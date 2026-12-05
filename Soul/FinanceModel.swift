// FinanceModel.swift – Finanzen: Abos, Portfolio, Kredite (Rechnen wie finance.js, portfolio.js, loanmath.js)
//
// Firestore (gleiche Sammlungen wie die PWA):
//   users/<ID>/subs      Abos       { name, amount, currency, cycle, anchor, since, trial, end, category, account, prices }
//   users/<ID>/holdings  Portfolio  { kind crypto|stock|cash, name, symbol, cgId, qty, buy, price, currency }
//   users/<ID>/loans     Kredite    { name, principal, rate, interest, cycle month|quarter, anchor, extra [{date, amount}], currency }

import Foundation
import FirebaseAuth
import FirebaseFirestore

nonisolated private func num(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue ?? (v as? String).flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) } }

// MARK: - Abos

nonisolated struct Cycle: Sendable {
    let id: String, label: String, per: String, months: Int, perMonth: Double
    static let all: [Cycle] = [
        Cycle(id: "week", label: "Wöchentlich", per: "Woche", months: 0, perMonth: 52.0 / 12),
        Cycle(id: "month", label: "Monatlich", per: "Monat", months: 1, perMonth: 1),
        Cycle(id: "quarter", label: "Vierteljährlich", per: "Quartal", months: 3, perMonth: 1.0 / 3),
        Cycle(id: "half", label: "Halbjährlich", per: "Halbjahr", months: 6, perMonth: 1.0 / 6),
        Cycle(id: "year", label: "Jährlich", per: "Jahr", months: 12, perMonth: 1.0 / 12),
    ]
    static func of(_ id: String) -> Cycle { all.first { $0.id == id } ?? all[1] }
}

nonisolated struct Sub: Identifiable, Sendable {
    let id: String
    var name: String
    var amount: Double
    var currency: String
    var cycle: String
    var anchor: String          // Datum einer Abbuchung
    var since: String?
    var trial: Bool
    var end: String?            // gekündigt zum
    var category: String
    var account: String
    var domain: String          // Website fürs Logo (z. B. claude.ai)
    var color: String?
    var prices: [(from: String, amount: Double, prev: Double?)]

    init(id: String, data d: [String: Any]) {
        self.id = id
        domain = d["domain"] as? String ?? ""
        color = d["color"] as? String
        name = d["name"] as? String ?? "Abo"
        amount = num(d["amount"]) ?? 0
        currency = d["currency"] as? String ?? "EUR"
        cycle = d["cycle"] as? String ?? "month"
        anchor = d["anchor"] as? String ?? ""
        since = d["since"] as? String
        trial = d["trial"] as? Bool ?? false
        end = d["end"] as? String
        category = d["category"] as? String ?? ""
        account = d["account"] as? String ?? ""
        prices = (d["prices"] as? [[String: Any]] ?? []).compactMap { p in
            guard let f = p["from"] as? String, let a = num(p["amount"]) else { return nil }
            return (from: f, amount: a, prev: num(p["prev"]))
        }
    }

    /// Preis an einem Tag (Preisänderungen werden in prices gemerkt)
    func amount(at d: String) -> Double {
        let ps = prices.sorted { $0.from < $1.from }
        var a = ps.first?.prev ?? amount
        for p in ps where p.from <= d { a = p.amount }
        return a
    }

    /// Alle Abbuchungs-Tage in [from, to)
    func chargeDays(from: String, to: String) -> [String] {
        guard DateText.parts(anchor) != nil else { return [] }   // kaputtes Datum: sonst Endlosschleife
        let first = trial ? anchor : (since.map { $0 < anchor ? $0 : anchor } ?? anchor)
        let lo = max(from, first)
        let hi = end.map { min($0, to) } ?? to
        guard lo < hi else { return [] }
        let c = Cycle.of(cycle)
        var out: [String] = []
        if c.months == 0 {
            var k = Int((Double(Money.daysBetween(anchor, lo)) / 7).rounded(.down)) - 1
            var d = DateText.addDays(anchor, k * 7)
            while d < hi { if d >= lo { out.append(d) }; k += 1; d = DateText.addDays(anchor, k * 7) }
        } else {
            var k = Int((Double(Money.monthsBetween(anchor, lo)) / Double(c.months)).rounded(.down)) - 1
            for _ in 0..<2000 {
                let d = DateText.addMonths(anchor, k * c.months)
                if d >= hi { break }
                if d >= lo { out.append(d) }
                k += 1
            }
        }
        return out
    }

    func status(_ t: String = DateText.today()) -> String {
        if let end, end <= t { return "Gekündigt" }
        if let end { return "Endet \(Money.short(end))" }
        if trial && anchor > t { return "Testphase" }
        return "Aktiv"
    }
    /// "ended" | "ending" | "trial" | "active" (wie status().id)
    func statusID(_ t: String = DateText.today()) -> String {
        if let end, end <= t { return "ended" }
        if end != nil { return "ending" }
        if trial && anchor > t { return "trial" }
        return "active"
    }
    /// Nächste Abbuchung ab heute
    func nextCharge(from t: String = DateText.today()) -> String? { chargeDays(from: t, to: DateText.addDays(t, 800)).first }
    func perMonth(at d: String) -> Double { amount(at: d) * Cycle.of(cycle).perMonth }
    var isEnded: Bool { end.map { $0 <= DateText.today() } ?? false }
    var perMonth: Double { amount(at: DateText.today()) * Cycle.of(cycle).perMonth }
}

