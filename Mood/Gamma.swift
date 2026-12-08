import Foundation

/// Gamma-Exposure aus der Optionskette (NDX für NQ, SPX für ES, verzögert).
/// Quellen wie im ATAS-Indikator „aenigma GEX Levels 3.1“: zuerst Nasdaq (api.nasdaq.com option-chain),
/// dann CBOE delayed_quotes, zuletzt die ETF-Kette (QQQ/SPY) auf den Index hochgerechnet.
/// Nasdaq liefert keine IV/Greeks: IV wird aus dem Mittelkurs (Bid/Ask) per Black-Scholes zurückgerechnet, Zins = SOFR.
/// Annahme wie üblich: Händler sind Calls long Gamma, Puts short Gamma (Vorzeichen + / −).
/// Zero Gamma = Indexstand, an dem das Netto-Gamma das Vorzeichen wechselt (Black-Scholes über ±8 % neu gerechnet).
/// Varianten wie im Aenigma-Board: Laufzeit „Alle ≤ 45 T“ oder „Nächster Verfall“, gewichtet mit Open Interest oder Volumen.
nonisolated enum GammaCalc {
    enum Mode: String, CaseIterable, Identifiable {
        case all = "Alle ≤ 45 T", next = "Nächster Verfall"
        var id: String { rawValue }
    }
    enum Weight: String, CaseIterable, Identifiable {
        case oi = "Open Interest", volume = "Volumen"
        var id: String { rawValue }
    }

    struct StrikeGex: Identifiable {
        var id: Double { strike }
        var strike: Double
        var net: Double
    }

    struct Variant {
        var zeroGamma: Double?
        var callWall: Double
        var putWall: Double
        var profile: [Double]
        var byStrike: [StrikeGex]     // Netto-GEX je Strike, ±5 % um den Spot
        var majorPos: Double? = nil   // Strike mit dem größten positiven Netto-GEX
        var majorNeg: Double? = nil   // Strike mit dem größten negativen Netto-GEX
    }

    struct OiStrike: Identifiable {
        var id: Double { strike }
        var strike: Double
        var call: Double
        var put: Double
    }

    struct Chain {
        var spot: Double
        var variants: [String: Variant]
        var oi: [OiStrike]           // größte Open-Interest-Strikes (alle Laufzeiten ≤ 45 T)
        var atmIV: Double? = nil     // ATM-IV des nächsten Verfalls ab 1 Tag (für Implied Move)
        var source = "CBOE"
    }

    struct Option {
        var strike: Double
        var call: Bool
        var expiry: Date
        var years: Double
        var iv: Double
        var oi: Double
        var volume: Double
        var gamma: Double
    }

    enum Failure: Error { case noData }

    static func key(_ m: Mode, _ w: Weight) -> String { "\(m.rawValue)|\(w.rawValue)" }

    static let ua = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    /// `symbol` = CBOE-Kürzel „_NDX“ / „_SPX“. Probiert Nasdaq, CBOE, dann die ETF-Kette.
    @concurrent static func load(_ symbol: String, indexSpot: Double?, now: Date = Date()) async throws -> Chain {
        let idx = String(symbol.dropFirst()).lowercased()            // ndx / spx
        let etf = idx == "ndx" ? "qqq" : "spy"
        let rate = await sofr() ?? 0.04
        if let (spot, opts) = try? await nasdaq(idx, assetClass: "index", rate: rate, now: now) {
            return build(opts, spot: spot, source: "Nasdaq \(idx.uppercased())")
        }
        if let (spot, opts) = try? await cboe(symbol, now: now) {
            return build(opts, spot: spot, source: "CBOE \(idx.uppercased())")
        }
        // ETF-Kette auf den Index skalieren (Verhältnis aus den Yahoo-Kursen).
        let (etfSpot, etfOpts) = try await nasdaq(etf, assetClass: "etf", rate: rate, now: now)
        guard let idxSpot = indexSpot, idxSpot > 0, etfSpot > 0 else { throw Failure.noData }
        let f = idxSpot / etfSpot
        guard f > 3, f < 60 else { throw Failure.noData }   // Verhältnis unplausibel
        let scaled = etfOpts.map { o -> Option in
            var n = o
            n.strike *= f
            n.oi /= f; n.volume /= f      // grob: Nominal je Kontrakt ist f-mal kleiner
            return n
        }
        return build(scaled, spot: idxSpot, source: "Nasdaq \(etf.uppercased()) × \(String(format: "%.2f", f))")
    }

    static func build(_ raw: [Option], spot: Double, source: String) -> Chain {
        let opts = raw.filter { $0.years <= 45.0 / 365 }
        let nextExp = opts.map(\.expiry).min()
        var variants: [String: Variant] = [:]
        for m in Mode.allCases {
            let set = m == .all ? opts : opts.filter { $0.expiry == nextExp }
            for w in Weight.allCases {
                variants[key(m, w)] = compute(set, spot: spot, weight: w)
            }
        }
        var byStrike: [Double: (Double, Double)] = [:]
        for o in opts where abs(o.strike / spot - 1) < 0.06 {
            var e = byStrike[o.strike] ?? (0, 0)
            if o.call { e.0 += o.oi } else { e.1 += o.oi }
            byStrike[o.strike] = e
        }
        let oi = byStrike.map { OiStrike(strike: $0.key, call: $0.value.0, put: $0.value.1) }
            .sorted { $0.call + $0.put > $1.call + $1.put }
        // ATM-IV: nächster Verfall mit mindestens ~1 Tag Restlaufzeit, Strikes nahe am Spot.
        let later = opts.filter { $0.years >= 0.8 / 365 && $0.iv > 0.01 }
        var atm: Double?
        if let exp = later.map(\.expiry).min() {
            let near = later.filter { $0.expiry == exp }.sorted { abs($0.strike - spot) < abs($1.strike - spot) }.prefix(4)
            if !near.isEmpty { atm = near.map(\.iv).reduce(0, +) / Double(near.count) }
        }
        return Chain(spot: spot, variants: variants, oi: Array(oi.prefix(12)), atmIV: atm, source: source)
    }

    static func cboe(_ symbol: String, now: Date) async throws -> (Double, [Option]) {
        var req = URLRequest(url: URL(string: "https://cdn.cboe.com/api/global/delayed_quotes/options/\(symbol).json")!)
        req.timeoutInterval = 40
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = obj["data"] as? [String: Any],
              let spot = num(d["current_price"]), spot > 0,
              let list = d["options"] as? [[String: Any]] else { throw Failure.noData }
        let opts = list.compactMap { parse($0, now: now) }
        guard !opts.isEmpty else { throw Failure.noData }
        return (spot, opts)
    }

    // MARK: Nasdaq

    private static func nasdaqRequest(_ path: String) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: "https://api.nasdaq.com/api/quote/\(path)")!)
        req.timeoutInterval = 40
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        req.setValue("https://www.nasdaq.com", forHTTPHeaderField: "Origin")
        req.setValue("https://www.nasdaq.com/", forHTTPHeaderField: "Referer")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = obj["data"] as? [String: Any] else { throw Failure.noData }
        return d
    }

    /// Zahl aus Nasdaq-Text wie „$21,523.07“, „1,234“ oder „--“.
    static func nq(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        guard let s = v as? String else { return nil }
        let t = s.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "$", with: "").trimmingCharacters(in: .whitespaces)
        return Double(t)
    }

    static func nasdaq(_ sym: String, assetClass: String, rate: Double, now: Date) async throws -> (Double, [Option]) {
        let d = try await nasdaqRequest("\(sym)/option-chain?assetclass=\(assetClass)&limit=20000&fromdate=all&todate=undefined&excode=oprac&callput=callput&money=all&type=all")
        // Spot: „LAST TRADE: $21,523.07 (AS OF DEC 8, 2026)“, sonst /info.
        var spot: Double?
        if let lt = d["lastTrade"] as? String, let r = lt.range(of: #"\$?([0-9][0-9,]*\.?[0-9]*)\s*\(AS OF"#, options: .regularExpression) {
            spot = nq(String(lt[r]).replacingOccurrences(of: "(AS OF", with: ""))
        }
        if spot == nil, let info = try? await nasdaqRequest("\(sym)/info?assetclass=\(assetClass)"),
           let p = info["primaryData"] as? [String: Any] {
            spot = nq(p["lastSalePrice"])
        }
        guard let s = spot, s > 0,
              let rows = (d["table"] as? [String: Any])?["rows"] as? [[String: Any]] else { throw Failure.noData }
        // 1. Zeilen je Verfall sammeln.
        struct Row { var k: Double; var cBid, cAsk, pBid, pAsk, cOI, cVol, pOI, pVol: Double }
        var byExp: [Date: [Row]] = [:]
        let ny = TimeZone(identifier: "America/New_York")!
        for r in rows {
            guard let k = nq(r["strike"]), k > 0, let url = r["drillDownURL"] as? String,
                  let m = url.range(of: #"(\d{6})[cp]\d{8}"#, options: .regularExpression) else { continue }
            let ds = String(url[m].prefix(6))
            guard let y = Int(ds.prefix(2)), let mo = Int(ds.dropFirst(2).prefix(2)), let dd = Int(ds.suffix(2)) else { continue }
            var c = DateComponents(); c.year = 2000 + y; c.month = mo; c.day = dd; c.hour = 16; c.timeZone = ny
            guard let exp = Calendar(identifier: .gregorian).date(from: c), exp > now,
                  exp.timeIntervalSince(now) <= 45 * 86400 else { continue }
            byExp[exp, default: []].append(Row(k: k,
                cBid: nq(r["c_Bid"]) ?? 0, cAsk: nq(r["c_Ask"]) ?? 0, pBid: nq(r["p_Bid"]) ?? 0, pAsk: nq(r["p_Ask"]) ?? 0,
                cOI: nq(r["c_Openinterest"]) ?? 0, cVol: nq(r["c_Volume"]) ?? 0, pOI: nq(r["p_Openinterest"]) ?? 0, pVol: nq(r["p_Volume"]) ?? 0))
        }
        // 2. Je Verfall den Forward aus der Put-Call-Parität (Strike mit kleinster |C − P|),
        //    dann IV aus dem OTM-Mittelkurs relativ zu diesem Forward. Robust gegen einen veralteten Spot.
        var out: [Option] = []
        var nearest: (Date, Double)?
        for (expiry, list) in byExp {
            let t = max(expiry.timeIntervalSince(now), 3600) / (365 * 86400)
            func mid(_ b: Double, _ a: Double) -> Double? { b > 0 && a >= b ? (b + a) / 2 : nil }
            let parity = list.compactMap { r -> (Double, Double)? in
                guard let c = mid(r.cBid, r.cAsk), let p = mid(r.pBid, r.pAsk) else { return nil }
                return (r.k, c - p)
            }.min { abs($0.1) < abs($1.1) }
            let fwd = parity.map { $0.0 + $0.1 * exp(rate * t) } ?? s * exp(rate * t)
            guard abs(fwd / s - 1) < 0.1 else { continue }
            if parity != nil, nearest == nil || expiry < nearest!.0 { nearest = (expiry, fwd) }
            for r in list {
                let callOTM = r.k >= fwd
                var iv = 0.0
                if let price = callOTM ? mid(r.cBid, r.cAsk) : mid(r.pBid, r.pAsk) {
                    // Preis auf den Forward bezogen: Zins 0, Spot = Forward, Prämie aufgezinst.
                    iv = impliedVol(price: price * exp(rate * t), spot: fwd, strike: r.k, years: t, rate: 0, call: callOTM)
                    if iv > 1.5 { iv = 0 }
                }
                if r.cOI > 0 || r.cVol > 0 { out.append(Option(strike: r.k, call: true, expiry: expiry, years: t, iv: iv, oi: r.cOI, volume: r.cVol, gamma: 0)) }
                if r.pOI > 0 || r.pVol > 0 { out.append(Option(strike: r.k, call: false, expiry: expiry, years: t, iv: iv, oi: r.pOI, volume: r.pVol, gamma: 0)) }
            }
        }
        guard !out.isEmpty else { throw Failure.noData }
        // Spot = Forward des nächsten Verfalls (aktueller als „Last Trade“ des Index).
        return (nearest?.1 ?? s, out)
    }

    /// Tagesaktueller SOFR (NY Fed) als Dezimalzahl, z. B. 0.043.
    static func sofr() async -> Double? {
        guard let url = URL(string: "https://markets.newyorkfed.org/api/rates/secured/sofr/last/1.json") else { return nil }
        var req = URLRequest(url: url); req.timeoutInterval = 10
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let r = (obj["refRates"] as? [[String: Any]])?.first,
              let p = num(r["percentRate"]), p > 0, p < 20 else { return nil }
        return p / 100
    }

    static func ncdf(_ x: Double) -> Double { 0.5 * erfc(-x / 2.0.squareRoot()) }

    static func bsPrice(spot s: Double, strike k: Double, years t: Double, rate r: Double, iv: Double, call: Bool) -> Double {
        let st = iv * t.squareRoot()
        let d1 = (log(s / k) + (r + 0.5 * iv * iv) * t) / st, d2 = d1 - st
        let df = exp(-r * t)
        return call ? s * ncdf(d1) - k * df * ncdf(d2) : k * df * ncdf(-d2) - s * ncdf(-d1)
    }

    /// IV per Bisektion (1 % … 300 %). 0 = nicht lösbar (Preis unter innerem Wert o. Ä.).
    static func impliedVol(price: Double, spot: Double, strike: Double, years: Double, rate: Double, call: Bool) -> Double {
        var lo = 0.01, hi = 3.0
        let pLo = bsPrice(spot: spot, strike: strike, years: years, rate: rate, iv: lo, call: call)
        let pHi = bsPrice(spot: spot, strike: strike, years: years, rate: rate, iv: hi, call: call)
        guard price > pLo, price < pHi else { return 0 }
        for _ in 0..<40 {
            let mid = (lo + hi) / 2
            if bsPrice(spot: spot, strike: strike, years: years, rate: rate, iv: mid, call: call) > price { hi = mid } else { lo = mid }
        }
        return (lo + hi) / 2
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
        guard let exp = Calendar(identifier: .gregorian).date(from: comps), exp > now else { return nil }
        let years = max(exp.timeIntervalSince(now), 3600) / (365 * 86400)
        return Option(strike: strikeI / 1000, call: cp == "C", expiry: exp, years: years,
                      iv: num(o["iv"]) ?? 0, oi: num(o["open_interest"]) ?? 0, volume: num(o["volume"]) ?? 0, gamma: num(o["gamma"]) ?? 0)
    }

    static func bsGamma(spot s: Double, strike k: Double, years t: Double, iv: Double) -> Double {
        guard iv > 0.001, t > 0, s > 0, k > 0 else { return 0 }
        let st = iv * t.squareRoot()
        let d1 = (log(s / k) + 0.5 * iv * iv * t) / st
        return exp(-0.5 * d1 * d1) / (2 * Double.pi).squareRoot() / (s * st)
    }

    static func compute(_ all: [Option], spot: Double, weight: Weight) -> Variant {
        let w: (Option) -> Double = { weight == .oi ? $0.oi : $0.volume }
        let opts = all.filter { w($0) > 0 }
        guard !opts.isEmpty else { return Variant(zeroGamma: nil, callWall: spot, putWall: spot, profile: [], byStrike: []) }

        func netGex(at s: Double) -> Double {
            var sum = 0.0
            for o in opts {
                sum += (o.call ? 1 : -1) * bsGamma(spot: s, strike: o.strike, years: o.years, iv: o.iv) * w(o) * 100 * s * s * 0.01
            }
            return sum
        }
        let steps = 80, lo = spot * 0.92, hi = spot * 1.08
        var prev: (Double, Double)?
        var crossings: [Double] = []
        for i in 0...steps {
            let s = lo + (hi - lo) * Double(i) / Double(steps)
            let v = netGex(at: s)
            if let (ps, pv) = prev, (pv < 0) != (v < 0), pv != v { crossings.append(ps + (s - ps) * (-pv) / (v - pv)) }
            prev = (s, v)
        }
        let zg = crossings.min { abs($0 - spot) < abs($1 - spot) }

        var callBy: [Double: Double] = [:], putBy: [Double: Double] = [:]
        for o in opts {
            let g = o.gamma > 0 ? o.gamma : bsGamma(spot: spot, strike: o.strike, years: o.years, iv: o.iv)
            let gex = g * w(o) * 100 * spot * spot * 0.01
            if o.call { callBy[o.strike, default: 0] += gex } else { putBy[o.strike, default: 0] += gex }
        }
        // Wie üblich (Call Resistance / Put Support): Call Wall über, Put Wall unter dem Spot.
        let callWall = callBy.filter { $0.key >= spot && $0.key <= spot * 1.1 }.max { $0.value < $1.value }?.key ?? spot
        let putWall = putBy.filter { $0.key <= spot && $0.key >= spot * 0.9 }.max { $0.value < $1.value }?.key ?? spot

        var buckets = [Double](repeating: 0, count: 6)
        var net: [Double: Double] = [:]
        for (k, v) in callBy { if let b = bucket(k, spot) { buckets[b] += v }; net[k, default: 0] += v }
        for (k, v) in putBy { if let b = bucket(k, spot) { buckets[b] -= v }; net[k, default: 0] -= v }
        let m = buckets.map(abs).max() ?? 0
        let strikes = net.filter { abs($0.key / spot - 1) < 0.05 }.map { StrikeGex(strike: $0.key, net: $0.value) }.sorted { $0.strike < $1.strike }
        let near = net.filter { abs($0.key / spot - 1) < 0.05 }
        let majorPos = near.filter { $0.value > 0 }.max { $0.value < $1.value }?.key
        let majorNeg = near.filter { $0.value < 0 }.min { $0.value < $1.value }?.key
        return Variant(zeroGamma: zg, callWall: callWall, putWall: putWall,
                       profile: m > 0 ? buckets.map { $0 / m } : buckets, byStrike: strikes,
                       majorPos: majorPos, majorNeg: majorNeg)
    }

    static func bucket(_ k: Double, _ spot: Double) -> Int? {
        let p = (k / spot - 1) * 100       // +3 … −3
        guard p < 3, p >= -3 else { return nil }
        return min(5, max(0, Int((3 - p).rounded(.down))))
    }
}
