import SwiftUI

/// Zeitraum- und Kontofilter für Dashboard, Trades, Statistik.
enum JournalRange: String, CaseIterable, Identifiable {
    case all = "Alles"
    case today = "Heutige Session"
    case last = "Letzte Session"
    case yesterday = "Gestern"
    case week = "Diese Woche"
    case last7 = "Letzte 7 Tage"
    case month = "Dieser Monat"
    case last30 = "Letzte 30 Tage"
    case year = "Dieses Jahr"
    case custom = "Eigener Zeitraum"
    var id: String { rawValue }

    /// Gruppen fürs Menü (Trenner dazwischen).
    static let groups: [[JournalRange]] = [[.today, .last, .yesterday], [.week, .last7, .month, .last30, .year], [.all, .custom]]

    private static func shift(_ day: String, _ n: Int) -> String {
        guard let d = JournalStats.day(day), let x = Calendar(identifier: .gregorian).date(byAdding: .day, value: n, to: d) else { return day }
        return JournalStats.dayF.string(from: x)
    }

    /// Erster und letzter Tag (NY, „yyyy-MM-dd“) des Zeitraums; nil = unbegrenzt.
    func bounds(today: String = JournalStore.nyDate(), lastSession: String?, from: String, to: String) -> (String, String)? {
        switch self {
        case .all: return nil
        case .today: return (today, today)
        case .last: let d = lastSession ?? today; return (d, d)
        case .yesterday: let d = Self.shift(today, -1); return (d, d)
        case .last7: return (Self.shift(today, -6), today)
        case .last30: return (Self.shift(today, -29), today)
        case .month: return (String(today.prefix(7)) + "-01", String(today.prefix(7)) + "-31")
        case .year: return (String(today.prefix(4)) + "-01-01", String(today.prefix(4)) + "-12-31")
        case .custom: return (min(from, to), max(from, to))
        case .week:
            guard let d = JournalStats.day(today) else { return nil }
            var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
            let wd = (cal.component(.weekday, from: d) + 5) % 7      // Mo = 0
            return (Self.shift(today, -wd), Self.shift(today, 6 - wd))
        }
    }
}

/// Alle Kennzahlen aus einer Trade-Liste (wie in der Journal-PWA).
struct JournalStats {
    var trades: [JournalStore.Trade]          // neueste zuerst
    var notes: [String: JournalStore.Doc]
    var lossLimit: Double?
    var maxTrades: Int?

