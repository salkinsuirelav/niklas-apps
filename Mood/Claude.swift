import Foundation
import Security

/// Claude-Analyse über die Anthropic-API. Der API-Key liegt im Schlüsselbund (nur auf diesem Gerät).
enum ClaudeAPI {
    static let models: [(id: String, name: String)] = [
        ("claude-opus-5-5", "Opus 5.5"),
        ("claude-sonnet-5-5", "Sonnet 5.5"),
        ("claude-haiku-5-5", "Haiku 5.5"),
    ]

    enum Failure: LocalizedError {
        case noKey, http(Int, String), empty
        var errorDescription: String? {
            switch self {
            case .noKey: "Kein API-Key hinterlegt."
            case let .http(code, msg): "Claude-Fehler \(code): \(msg)"
            case .empty: "Leere Antwort."
            }
        }
    }

    nonisolated static func analyze(prompt: String, system: String, model: String, key: String) async throws -> String {
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            "system": system,
            "messages": [["role": "user", "content": prompt]],
        ]
        // Bei einer Ablehnung durch Sicherheitsfilter springt automatisch ein anderes Modell ein.
        if model != "claude-haiku-5-5" {
            body["fallbacks"] = "default"
            req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            let msg = ((obj["error"] as? [String: Any])?["message"] as? String) ?? String(decoding: data.prefix(300), as: UTF8.self)
            throw Failure.http(http.statusCode, msg)
        }
        if (obj["stop_reason"] as? String) == "refusal" { return "Claude hat die Anfrage abgelehnt." }
        let text = (obj["content"] as? [[String: Any]] ?? [])
            .filter { ($0["type"] as? String) == "text" }
            .compactMap { $0["text"] as? String }
            .joined(separator: "\n\n")
        guard !text.isEmpty else { throw Failure.empty }
        return text
    }
}

/// Minimaler Schlüsselbund-Zugriff für den API-Key.
enum KeyStore {
    static let service = "com.niklasvalerius.makro.anthropic"

    static func read() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        let s = String(decoding: d, as: UTF8.self)
        return s.isEmpty ? nil : s
    }

    static func save(_ key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemDelete(q as CFDictionary)
        guard !key.isEmpty else { return }
        var add = q
        add[kSecValueData as String] = Data(key.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }
}

extension MakroStore {
    /// Lagebild als Text für Claude: Kurse, Risk Tone, Bias, COT, Gamma, Termine, Headlines.
    func claudeContext() -> String {
        var l: [String] = []
        let df = DateFormatter()
        df.locale = Locale(identifier: "de_DE")
        df.dateFormat = "EE dd.MM. HH:mm"
        l.append("Stand: \(df.string(from: Date())) (Zeitzone \(TimeZone.current.identifier))")
        l.append("\n## Kurse")
        for s in Instrument.allCases { if let q = quotes[s] { l.append("- \(s.rawValue): \(Fmt.num(q.price, 2)) (\(Fmt.pct(q.change)))") } }
        if let v = vix { l.append("- VIX: \(Fmt.num(v.price, 2)) (\(Fmt.pct(v.change)))") }
        if let g = gold { l.append("- Gold: \(Fmt.num(g.price, 1)) (\(Fmt.pct(g.change)))") }
        l.append("\n## Risk Tone: \(Fmt.signed(Double(risk.value))) (\(risk.label))")
        for p in risk.parts { l.append("- \(p.label): \(Fmt.signed(p.value * 100)) · Gewicht \(Int(p.weight * 100)) % · \(p.text)") }
        l.append("\n## Makro-Bias (−100…+100, 50 % Makro-Daten, 50 % COT)")
        for s in Instrument.allCases {
            if let b = bias[s] { l.append("- \(s.rawValue): \(Fmt.signed(Double(b.total))) \(b.label), Woche 1 \(Fmt.signed(Double(b.week1))), Woche 2 \(Fmt.signed(Double(b.week2))), COT \(Fmt.signed(Double(b.cot))), Konfidenz \(b.confidence) %") }
        }
        l.append("\n## COT (Non-Commercials netto)")
        for s in Instrument.allCases {
            if let a = Cot.analyze(cot[s] ?? []) { l.append("- \(s.rawValue) \(a.current.date): netto \(Fmt.signed(a.current.net)), 2-Wochen-Änderung \(Fmt.signed(a.change2w)), 52W-Index \(Int(a.index52w))") }
        }
        l.append("\n## Gamma (Future-Punkte, Basis aus Future − Index)")
        for s in Instrument.allCases {
            if let g = gamma(s, Pref.mode, Pref.weight) { l.append("- \(s.rawValue): Spot \(Fmt.num(g.spot)), Zero Gamma \(g.zeroGamma.map { Fmt.num($0) } ?? "–"), Call Wall \(Fmt.num(g.callWall)), Put Wall \(Fmt.num(g.putWall))") }
        }
        l.append("\n## US-Wirtschaftstermine (★ = Wichtigkeit 1–3)")
        let cal = Calendar.current
        let from = cal.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        let to = cal.date(byAdding: .day, value: 7, to: Date()) ?? Date()
        for e in events.filter({ $0.date >= from && $0.date <= to && $0.importance >= 2 }).sorted(by: { $0.date < $1.date }) {
            l.append("- \(df.string(from: e.date)) \(String(repeating: "★", count: e.importance)) \(e.name): Ist \(e.actual ?? "offen"), Prognose \(e.forecast), Vorher \(e.previous)")
        }
        l.append("\n## Headlines \(instrument.rawValue)")
        for h in currentHeadlines.prefix(20) { l.append("- \(df.string(from: h.time)) [\(h.source)] \(h.title)") }
        return l.joined(separator: "\n")
    }
}

