// ICloudMail.swift – iCloud-Mail direkt per IMAP (imap.mail.me.com:993), ohne Mac-Helfer
//
// Eine native App darf selbst Verbindungen aufbauen – das konnte die PWA nicht. Darum geht iCloud jetzt
// auch auf dem iPhone. Anmeldung: iCloud-Adresse + App-spezifisches Passwort (liegt nur im Schlüsselbund).
// Aufbau wie helper/mail-icloud.mjs: Befehl schicken, Antwort bis zur Zeile "<Tag> OK" lesen, zerlegen.

import Foundation
import Network

nonisolated enum IMAPError: LocalizedError {
    case failed(String)
    var errorDescription: String? { if case .failed(let m) = self { return m }; return nil }
}

// MARK: - Verbindung

/// Eine IMAP-Verbindung. Alles läuft nacheinander (ein Befehl, eine Antwort).
nonisolated final class IMAPConnection: @unchecked Sendable {
    private let conn: NWConnection
    private let queue = DispatchQueue(label: "soul.imap")
    private var buffer = Data()
    private var n = 0

    init(host: String = "imap.mail.me.com", port: UInt16 = 993) {
        conn = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: .tls)
    }

    func open(user: String, password: String) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            var done = false
            conn.stateUpdateHandler = { state in
                guard !done else { return }
                switch state {
                case .ready: done = true; c.resume()
                case .failed(let e), .waiting(let e): done = true; c.resume(throwing: IMAPError.failed("iCloud nicht erreichbar: \(e.localizedDescription)"))
                default: break
                }
            }
            conn.start(queue: queue)
        }
        _ = try await readUntil { $0.range(of: Data("\r\n".utf8)) != nil }   // Begrüßung "* OK"
        buffer = Data()
        do { _ = try await command("LOGIN \(Self.q(user)) \(Self.q(password))") }
        catch { throw IMAPError.failed("iCloud lehnt die Anmeldung ab. Stimmt das App-spezifische Passwort?") }
    }

    func close() {
        conn.send(content: Data("Z LOGOUT\r\n".utf8), completion: .contentProcessed { _ in })
        conn.cancel()
    }

    /// Befehl senden und die komplette Antwort (als Latin-1-Text = Bytes 1:1) zurückgeben
    func command(_ text: String) async throws -> String {
        n += 1
        let tag = "S\(n)"
        try await send(Data("\(tag) \(text)\r\n".utf8))
        let marker = Data("\r\n\(tag) ".utf8), start = Data("\(tag) ".utf8)
        let data = try await readUntil { buf in
            // fertig, sobald eine Zeile mit unserem Tag beginnt und mit \r\n endet
            let r = buf.starts(with: start) ? buf.startIndex..<buf.startIndex : buf.range(of: marker)
            guard let r else { return false }
            return buf[r.upperBound...].range(of: Data("\r\n".utf8)) != nil
        }
        let s = String(data: data, encoding: .isoLatin1) ?? ""   // Latin-1 = jedes Byte ein Zeichen
        let lines = s.components(separatedBy: "\r\n")
        guard let status = lines.last(where: { $0.hasPrefix(tag + " ") }) else { throw IMAPError.failed("Unerwartete Antwort von iCloud") }
        if !status.dropFirst(tag.count + 1).uppercased().hasPrefix("OK") {
            throw IMAPError.failed("iCloud: " + String(status.dropFirst(tag.count + 1).prefix(160)))
        }
        return s
    }

    private func send(_ d: Data) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            conn.send(content: d, completion: .contentProcessed { e in
                if let e { c.resume(throwing: IMAPError.failed(e.localizedDescription)) } else { c.resume() }
            })
        }
    }

    /// So lange lesen, bis `done(buffer)` stimmt. Gibt alles bis dahin zurück und leert den Puffer.
    private func readUntil(_ done: @escaping (Data) -> Bool) async throws -> Data {
        while !done(buffer) {
            let chunk: Data = try await withCheckedThrowingContinuation { c in
                conn.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { data, _, isComplete, e in
                    if let e { c.resume(throwing: IMAPError.failed(e.localizedDescription)) }
                    else if let data, !data.isEmpty { c.resume(returning: data) }
                    else if isComplete { c.resume(throwing: IMAPError.failed("Verbindung zu iCloud getrennt.")) }
                    else { c.resume(returning: Data()) }
                }
            }
            buffer.append(chunk)
        }
        let out = buffer
        buffer = Data()
        return out
    }

    static func q(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

// MARK: - MIME (wie walk()/words() im Helfer)

nonisolated enum MIME {
    /// Latin-1-Text (Bytes 1:1) → echte Bytes
    static func bytes(_ s: String) -> Data { s.data(using: .isoLatin1) ?? Data(s.utf8) }

    static func decode(_ d: Data, charset: String?) -> String {
        let cs = (charset ?? "utf-8").lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
        let enc: String.Encoding = switch cs {
        case "iso-8859-1", "latin1", "iso-8859-15": .isoLatin1
        case "windows-1252", "cp1252": .windowsCP1252
        case "us-ascii", "ascii": .ascii
        default: .utf8
        }
        return String(data: d, encoding: enc) ?? String(decoding: d, as: UTF8.self)
    }

    /// Kopfzeile mit rohen 8-Bit-Zeichen: als UTF-8 lesen, wenn es passt
    static func raw(_ s: String) -> String {
        guard s.unicodeScalars.contains(where: { $0.value > 0x7f }) else { return s }
        return String(data: bytes(s), encoding: .utf8) ?? s
    }

    /// =?utf-8?B?...?= und =?iso-8859-1?Q?...?=
    static func words(_ input: String) -> String {
        let s = raw(input)
        guard s.contains("=?"), let re = try? NSRegularExpression(pattern: "=\\?([^?*]+)(?:\\*[^?]*)?\\?([bBqQ])\\?([^?]*)\\?=(\\s+(?==\\?))?") else { return s }
        var out = ""
        var last = s.startIndex
        for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            guard let r = Range(m.range, in: s), let cs = Range(m.range(at: 1), in: s),
                  let kind = Range(m.range(at: 2), in: s), let txt = Range(m.range(at: 3), in: s) else { continue }
            out += s[last..<r.lowerBound]
            let t = String(s[txt])
            let d: Data = s[kind].uppercased() == "B"
                ? (Data(base64Encoded: padded(t)) ?? Data())
                : qp(t.replacingOccurrences(of: "_", with: " "))
            out += decode(d, charset: String(s[cs]))
            last = r.upperBound
        }
        return out + s[last...]
    }

    static func padded(_ s: String) -> String {
        var b = s.filter { $0.isLetter || $0.isNumber || $0 == "+" || $0 == "/" }
        while b.count % 4 != 0 { b += "=" }
        return b
    }

    static func qp(_ s: String) -> Data {
        var out = Data()
        let b = Array(s.replacingOccurrences(of: "=\r\n", with: "").replacingOccurrences(of: "=\n", with: "").unicodeScalars)
        var i = 0
        while i < b.count {
            if b[i] == "=", i + 2 < b.count, let v = UInt8(String(b[i + 1]) + String(b[i + 2]), radix: 16) {
                out.append(v); i += 3
            } else {
                out.append(UInt8(truncatingIfNeeded: b[i].value)); i += 1
            }
        }
        return out
    }

    static func split(_ raw: String) -> (head: String, body: String) {
        if let r = raw.range(of: "\r\n\r\n") ?? raw.range(of: "\n\n") { return (String(raw[..<r.lowerBound]), String(raw[r.upperBound...])) }
        return (raw, "")
    }

    static func headers(_ head: String) -> [String: String] {
        var h: [String: String] = [:]
        let unfolded = head.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n[ \t]+", with: " ", options: .regularExpression)
        for l in unfolded.components(separatedBy: "\n") {
            guard let i = l.firstIndex(of: ":") else { continue }
            let k = l[..<i].trimmingCharacters(in: .whitespaces).lowercased()
            if h[k] == nil { h[k] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces) }
        }
        return h
    }

    /// "text/plain; charset=utf-8" → ("text/plain", ["charset": "utf-8"])
    static func ctype(_ v: String) -> (type: String, p: [String: String]) {
        let parts = v.components(separatedBy: ";")
        var p: [String: String] = [:]
        for x in parts.dropFirst() {
            guard let i = x.firstIndex(of: "=") else { continue }
            p[x[..<i].trimmingCharacters(in: .whitespaces).lowercased()] = x[x.index(after: i)...].trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
        }
        let t = parts.first?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        return (t.isEmpty ? "text/plain" : t, p)
    }

    static func body(_ body: String, cte: String?) -> Data {
        switch (cte ?? "").lowercased().trimmingCharacters(in: .whitespaces) {
        case "base64": Data(base64Encoded: padded(body)) ?? Data()
        case "quoted-printable": qp(body)
        default: bytes(body)
        }
    }

    /// Text einer Mail suchen: text/plain bevorzugt, sonst HTML
    static func text(_ raw: String, depth: Int = 0) -> (plain: String?, html: String?) {
        let (head, b) = split(raw)
        let h = headers(head)
        let ct = ctype(h["content-type"] ?? "text/plain")
        if ct.type.hasPrefix("multipart/"), let boundary = ct.p["boundary"], depth < 12 {
            var plain: String?, html: String?
            for part in b.components(separatedBy: "--" + boundary).dropFirst() where !part.hasPrefix("--") {
                let r = text(String(part.drop { $0 == "\r" || $0 == "\n" }), depth: depth + 1)
                plain = plain ?? r.plain
                html = html ?? r.html
            }
            return (plain, html)
        }
        let disp = (h["content-disposition"] ?? "").lowercased()
        if disp.hasPrefix("attachment") { return (nil, nil) }
        let s = decode(body(b, cte: h["content-transfer-encoding"]), charset: ct.p["charset"])
        if ct.type == "text/plain" { return (s, nil) }
        if ct.type == "text/html" { return (nil, s) }
        return (nil, nil)
    }
}