    static let dayF: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = TimeZone(identifier: "UTC"); return f
    }()
    static func day(_ s: String) -> Date? { dayF.date(from: s) }

    var chrono: [JournalStore.Trade] { trades.reversed() }
    var net: Double { trades.map(\.netUsd).reduce(0, +) }
    var fees: Double { trades.map { abs($0.fees) }.reduce(0, +) }
    var wins: [JournalStore.Trade] { trades.filter { $0.netUsd > 0 } }
    var losses: [JournalStore.Trade] { trades.filter { $0.netUsd < 0 } }
    var breakeven: Int { trades.count - wins.count - losses.count }
    var winRate: Double { trades.isEmpty ? 0 : Double(wins.count) / Double(trades.count) }
    var grossWin: Double { wins.map(\.netUsd).reduce(0, +) }
    var grossLoss: Double { abs(losses.map(\.netUsd).reduce(0, +)) }
    var avgWin: Double { wins.isEmpty ? 0 : grossWin / Double(wins.count) }
    var avgLoss: Double { losses.isEmpty ? 0 : -grossLoss / Double(losses.count) }
    var profitFactor: Double { grossLoss == 0 ? (grossWin > 0 ? 99 : 0) : grossWin / grossLoss }
    var expectancy: Double { trades.isEmpty ? 0 : net / Double(trades.count) }
    var avgR: Double? {
        let r = trades.compactMap(\.r)
        return r.isEmpty ? nil : r.reduce(0, +) / Double(r.count)
    }
    var median: Double {
        let s = trades.map(\.netUsd).sorted()
        guard !s.isEmpty else { return 0 }
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
    var avgMinutes: Double {
        let m = trades.compactMap(\.minutes)
        return m.isEmpty ? 0 : m.reduce(0, +) / Double(m.count)
    }

    /// Kumulierte P&L (chronologisch) und maximaler Drawdown.
    var equity: [(i: Int, v: Double)] {
        var s = 0.0
        return chrono.enumerated().map { i, t in s += t.netUsd; return (i + 1, s) }
    }
    var maxDrawdown: Double {
        var peak = 0.0, dd = 0.0, s = 0.0
        for t in chrono { s += t.netUsd; peak = max(peak, s); dd = min(dd, s - peak) }
        return dd
    }
    /// Längste Strecke (in Trades) ohne neues Hoch.
    var longestRecovery: Int {
        var peak = 0.0, s = 0.0, run = 0, best = 0
        for t in chrono {
            s += t.netUsd
            if s >= peak { peak = s; run = 0 } else { run += 1; best = max(best, run) }
        }
        return best
    }

    // Tage
    var byDay: [String: [JournalStore.Trade]] { Dictionary(grouping: trades, by: \.dateNy) }
    var dayNets: [String: Double] { byDay.mapValues { $0.map(\.netUsd).reduce(0, +) } }
    var tradingDays: Int { byDay.count }
    var dayWinRate: Double { dayNets.isEmpty ? 0 : Double(dayNets.values.filter { $0 > 0 }.count) / Double(dayNets.count) }
    var avgTradesPerDay: Double { tradingDays == 0 ? 0 : Double(trades.count) / Double(tradingDays) }
    var daysOverLimit: Int { lossLimit.map { l in dayNets.values.filter { $0 <= -l }.count } ?? 0 }

    // Review
    func note(_ t: JournalStore.Trade) -> JournalStore.Doc { notes[t.id] ?? [:] }
    var reviewed: Int { trades.filter { !note($0).str("setup").isEmpty }.count }
    var openReviews: Int { trades.count - reviewed }
    var ruleBreaks: [JournalStore.Trade] { trades.filter { note($0).str("rule") == "nein" } }
    var ruled: Int { trades.filter { !note($0).str("rule").isEmpty }.count }
    var ruleBreakShare: Double { ruled == 0 ? 0 : Double(ruleBreaks.count) / Double(ruled) }

    struct Group: Identifiable {
        var id: String { name }
        var name: String
        var trades: [JournalStore.Trade]
        var net: Double { trades.map(\.netUsd).reduce(0, +) }
        var winRate: Double { trades.isEmpty ? 0 : Double(trades.filter { $0.netUsd > 0 }.count) / Double(trades.count) }
        var perTrade: Double { trades.isEmpty ? 0 : net / Double(trades.count) }
        var pf: Double {
            let w = trades.filter { $0.netUsd > 0 }.map(\.netUsd).reduce(0, +)
            let l = abs(trades.filter { $0.netUsd < 0 }.map(\.netUsd).reduce(0, +))
            return l == 0 ? (w > 0 ? 99 : 0) : w / l
        }
        var avgWin: Double { let w = trades.filter { $0.netUsd > 0 }; return w.isEmpty ? 0 : w.map(\.netUsd).reduce(0, +) / Double(w.count) }
        var avgLoss: Double { let l = trades.filter { $0.netUsd < 0 }; return l.isEmpty ? 0 : l.map(\.netUsd).reduce(0, +) / Double(l.count) }
        var curve: [(i: Int, v: Double)] {
            var s = 0.0
            return trades.reversed().enumerated().map { i, t in s += t.netUsd; return (i, s) }
        }
    }

    func groups(_ key: (JournalStore.Trade) -> [String]) -> [Group] {
        var map: [String: [JournalStore.Trade]] = [:]
        for t in trades { for k in key(t) { map[k, default: []].append(t) } }
        return map.map { Group(name: $0.key, trades: $0.value) }.sorted { $0.net > $1.net }
    }
    var bySetup: [Group] { groups { t in let s = note(t).str("setup"); return [s.isEmpty ? "ohne Setup" : s] } }
    var byMistake: [Group] { groups { note($0).strs("mistakes") }.sorted { $0.net < $1.net } }
    var byEmotion: [Group] { groups { t in let e = note(t).str("emotion"); return e.isEmpty ? [] : [e] } }
    var bySide: [Group] { groups { [$0.long ? "Long" : "Short"] } }

    static func lead(_ s: String) -> Int { Int(String(s.prefix(while: { c in c.isNumber }))) ?? 0 }

    struct Breakdown: Identifiable {
        var id: String { title }
        var title: String
        var groups: [Group]
    }

    private func ordered(_ g: [Group], _ order: [String]) -> [Group] {
        g.sorted { (order.firstIndex(of: $0.name) ?? 99, $0.name) < (order.firstIndex(of: $1.name) ?? 99, $1.name) }
    }

    /// Alle Auswertungen wie in der Journal-PWA (je Gruppe: Netto, Anzahl, Winrate).
    var breakdowns: [Breakdown] {
        let side: (JournalStore.Trade) -> String = { $0.long ? "Long" : "Short" }
        let weekdays = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        func third(_ p: Double) -> String { p < 33.4 ? "unteres Drittel" : p < 66.7 ? "mittleres Drittel" : "oberes Drittel" }
        return [
            Breakdown(title: "Emotion", groups: groups { t in let e = note(t).str("emotion"); return [e.isEmpty ? "(leer)" : e] }),
            Breakdown(title: "Fehler", groups: byMistake.sorted { $0.net > $1.net }),
            Breakdown(title: "Ausführung (Note)", groups: ordered(groups { t in let g = note(t).str("grade"); return [g.isEmpty ? "(leer)" : g] },
                                                          ["(leer)", "A", "B", "C", "D"])),
            Breakdown(title: "Lage zur Opening Range", groups: groups { t in
                let o = t.orPosition ?? ""
                return [o.isEmpty ? "(vor 09:45 / unbekannt)" : o]
            }),
            Breakdown(title: "Richtung und Session", groups: groups { t in ["\(side(t)) · \(t.session.isEmpty ? "?" : t.session)"] }),
            Breakdown(title: "Wochentag", groups: ordered(groups { t in
                guard let d = JournalStats.day(t.dateNy) else { return [] }
                return [weekdays[(cal.component(.weekday, from: d) + 5) % 7]]
            }, weekdays)),
            Breakdown(title: "Uhrzeit NY", groups: groups { [String(format: "%02d:00", $0.minuteOfDay / 60)] }.sorted { $0.name < $1.name }),
            Breakdown(title: "VWAP beim Einstieg", groups: groups { t in t.vwapSide.map { ["\(side(t)) \($0)"] } ?? [] }),
            Breakdown(title: "Delta vor Einstieg", groups: groups { t in
                guard let d = t.deltaAlign, !d.isEmpty else { return [] }
                return [d == "mit" ? "mit der Richtung" : d == "gegen" ? "gegen die Richtung" : d]
            }),
            Breakdown(title: "Lage in der Tagesrange", groups: groups { t in t.rangePos.map { ["\(side(t)) · \(third($0))"] } ?? [] }),
            Breakdown(title: "Relatives Volumen", groups: ordered(groups { t in
                guard let v = t.relVol else { return [] }
                return [v < 0.8 ? "niedrig (< 0,8×)" : v > 1.5 ? "hoch (> 1,5×)" : "normal"]
            }, ["niedrig (< 0,8×)", "normal", "hoch (> 1,5×)"])),
            Breakdown(title: "Kontrakte", groups: groups { t in
                let q = Int(t.qty.rounded()); return ["\(q) \(q == 1 ? "Kontrakt" : "Kontrakte")"]
            }.sorted { a, b in Self.lead(a.name) < Self.lead(b.name) }),
        ].filter { !$0.groups.isEmpty }
    }

    /// Disziplin-Score 0–100 aus sechs Achsen (je 0…1).
    var radar: [(String, Double)] {
        [("Winrate", min(winRate / 0.6, 1)),
         ("Profit-Faktor", min(profitFactor / 2, 1)),
         ("Gewinn/Verlust", avgLoss == 0 ? 1 : min(avgWin / abs(avgLoss) / 2, 1)),
         ("Drawdown", net == 0 && maxDrawdown == 0 ? 1 : max(0, 1 - abs(maxDrawdown) / max(grossWin + grossLoss, 1) * 2)),
         ("Regeln", ruled == 0 ? 0.5 : 1 - ruleBreakShare),
         ("Reviews", trades.isEmpty ? 0 : Double(reviewed) / Double(trades.count))]
    }
    var score: Int { Int((radar.map(\.1).reduce(0, +) / Double(radar.count) * 100).rounded()) }

    var best: JournalStore.Trade? { trades.max { $0.netUsd < $1.netUsd } }
    var worst: JournalStore.Trade? { trades.min { $0.netUsd < $1.netUsd } }
}