/// Eine einzelne Abbuchung (Abo oder Kreditrate)
nonisolated struct Charge: Identifiable, Sendable {
    var id: String { "\(source)-\(date)" }
    let source: String
    let name: String
    let date: String
    let amount: Double
    let currency: String
    let isLoan: Bool
    var trialEnd = false        // erste Abbuchung nach der Testphase
    var cycleMonths = 1         // Abo: Rhythmus in Monaten (12 = jährlich)
    var loanNote = ""           // Kredit: "Kreditrate 3/48", "letzte Kreditrate 🎉", "Sondertilgung"
    var isLastRate = false
}

// MARK: - Portfolio

nonisolated struct Holding: Identifiable, Sendable {
    let id: String
    var kind: String            // crypto | stock | cash
    var name: String
    var symbol: String
    var cgId: String?           // CoinGecko-ID für Krypto
    var qty: Double
    var buy: Double?            // Kaufkurs pro Stück
    var price: Double?          // Kurs von Hand (Aktien)
    var currency: String

    init(id: String, data d: [String: Any]) {
        self.id = id
        kind = d["kind"] as? String ?? "stock"
        name = d["name"] as? String ?? ""
        symbol = d["symbol"] as? String ?? ""
        cgId = d["cgId"] as? String
        qty = num(d["qty"]) ?? 0
        buy = num(d["buy"])
        price = num(d["price"])
        currency = d["currency"] as? String ?? "EUR"
    }
}

// MARK: - Kredite (Annuität wie loanmath.js)

nonisolated struct Loan: Identifiable, Sendable {
    nonisolated struct Row: Sendable { let date: String; let amount, interest, principal, balance: Double; let extra: Bool }
    let id: String
    var name: String
    var principal: Double
    var rate: Double
    var interest: Double        // Sollzins in % pro Jahr
    var cycle: String           // month | quarter
    var anchor: String
    var extra: [(date: String, amount: Double)]
    var currency: String
    var lender: String
    var domain: String
    var account: String

    init(id: String, data d: [String: Any]) {
        self.id = id
        lender = d["lender"] as? String ?? ""
        domain = d["domain"] as? String ?? ""
        account = d["account"] as? String ?? ""
        name = d["name"] as? String ?? "Kredit"
        principal = num(d["principal"]) ?? 0
        rate = num(d["rate"]) ?? 0
        interest = num(d["interest"]) ?? 0
        cycle = d["cycle"] as? String ?? "month"
        anchor = d["anchor"] as? String ?? ""
        currency = d["currency"] as? String ?? "EUR"
        extra = (d["extra"] as? [[String: Any]] ?? []).compactMap { x in
            guard let dt = x["date"] as? String, let a = num(x["amount"]), a > 0 else { return nil }
            return (date: dt, amount: a)
        }
    }

    private static func r2(_ x: Double) -> Double { (x * 100).rounded() / 100 }

    /// Tilgungsplan. nil = Eingaben passen nicht (z. B. Rate deckt die Zinsen nicht)
    var schedule: [Row]? {
        let months = cycle == "quarter" ? 3 : 1
        let r = interest / 100 * Double(months) / 12
        guard !anchor.isEmpty, principal > 0, rate > 0 else { return nil }
        let extras = extra.sorted { $0.date < $1.date }
        var list: [Row] = []
        var b = Self.r2(principal), ei = 0
        for k in 0..<1200 where b > 0.004 {
            let date = DateText.addMonths(anchor, k * months)
            while ei < extras.count && extras[ei].date <= date && b > 0.004 {
                let a = Self.r2(min(b, extras[ei].amount))
                b = Self.r2(b - a)
                list.append(Row(date: extras[ei].date, amount: a, interest: 0, principal: a, balance: b, extra: true))
                ei += 1
            }
            if b <= 0.004 { break }
            let int = Self.r2(b * r)
            let pay = Self.r2(min(rate, b + int))
            let pr = Self.r2(pay - int)
            if pr <= 0 { return nil }
            b = Self.r2(b - pr)
            list.append(Row(date: date, amount: pay, interest: int, principal: pr, balance: b, extra: false))
        }
        return b > 0.004 ? nil : list
    }

    nonisolated struct Stats: Sendable { let balance, paid, left, leftInterest, pct: Double; let next: Row?; let end: String?; let count, done: Int }
    func stats(_ t: String = DateText.today()) -> Stats? {
        guard let list = schedule else { return nil }
        let past = list.filter { $0.date <= t }, future = list.filter { $0.date > t }
        let regular = list.filter { !$0.extra }
        let balance = past.last?.balance ?? principal
        return Stats(balance: balance, paid: past.reduce(0) { $0 + $1.amount }, left: future.reduce(0) { $0 + $1.amount },
                     leftInterest: future.reduce(0) { $0 + $1.interest },
                     pct: principal > 0 ? max(0, min(1, (principal - balance) / principal)) : 0,
                     next: future.first { !$0.extra }, end: regular.last?.date,
                     count: regular.count, done: regular.filter { $0.date <= t }.count)
    }

    func charges(from: String, to: String) -> [Charge] {
        let list = schedule ?? []
        let total = list.filter { !$0.extra }.count
        var n = 0
        var out: [Charge] = []
        for r in list {
            if !r.extra { n += 1 }
            guard r.date >= from && r.date < to else { continue }
            let last = !r.extra && n == total
            out.append(Charge(source: id, name: name, date: r.date, amount: r.amount, currency: currency, isLoan: true,
                              loanNote: r.extra ? "Sondertilgung" : last ? "letzte Kreditrate 🎉" : "Kreditrate \(n)/\(total)",
                              isLastRate: last))
        }
        return out
    }
}

