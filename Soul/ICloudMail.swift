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

    /// Mail in einen Ordner legen (für "Gesendet"): ankündigen {Länge}, auf "+" warten, Bytes schicken
    func append(box: String, data: Data) async throws {
        n += 1
        let tag = "S\(n)"
        try await send(Data("\(tag) APPEND \(Self.q(box)) (\\Seen) {\(data.count)}\r\n".utf8))
        _ = try await readUntil { $0.starts(with: Data("+".utf8)) && $0.range(of: Data("\r\n".utf8)) != nil }
        try await send(data + Data("\r\n".utf8))
        let res = try await readUntil { $0.range(of: Data("\(tag) ".utf8)) != nil && $0.suffix(2) == Data("\r\n".utf8) }
        let s = String(data: res, encoding: .isoLatin1) ?? ""
        if !s.contains("\(tag) OK") { throw IMAPError.failed("Kopie in „Gesendet“ fehlgeschlagen.") }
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

// MARK: - Senden: SMTP von iCloud (smtp.mail.me.com:587 mit STARTTLS)
//
// Network.framework kann eine Verbindung nicht nachträglich verschlüsseln. URLSessionStreamTask kann das
// (startSecureConnection) – genau das braucht STARTTLS: erst Klartext "Hallo", dann auf TLS umschalten.

nonisolated enum SMTP {
    static func send(user: String, password: String, rcpts: [String], data: Data) async throws {
        let task = URLSession.shared.streamTask(withHostName: "smtp.mail.me.com", port: 587)
        task.resume()
        defer { task.closeWrite(); task.cancel() }
        var buffer = ""

        /// Antwort lesen: Zeilen bis "250 ..." (letzte Zeile hat Leerzeichen nach dem Code)
        func reply() async throws -> (Int, String) {
            while true {
                let lines = buffer.components(separatedBy: "\r\n")
                if let k = lines.dropLast().firstIndex(where: { $0.count >= 3 && Int($0.prefix(3)) != nil && ($0.count == 3 || $0.dropFirst(3).first == " ") }) {
                    let text = lines[...k].joined(separator: " ")
                    buffer = lines[(k + 1)...].joined(separator: "\r\n")
                    return (Int(lines[k].prefix(3)) ?? 0, text)
                }
                let (d, eof) = try await task.readData(ofMinLength: 1, maxLength: 65536, timeout: 60)
                if let d { buffer += String(data: d, encoding: .isoLatin1) ?? "" }
                if eof && (d?.isEmpty ?? true) { throw IMAPError.failed("iCloud hat die Verbindung beim Senden getrennt.") }
            }
        }
        func step(_ line: String?, _ ok: [Int], _ fail: String? = nil) async throws {
            if let line { try await task.write(Data((line + "\r\n").utf8), timeout: 60) }
            let (code, text) = try await reply()
            guard ok.contains(code) else { throw IMAPError.failed(fail ?? "iCloud: \(text.prefix(160))") }
        }

        try await step(nil, [220])
        try await step("EHLO soul", [250])
        try await step("STARTTLS", [220])
        task.startSecureConnection()          // ab hier verschlüsselt
        try await step("EHLO soul", [250])
        let auth = Data("\0\(user)\0\(password)".utf8).base64EncodedString()
        try await step("AUTH PLAIN \(auth)", [235], "iCloud lehnt die Anmeldung zum Senden ab. Stimmt das App-spezifische Passwort?")
        try await step("MAIL FROM:<\(user)>", [250])
        for r in rcpts { try await step("RCPT TO:<\(r)>", [250, 251], "iCloud lehnt die Adresse \(r) ab.") }
        try await step("DATA", [354])
        // Zeilen, die mit einem Punkt beginnen, bekommen einen zweiten (sonst endet DATA zu früh)
        let body = (String(data: data, encoding: .isoLatin1) ?? "").replacingOccurrences(of: "\r\n.", with: "\r\n..")
        try await task.write(body.data(using: .isoLatin1) ?? data, timeout: 60)
        try await step(".", [250])
        try? await task.write(Data("QUIT\r\n".utf8), timeout: 10)
    }

    /// Fertige Mail (Kopfzeilen + Text) wie buildMessage() im Helfer
    static func build(from: String, fromName: String, to: [String], subject: String, text: String,
                      inReplyTo: String?, references: String?) -> (data: Data, messageId: String) {
        func oneLine(_ s: String) -> String { s.replacingOccurrences(of: "[\r\n\0]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
        func enc(_ s: String) -> String {
            s.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value < 0x7f } ? s : "=?UTF-8?B?\(Data(s.utf8).base64EncodedString())?="
        }
        let dom = from.split(separator: "@").last.map(String.init) ?? "icloud.com"
        let mid = "<\(String(Int(Date().timeIntervalSince1970 * 1000), radix: 36)).\(UUID().uuidString.prefix(12).lowercased())@\(dom)>"
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        var h = [
            "From: " + (fromName.isEmpty ? from : "\(enc(fromName)) <\(from)>"),
            "To: " + to.joined(separator: ", "),
            "Subject: " + enc(oneLine(subject)),
            "Date: " + df.string(from: Date()),
            "Message-ID: " + mid,
        ]
        if let r = inReplyTo, !r.isEmpty { h.append("In-Reply-To: " + oneLine(r)) }
        if let r = references, !r.isEmpty { h.append("References: " + oneLine(r)) }
        h += ["MIME-Version: 1.0", "Content-Type: text/plain; charset=\"UTF-8\"", "Content-Transfer-Encoding: base64"]
        let body = Data(text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n").utf8)
            .base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
        return (Data((h.joined(separator: "\r\n") + "\r\n\r\n" + body + "\r\n").utf8), mid)
    }
}

extension ICloudMail {
    /// Senden über iCloud + Kopie in "Sent Messages" (wie Apple Mail)
    func send(to: String, subject: String, text: String, replyTo: MailItem? = nil) async -> Bool {
        guard let user, let pass = Keychain.get("icloud") else { error = "iCloud ist nicht eingerichtet."; return false }
        let rcpts = to.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == " " })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "<> ")) }.filter { $0.contains("@") }
        guard !rcpts.isEmpty else { error = "An wen soll die Mail gehen?"; return false }
        let msg = SMTP.build(from: user, fromName: UserDefaults.standard.string(forKey: "icloudName") ?? "", to: rcpts,
                             subject: subject, text: text, inReplyTo: replyTo?.messageId, references: replyTo?.messageId)
        do {
            try await SMTP.send(user: user, password: pass, rcpts: rcpts, data: msg.data)
        } catch {
            self.error = error.localizedDescription
            return false
        }
        // Kopie in "Gesendet" – klappt das nicht, ist die Mail trotzdem raus
        let c = IMAPConnection()
        if (try? await c.open(user: user, password: pass)) != nil {
            try? await c.append(box: "Sent Messages", data: msg.data)
            c.close()
        }
        error = nil
        return true
    }
}
