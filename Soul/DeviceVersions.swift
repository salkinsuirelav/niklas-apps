// DeviceVersions.swift – welche App-Version läuft auf welchem Gerät?
//
// Jede App (Soul am iPhone + Mac, Pulse am iPhone) meldet beim Start ihren Stand nach Firebase:
//   users/<uid>/meta/devices  →  ein Feld pro App + Gerät, z. B. "Soul_<Geräte-ID>": { app, device, os, version, build, builtAt, lastSeen }
// Die Einstellungen lesen das Dokument und zeigen ALLE Geräte.
//
// „Aktuell“ oder nicht: Wir fragen GitHub, wann zuletzt etwas in <App>/ auf main geändert wurde.
// Ist das Repo privat, braucht es einmalig einen GitHub-Token (nur Lesen), siehe Einstellungen.
// Wurde die App auf einem Gerät VOR dieser Änderung gebaut, fehlt dort das Update (→ git pull + ▶).
//
// Achtung: Diese Datei gibt es zweimal (Soul/ und Pulse/), weil jedes Target seinen eigenen Ordner hat.
// Änderungen bitte in beiden Kopien machen – sie sind absichtlich identisch.

import SwiftUI
import FirebaseAuth
import FirebaseFirestore
#if os(iOS)
import UIKit
#endif

nonisolated struct DeviceVersion: Identifiable, Hashable, Sendable {
    let id: String          // Feldname im Dokument ("Soul_<Geräte-ID>")
    let app: String         // "Soul", "Pulse"
    let deviceId: String
    let device: String      // "iPhone", "iPad", "Mac"
    let os: String          // "iOS 26.1"
    let version: String     // "1.0 (1)"
    let builtAt: Date?
    let lastSeen: Date?
}

enum DeviceVersions {
    nonisolated static let repo = "salkinsuirelav/niklas-apps"
    /// Fine-grained GitHub-Token mit „Contents: Read-only“ nur für niklas-apps. Liegt nur lokal auf dem Gerät.
    nonisolated static let tokenKey = "githubToken"
    /// App → Ordner im Repo
    nonisolated static let repoPaths: [String: String] = ["Soul": "Soul", "Pulse": "Pulse", "Mood": "Mood"]

    // MARK: Dieses Gerät

