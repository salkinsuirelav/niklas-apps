import Foundation

/// COT-Report der CFTC (Legacy, Futures only): Non-Commercials netto + Commercials.
/// Gleiche Abfrage wie die Vorlage-App: publicreporting.cftc.gov, letzte 60 Wochen.
enum Cot {
    struct Report: Identifiable {
        var id: String { date }
        var date: String        // yyyy-MM-dd
        var long: Double, short: Double, openInterest: Double
        var commLong: Double, commShort: Double
        var net: Double { long - short }
        var commNet: Double { commLong - commShort }
    }

    struct Analysis {
        var current: Report
        var index52w: Double     // 0…100: Lage des Netto im 52-Wochen-Bereich
        var change2w: Double     // Netto-Änderung in 2 Wochen
        var z: Double
        var score: Double        // −1…+1
    }

    static func code(_ sym: Instrument) -> String { sym == .es ? "13874A" : "209742" }

    nonisolated static func fetch(code: String) async throws -> [Report] {
        var c = URLComponents(string: "https://publicreporting.cftc.gov/resource/6dca-aqww.json")!
        c.queryItems = [
            URLQueryItem(name: "$limit", value: "60"),
            URLQueryItem(name: "$where", value: "cftc_contract_market_code='\(code)'"),
            URLQueryItem(name: "$order", value: "report_date_as_yyyy_mm_dd DESC"),
        ]
        var req = URLRequest(url: c.url!)
        req.timeoutInterval = 25
        let (data, _) = try await URLSession.shared.data(for: req)
        let rows = (try JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
        func num(_ r: [String: Any], _ k: String) -> Double { Double(r[k] as? String ?? "") ?? (r[k] as? Double ?? 0) }
        return rows.compactMap { r -> Report? in
            guard let d = r["report_date_as_yyyy_mm_dd"] as? String else { return nil }
            return Report(date: String(d.prefix(10)),
                          long: num(r, "noncomm_positions_long_all"), short: num(r, "noncomm_positions_short_all"),
                          openInterest: num(r, "open_interest_all"),
                          commLong: num(r, "comm_positions_long_all"), commShort: num(r, "comm_positions_short_all"))
        }
        .sorted { $0.date < $1.date }
    }

    /// 1:1 wie cotAnalysis() der Vorlage: 65 % Momentum (z-Wert der 2-Wochen-Änderung), 35 % Lage im 52W-Bereich.
    static func analyze(_ c: [Report]) -> Analysis? {
        guard c.count >= 3 else { return nil }
        let cur = c[c.count - 1], w2 = c[c.count - 3]
        let last52 = Array(c.suffix(52))
        let nets = last52.map(\.net)
        let mn = nets.min() ?? 0, mx = nets.max() ?? 0
        let idx = mx == mn ? 50 : (cur.net - mn) / (mx - mn) * 100
        let diffs = zip(last52.dropFirst(), last52).map { $0.net - $1.net }
        let sd = diffs.isEmpty ? 1 : (sqrt(diffs.reduce(0) { $0 + $1 * $1 } / Double(diffs.count)).nonZero ?? 1)
        let d2 = cur.net - w2.net
        let z = d2 / (sd * 2.0.squareRoot())
        let score = min(1, max(-1, 0.65 * min(1, max(-1, z / 2)) + 0.35 * (idx - 50) / 50))
        return Analysis(current: cur, index52w: idx, change2w: d2, z: z, score: score)
    }
}

private extension Double {
    var nonZero: Double? { self == 0 ? nil : self }
}

extension Cot {
    /// „2026-12-02“ → Date (für die Anzeige).
    static func date(_ s: String) -> Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: s) ?? Date()
    }
}
