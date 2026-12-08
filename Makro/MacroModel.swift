import Foundation

/// Makro-Modell der Vorlage-App (1:1 aus dem JavaScript übernommen, nur ES/NQ).
/// Jeder Termin mit Ist-Wert bekommt ein Signal (+/−) × Gewicht × Stärke der Überraschung.
/// Woche 1 = vor 8–14 Tagen, Woche 2 = letzte 7 Tage; Makro = 40 % W1 + 60 % W2.
enum MacroModel {
    struct Category {
        var name: String
        var dir: Double        // Wirkung auf ES/NQ: +1 stärker = gut, −1 heißer = schlecht
        var weight: Double
        var pattern: String
    }

    static let categories: [Category] = [
        Category(name: "Inflation", dir: -1, weight: 1.0, pattern: "CPI|PPI|PCE|Inflation|Price Index|Deflator|Hourly Earnings|Employment Cost|Unit Labor"),
        Category(name: "Arbeitsmarkt", dir: 1, weight: 0.8, pattern: "Payroll|Jobless|Unemployment|ADP|JOLTS|Job Openings|Employment|Challenger"),
        Category(name: "Wachstum", dir: 1, weight: 0.7, pattern: "GDP|Retail|Industrial|Manufacturing|ISM|PMI|Durable|Factory|Empire|Philadelphia|Philly|Richmond|Kansas|Chicago|Dallas|Productivity|Capacity|Business Inventories"),
        Category(name: "Konsum/Immo", dir: 1, weight: 0.5, pattern: "Michigan|Consumer Confidence|Consumer Sentiment|Consumer Expectations|Consumer Credit|Home|Housing|Building|Pending|Personal Spending|Personal Income"),
    ]
    static let exclude = "Crude|Cushing|Rig Count|CFTC|Auction|Balance Sheet|Budget|TIC|Speaks|Minutes|Beige|WASDE|OPEC|IEA|EIA|Trade Balance|^Exports|^Imports|Treasury|Statement|Press Conference|Projections|Inventories Ex Auto"

    struct Scored {
        var row: EconCalendar.Row
        var category: String
        var signal: Int
        var weight: Double
        var contrib: Double
    }

    struct Result {
        var week1: Double, week2: Double, macro: Double
        var cot: Double?
        var total: Double
        var past: [Scored]
        var confidence: Int
    }

    static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func parseNum(_ s: String) -> Double? {
        let t = s.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "")
        guard !t.isEmpty else { return nil }
        let units: [Character: Double] = ["K": 1e3, "M": 1e6, "B": 1e9, "T": 1e12]
        var body = t, mult = 1.0
        if t.hasSuffix("%") { body = String(t.dropLast()) }
        else if let last = t.last, let u = units[Character(last.uppercased())] { body = String(t.dropLast()); mult = u }
        guard let v = Double(body) else { return nil }
        return v * mult
    }

    static func score(_ r: EconCalendar.Row) -> Scored? {
        guard let cat = categories.first(where: { matches(r.name, $0.pattern) }), !matches(r.name, exclude),
              !r.actual.isEmpty, !r.forecast.isEmpty,
              let a = parseNum(r.actual), let f = parseNum(r.forecast) else { return nil }
        if r.color == 0 && a != f { return nil }
        var mag = 0.5
        if a != f {
            let base = max(abs(f), r.forecast.contains("%") ? 0.2 : (f == 0 ? 1 : abs(f) * 0.05))
            mag = min(2, max(0.25, abs(a - f) / base))
        }
        let weight = cat.weight * (r.bulls >= 3 ? 1.5 : 1)
        let signal = r.color * Int(cat.dir)
        return Scored(row: r, category: cat.name, signal: signal, weight: weight, contrib: Double(signal) * weight * mag)
    }

    static func weekScore(_ l: [Scored]) -> Double {
        let w = l.reduce(0) { $0 + $1.weight }
        return w > 0 ? min(1, max(-1, l.reduce(0) { $0 + $1.contrib } / w)) : 0
    }

    static func evaluate(_ rows: [EconCalendar.Row], cot: Double?, now: Date = Date()) -> Result {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let start = cal.date(byAdding: .day, value: -14, to: today) ?? today
        let cut = cal.date(byAdding: .day, value: -7, to: today) ?? today
        let past = rows.compactMap(score).filter { $0.row.date >= start && $0.row.date <= now }
        let w1 = past.filter { $0.row.date < cut }, w2 = past.filter { $0.row.date >= cut }
        let s1 = weekScore(w1), s2 = weekScore(w2)
        let macro = min(1, max(-1, 0.4 * s1 + 0.6 * s2))
        let c = cot ?? 0
        let total = min(1, max(-1, 0.5 * macro + 0.5 * c))
        let agree = (macro > 0) == (c > 0) && abs(macro) > 0.1 && abs(c) > 0.1
        let conflict = (macro > 0) != (c > 0) && abs(macro) > 0.1 && abs(c) > 0.1
        var conf = 50 + abs(total) * 45
        if agree { conf += 8 }
        if conflict { conf -= 10 }
        if cot == nil { conf -= 10 }
        if past.isEmpty { conf -= 10 }
        return Result(week1: s1, week2: s2, macro: macro, cot: cot, total: total, past: past, confidence: Int(min(95, max(25, conf)).rounded()))
    }

    /// Wirkung eines Termins auf ES/NQ für die Tabelle.
    static func effect(_ r: EconCalendar.Row) -> EconEvent.Effect {
        if r.actual.isEmpty { return .open }
        guard let s = score(r) else { return .none }
        return s.signal > 0 ? .positive : s.signal < 0 ? .negative : .inLine
    }
}