    /// Wann diese App gebaut wurde = Änderungsdatum der ausführbaren Datei (Xcode schreibt sie bei jedem Build neu)
    static let builtAt: Date? = {
        let fm = FileManager.default
        for path in [Bundle.main.executablePath, Bundle.main.path(forResource: "Info", ofType: "plist")].compactMap({ $0 }) {
            if let d = (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date { return d }
        }
        return nil
    }()

    static var version: String {
        let i = Bundle.main.infoDictionary ?? [:]
        let v = i["CFBundleShortVersionString"] as? String ?? "?"
        let b = i["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }

    static var deviceKind: String {
        #if os(macOS)
        return "Mac"
        #else
        return UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
    }

    static var osText: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        #if os(macOS)
        let name = "macOS"
        #else
        let name = UIDevice.current.userInterfaceIdiom == .pad ? "iPadOS" : "iOS"
        #endif
        return "\(name) \(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : "")
    }

    /// Geräte-ID: am iPhone die Hersteller-ID (gleich für Soul und Pulse → beide landen beim selben Gerät),
    /// am Mac eine einmal erzeugte ID.
    static var deviceId: String {
        #if os(iOS)
        if let v = UIDevice.current.identifierForVendor?.uuidString { return v }
        #endif
        let key = "deviceVersionsId"
        if let v = UserDefaults.standard.string(forKey: key) { return v }
        let v = UUID().uuidString
        UserDefaults.standard.set(v, forKey: key)
        return v
    }

    // MARK: Melden

    private static var authHandle: AuthStateDidChangeListenerHandle?

    /// Einmal beim App-Start aufrufen: meldet den Stand, sobald jemand angemeldet ist.
    static func startReporting(app: String) {
        guard authHandle == nil else { return }
        authHandle = Auth.auth().addStateDidChangeListener { _, user in
            if let uid = user?.uid { report(app: app, uid: uid) }
        }
    }

    static func report(app: String, uid: String) {
        var entry: [String: Any] = [
            "app": app,
            "deviceId": deviceId,
            "device": deviceKind,
            "os": osText,
            "version": version,
            "lastSeen": Timestamp(date: Date()),
        ]
        if let builtAt { entry["builtAt"] = Timestamp(date: builtAt) }
        doc(uid).setData(["\(app)_\(deviceId)": entry], merge: true)
    }

    // MARK: Lesen

    static func doc(_ uid: String) -> DocumentReference {
        Firestore.firestore().collection("users").document(uid).collection("meta").document("devices")
    }

    nonisolated static func fetchAll(uid: String) async throws -> [DeviceVersion] {
        let d = try await Firestore.firestore()
            .collection("users").document(uid)
            .collection("meta").document("devices")
            .getDocument().data() ?? [:]
        return d.compactMap { key, value -> DeviceVersion? in
            guard let m = value as? [String: Any], let app = m["app"] as? String else { return nil }
            return DeviceVersion(
                id: key,
                app: app,
                deviceId: m["deviceId"] as? String ?? key,
                device: m["device"] as? String ?? "?",
                os: m["os"] as? String ?? "",
                version: m["version"] as? String ?? "?",
                builtAt: (m["builtAt"] as? Timestamp)?.dateValue(),
                lastSeen: (m["lastSeen"] as? Timestamp)?.dateValue()
            )
        }
    }

    nonisolated struct RepoChange: Hashable, Sendable {
        let date: Date
        let message: String
    }

    /// Letzte Änderung an <App>/ auf main (GitHub-API; mit Token aus den Einstellungen, falls das Repo privat ist)
    nonisolated static func latestChange(app: String) async -> RepoChange? {
        guard let path = repoPaths[app],
              let url = URL(string: "https://api.github.com/repos/\(repo)/commits?sha=main&per_page=1&path=\(path)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let token = (UserDefaults.standard.string(forKey: tokenKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !token.isEmpty { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }   // nur nötig, wenn das Repo privat ist
        req.timeoutInterval = 15
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let commit = list.first?["commit"] as? [String: Any],
              let committer = commit["committer"] as? [String: Any],
              let dateText = committer["date"] as? String,
              let date = ISO8601DateFormatter().date(from: dateText) else { return nil }
        let message = (commit["message"] as? String ?? "").components(separatedBy: "\n").first ?? ""
        return RepoChange(date: date, message: message)
    }

    // MARK: Formatieren (Formatter nur einmal anlegen – sonst wird's langsam)

    static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "dd.MM. HH:mm"
        return f
    }()

    static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.unitsStyle = .short
        return f
    }()

    static func stamp(_ d: Date?) -> String { d.map { stampFormatter.string(from: $0) } ?? "–" }
    static func ago(_ d: Date?) -> String {
        guard let d else { return "–" }
        return Date().timeIntervalSince(d) < 60 ? "gerade eben" : relativeFormatter.localizedString(for: d, relativeTo: Date())
    }
}

// MARK: - Ansicht für die Einstellungen

/// Liste aller Geräte mit ihren App-Ständen. Passt in eine Form-Section (Soul) und in eine Karte (Pulse).
struct DeviceVersionsList: View {
    let currentApp: String
    @State private var devices: [DeviceVersion] = []
    @State private var latest: [String: DeviceVersions.RepoChange] = [:]
    @State private var loading = true
    @State private var error: String?
    @AppStorage(DeviceVersions.tokenKey) private var githubToken = ""

    private var thisDevice: String { DeviceVersions.deviceId }

