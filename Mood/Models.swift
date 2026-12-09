import SwiftUI
import Observation

enum Instrument: String, CaseIterable, Identifiable {
    case nq = "NQ", es = "ES"
    var id: String { rawValue }
    var name: String { self == .es ? "S&P 500" : "Nasdaq 100" }
    /// Yahoo-Symbole: Future und Index (für die Basis Future − Index bei Gamma-Levels).
    var future: String { self == .es ? "ES=F" : "NQ=F" }
    var index: String { self == .es ? "^GSPC" : "^NDX" }
    /// CBOE-Optionskette des Index.
    var cboe: String { self == .es ? "_SPX" : "_NDX" }
}

struct Quote {
    var price: Double
    var change: Double   // in % ggü. Vortag
}

struct EconEvent: Identifiable {
    enum Effect { case positive, negative, inLine, open, none }
    var id: String { "\(date.timeIntervalSince1970)|\(name)" }
    var date: Date
    var name: String
    var importance: Int          // 1…3
    var actual: String?
    var forecast: String
    var previous: String
    var effect: Effect
}

struct Headline: Identifiable {
    var id: String { link.isEmpty ? title : link }
    var title: String
    var source: String
    var time: Date
    var link: String
    var direct: Bool      // betrifft das Instrument direkt (sonst Makro allgemein)
}

/// Makro-Bias je Instrument (Score −100…+100).
struct Bias {
    var total: Int
    var week1: Int
    var week2: Int
    var cot: Int
    var confidence: Int
    var label: String { total > 15 ? "Long" : total < -15 ? "Short" : "Neutral" }
}

/// Gamma-Levels einer Variante (Laufzeit × Gewichtung), schon auf den Future umgerechnet.
struct GammaLevels {
    var zeroGamma: Double?   // in Future-Punkten
    var spot: Double         // Future
    var callWall: Double
    var putWall: Double
    var updated: Date
    var basis: Double        // Future − Index
    /// Netto-Gamma in 6 Bereichen von +3 % bis −3 % um den Spot (−1…+1).
    var profile: [Double]
    /// Netto-GEX je Strike (Strike bereits in Future-Punkten).
    var byStrike: [GammaCalc.StrikeGex]
    /// Größte Open-Interest-Strikes (in Future-Punkten).
    var oi: [GammaCalc.OiStrike]
    var majorPos: Double? = nil
    var majorNeg: Double? = nil
    /// Erwartete Bewegung (±Punkte) aus der ATM-IV: 1 Handelstag und 5 Handelstage.
    var move1: Double? = nil
    var move5: Double? = nil
    var source = ""
}

/// Einstellungen (UserDefaults-Schlüssel, damit Store und Ansichten dieselben nutzen).
enum Pref {
    static let instrument = "defaultInstrument"     // "ES" | "NQ", Standard NQ
    static let refresh = "refreshSeconds"           // 0 = aus
    static let gammaMode = "gammaMode"
    static let gammaWeight = "gammaWeight"
    static let claudeAccess = "claudeAccess"        // "abo" | "api"
    static let claudeModel = "claudeModel"

    static var refreshSeconds: Int {
        UserDefaults.standard.object(forKey: refresh) == nil ? 30 : UserDefaults.standard.integer(forKey: refresh)
    }
    static var mode: GammaCalc.Mode { GammaCalc.Mode(rawValue: UserDefaults.standard.string(forKey: gammaMode) ?? "") ?? .all }
    static var weight: GammaCalc.Weight { GammaCalc.Weight(rawValue: UserDefaults.standard.string(forKey: gammaWeight) ?? "") ?? .oi }
}

/// Risk Tone −100…+100 und seine Bausteine (wie riskTone() der Vorlage).
struct RiskTone {
    struct Part: Identifiable {
        var id: String { label }
        var label: String
        var value: Double     // −1…+1
        var weight: Double
        var text: String
    }
    var value: Int = 0
    var parts: [Part] = []
    var label: String {
        value < -60 ? "Strong risk off" : value < -20 ? "Risk off" : value <= 20 ? "Neutral" : value <= 60 ? "Risk on" : "Strong risk on"
    }
}

struct ZgPoint: Identifiable {
    var id: Date { t }
    var t: Date
    var zg: Double
}

/// Einstellungen der Kalender-Tabelle (bleiben gespeichert).
enum CalRange: String, CaseIterable, Identifiable {
    case today = "Heute", week = "Diese Woche", next = "Nächste Woche"
    var id: String { rawValue }
}