// MARK: - iCloud-Postfach

@MainActor
@Observable
final class ICloudMail {
    var items: [MailItem] = []
    var error: String?
    var user: String? = UserDefaults.standard.string(forKey: "icloudUser")
    private var folders: [String]?

    var isSetUp: Bool { user != nil && Keychain.get("icloud") != nil }

    func setUp(user: String, password: String) async -> Bool {
        let u = user.trimmingCharacters(in: .whitespaces).lowercased()
        let p = password.replacingOccurrences(of: " ", with: "")
        do {
            let c = IMAPConnection()
            try await c.open(user: u, password: p)
            c.close()
        } catch {
            self.error = error.localizedDescription
            return false
        }
        Keychain.set(p, for: "icloud")
        UserDefaults.standard.set(u, forKey: "icloudUser")
        self.user = u
        error = nil
        await refresh()
        return true
    }

    func remove() {
        Keychain.set(nil, for: "icloud")
        UserDefaults.standard.removeObject(forKey: "icloudUser")
        user = nil
        items = []
    }

    /// Verbindung auf, Arbeit erledigen, Verbindung zu
    private func with<T>(_ work: (IMAPConnection) async throws -> T) async throws -> T {
        guard let user, let pass = Keychain.get("icloud") else { throw IMAPError.failed("iCloud ist nicht eingerichtet.") }
        let c = IMAPConnection()
        try await c.open(user: user, password: pass)
        defer { c.close() }
        return try await work(c)
    }

