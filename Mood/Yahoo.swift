import Foundation

/// Kurse und Kerzen von Yahoo Finance (gleiche Quelle wie /api/nq der Vorlage, ca. 10–15 min verzögert bei Futures je nach Börse).
enum Yahoo {
    struct Bar: Identifiable {
        var id: Date { t }
        var t: Date
        var o: Double, h: Double, l: Double, c: Double
        var v: Double = 0
    }

    enum Timeframe: String, CaseIterable, Identifiable {
        case m1 = "1m", m5 = "5m", m15 = "15m", h1 = "1h"
        var id: String { rawValue }
        var query: (interval: String, range: String) {
            switch self {
            case .m1: ("1m", "1d")
            case .m5: ("5m", "5d")
            case .m15: ("15m", "5d")
            case .h1: ("60m", "1mo")
            }
        }
    }

    enum Failure: Error { case noData }

    nonisolated private static func request(_ symbol: String, interval: String, range: String, span: (Date, Date)? = nil) async throws -> [String: Any] {
        let path = symbol.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "=.-"))) ?? symbol
        let when = span.map { "period1=\(Int($0.0.timeIntervalSince1970))&period2=\(Int($0.1.timeIntervalSince1970))" } ?? "range=\(range)"
        let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(path)?interval=\(interval)&\(when)&includePrePost=true")!
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let chart = obj["chart"] as? [String: Any],
              let result = (chart["result"] as? [[String: Any]])?.first else { throw Failure.noData }
        return result
    }

    /// Letzter Kurs + Veränderung in % je Symbol. Fehlende Symbole fehlen im Ergebnis.
    nonisolated static func quotes(_ symbols: [String]) async throws -> [String: Quote] {
        let raw = await withTaskGroup(of: (String, Double, Double)?.self) { group in
            for s in symbols {
                group.addTask {
                    guard let r = try? await request(s, interval: "1d", range: "1d"),
                          let meta = r["meta"] as? [String: Any],
                          let price = meta["regularMarketPrice"] as? Double else { return nil }
                    let prev = (meta["previousClose"] as? Double) ?? (meta["chartPreviousClose"] as? Double) ?? price
                    return (s, price, prev)
                }
            }
            var out: [(String, Double, Double)] = []
            for await r in group { if let r { out.append(r) } }
            return out
        }
        var res: [String: Quote] = [:]
        for (s, p, prev) in raw { res[s] = Quote(price: p, change: prev != 0 ? (p / prev - 1) * 100 : 0) }
        return res
    }

    /// Kerzen für den Chart (höchstens die letzten 300).
    nonisolated static func bars(_ symbol: String, _ tf: Timeframe) async throws -> [Bar] {
        try parse(try await request(symbol, interval: tf.query.interval, range: tf.query.range))
    }

    /// Kerzen in einem festen Zeitraum (z. B. rund um einen Trade). 1m geht bei Yahoo nur ~30 Tage zurück.
    nonisolated static func bars(_ symbol: String, interval: String, from: Date, to: Date) async throws -> [Bar] {
        try parse(try await request(symbol, interval: interval, range: "", span: (from, to)))
    }

    nonisolated private static func parse(_ r: [String: Any]) throws -> [Bar] {
        guard let ts = r["timestamp"] as? [Double],
              let q = ((r["indicators"] as? [String: Any])?["quote"] as? [[String: Any]])?.first else { throw Failure.noData }
        func col(_ k: String) -> [Double?] { (q[k] as? [Any] ?? []).map { $0 as? Double } }
        let o = col("open"), h = col("high"), l = col("low"), c = col("close"), v = col("volume")
        var out: [Bar] = []
        for i in ts.indices where i < o.count && i < h.count && i < l.count && i < c.count {
            guard let oo = o[i], let hh = h[i], let ll = l[i], let cc = c[i] else { continue }
            let vv = i < v.count ? (v[i] ?? 0) : 0
            out.append(Bar(t: Date(timeIntervalSince1970: ts[i]), o: oo, h: hh, l: ll, c: cc, v: vv))
        }
        return Array(out.suffix(3000))
    }

    /// Tageskerzen der letzten Tage (für Vortageshoch/-tief/-schluss).
    nonisolated static func daily(_ symbol: String) async throws -> [Bar] {
        let r = try await request(symbol, interval: "1d", range: "10d")
        guard let ts = r["timestamp"] as? [Double],
              let q = ((r["indicators"] as? [String: Any])?["quote"] as? [[String: Any]])?.first else { throw Failure.noData }
        func col(_ k: String) -> [Double?] { (q[k] as? [Any] ?? []).map { $0 as? Double } }
        let o = col("open"), h = col("high"), l = col("low"), c = col("close")
        var out: [Bar] = []
        for i in ts.indices where i < o.count && i < h.count && i < l.count && i < c.count {
            guard let oo = o[i], let hh = h[i], let ll = l[i], let cc = c[i] else { continue }
            out.append(Bar(t: Date(timeIntervalSince1970: ts[i]), o: oo, h: hh, l: ll, c: cc))
        }
        return out
    }
}