@Observable
final class MakroStore {
    var instrument: Instrument = Instrument(rawValue: UserDefaults.standard.string(forKey: Pref.instrument) ?? "NQ") ?? .nq
    var quotes: [Instrument: Quote] = [:]
    var indexQuotes: [Instrument: Quote] = [:]
    var vix: Quote?
    var gold: Quote?
    var risk = RiskTone()
    var bias: [Instrument: Bias] = [:]
    var macro: [Instrument: MacroModel.Result] = [:]
    private(set) var chains: [Instrument: GammaCalc.Chain] = [:]
    private(set) var chainBasis: [Instrument: Double] = [:]
    var gammaUpdated: Date?
    /// Zero-Gamma-Verlauf seit App-Start je Instrument und Variante.
    private(set) var zgHistory: [String: [ZgPoint]] = [:]
    var events: [EconEvent] = []
    var headlines: [Instrument: [Headline]] = [:]
    /// Alle Meldungen für die News-Seite, neueste zuerst.
    var news: [NewsItem] = []
    var newsUpdated: Date?
    var banks: [CentralBanks.Bank] = MakroStore.cached("cache.banks") ?? [] {
        didSet { MakroStore.store(banks, "cache.banks") }
    }

    var calendarError: String?
    var calendarUpdated: Date? = UserDefaults.standard.object(forKey: "cache.calendarDate") as? Date
    var quotesError: String?
    var quotesUpdated: Date?
    var newsError: String?
    var gammaError: String?
    var cot: [Instrument: [Cot.Report]] = [:]
    var cotError: String?
    /// Letzter erfolgreicher Stand bleibt gespeichert: Bremst investing.com nach einem Neustart, sind die Termine trotzdem da.
    private(set) var calendarRows: [EconCalendar.Row] = MakroStore.cached("cache.calendar") ?? [] {
        didSet { MakroStore.store(calendarRows, "cache.calendar") }
    }
    private var lastGamma: Date = .distantPast
    private var lastNews: Date = .distantPast
    private var lastCalendar: Date = .distantPast
    private var lastCot: Date = .distantPast
    private var lastBanks: Date = .distantPast
    private var calendarPausedUntil: Date = .distantPast
    private var calendarStrikes = 0

    static func cached<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
    static func store<T: Encodable>(_ value: T, _ key: String) {
        if let d = try? JSONEncoder().encode(value) { UserDefaults.standard.set(d, forKey: key) }
    }

    // MARK: Laden

    /// Alles neu laden (Start und Knopf oben rechts).
    func refresh() async {
        async let cal: Void = refreshCalendar()
        async let cotLoad: Void = refreshCot()
        async let q: Void = refreshQuotes()
        async let n: Void = refreshNews()
        _ = await (cal, cotLoad, q, n)
        // Leitzinsen erst nach dem Kalender: beides geht an investing.com, parallel drosselt investing die App.
        if Date() >= calendarPausedUntil, Date().timeIntervalSince(lastBanks) > 600 { await refreshBanks() }
        applyCalendar()
        await refreshGamma()
        computeRisk()
    }

    /// Auto-Update im Intervall aus den Einstellungen (Standard 30 s, 0 = aus):
    /// Kurse jedes Mal, Kalender jede Minute (rund um eine Veröffentlichung jedes Mal),
    /// News jede Minute, Zero Gamma alle 5 min (CBOE ist ohnehin 15 min verzögert), COT alle 6 h.
    func run() async {
        await refresh()
        while !Task.isCancelled {
            let secs = Pref.refreshSeconds
            try? await Task.sleep(for: .seconds(secs > 0 ? secs : 5))
            if Task.isCancelled { break }
            if secs == 0 { continue }
            await refreshQuotes()
            let now = Date()
            // Kalender alle 3 min, rund um eine Veröffentlichung alle 30 s, nie während investing bremst.
            if now >= calendarPausedUntil,
               now.timeIntervalSince(lastCalendar) > 180 || (releaseWindow(now) && now.timeIntervalSince(lastCalendar) > 30) {
                await refreshCalendar()
                applyCalendar()
            }
            if now.timeIntervalSince(lastNews) > 60 { await refreshNews() }
            if now.timeIntervalSince(lastGamma) > 300 { await refreshGamma() }
            if now.timeIntervalSince(lastCot) > 6 * 3600 { await refreshCot(); applyCalendar() }
            if now >= calendarPausedUntil, now.timeIntervalSince(lastBanks) > 6 * 3600 || bankWindow(now) { await refreshBanks() }
            computeRisk()
        }
    }

    /// Ein Termin ohne Ist-Wert ist vor höchstens 5 Minuten fällig geworden.
    private func releaseWindow(_ now: Date) -> Bool {
        calendarRows.contains { $0.actual.isEmpty && now.timeIntervalSince($0.date) >= 0 && now.timeIntervalSince($0.date) < 300 }
    }

