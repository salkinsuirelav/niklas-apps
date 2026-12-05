// MailModel.swift – Gmail direkt aus der App (ohne Server)
//
// Anmeldung: Google "iOS"-OAuth-Client + PKCE. So braucht die App KEIN Client-Secret und
// bleibt dauerhaft angemeldet (Refresh-Token liegt nur im Schlüsselbund dieses Geräts).
// Die Client-ID trägst du einmal in der App ein (Mail → Einrichten). Mails landen nie in Firebase.

import Foundation
import CryptoKit
import Security

nonisolated struct MailItem: Identifiable, Sendable, Hashable {
    let id: String
    let threadId: String
    var from: String
    var fromAddress: String
    var subject: String
    var snippet: String
    var date: Date
    var unread: Bool
    var messageId: String       // Header "Message-ID" (für Antworten)
    var source = "gmail"        // "gmail" oder "icloud"
    var uid = 0                 // iCloud: Nummer der Mail im Postfach
}

nonisolated enum MailError: LocalizedError {
    case notSetUp, auth(String), http(Int, String)
    var errorDescription: String? {
        switch self {
        case .notSetUp: "Gmail ist noch nicht eingerichtet."
        case .auth(let m): "Anmeldung fehlgeschlagen: \(m)"
        case .http(let c, let m): "Gmail antwortet mit \(c): \(m)"
        }
    }
}

// MARK: - Schlüsselbund