// MARK: - Bausteine für Statistik-Ansichten

/// Kleine Bogen-Anzeige (0…1) wie in der PWA.
struct ArcGauge: View {
    var value: Double
    var color: Color
    var body: some View {
        ZStack {
            Circle().trim(from: 0.1, to: 0.9).stroke(Color.black.opacity(0.07), style: StrokeStyle(lineWidth: 7, lineCap: .round))
            Circle().trim(from: 0.1, to: 0.1 + 0.8 * min(max(value, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
        }
        .rotationEffect(.degrees(90))
        .frame(width: 54, height: 54)
    }
}

/// Netz-Diagramm für den Disziplin-Score.
struct RadarChart: View {
    var axes: [(String, Double)]
    var body: some View {
        GeometryReader { geo in chart(geo.size) }
    }

    private func chart(_ size: CGSize) -> some View {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let r = min(size.width, size.height) / 2 - 34
        let n = max(axes.count, 3)
        func pt(_ i: Int, _ f: Double) -> CGPoint {
            let a = -Double.pi / 2 + Double(i) / Double(n) * 2 * .pi
            return CGPoint(x: c.x + CGFloat(cos(a) * f) * r, y: c.y + CGFloat(sin(a) * f) * r)
        }
        return ZStack {
                ForEach([0.33, 0.66, 1.0], id: \.self) { f in
                    Path { p in
                        for i in 0..<n { i == 0 ? p.move(to: pt(i, f)) : p.addLine(to: pt(i, f)) }
                        p.closeSubpath()
                    }
                    .stroke(Color.black.opacity(0.08), lineWidth: 1)
                }
                Path { p in
                    for i in 0..<axes.count { i == 0 ? p.move(to: pt(i, axes[i].1)) : p.addLine(to: pt(i, axes[i].1)) }
                    p.closeSubpath()
                }
                .fill(MT.lime.opacity(0.35))
                Path { p in
                    for i in 0..<axes.count { i == 0 ? p.move(to: pt(i, axes[i].1)) : p.addLine(to: pt(i, axes[i].1)) }
                    p.closeSubpath()
                }
                .stroke(MT.ink.opacity(0.7), lineWidth: 1.5)
                ForEach(axes.indices, id: \.self) { i in
                    Text(axes[i].0).font(.system(size: 10.5, weight: .medium)).foregroundStyle(MT.muted)
                        .position(pt(i, 1.28))
                }
            }
    }
}

/// Kennzahl-Kachel.
struct Kpi: View {
    var title: String
    var value: String
    var color: Color = MT.ink
    var sub: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 11.5)).foregroundStyle(MT.muted)
            Text(value).font(.system(size: 22, weight: .semibold)).tracking(-0.5).foregroundStyle(color).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
            if let sub { Text(sub).font(.system(size: 11.5)).foregroundStyle(MT.muted).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum Money {
    static func usd(_ v: Double, _ digits: Int = 0) -> String {
        (v < 0 ? "−" : v > 0 ? "+" : "") + "$" + Fmt.num(abs(v), digits)
    }
    static func color(_ v: Double) -> Color { v < 0 ? MT.neg : v > 0 ? MT.pos : MT.ink }
}