    func refresh() async {
        guard isSetUp else { return }
        do {
            let list: [MailItem] = try await with { (c: IMAPConnection) async throws -> [MailItem] in
                let sel = try await c.command("SELECT INBOX")
                let exists = Self.exists(sel)
                guard exists > 0 else { return [] }
                let r = try await c.command("FETCH \(max(1, exists - 39)):\(exists) (UID FLAGS INTERNALDATE BODY.PEEK[HEADER.FIELDS (FROM SUBJECT MESSAGE-ID)])")
                return Self.parseList(r)
            }
            items = list.sorted { $0.date > $1.date }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func body(_ m: MailItem) async -> String {
        do {
            return try await with { (c: IMAPConnection) async throws -> String in
                _ = try await c.command("SELECT INBOX")
                let r = try await c.command("UID FETCH \(m.uid) (BODY.PEEK[]<0.2000000>)")
                guard let lit = Self.literals(r).first else { return m.snippet }
                let t = MIME.text(lit)
                return t.plain ?? t.html.map(MailStore.stripHTML) ?? m.snippet
            }
        } catch {
            return error.localizedDescription
        }
    }

    func markRead(_ m: MailItem) async {
        guard m.unread else { return }
        if let i = items.firstIndex(of: m) { items[i].unread = false }
        _ = try? await with { (c: IMAPConnection) async throws -> String in
            _ = try await c.command("SELECT INBOX")
            return try await c.command("UID STORE \(m.uid) +FLAGS.SILENT (\\Seen)")
        }
    }

    func archive(_ m: MailItem) async { await move(m, to: ["Archive", "Archiv"], create: "Archive") }
    func trash(_ m: MailItem) async { await move(m, to: ["Deleted Messages", "Trash", "Papierkorb"], create: nil) }

    /// Verschieben. iCloud kann UID MOVE (meldet es nur nicht). Gibt es den Archiv-Ordner nicht, legen wir ihn an.
    private func move(_ m: MailItem, to names: [String], create: String?) async {
        items.removeAll { $0.id == m.id }
        do {
            try await with { (c: IMAPConnection) async throws -> Void in
                let list = try await c.command("LIST \"\" \"*\"")
                let lower = list.lowercased()
                var dest = names.first { lower.contains("\"\($0.lowercased())\"") || lower.contains(" \($0.lowercased())\r\n") }
                if dest == nil, let create { _ = try? await c.command("CREATE \(IMAPConnection.q(create))"); dest = create }
                guard let dest else { throw IMAPError.failed("Ordner nicht gefunden.") }
                _ = try await c.command("SELECT INBOX")
                _ = try await c.command("UID MOVE \(m.uid) \(IMAPConnection.q(dest))")
            }
        } catch {
            self.error = error.localizedDescription
            await refresh()
        }
    }

    // MARK: Zerlegen

    nonisolated static func exists(_ s: String) -> Int {
        for l in s.components(separatedBy: "\r\n") {
            let p = l.split(separator: " ")
            if p.count >= 3, p[0] == "*", p[2].uppercased() == "EXISTS", let n = Int(p[1]) { return n }
        }
        return 0
    }

    /// Alle Literale {n}\r\n<n Bytes> einer Antwort
    nonisolated static func literals(_ s: String) -> [String] {
        var out: [String] = []
        let u = Array(s.unicodeScalars)
        var i = 0
        while i < u.count {
            if u[i] == "{", let close = u[i...].firstIndex(of: "}"), close - i < 12,
               let n = Int(String(String.UnicodeScalarView(u[(i + 1)..<close]))),
               close + 2 < u.count, u[close + 1] == "\r", u[close + 2] == "\n" {
                let a = close + 3, b = min(u.count, a + n)
                out.append(String(String.UnicodeScalarView(u[a..<b])))
                i = b
            } else {
                i += 1
            }
        }
        return out
    }

    /// "* 5 FETCH (UID 12 FLAGS (\Seen) INTERNALDATE "..." BODY[HEADER...] {n}\r\n... BODY[TEXT]<0> {n}\r\n...)"
    nonisolated static func parseList(_ s: String) -> [MailItem] {
        var out: [MailItem] = []
        let blocks = s.components(separatedBy: "\r\n* ").map { $0.hasPrefix("* ") ? String($0.dropFirst(2)) : $0 }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "d-MMM-yyyy HH:mm:ss Z"
        for b in blocks where b.contains(" FETCH (") {
            guard let uid = firstMatch("UID (\\d+)", b).flatMap({ Int($0) }) else { continue }
            let flags = firstMatch("FLAGS \\(([^)]*)\\)", b) ?? ""
            let date = firstMatch("INTERNALDATE \"([^\"]+)\"", b).flatMap { df.date(from: $0.trimmingCharacters(in: .whitespaces)) } ?? Date()
            let lits = literals(b)
            let h = MIME.headers(lits.first ?? "")
            let from = MIME.words(h["from"] ?? "")
            let name = from.components(separatedBy: "<").first?.trimmingCharacters(in: CharacterSet(charactersIn: " \"")) ?? from
            let addr = from.components(separatedBy: "<").last?.replacingOccurrences(of: ">", with: "").trimmingCharacters(in: .whitespaces) ?? from
            out.append(MailItem(id: "icloud-\(uid)", threadId: "", from: name.isEmpty ? addr : name, fromAddress: addr,
                                subject: MIME.words(h["subject"] ?? "").isEmpty ? "(kein Betreff)" : MIME.words(h["subject"] ?? ""),
                                snippet: "", date: date,
                                unread: !flags.lowercased().contains("\\seen"), messageId: h["message-id"] ?? "",
                                source: "icloud", uid: uid))
        }
        return out
    }

    nonisolated static func firstMatch(_ pattern: String, _ s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }
}