nonisolated enum Keychain {
    static func set(_ value: String?, for key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "soul.mail", kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
        guard let value else { return }
        var add = q
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "soul.mail",
                                kSecAttrAccount as String: key, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
}

// MARK: - Gmail

@MainActor
@Observable
final class MailStore {
    var items: [MailItem] = []
    var loading = false
    var error: String?
    var account: String? = UserDefaults.standard.string(forKey: "gmailAccount")

    private var accessToken: String?
    private var tokenExpiry = Date.distantPast

    var clientId: String { UserDefaults.standard.string(forKey: "gmailClientId") ?? "" }
    var isSignedIn: Bool { Keychain.get("refresh") != nil }

    /// "123-abc.apps.googleusercontent.com" → "com.googleusercontent.apps.123-abc"
    var redirectScheme: String {
        "com.googleusercontent.apps." + clientId.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
    }
    var redirectURI: String { redirectScheme + ":/oauth2redirect" }

    // MARK: Anmelden (PKCE)

    struct LoginRequest { let url: URL; let verifier: String; let scheme: String }

    func loginRequest() -> LoginRequest? {
        guard !clientId.isEmpty else { return nil }
        let verifier = Self.randomString(64)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = [
            .init(name: "client_id", value: clientId),
            .init(name: "redirect_uri", value: redirectURI),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: "https://www.googleapis.com/auth/gmail.modify email"),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "prompt", value: "consent"),
        ]
        return LoginRequest(url: c.url!, verifier: verifier, scheme: redirectScheme)
    }

    /// Rückkehr von Google: Code gegen Tokens tauschen
    func finishLogin(callback: URL, verifier: String) async {
        guard let code = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "code" })?.value else {
            error = "Kein Code von Google erhalten."
            return
        }
        do {
            let j = try await Self.tokenRequest([
                "code": code, "client_id": clientId, "redirect_uri": redirectURI,
                "grant_type": "authorization_code", "code_verifier": verifier,
            ])
            guard let refreshToken = j["refresh_token"] as? String else { throw MailError.auth("kein Refresh-Token") }
            Keychain.set(refreshToken, for: "refresh")
            accessToken = j["access_token"] as? String
            tokenExpiry = Date().addingTimeInterval((j["expires_in"] as? Double ?? 3600) - 60)
            let profile = try await api("profile")
            account = profile["emailAddress"] as? String
            UserDefaults.standard.set(account, forKey: "gmailAccount")
            error = nil
            await refresh()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func logout() {
        Keychain.set(nil, for: "refresh")
        accessToken = nil
        items = []
        account = nil
        UserDefaults.standard.removeObject(forKey: "gmailAccount")
    }

    private func token() async throws -> String {
        if let accessToken, Date() < tokenExpiry { return accessToken }
        guard let refreshToken = Keychain.get("refresh"), !clientId.isEmpty else { throw MailError.notSetUp }
        let j = try await Self.tokenRequest(["client_id": clientId, "refresh_token": refreshToken, "grant_type": "refresh_token"])
        guard let t = j["access_token"] as? String else { throw MailError.auth(j["error"] as? String ?? "?") }
        accessToken = t
        tokenExpiry = Date().addingTimeInterval((j["expires_in"] as? Double ?? 3600) - 60)
        return t
    }

    // MARK: Lesen

    func refresh() async {
        guard isSignedIn else { return }
        loading = true
        defer { loading = false }
        do {
            let list = try await api("messages?labelIds=INBOX&maxResults=40")
            let ids = (list["messages"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
            var out: [MailItem] = []
            try await withThrowingTaskGroup(of: MailItem?.self) { group in
                for id in ids {
                    let t = try await token()
                    group.addTask { try await Self.fetchMeta(id: id, token: t) }
                }
                for try await m in group { if let m { out.append(m) } }
            }
            items = out.sorted { $0.date > $1.date }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Text einer Mail (text/plain bevorzugt, sonst HTML ohne Tags)
    func body(_ m: MailItem) async -> String {
        do {
            let j = try await api("messages/\(m.id)?format=full")
            return Self.extractText(j["payload"] as? [String: Any] ?? [:]) ?? m.snippet
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: Ändern

    func archive(_ m: MailItem) async { await modify(m, remove: ["INBOX"]); items.removeAll { $0.id == m.id } }
    func markRead(_ m: MailItem) async {
        guard m.unread else { return }
        if let i = items.firstIndex(of: m) { items[i].unread = false }
        await modify(m, remove: ["UNREAD"])
    }
    func trash(_ m: MailItem) async {
        items.removeAll { $0.id == m.id }
        _ = try? await api("messages/\(m.id)/trash", method: "POST", body: [:])
    }
    private func modify(_ m: MailItem, remove: [String]) async {
        _ = try? await api("messages/\(m.id)/modify", method: "POST", body: ["removeLabelIds": remove])
    }

    /// Senden (neue Mail oder Antwort)
    func send(to: String, subject: String, text: String, replyTo: MailItem? = nil) async -> Bool {
        var headers = [
            "To: \(to)",
            "Subject: =?UTF-8?B?\(Data(subject.utf8).base64EncodedString())?=",
            "MIME-Version: 1.0",
            "Content-Type: text/plain; charset=UTF-8",
            "Content-Transfer-Encoding: base64",
        ]
        if let r = replyTo, !r.messageId.isEmpty {
            headers += ["In-Reply-To: \(r.messageId)", "References: \(r.messageId)"]
        }
        let raw = headers.joined(separator: "\r\n") + "\r\n\r\n" + Data(text.utf8).base64EncodedString(options: .lineLength76Characters)
        var body: [String: Any] = ["raw": Data(raw.utf8).base64URL]
        if let r = replyTo { body["threadId"] = r.threadId }
        do {
            _ = try await api("messages/send", method: "POST", body: body)
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    // MARK: Netzwerk

    private func api(_ path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> [String: Any] {
        try await Self.call(path, method: method, body: body, token: try await token())
    }

    nonisolated static func call(_ path: String, method: String = "GET", body: [String: Any]? = nil, token: String) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/" + path)!)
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

    nonisolated static func tokenRequest(_ form: [String: String]) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var c = URLComponents()
        c.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
        req.httpBody = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let (data, _) = try await URLSession.shared.data(for: req)
        let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if let e = j["error"] as? String { throw MailError.auth((j["error_description"] as? String) ?? e) }
        return j
    }

    nonisolated static func fetchMeta(id: String, token: String) async throws -> MailItem? {
        let j = try await call("messages/\(id)?format=metadata&metadataHeaders=From&metadataHeaders=Subject&metadataHeaders=Message-ID", token: token)
        let hs = ((j["payload"] as? [String: Any])?["headers"] as? [[String: Any]]) ?? []
        func h(_ n: String) -> String { hs.first { ($0["name"] as? String)?.lowercased() == n.lowercased() }?["value"] as? String ?? "" }
        let from = h("From")
        let name = from.components(separatedBy: "<").first?.trimmingCharacters(in: CharacterSet(charactersIn: " \"")) ?? from
        let addr = from.components(separatedBy: "<").last?.replacingOccurrences(of: ">", with: "") ?? from
        let ms = Double(j["internalDate"] as? String ?? "0") ?? 0
        return MailItem(id: id, threadId: j["threadId"] as? String ?? id, from: name.isEmpty ? addr : name, fromAddress: addr,
                        subject: h("Subject").isEmpty ? "(kein Betreff)" : h("Subject"),
                        snippet: (j["snippet"] as? String ?? "").replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&quot;", with: "\""),
                        date: Date(timeIntervalSince1970: ms / 1000),
                        unread: (j["labelIds"] as? [String] ?? []).contains("UNREAD"), messageId: h("Message-ID"))
    }

    nonisolated static func extractText(_ part: [String: Any]) -> String? {
        let mime = part["mimeType"] as? String ?? ""
        if let data = (part["body"] as? [String: Any])?["data"] as? String, let d = Data(base64URL: data), let s = String(data: d, encoding: .utf8) {
            if mime == "text/plain" { return s }
            if mime == "text/html" { return stripHTML(s) }
        }
        let parts = part["parts"] as? [[String: Any]] ?? []
        if let plain = parts.first(where: { ($0["mimeType"] as? String) == "text/plain" }), let s = extractText(plain) { return s }
        for p in parts { if let s = extractText(p) { return s } }
        return nil
    }

    nonisolated static func stripHTML(_ html: String) -> String {
        var s = html.replacingOccurrences(of: "<(style|script)[^>]*>[\\s\\S]*?</\\1>", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "<br\\s*/?>|</p>|</div>|</tr>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (a, b) in [("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'")] {
            s = s.replacingOccurrences(of: a, with: b)
        }
        return s.replacingOccurrences(of: "\n\\s*\n\\s*\n+", with: "\n\n", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated static func randomString(_ n: Int) -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return String((0..<n).map { _ in chars.randomElement()! })
    }
}

extension Data {
    nonisolated var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    nonisolated init?(base64URL s: String) {
        var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        self.init(base64Encoded: b)
    }
}