    private func refreshQuotes() async {
        do {
            let syms = Instrument.allCases.flatMap { [$0.future, $0.index] } + ["^VIX", "GC=F"]
            let res = try await Yahoo.quotes(syms)
            for sym in Instrument.allCases {
                if let q = res[sym.future] { quotes[sym] = q }
                if let q = res[sym.index] { indexQuotes[sym] = q }
            }
            vix = res["^VIX"] ?? vix
            gold = res["GC=F"] ?? gold
            quotesUpdated = Date()
            quotesError = res.isEmpty ? "Kurse nicht erreichbar" : nil
        } catch {
            quotesError = "Kurse nicht erreichbar"
        }
    }

    private func refreshCot() async {
        lastCot = Date()
        var failed = false
        for sym in Instrument.allCases {
            do { cot[sym] = try await Cot.fetch(code: Cot.code(sym)) } catch { failed = true }
        }
        cotError = failed ? "COT nicht erreichbar" : nil
    }

    /// investing.com antwortet bei zu vielen Anfragen mit 429 (oder 403). Dann wartet Mood immer länger
    /// (2, 5, 15, 30 min), statt weiter jede Minute zu fragen, was die Sperre nur verlängert.
    private func refreshCalendar() async {
        let now = Date()
        guard now >= calendarPausedUntil else { return }
        lastCalendar = now
        do {
            calendarRows = try await EconCalendar.fetch()
            UserDefaults.standard.set(Date(), forKey: "cache.calendarDate")
            calendarUpdated = Date()
            calendarError = nil
            calendarStrikes = 0
        } catch EconCalendar.Failure.http(let code) where code == 429 || code == 403 {
            let waits: [Double] = [120, 300, 900, 1800]
            let wait = waits[min(calendarStrikes, waits.count - 1)]
            calendarStrikes += 1
            calendarPausedUntil = now.addingTimeInterval(wait)
            calendarError = "investing.com bremst (HTTP \(code)) · nächster Versuch \(Fmt.time(calendarPausedUntil))"
        } catch EconCalendar.Failure.http(let code) {
            calendarError = "Kalender nicht erreichbar (HTTP \(code))"
        } catch {
            calendarError = "Kalender nicht erreichbar"
        }
    }

    private func refreshNews() async {
        lastNews = Date()
        let items = await News.fetchAll()
        if items.isEmpty { newsError = "News nicht erreichbar"; return }
        newsError = nil
        for sym in Instrument.allCases { headlines[sym] = News.relevant(items, for: sym) }
        news = News.feed(items)
        newsUpdated = Date()
    }

    /// Leitzinsen höchstens alle 6 h, rund um eine Sitzung (bis 20 min danach) alle 3 Minuten.
    private func refreshBanks() async {
        lastBanks = Date()
        let list = await CentralBanks.fetch()
        if !list.isEmpty { banks = list }
    }

    private func bankWindow(_ now: Date) -> Bool {
        now.timeIntervalSince(lastBanks) > 180 && banks.contains {
            guard let n = $0.next else { return false }
            return now.timeIntervalSince(n) >= 0 && now.timeIntervalSince(n) < 1200
        }
    }

    private func refreshGamma() async {
        lastGamma = Date()
        var failed = false
        for sym in Instrument.allCases {
            do {
                let chain = try await GammaCalc.load(sym.cboe, indexSpot: indexQuotes[sym]?.price)
                let fut = quotes[sym]?.price, idx = indexQuotes[sym]?.price
                let basis = (fut != nil && idx != nil) ? fut! - idx! : 0
                chains[sym] = chain
                chainBasis[sym] = basis
                for (k, v) in chain.variants {
                    if let zg = v.zeroGamma { zgHistory["\(sym.rawValue)|\(k)", default: []].append(ZgPoint(t: Date(), zg: zg + basis)) }
                }
            } catch { failed = true }
        }
        gammaUpdated = Date()
        gammaError = failed ? "Gamma nicht erreichbar" : nil
    }

    // MARK: Ableiten

    private func applyCalendar() {
        events = calendarRows.map { r in
            EconEvent(date: r.date, name: r.name, importance: r.bulls, actual: r.actual.isEmpty ? nil : r.actual,
                      forecast: r.forecast.isEmpty ? "–" : r.forecast, previous: r.previous.isEmpty ? "–" : r.previous,
                      effect: MacroModel.effect(r))
        }
        guard !calendarRows.isEmpty || !cot.isEmpty else { return }
        // Das Modell rechnet wie die Vorlage nur mit ★★ und ★★★.
        let rows = calendarRows.filter { $0.bulls >= 2 }
        for sym in Instrument.allCases {
            let c = Cot.analyze(cot[sym] ?? [])
            let m = MacroModel.evaluate(rows, cot: c?.score)
            macro[sym] = m
            bias[sym] = Bias(total: Int((m.total * 100).rounded()), week1: Int((m.week1 * 100).rounded()),
                             week2: Int((m.week2 * 100).rounded()), cot: Int(((c?.score ?? 0) * 100).rounded()), confidence: m.confidence)
        }
    }

