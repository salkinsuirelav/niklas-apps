import Foundation

/// Gamma-Exposure aus der CBOE-Optionskette (SPX für ES, NDX für NQ, 15 min verzögert).
/// Annahme wie üblich: Händler sind Calls long Gamma, Puts short Gamma (Vorzeichen + / −).
/// Zero Gamma = Indexstand, an dem das Netto-Gamma aller Optionen (bis 45 Tage Laufzeit, gewichtet mit Open Interest)
/// das Vorzeichen wechselt; dafür wird Black-Scholes-Gamma über ±8 % um den Spot neu gerechnet.
nonisolated enum GammaCalc {
    struct Chain {
        var spot: Double
        var zeroGamma: Double?
        var callWall: Double
        var putWall: Double
        var profile: [Double]
    }

    struct Option {
        var strike: Double
        var call: Bool
        var years: Double
        var iv: Double
        var oi: Double
        var gamma: Double
    }

    enum Failure: Error { case noData }

    @concurrent static func load(_ symbol: String, now: Date = Date()) async throws -> Chain {
        var req = URLRequest(url: URL(string: "https://cdn.cboe.com/api/global/delayed_quotes/options/\(symbol).json")!)
        req.timeoutInterval = 40
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = obj["data"] as? [String: Any],
              let spot = num(d["current_price"]), spot > 0,
              let list = d["options"] as? [[String: Any]] else { throw Failure.noData }
        let opts = list.compactMap { parse($0, now: now) }.filter { $0.years <= 45.0 / 365 && $0.oi > 0 }
        guard !opts.isEmpty else { throw Failure.noData }
        return compute(opts, spot: spot)
    }

    static func num(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        if let s = v as? String { return Double(s) }
        return nil
    }

    /// Optionssymbol wie „SPXW251219C06800000“: Datum yyMMdd, C/P, Strike × 1000.
    static func parse(_ o: [String: Any], now: Date) -> Option? {
        guard let sym = o["option"] as? String, sym.count > 15 else { return nil }
        let tail = String(sym.suffix(15))
        let date = String(tail.prefix(6)), cp = tail.dropFirst(6).prefix(1), strikeS = tail.suffix(8)
        guard let strikeI = Double(strikeS), cp == "C" || cp == "P",
              let y = Int(date.prefix(2)), let m = Int(date.dropFirst(2).prefix(2)), let dd = Int(date.suffix(2)) else { return nil }
        var comps = DateComponents()
        comps.year = 2000 + y; comps.month = m; comps.day = dd; comps.hour = 16
        comps.timeZone = TimeZone(identifier: "America/New_York")
        guard let exp = Calendar(identifier: .gregorian).date(from: comps) else { return nil }
        let years = max(exp.timeIntervalSince(now), 3600) / (365 * 86400)
        guard exp > now else { return nil }
        return Option(strike: strikeI / 1000, call: cp == "C", years: years,
                      iv: num(o["iv"]) ?? 0, oi: num(o["open_interest"]) ?? 0, gamma: num(o["gamma"]) ?? 0)
    }

    static func bsGamma(spot s: Double, strike k: Double, years t: Double, iv: Double) -> Double {
        guard iv > 0.001, t > 0, s > 0, k > 0 else { return 0 }
        let st = iv * t.squareRoot()
        let d1 = (log(s / k) + 0.5 * iv * iv * t) / st
        return exp(-0.5 * d1 * d1) / (2 * Double.pi).squareRoot() / (s * st)
    }

    /// Netto-GEX in $ je 1 % Bewegung bei Indexstand `s`.
    static func netGex(_ opts: [Option], at s: Double) -> Double {
        var sum = 0.0
        for o in opts {
            let g = bsGamma(spot: s, strike: o.strike, years: o.years, iv: o.iv)
            sum += (o.call ? 1 : -1) * g * o.oi * 100 * s * s * 0.01
        }
        return sum
    }

    static func compute(_ opts: [Option], spot: Double) -> Chain {
        // Zero Gamma: Profil über ±8 %, Nulldurchgang am nächsten zum Spot.
        let steps = 80
        let lo = spot * 0.92, hi = spot * 1.08
        var prev: (Double, Double)?
        var crossings: [Double] = []
        for i in 0...steps {
            let s = lo + (hi - lo) * Double(i) / Double(steps)
            let v = netGex(opts, at: s)
            if let (ps, pv) = prev, (pv < 0) != (v < 0), pv != v {
                crossings.append(ps + (s - ps) * (-pv) / (v - pv))
            }
            prev = (s, v)
        }
        let zg = crossings.min { abs($0 - spot) < abs($1 - spot) }

        // Walls: Strike mit dem größten Call- bzw. Put-Gamma beim aktuellen Spot (CBOE-Gamma, sonst Black-Scholes).
        var callBy: [Double: Double] = [:], putBy: [Double: Double] = [:]
        for o in opts {
            let g = o.gamma > 0 ? o.gamma : bsGamma(spot: spot, strike: o.strike, years: o.years, iv: o.iv)
            let gex = g * o.oi * 100 * spot * spot * 0.01
            if o.call { callBy[o.strike, default: 0] += gex } else { putBy[o.strike, default: 0] += gex }
        }
        let callWall = callBy.filter { $0.key >= spot * 0.97 }.max { $0.value < $1.value }?.key ?? spot
        let putWall = putBy.filter { $0.key <= spot * 1.03 }.max { $0.value < $1.value }?.key ?? spot

        // Profil für die Mini-Balken: Netto-Gamma je 1-%-Bereich von +3 % bis −3 %.
        var buckets = [Double](repeating: 0, count: 6)
        for (k, v) in callBy { if let b = bucket(k, spot) { buckets[b] += v } }
        for (k, v) in putBy { if let b = bucket(k, spot) { buckets[b] -= v } }
        let m = buckets.map(abs).max() ?? 0
        return Chain(spot: spot, zeroGamma: zg, callWall: callWall, putWall: putWall, profile: m > 0 ? buckets.map { $0 / m } : buckets)
    }

    static func bucket(_ k: Double, _ spot: Double) -> Int? {
        let p = (k / spot - 1) * 100       // +3 … −3
        guard p < 3, p >= -3 else { return nil }
        return min(5, max(0, Int((3 - p).rounded(.down))))
    }
}