// MARK: - Geld + Datum

nonisolated enum Money {
    static let currencies = ["EUR", "USD", "KRW", "GBP", "CHF"]

    static func format(_ v: Double, _ cur: String) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.locale = Locale(identifier: "de_DE")
        f.currencyCode = cur
        f.maximumFractionDigits = cur == "KRW" ? 0 : 2
        f.minimumFractionDigits = cur == "KRW" ? 0 : 2
        return f.string(from: NSNumber(value: v)) ?? "\(v) \(cur)"
    }
    static func daysBetween(_ a: String, _ b: String) -> Int {
        guard let x = DateText.date(from: a), let y = DateText.date(from: b) else { return 0 }
        return DateText.calendar.dateComponents([.day], from: x, to: y).day ?? 0
    }
    static func monthsBetween(_ a: String, _ b: String) -> Int {
        let p = { (s: String) in s.split(separator: "-").compactMap { Int($0) } }
        let x = p(a), y = p(b)
        guard x.count == 3, y.count == 3 else { return 0 }
        return (y[0] - x[0]) * 12 + (y[1] - x[1])
    }
    static func short(_ d: String) -> String {
        guard let date = DateText.date(from: d) else { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.setLocalizedDateFormatFromTemplate("d MMM")
        return f.string(from: date)
    }
}

// MARK: - Daten + Kurse

@MainActor
@Observable
final class FinanceStore {
    var subs: [Sub] = []
    var holdings: [Holding] = []
    var loans: [Loan] = []
    var rates: [String: Double] = [:]          // 1 Basis = x Fremdwährung (EZB)
    var coinPrices: [String: Double] = [:]     // CoinGecko-ID → Kurs in Basiswährung
    var ratesDate: String?
    private var listeners: [ListenerRegistration] = []

    var base: String { UserDefaults.standard.string(forKey: "baseCurrency") ?? "EUR" }

