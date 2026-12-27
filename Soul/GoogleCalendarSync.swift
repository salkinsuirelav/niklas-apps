// GoogleCalendarSync.swift – Soul-Termine in einen eigenen Google-Kalender „Soul“ spiegeln
//
// Warum: KI-Assistenten (ChatGPT, Claude …) können Google Calendar lesen, aber nicht Soul/Firestore.
// Richtung: nur Soul → Google. Änderungen im Google-Kalender werden beim nächsten Abgleich überschrieben.
//
// Was kommt rein: Aufgaben mit Datum UND Uhrzeit (offen und erledigt), 7 Tage zurück bis 90 Tage voraus.
// Dauer = task.duration (Feld „Bis“ im Blatt). Aufgaben ohne Uhrzeit bleiben draußen.
//
// Anmeldung: derselbe Google-iOS-Client wie Mail (Client-ID aus Mail → Konten), eigenes Refresh-Token
// mit dem engen Recht „calendar.app.created“: Soul sieht und ändert NUR den Kalender, den es selbst angelegt hat.
// Die Kalender-ID liegt in Firestore (meta/gcal), damit iPhone und Mac denselben Kalender benutzen.
//
// Termin-IDs sind fest aus der Aufgaben-ID abgeleitet → mehrfaches Abgleichen (iPhone + Mac) erzeugt keine Doppelten.

import Foundation
import CryptoKit
import FirebaseFirestore

@MainActor
@Observable
final class GoogleCalendarSync {
    static let shared = GoogleCalendarSync()

    var error: String?
    var syncing = false
    var lastSync: Date? = UserDefaults.standard.object(forKey: "gcalLastSync") as? Date
    var account: String? = UserDefaults.standard.string(forKey: "gcalAccount")
    var isSignedIn: Bool { Keychain.get("gcalRefresh") != nil }

    private var accessToken: String?
    private var tokenExpiry = Date.distantPast
    private var calendarId: String?
    private var pending: Task<Void, Never>?
    private var lastSignature = ""

    static let scope = "https://www.googleapis.com/auth/calendar.app.created"
    var clientId: String { UserDefaults.standard.string(forKey: "gmailClientId") ?? "" }
    var redirectScheme: String {
        "com.googleusercontent.apps." + clientId.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
    }
    var redirectURI: String { redirectScheme + ":/oauth2redirect" }

    // MARK: Anmelden (PKCE, wie Mail)