#if os(macOS)
/// Claude über das Abo: startet Claude Code (`claude -p`) auf diesem Mac. Läuft nur ohne App-Sandbox.
enum ClaudeCLI {
    enum Failure: LocalizedError {
        case notFound, failed(String)
        var errorDescription: String? {
            switch self {
            case .notFound: "Claude Code nicht gefunden. Im Terminal installieren und einmal `claude` starten und anmelden."
            case let .failed(msg): "Claude Code: \(msg)"
            }
        }
    }

    /// Pfad zu `claude`: bekannte Orte, sonst über die Login-Shell.
    nonisolated static func locate() async -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        for p in ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
        where FileManager.default.isExecutableFile(atPath: p) { return p }
        let out = try? await shell(["-lic", "command -v claude"], input: nil)
        let path = out?.split(separator: "\n").last.map(String.init)?.trimmingCharacters(in: .whitespaces)
        return (path?.hasPrefix("/") ?? false) ? path : nil
    }

    /// Modell-ID → Alias für Claude Code.
    static func alias(_ id: String) -> String { id.contains("haiku") ? "haiku" : id.contains("sonnet") ? "sonnet" : "opus" }

    nonisolated static func analyze(prompt: String, system: String, model: String) async throws -> String {
        guard let bin = await locate() else { throw Failure.notFound }
        let q: (String) -> String = { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        // Login-Shell, damit PATH (node usw.) wie im Terminal gesetzt ist. Prompt kommt über stdin.
        let cmd = "\(q(bin)) -p --model \(alias(model)) --output-format text --append-system-prompt \(q(system))"
        let out = try await shell(["-lc", cmd], input: prompt)
        let text = out.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw Failure.failed("leere Antwort") }
        return text
    }

    @concurrent nonisolated static func shell(_ args: [String], input: String?) async throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = args
        p.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        let out = Pipe(), err = Pipe(), inp = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = inp
        try p.run()
        if let input { inp.fileHandleForWriting.write(Data(input.utf8)) }
        try? inp.fileHandleForWriting.close()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let edata = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        if p.terminationStatus != 0 {
            let msg = String(decoding: edata.isEmpty ? data : edata, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw Failure.failed(String(msg.suffix(300)))
        }
        return String(decoding: data, as: UTF8.self)
    }
}
#endif