    func start() {
        guard listeners.isEmpty, let uid = Auth.auth().currentUser?.uid else { return }
        let u = Firestore.firestore().collection("users").document(uid)
        listeners = [
            u.collection("subs").addSnapshotListener { [weak self] snap, _ in
                let items = snap?.documents.map { Sub(id: $0.documentID, data: $0.data()) }
                Task { @MainActor in if let items { self?.subs = items.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }; await self?.refreshRates() } }
            },
            u.collection("holdings").addSnapshotListener { [weak self] snap, _ in
                let items = snap?.documents.map { Holding(id: $0.documentID, data: $0.data()) }
                Task { @MainActor in if let items { self?.holdings = items; await self?.refreshRates() } }
            },
            u.collection("loans").addSnapshotListener { [weak self] snap, _ in
                let items = snap?.documents.map { Loan(id: $0.documentID, data: $0.data()) }
                Task { @MainActor in if let items { self?.loans = items.sorted { $0.anchor < $1.anchor } } }
            },
        ]
    }

    /// In die Basiswährung umrechnen. nil = kein Kurs da (dann nicht raten, sondern weglassen)
    func toBase(_ v: Double, _ cur: String) -> Double? {
        if cur == base { return v }
        guard let r = rates[cur], r > 0 else { return nil }
        return v / r
    }

    func charges(from: String, to: String) -> [Charge] {
        let s = subs.flatMap { sub in
            sub.chargeDays(from: from, to: to).map {
                Charge(source: sub.id, name: sub.name, date: $0, amount: sub.amount(at: $0), currency: sub.currency, isLoan: false,
                       trialEnd: sub.trial && $0 == sub.anchor, cycleMonths: Cycle.of(sub.cycle).months)
            }
        }
        return (s + loans.flatMap { $0.charges(from: from, to: to) }).sorted { ($0.date, $0.name) < ($1.date, $1.name) }
    }

    /// Summe in Basiswährung; Währungen ohne Kurs werden nicht geraten, sondern gemeldet
    func sum(_ cs: [Charge]) -> (total: Double, missing: Set<String>) {
        var t = 0.0, m = Set<String>()
        for c in cs { if let v = toBase(c.amount, c.currency) { t += v } else { m.insert(c.currency) } }
        return (t, m)
    }
    func sub(_ id: String) -> Sub? { subs.first { $0.id == id } }

    func price(_ h: Holding) -> Double? {
        switch h.kind {
        case "cash": 1
        case "crypto": h.cgId.flatMap { coinPrices[$0] } ?? h.price
        default: h.price
        }
    }
    /// Wert einer Position in Basiswährung (Krypto-Kurse kommen schon in Basiswährung)
    func value(_ h: Holding) -> Double? {
        guard let p = price(h) else { return nil }
        if h.kind == "crypto", let id = h.cgId, coinPrices[id] != nil { return p * h.qty }
        return toBase(p * h.qty, h.currency)
    }

    /// Wechselkurse (frankfurter.dev, EZB) und Krypto-Kurse (CoinGecko) laden – beides ohne Schlüssel
    func refreshRates() async {
        let need = Set(subs.map(\.currency) + holdings.map(\.currency) + loans.map(\.currency)).subtracting([base])
        if !need.isEmpty, need.contains(where: { rates[$0] == nil }) {
            if let r = await Self.fetchRates(base: base, symbols: Array(need)) { rates.merge(r.rates) { $1 }; ratesDate = r.date }
        }
        let ids = Set(holdings.filter { $0.kind == "crypto" }.compactMap(\.cgId))
        if !ids.isEmpty, let p = await Self.fetchCoins(ids: Array(ids), vs: base.lowercased()) {
            coinPrices.merge(p) { $1 }
        }
    }

    nonisolated static func fetchRates(base: String, symbols: [String]) async -> (rates: [String: Double], date: String)? {
        guard let url = URL(string: "https://api.frankfurter.dev/v1/latest?base=\(base)&symbols=\(symbols.joined(separator: ","))"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let r = j["rates"] as? [String: Any] else { return nil }
        return (r.compactMapValues { ($0 as? NSNumber)?.doubleValue }, j["date"] as? String ?? "")
    }

    nonisolated static func fetchCoins(ids: [String], vs: String) async -> [String: Double]? {
        guard let url = URL(string: "https://api.coingecko.com/api/v3/simple/price?ids=\(ids.joined(separator: ","))&vs_currencies=\(vs)"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] else { return nil }
        return j.compactMapValues { ($0[vs] as? NSNumber)?.doubleValue }
    }

    // MARK: Schreiben

    private func ref(_ coll: String) -> CollectionReference? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        return Firestore.firestore().collection("users").document(uid).collection(coll)
    }

    /// Anlegen (id leer) oder einzelne Felder ändern
    func save(_ coll: String, id: String?, _ fields: [String: Any]) {
        guard let r = ref(coll) else { return }
        var f = fields
        let now = TaskStore.nowMs()
        f["updatedAt"] = now
        if let id, !id.isEmpty {
            r.document(id).updateData(f)
        } else {
            let nid = TaskStore.newID()
            f["id"] = nid
            f["createdAt"] = now
            r.document(nid).setData(f)
        }
    }

    func delete(_ coll: String, id: String) { ref(coll)?.document(id).delete() }
}