    func loginRequest() -> MailStore.LoginRequest? {
        guard !clientId.isEmpty else { return nil }
        let verifier = MailStore.randomString(64)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = [
            .init(name: "client_id", value: clientId),
            .init(name: "redirect_uri", value: redirectURI),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: Self.scope + " email"),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "prompt", value: "consent"),
        ]
        return MailStore.LoginRequest(url: c.url!, verifier: verifier, scheme: redirectScheme)
    }

    func finishLogin(callback: URL, verifier: String, store: TaskStore) async {
        guard let code = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "code" })?.value else {
            error = "Kein Code von Google erhalten."
            return
        }
        do {
            let j = try await MailStore.tokenRequest([
                "code": code, "client_id": clientId, "redirect_uri": redirectURI,
                "grant_type": "authorization_code", "code_verifier": verifier,
            ])
            guard let refresh = j["refresh_token"] as? String else { throw MailError.auth("kein Refresh-Token") }
            Keychain.set(refresh, for: "gcalRefresh")
            accessToken = j["access_token"] as? String
            tokenExpiry = Date().addingTimeInterval((j["expires_in"] as? Double ?? 3600) - 60)
            if let t = accessToken, let info = try? await Self.request("https://www.googleapis.com/oauth2/v3/userinfo", token: t) {
                account = info["email"] as? String
                UserDefaults.standard.set(account, forKey: "gcalAccount")
            }
            error = nil
            lastSignature = ""
            await sync(store)
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Trennen: nur auf diesem Gerät abmelden. Der Kalender in Google bleibt stehen (löschen nur von Hand in Google).
    func logout() {
        Keychain.set(nil, for: "gcalRefresh")
        accessToken = nil
        account = nil
        calendarId = nil
        lastSignature = ""
        UserDefaults.standard.removeObject(forKey: "gcalAccount")
    }

    private func token() async throws -> String {
        if let accessToken, Date() < tokenExpiry { return accessToken }
        guard let refresh = Keychain.get("gcalRefresh"), !clientId.isEmpty else { throw MailError.notSetUp }
        let j = try await MailStore.tokenRequest(["client_id": clientId, "refresh_token": refresh, "grant_type": "refresh_token"])
        guard let t = j["access_token"] as? String else { throw MailError.auth(j["error"] as? String ?? "?") }
        accessToken = t
        tokenExpiry = Date().addingTimeInterval((j["expires_in"] as? Double ?? 3600) - 60)
        return t
    }

    // MARK: Abgleich

    /// Nach jeder Änderung an den Aufgaben: 4 s warten (mehrere Änderungen zusammenfassen), dann abgleichen.
    func schedule(_ store: TaskStore) {
        guard isSignedIn else { return }
        let sig = Self.signature(Self.desired(store.tasks))
        guard sig != lastSignature else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            await self?.sync(store)
        }
    }

    func sync(_ store: TaskStore) async {
        guard isSignedIn, !syncing, let uid = store.currentUID else { return }
        syncing = true
        defer { syncing = false }
        let want = Self.desired(store.tasks)
        let sig = Self.signature(want)
        do {
            let t = try await token()
            let cal = try await ensureCalendar(uid: uid, token: t)
            try await Self.reconcile(calendarId: cal, want: want, token: t)
            lastSignature = sig
            lastSync = Date()
            UserDefaults.standard.set(lastSync, forKey: "gcalLastSync")
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Kalender „Soul“ finden oder anlegen. ID in Firestore, damit alle Geräte denselben nutzen.
    private func ensureCalendar(uid: String, token: String) async throws -> String {
        if let calendarId { return calendarId }
        let ref = Firestore.firestore().collection("users").document(uid).collection("meta").document("gcal")
        if let id = try? await ref.getDocument().data()?["calendarId"] as? String,
           (try? await Self.request(Self.api + "calendars/" + Self.enc(id), token: token)) != nil {
            calendarId = id
            return id
        }
        let made = try await Self.request(Self.api + "calendars", method: "POST",
                                          body: ["summary": "Soul", "description": "Termine aus der Soul-App (nur lesen – wird automatisch überschrieben)",
                                                 "timeZone": TimeZone.current.identifier], token: token)
        guard let id = made["id"] as? String else { throw MailError.auth("Kalender nicht angelegt") }
        try await ref.setData(["calendarId": id, "updatedAt": TaskStore.nowMs()], merge: true)
        calendarId = id
        return id
    }

    // MARK: Was soll im Kalender stehen?

    nonisolated struct Event: Sendable, Equatable {
        let id: String           // Google-Termin-ID (aus der Aufgaben-ID)
        let summary: String
        let description: String
        let start: String        // "2026-12-16T14:00:00" (lokale Zeit)
        let end: String
    }

    static let windowBack = 7, windowAhead = 90

    nonisolated static func desired(_ tasks: [TaskItem]) -> [Event] {
        let today = DateText.today()
        let from = DateText.addDays(today, -windowBack), to = DateText.addDays(today, windowAhead)
        // Termin-Serien: jeden Termin im Fenster einzeln eintragen (der erste behält die ID der Aufgabe)
        return tasks.flatMap { t in t.occurrences(from: from, to: to).map { (t, $0) } }.compactMap { (t: TaskItem, d: String) -> Event? in
            guard let tm = t.time,
                  let start = DateText.date(from: d).flatMap({ day in DateText.time(from: tm).map { combine(day, $0) } }) else { return nil }
            let end = start.addingTimeInterval(Double(max(15, t.duration)) * 60)
            var desc = t.isDone ? "✓ erledigt" : ""
            let notes = t.notes.trimmingCharacters(in: .whitespacesAndNewlines)
            if !notes.isEmpty { desc += (desc.isEmpty ? "" : "\n\n") + notes }
            return Event(id: eventId(d == t.date ? t.id : "\(t.id)|\(d)"), summary: (t.isDone ? "✓ " : "") + t.title, description: desc,
                         start: local(start), end: local(end))
        }
        .sorted { $0.id < $1.id }
    }

    nonisolated static func signature(_ e: [Event]) -> String {
        e.map { "\($0.id)|\($0.summary)|\($0.start)|\($0.end)|\($0.description.count)" }.joined(separator: "\n")
    }

    /// Google erlaubt in IDs nur 0-9 und a-v → Aufgaben-ID als Hex (0-9a-f) schreiben
    nonisolated static func eventId(_ taskId: String) -> String {
        "50" + Data(taskId.utf8).map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func combine(_ day: Date, _ time: Date) -> Date {
        let cal = DateText.calendar
        let hm = cal.dateComponents([.hour, .minute], from: time)
        return cal.date(bySettingHour: hm.hour ?? 0, minute: hm.minute ?? 0, second: 0, of: day) ?? day
    }

    nonisolated static func local(_ d: Date) -> String {
        let c = DateText.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: d)
        return String(format: "%04d-%02d-%02dT%02d:%02d:00", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0)
    }

    // MARK: Google Calendar API

    nonisolated static let api = "https://www.googleapis.com/calendar/v3/"

    nonisolated static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s
    }

    /// Vorhandene Termine holen, dann nur Unterschiede schreiben (neu / ändern / löschen)
    nonisolated static func reconcile(calendarId: String, want: [Event], token: String) async throws {
        let base = api + "calendars/" + enc(calendarId) + "/events"
        let tz = TimeZone.current.identifier
        var have: [String: [String: Any]] = [:]
        var page: String? = nil
        repeat {
            var url = base + "?maxResults=2500&showDeleted=false&singleEvents=true"
            if let page { url += "&pageToken=" + enc(page) }
            let j = try await request(url, token: token)
            for e in j["items"] as? [[String: Any]] ?? [] { if let id = e["id"] as? String { have[id] = e } }
            page = j["nextPageToken"] as? String
        } while page != nil

        for e in want {
            let body: [String: Any] = [
                "id": e.id, "summary": e.summary, "description": e.description, "status": "confirmed",
                "start": ["dateTime": e.start, "timeZone": tz], "end": ["dateTime": e.end, "timeZone": tz],
                "reminders": ["useDefault": false],      // erinnern tut Soul selbst
                "transparency": e.summary.hasPrefix("✓ ") ? "transparent" : "opaque",
            ]
            if let old = have.removeValue(forKey: e.id) {
                let same = old["summary"] as? String == e.summary
                    && (old["description"] as? String ?? "") == e.description
                    && sameTime(old["start"], e.start) && sameTime(old["end"], e.end)
                if !same { _ = try await request(base + "/" + e.id, method: "PUT", body: body, token: token) }
            } else {
                do {
                    _ = try await request(base, method: "POST", body: body, token: token)
                } catch MailError.http(409, _) {
                    // ID gab es schon (früher gelöscht oder anderes Gerät war schneller) → überschreiben
                    _ = try await request(base + "/" + e.id, method: "PUT", body: body, token: token)
                }
            }
        }
        // Was übrig ist, gibt es in Soul nicht mehr (gelöscht, Uhrzeit entfernt, verschoben aus dem Fenster)
        for id in have.keys {
            do { _ = try await request(base + "/" + id, method: "DELETE", token: token) }
            catch MailError.http(410, _) {} catch MailError.http(404, _) {}
        }
    }

    /// Google liefert "2026-12-16T14:00:00+09:00" – nur Datum + Uhrzeit vergleichen
    nonisolated static func sameTime(_ g: Any?, _ local: String) -> Bool {
        guard let s = (g as? [String: Any])?["dateTime"] as? String else { return false }
        return s.prefix(16) == local.prefix(16)
    }

    nonisolated static func request(_ url: String, method: String = "GET", body: [String: Any]? = nil, token: String) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: url)!)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (200..<300).contains(code) else {
            throw MailError.http(code, (j["error"] as? [String: Any])?["message"] as? String ?? "")
        }
        return j
    }
}