    /// Gruppiert nach Gerät, dieses Gerät zuerst, danach zuletzt benutzte
    private var groups: [(id: String, title: String, os: String, apps: [DeviceVersion])] {
        let byDevice = Dictionary(grouping: devices, by: \.deviceId)
        return byDevice.map { id, apps in
            let first = apps[0]
            let title = id == thisDevice ? (first.device == "Mac" ? "Dieser Mac" : "Dieses \(first.device)") : first.device
            return (id, title, first.os, apps.sorted { $0.app < $1.app })
        }
        .sorted { a, b in
            if a.id == thisDevice { return true }
            if b.id == thisDevice { return false }
            let la = a.apps.compactMap(\.lastSeen).max() ?? .distantPast
            let lb = b.apps.compactMap(\.lastSeen).max() ?? .distantPast
            return la > lb
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if loading && devices.isEmpty {
                ProgressView().frame(maxWidth: .infinity)
            } else if let error, devices.isEmpty {
                Text(error).font(.system(size: 13)).foregroundStyle(.red)
            } else {
                ForEach(groups, id: \.id) { g in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: g.title.hasSuffix("Mac") ? "laptopcomputer" : "iphone")
                            Text(g.title).font(.system(size: 15, weight: .semibold))
                            Text(g.os).font(.system(size: 13)).foregroundStyle(.secondary)
                        }
                        ForEach(g.apps) { row($0) }
                    }
                }
                if !latest.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Neuester Stand auf GitHub").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                        ForEach(latest.keys.sorted(), id: \.self) { app in
                            if let c = latest[app] {
                                Text("\(app): \(DeviceVersions.stamp(c.date)) · \(c.message)")
                                    .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
                if latest.isEmpty && !loading {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("GitHub-Token (für „Aktuell / Update fehlt“)").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                        SecureField("github_pat_…", text: $githubToken)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 13))
                            .onSubmit { Task { await load() } }
                        Text("Fine-grained Token, nur Repo niklas-apps, Contents: Read-only. Bleibt auf diesem Gerät.")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .padding(.top, 2)
                }
            }
            Button { Task { await load() } } label: { Label("Aktualisieren", systemImage: "arrow.clockwise") }
                .buttonStyle(.borderless)
                .font(.system(size: 14))
        }
        .padding(.vertical, 4)
        .task { await load() }
    }

    private func row(_ d: DeviceVersion) -> some View {
        let state = status(d)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(d.app) \(d.version)").font(.system(size: 14, weight: .medium))
                Text("gebaut \(DeviceVersions.stamp(d.builtAt)) · geöffnet \(DeviceVersions.ago(d.lastSeen))")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let state {
                Text(state.text)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(state.color)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(state.color.opacity(0.14), in: Capsule())
                    .fixedSize()
            }
        }
    }

    /// aktuell = nach der letzten Änderung auf GitHub gebaut. 2 Min Puffer für Uhren-Abweichung.
    private func status(_ d: DeviceVersion) -> (text: String, color: Color)? {
        guard let built = d.builtAt, let change = latest[d.app] else { return nil }
        return built.addingTimeInterval(120) >= change.date ? ("Aktuell", .green) : ("Update fehlt", .orange)
    }

    private func load() async {
        loading = true
        defer { loading = false }
        guard let uid = Auth.auth().currentUser?.uid else { error = "Nicht angemeldet"; return }
        DeviceVersions.report(app: currentApp, uid: uid)          // eigenen Stand frisch halten
        do {
            devices = try await DeviceVersions.fetchAll(uid: uid)
            error = nil
        } catch {
            self.error = "Geräte konnten nicht geladen werden (offline?)"
        }
        var result: [String: DeviceVersions.RepoChange] = [:]
        for app in Set(devices.map(\.app)).union([currentApp]) {
            if let c = await DeviceVersions.latestChange(app: app) { result[app] = c }
        }
        latest = result
    }
}