    private func computeRisk() {
        var parts: [RiskTone.Part] = []
        func add(_ label: String, _ v: Double, _ w: Double, _ text: String) {
            guard v.isFinite else { return }
            parts.append(.init(label: label, value: min(1, max(-1, v)), weight: w, text: text))
        }
        if let v = vix { add("Volatilität (VIX)", -v.change / 8, 0.3, "VIX \(Fmt.num(v.price, 2)) · \(Fmt.pct(v.change))") }
        if let es = quotes[.es], let nq = quotes[.nq] {
            add("Aktien-Futures", (es.change + nq.change) / 2 / 1.2, 0.25, "ES \(Fmt.pct(es.change)) · NQ \(Fmt.pct(nq.change))")
        }
        if let g = gamma(.es, .all, .oi), let zg = g.zeroGamma {
            add("Gamma-Regime ES", (g.spot - zg) / (g.spot * 0.01), 0.15, "Spot \(Fmt.num(g.spot)) \(g.spot >= zg ? "über" : "unter") Zero Gamma \(Fmt.num(zg))")
        }
        if let es = bias[.es], let nq = bias[.nq] {
            add("Makro & COT", Double(es.total + nq.total) / 200, 0.2, "Bias ES \(Fmt.signed(Double(es.total))) · NQ \(Fmt.signed(Double(nq.total)))")
        }
        if let g = gold { add("Gold (sicherer Hafen)", -g.change / 1.5, 0.1, "Gold \(Fmt.pct(g.change))") }
        let w = parts.reduce(0) { $0 + $1.weight }
        let v = w > 0 ? parts.reduce(0) { $0 + $1.value * $1.weight } / w : 0
        risk = RiskTone(value: Int((v * 100).rounded()), parts: parts)
    }

    // MARK: Für die Ansichten

    var currentBias: Bias { bias[instrument] ?? Bias(total: 0, week1: 0, week2: 0, cot: 0, confidence: 0) }
    /// Levels einer Variante, auf den Future umgerechnet.
    func gamma(_ sym: Instrument, _ mode: GammaCalc.Mode, _ weight: GammaCalc.Weight) -> GammaLevels? {
        guard let c = chains[sym], let v = c.variants[GammaCalc.key(mode, weight)] else { return nil }
        let b = chainBasis[sym] ?? 0
        return GammaLevels(zeroGamma: v.zeroGamma.map { $0 + b }, spot: quotes[sym]?.price ?? c.spot + b,
                           callWall: v.callWall + b, putWall: v.putWall + b, updated: gammaUpdated ?? Date(), basis: b,
                           profile: v.profile,
                           byStrike: v.byStrike.map { .init(strike: $0.strike + b, net: $0.net) },
                           oi: c.oi.map { .init(strike: $0.strike + b, call: $0.call, put: $0.put) },
                           majorPos: v.majorPos.map { $0 + b }, majorNeg: v.majorNeg.map { $0 + b },
                           move1: c.atmIV.map { c.spot * $0 * (1.0 / 252).squareRoot() },
                           move5: c.atmIV.map { c.spot * $0 * (5.0 / 252).squareRoot() },
                           source: c.source)
    }

    /// Variante aus den Einstellungen.
    var currentGamma: GammaLevels? { gamma(instrument, Pref.mode, Pref.weight) }

    func history(_ sym: Instrument, _ mode: GammaCalc.Mode, _ weight: GammaCalc.Weight) -> [ZgPoint] {
        zgHistory["\(sym.rawValue)|\(GammaCalc.key(mode, weight))"] ?? []
    }
    var currentHeadlines: [Headline] { headlines[instrument] ?? [] }

    func events(in range: CalRange, minStars: Int, now: Date = Date()) -> [EconEvent] {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        let interval: DateInterval?
        switch range {
        case .today: interval = cal.dateInterval(of: .day, for: now)
        case .week: interval = cal.dateInterval(of: .weekOfYear, for: now)
        case .next: interval = cal.date(byAdding: .day, value: 7, to: now).flatMap { cal.dateInterval(of: .weekOfYear, for: $0) }
        }
        return events.filter { $0.importance >= minStars && (interval?.contains($0.date) ?? true) }.sorted { $0.date < $1.date }
    }

    /// Ein Satz für die Überschrift: „Risk on, Bias neutral.“
    var headline: String {
        "\(risk.label), Bias \(currentBias.label.lowercased())."
    }
}
