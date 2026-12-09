import SwiftUI
import Charts

// MARK: - Dashboard (KPIs, Kurven, Disziplin, Muster)

struct JournalDashboard: View {
    var stats: JournalStats

    var body: some View {
        let s = stats
        VStack(alignment: .leading, spacing: MT.gap) {
            kpis(s)
            grid {
                equityCard(s)
                distributionCard(s)
                disciplineCard(s)
                heatmapCard(s)
                scatterCard(title: "Uhrzeit und Ergebnis", unit: "Uhrzeit NY", points: s.trades.map { (Double($0.minuteOfDay) / 60, $0.netUsd) }, hours: true)
                scatterCard(title: "Haltedauer und Ergebnis", unit: "Minuten", points: s.trades.compactMap { t in t.minutes.map { ($0, t.netUsd) } }, hours: false)
            }
        }
    }

    @ViewBuilder private func grid<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        #if os(macOS)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: MT.gap, alignment: .top), count: 3), spacing: MT.gap) { c() }
        #else
        VStack(spacing: MT.gap) { c() }
        #endif
    }

    private func kpis(_ s: JournalStats) -> some View {
        let items: [(String, String, Color, String, Double)] = [
            ("Netto P&L", Money.usd(s.net), Money.color(s.net), "Gebühren $\(Fmt.num(s.fees))", s.net >= 0 ? 0.8 : 0.25),
            ("Trade-Winrate", "\(Int((s.winRate * 100).rounded())) %", MT.ink, "\(s.wins.count) G · \(s.breakeven) BE · \(s.losses.count) V", s.winRate),
            ("Tages-Winrate", "\(Int((s.dayWinRate * 100).rounded())) %", MT.ink, "\(s.tradingDays) Handelstage", s.dayWinRate),
            ("Profit-Faktor", Fmt.num(min(s.profitFactor, 99), 2), s.profitFactor >= 1 ? MT.pos : MT.neg, "Expectancy \(Money.usd(s.expectancy, 2))", min(s.profitFactor / 2, 1)),
            ("Max. Drawdown", Money.usd(s.maxDrawdown), MT.neg, "Ø R \(s.avgR.map { Fmt.signed($0, 2) } ?? "–")", 1 - min(abs(s.maxDrawdown) / max(s.grossWin, 1), 1)),
        ]
        return AdaptiveRow {
            ForEach(items.indices, id: \.self) { i in
                let it = items[i]
                HStack(alignment: .center) {
                    Kpi(title: it.0, value: it.1, color: it.2, sub: it.3)
                    ArcGauge(value: it.4, color: it.4 >= 0.5 ? MT.pos : it.4 >= 0.3 ? MT.amber : MT.neg)
                }
                .card()
            }
        }
    }

    private func equityCard(_ s: JournalStats) -> some View {
        let eq = s.equity
        return VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Kumulierte P&L", accent: nil)
            Chart {
                ForEach(eq.indices, id: \.self) { i in
                    AreaMark(x: .value("Trade", eq[i].i), y: .value("P&L", eq[i].v))
                        .foregroundStyle(LinearGradient(colors: [Money.color(s.net).opacity(0.25), .clear], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Trade", eq[i].i), y: .value("P&L", eq[i].v))
                        .foregroundStyle(Money.color(s.net)).lineStyle(StrokeStyle(lineWidth: 1.6))
                }
                RuleMark(y: .value("0", 0)).foregroundStyle(MT.ink.opacity(0.2)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            .chartYAxis { AxisMarks(position: .leading) { _ in AxisGridLine().foregroundStyle(MT.line); AxisValueLabel() } }
            .frame(height: 200)
            HStack {
                Kpi(title: "Netto", value: Money.usd(s.net), color: Money.color(s.net))
                Kpi(title: "Max. Drawdown", value: Money.usd(s.maxDrawdown), color: MT.neg)
                Kpi(title: "Längste Erholung", value: "\(s.longestRecovery) Trades")
            }
        }
        .card()
    }

    private func distributionCard(_ s: JournalStats) -> some View {
        let vals = s.trades.map(\.netUsd)
        let lo = vals.min() ?? 0, hi = vals.max() ?? 0
        let n = 24
        let w = max((hi - lo) / Double(n), 1)
        var bins = [Int](repeating: 0, count: n)
        for v in vals { bins[min(n - 1, max(0, Int((v - lo) / w)))] += 1 }
        return VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "P&L-Verteilung")
            Chart {
                ForEach(bins.indices, id: \.self) { i in
                    let mid = lo + (Double(i) + 0.5) * w
                    BarMark(x: .value("P&L", mid), y: .value("Anzahl", bins[i]), width: .ratio(0.85))
                        .foregroundStyle(mid < 0 ? MT.neg.opacity(0.8) : MT.pos.opacity(0.8))
                }
                RuleMark(x: .value("Ø", s.expectancy)).foregroundStyle(MT.ink).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .annotation(position: .top) { Text("Ø \(Money.usd(s.expectancy))").font(.system(size: 10)) }
            }
            .chartXScale(domain: .automatic(includesZero: false))
            .frame(height: 200)
            HStack {
                Kpi(title: "Median", value: Money.usd(s.median), color: Money.color(s.median))
                Kpi(title: "Ø Gewinn", value: Money.usd(s.avgWin), color: MT.pos)
                Kpi(title: "Ø Verlust", value: Money.usd(s.avgLoss), color: MT.neg)
            }
        }
        .card()
    }

    private func disciplineCard(_ s: JournalStats) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Disziplin-Score")
            RadarChart(axes: s.radar).frame(height: 200)
            HStack(alignment: .firstTextBaseline) {
                Text("\(s.score)").font(.system(size: 30, weight: .semibold))
                Text("/ 100").font(.system(size: 12)).foregroundStyle(MT.muted)
                Spacer()
                Text("Winrate, PF, G/V, Drawdown, Regeln, Reviews").font(.system(size: 10.5)).foregroundStyle(MT.muted)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(LinearGradient(colors: [MT.neg, MT.amber, MT.pos], startPoint: .leading, endPoint: .trailing)).frame(height: 5)
                    Circle().fill(MT.ink).frame(width: 12, height: 12)
                        .offset(x: g.size.width * CGFloat(s.score) / 100 - 6)
                }
            }
            .frame(height: 12)
        }
        .card()
    }

    private func heatmapCard(_ s: JournalStats) -> some View {
        // Wochentag (Mo–Fr) × halbe Stunde 8:00–15:00 NY.
        let days = ["Mo", "Di", "Mi", "Do", "Fr"]
        var cells: [String: Double] = [:]
        for t in s.trades {
            guard let d = JournalStats.day(t.dateNy) else { continue }
            var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
            let wd = cal.component(.weekday, from: d) - 2       // Mo = 0
            let slot = (t.minuteOfDay - 480) / 30
            guard wd >= 0, wd < 5, slot >= 0, slot < 14 else { continue }
            cells["\(wd)|\(slot)", default: 0] += t.netUsd
        }
        let m = max(cells.values.map(abs).max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Wochentag × Uhrzeit (NY)")
            Grid(alignment: .leading, horizontalSpacing: 3, verticalSpacing: 3) {
                ForEach(0..<5, id: \.self) { d in
                    GridRow {
                        Text(days[d]).font(.system(size: 11, weight: .medium)).foregroundStyle(MT.muted)
                            .frame(width: 22, alignment: .leading)
                        ForEach(0..<14, id: \.self) { sl in
                            let v = cells["\(d)|\(sl)"] ?? 0
                            RoundedRectangle(cornerRadius: 4)
                                .fill(v == 0 ? Color.black.opacity(0.04) : (v > 0 ? MT.pos : MT.neg).opacity(0.2 + 0.7 * abs(v) / m))
                                .frame(maxWidth: .infinity).frame(height: 28)
                                .help(v == 0 ? "" : "\(days[d]) \(String(format: "%02d:%02d", 8 + sl / 2, sl % 2 * 30)) · \(Money.usd(v))")
                        }
                    }
                }
                GridRow {
                    Color.clear.frame(width: 22, height: 1)
                    ForEach(0..<14, id: \.self) { sl in
                        Text(sl % 2 == 0 ? "\(8 + sl / 2)" : "")
                            .font(.system(size: 10.5)).foregroundStyle(MT.muted).monospacedDigit()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            Text("Halbe Stunden 8–15 Uhr NY · Grün = Gewinn, Rot = Verlust, kräftiger = mehr").font(.system(size: 11)).foregroundStyle(MT.muted)
        }
        .card()
    }

    private func scatterCard(title: String, unit: String, points: [(Double, Double)], hours: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: title)
            Chart {
                ForEach(points.indices, id: \.self) { i in
                    PointMark(x: .value(unit, points[i].0), y: .value("P&L", points[i].1))
                        .foregroundStyle(points[i].1 >= 0 ? MT.pos : MT.neg).symbolSize(22).opacity(0.75)
                }
                RuleMark(y: .value("0", 0)).foregroundStyle(MT.ink.opacity(0.2))
            }
            .chartXScale(domain: .automatic(includesZero: false))
            .chartXAxis {
                AxisMarks { v in
                    AxisGridLine().foregroundStyle(MT.line)
                    AxisValueLabel {
                        if let d = v.as(Double.self) {
                            Text(hours ? String(format: "%d:%02d", Int(d), Int((d - floor(d)) * 60)) : "\(Int(d))")
                        }
                    }
                }
            }
            .frame(height: 200)
            Text(unit).font(.system(size: 11)).foregroundStyle(MT.muted)
        }
        .card()
    }
}

/// Reihe, die am Mac nebeneinander und am iPhone untereinander liegt.
struct AdaptiveRow<C: View>: View {
    @ViewBuilder var content: C
    var body: some View {
        #if os(macOS)
        HStack(spacing: MT.gap) { content }.fixedSize(horizontal: false, vertical: true)
        #else
        VStack(spacing: MT.gap) { content }
        #endif
    }
}

// MARK: - Statistik

struct JournalStatistics: View {
    @Environment(JournalStore.self) private var journal
    var stats: JournalStats
    var openDay: (String) -> Void

    var body: some View {
        let s = stats
        VStack(alignment: .leading, spacing: MT.gap) {
            #if os(macOS)
            HStack(alignment: .top, spacing: MT.gap) {
                MonthGrid(stats: s, compact: true, openDay: openDay).frame(width: 340)
                keyFigures(s)
                recent(s).frame(width: 320)
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: MT.gap) {
                equity(s)
                setups(s).frame(width: 520)
            }
            .fixedSize(horizontal: false, vertical: true)
            #else
            keyFigures(s); equity(s); setups(s); recent(s)
            #endif
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: MT.gap, alignment: .top), count: breakdownColumns),
                      alignment: .leading, spacing: MT.gap) {
                ForEach(s.breakdowns) { b in breakdownCard(b) }
            }
        }
    }

    private func keyFigures(_ s: JournalStats) -> some View {
        let setupBest = s.bySetup.first { $0.name != "ohne Setup" }
        let costly = s.byMistake.first
        let breakCost = s.ruleBreaks.map(\.netUsd).reduce(0, +)
        return VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Kennzahlen")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                tile("Netto", Money.usd(s.net), Money.color(s.net))
                tile("Winrate", "\(Int((s.winRate * 100).rounded())) %", MT.ink)
                tile("Ø Gewinn", Money.usd(s.avgWin), MT.pos)
                tile("Ø Verlust", Money.usd(s.avgLoss), MT.neg)
                tile("Profit-Faktor", Fmt.num(min(s.profitFactor, 99), 2), s.profitFactor >= 1 ? MT.pos : MT.neg)
                tile("Expectancy", Money.usd(s.expectancy, 2), Money.color(s.expectancy))
                tile("Gewinner", "\(s.wins.count)", MT.ink)
                tile("Verlierer", "\(s.losses.count)", MT.ink)
            }
            (Text("\(s.trades.count) Trades für netto ") + Text(Money.usd(s.net, 2)).foregroundStyle(Money.color(s.net)).fontWeight(.semibold)
             + Text(" an \(s.tradingDays) Handelstagen.")).font(.system(size: 14))
            AdaptiveRow {
                bullets("Highlights", [
                    "Winrate \(Int((s.winRate * 100).rounded())) % (\(s.wins.count) G / \(s.losses.count) V / \(s.breakeven) BE)",
                    "Ø Haltedauer \(Fmt.num(s.avgMinutes, 1)) Min",
                    s.best.map { "Bester Trade: \($0.instrument) \($0.side) \(Money.usd($0.netUsd)) am \(TradesTable.dayText($0.dateNy).0)" },
                    setupBest.map { "Stärkstes Setup: \($0.name) (\(Money.usd($0.net)))" },
                ].compactMap { $0 }, dot: MT.ink)
                bullets("Fokus fürs Review", [
                    "Ø \(Fmt.num(s.avgTradesPerDay, 1)) Trades pro Tag\(s.maxTrades.map { ", Limit \($0)" } ?? "").",
                    s.lossLimit.map { "\(s.daysOverLimit) Tage über dem Verlustlimit von $\(Fmt.num($0))." },
                    s.ruled > 0 ? "\(Int((s.ruleBreakShare * 100).rounded())) % Regelbrüche, kosten \(Money.usd(breakCost))." : nil,
                    costly.map { "Teuerster Fehler: „\($0.name)“ (\(Money.usd($0.net)))." },
                    s.openReviews > 0 ? "\(s.openReviews) Trades ohne Review." : nil,
                ].compactMap { $0 }, dot: MT.amber)
            }
        }
        .card()
    }

    private func tile(_ t: String, _ v: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t).font(.system(size: 11)).foregroundStyle(MT.muted)
            Text(v).font(.system(size: 18, weight: .semibold)).foregroundStyle(c).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.035)))
    }

    private func bullets(_ title: String, _ items: [String], dot: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 11.5, weight: .medium)).foregroundStyle(MT.muted)
            ForEach(items, id: \.self) { i in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(dot).frame(width: 5, height: 5)
                    Text(i).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.black.opacity(0.035)))
    }

    private func recent(_ s: JournalStats) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            CardHeader(title: "Letzte Trades")
            ForEach(s.trades.prefix(12)) { t in
                Button { journal.openTrade = t.id } label: {
                    HStack(spacing: 10) {
                        Text(String(t.timeNy.prefix(5))).foregroundStyle(MT.muted)
                        Text(t.instrument).fontWeight(.semibold)
                        Text(t.long ? "Long" : "Short").foregroundStyle(t.long ? MT.pos : MT.amber)
                        Spacer()
                        Text(Money.usd(t.netUsd)).foregroundStyle(Money.color(t.netUsd))
                    }
                    .font(.system(size: 13)).monospacedDigit()
                    .padding(.vertical, 5).contentShape(Rectangle())
                }
                .buttonStyle(.plain).hoverRow()
            }
        }
        .card()
    }

    private func equity(_ s: JournalStats) -> some View {
        let eq = s.equity
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                CardHeader(title: "Equity-Kurve")
                Text("\(Money.usd(s.net, 2)) netto").font(.system(size: 12)).foregroundStyle(MT.muted)
            }
            Chart {
                ForEach(eq.indices, id: \.self) { i in
                    AreaMark(x: .value("Trade", eq[i].i), y: .value("P&L", eq[i].v))
                        .foregroundStyle(LinearGradient(colors: [Money.color(s.net).opacity(0.25), .clear], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Trade", eq[i].i), y: .value("P&L", eq[i].v))
                        .foregroundStyle(Money.color(s.net)).lineStyle(StrokeStyle(lineWidth: 1.8))
                }
                RuleMark(y: .value("0", 0)).foregroundStyle(MT.ink.opacity(0.25)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            .chartYAxis { AxisMarks(position: .leading) { _ in AxisGridLine().foregroundStyle(MT.line); AxisValueLabel() } }
            .frame(height: 300)
        }
        .card()
    }

    private func setups(_ s: JournalStats) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                CardHeader(title: "P&L nach Setup")
                Text("\(s.bySetup.count) Setups").font(.system(size: 12)).foregroundStyle(MT.muted)
            }
            ForEach(s.bySetup) { g in
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(g.name).font(.system(size: 14, weight: .semibold))
                        Text("\(g.trades.count) Trades · \(Int((g.winRate * 100).rounded())) % WR").font(.system(size: 11.5)).foregroundStyle(MT.muted)
                    }
                    .frame(width: 130, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Money.usd(g.net)).font(.system(size: 15, weight: .semibold)).foregroundStyle(Money.color(g.net))
                        Text("\(Money.usd(g.perTrade))/Trade").font(.system(size: 11.5)).foregroundStyle(MT.muted)
                    }
                    .frame(width: 90, alignment: .leading)
                    let c = g.curve
                    Chart {
                        ForEach(c.indices, id: \.self) { i in
                            LineMark(x: .value("i", c[i].i), y: .value("v", c[i].v)).foregroundStyle(Money.color(g.net))
                        }
                    }
                    .chartXAxis(.hidden).chartYAxis(.hidden)
                    .frame(height: 36)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("PF \(Fmt.num(min(g.pf, 99), 2))").font(.system(size: 11.5, weight: .semibold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Capsule().fill((g.pf >= 1 ? MT.pos : MT.neg).opacity(0.12)))
                            .foregroundStyle(g.pf >= 1 ? MT.pos : MT.neg)
                        Text("\(Money.usd(g.avgWin)) / \(Money.usd(g.avgLoss))").font(.system(size: 11)).foregroundStyle(MT.muted)
                    }
                    .frame(width: 110, alignment: .trailing)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.03)))
            }
        }
        .card()
    }

    private var breakdownColumns: Int {
        #if os(macOS)
        3
        #else
        1
        #endif
    }

    /// Auswertung einer Eigenschaft: Name, Balken (Höhe P&L), Netto, Anzahl · Winrate.
    private func breakdownCard(_ b: JournalStats.Breakdown) -> some View {
        let m = max(b.groups.map { abs($0.net) }.max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 9) {
            CardHeader(title: b.title)
            ForEach(b.groups) { g in
                HStack(spacing: 10) {
                    Text(g.name).font(.system(size: 12.5)).lineLimit(1).truncationMode(.tail)
                        .frame(width: 128, alignment: .leading)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.black.opacity(0.06))
                            Capsule().fill(g.net >= 0 ? MT.pos.opacity(0.75) : MT.neg.opacity(0.75))
                                .frame(width: max(geo.size.width * CGFloat(abs(g.net) / m), 4))
                        }
                    }
                    .frame(height: 6)
                    Text(Money.usd(g.net)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Money.color(g.net))
                        .monospacedDigit().frame(width: 66, alignment: .trailing)
                    Text("\(g.trades.count) · \(Int((g.winRate * 100).rounded())) %").font(.system(size: 11.5)).foregroundStyle(MT.muted)
                        .monospacedDigit().frame(width: 62, alignment: .trailing)
                }
                .help("\(g.name): \(g.trades.count) Trades, Winrate \(Int((g.winRate * 100).rounded())) %, \(Money.usd(g.perTrade, 2)) pro Trade")
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .card()
    }
}

// MARK: - Kalender

/// Monatsraster mit Tages-P&L, Plan-Markierung und Wochensumme. Klick auf einen Tag öffnet den Plan.
struct MonthGrid: View {
    @Environment(JournalStore.self) private var journal
    var stats: JournalStats
    var compact = false
    var openDay: (String) -> Void
    @State private var month = String(JournalStore.nyDate().prefix(7))     // „yyyy-MM“

    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; c.firstWeekday = 2; return c }

    /// Wochen als Liste von 7 Tagen („yyyy-MM-dd“ oder nil für Tage außerhalb des Monats).
    private var weeks: [[String?]] {
        guard let first = JournalStats.day(month + "-01"), let range = cal.range(of: .day, in: .month, for: first) else { return [] }
        let lead = (cal.component(.weekday, from: first) + 5) % 7        // Mo = 0
        var cells: [String?] = Array(repeating: nil, count: lead)
        for d in range { cells.append(month + String(format: "-%02d", d)) }
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    private var title: String {
        guard let d = JournalStats.day(month + "-01") else { return month }
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "LLLL yyyy"; f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: d)
    }

    private func shift(_ n: Int) {
        guard let d = JournalStats.day(month + "-01"), let m = cal.date(byAdding: .month, value: n, to: d) else { return }
        month = String(JournalStats.dayF.string(from: m).prefix(7))
    }

    var body: some View {
        let nets = stats.dayNets
        let byDay = stats.byDay
        let monthDays = nets.filter { $0.key.hasPrefix(month) }
        let monthNet = monthDays.values.reduce(0, +)
        let monthTrades = byDay.filter { $0.key.hasPrefix(month) }.map(\.value.count).reduce(0, +)
        let green = monthDays.values.filter { $0 > 0 }.count
        let plans = journal.days.keys.filter { $0.hasPrefix(month) }.count
        let m = max(nets.values.map(abs).max() ?? 1, 1)
        VStack(alignment: .leading, spacing: compact ? 10 : 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: compact ? 16 : 22, weight: .semibold)).tracking(-0.5)
                    (Text(Money.usd(monthNet)).foregroundStyle(Money.color(monthNet)).fontWeight(.semibold)
                     + Text(" · \(monthTrades) Trades · \(green)/\(monthDays.count) grüne Tage · \(plans) mit Plan").foregroundStyle(MT.muted))
                        .font(.system(size: compact ? 11.5 : 12.5))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                CircleIcon("chevron.left") { shift(-1) }
                CircleIcon("chevron.right") { shift(1) }
            }
            Grid(horizontalSpacing: compact ? 4 : 6, verticalSpacing: compact ? 4 : 6) {
                GridRow {
                    ForEach(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So", compact ? "W" : "Σ"], id: \.self) { d in
                        Text(d).font(.system(size: 11, weight: .medium)).foregroundStyle(MT.muted).frame(maxWidth: .infinity)
                    }
                }
                ForEach(weeks.indices, id: \.self) { w in
                    GridRow {
                        ForEach(0..<7, id: \.self) { i in
                            if let day = weeks[w][i] {
                                dayCell(day, net: nets[day], count: byDay[day]?.count ?? 0, m: m)
                            } else {
                                Color.clear.frame(minHeight: compact ? 44 : 64, maxHeight: compact ? 44 : .infinity)
                            }
                        }
                        weekCell(weeks[w].compactMap { $0 }, nets: nets, byDay: byDay)
                    }
                }
            }
        }
        .card()
    }

    private func dayCell(_ day: String, net: Double?, count: Int, m: Double) -> some View {
        let plan = journal.days[day]
        let bias = plan?.str("bias") ?? ""
        let isToday = day == JournalStore.nyDate()
        return Button { openDay(day) } label: {
            VStack(alignment: .leading, spacing: compact ? 1 : 2) {
                HStack(spacing: 3) {
                    Text(String(Int(day.suffix(2)) ?? 0)).font(.system(size: compact ? 11 : 13, weight: .medium))
                    Spacer(minLength: 0)
                    if plan != nil && !compact {
                        HStack(spacing: 2) {
                            Image(systemName: bias == "short" ? "arrowtriangle.down.fill" : bias == "long" ? "arrowtriangle.up.fill" : "circle.fill")
                                .font(.system(size: 7))
                            Text("Plan").font(.system(size: 10.5, weight: .semibold))
                            if plan?.str("followed") == "ja" { Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)) }
                        }
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill((bias == "short" ? MT.amber : MT.lime).opacity(0.35)))
                    } else if plan != nil {
                        Circle().fill(bias == "short" ? MT.amber : MT.pos).frame(width: 4, height: 4)
                    }
                }
                if let net {
                    Text(Money.usd(net)).font(.system(size: compact ? 9.5 : 14, weight: .semibold)).foregroundStyle(Money.color(net))
                        .lineLimit(1).minimumScaleFactor(0.6)
                    if !compact { Text("\(count) Trades").font(.system(size: 11)).foregroundStyle(MT.muted) }
                }
                Spacer(minLength: 0)
            }
            .padding(compact ? 5 : 8)
            .frame(maxWidth: .infinity, minHeight: compact ? 44 : 64, maxHeight: compact ? 44 : .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: compact ? 8 : 14)
                .fill(net.map { ($0 >= 0 ? MT.pos : MT.neg).opacity(0.12 + 0.3 * abs($0) / m) } ?? Color.black.opacity(0.03)))
            .overlay(RoundedRectangle(cornerRadius: compact ? 8 : 14).stroke(isToday ? MT.ink.opacity(0.6) : .clear, lineWidth: 1.2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.soft)
    }

    private func weekCell(_ days: [String], nets: [String: Double], byDay: [String: [JournalStore.Trade]]) -> some View {
        let net = days.compactMap { nets[$0] }.reduce(0, +)
        let n = days.compactMap { byDay[$0]?.count }.reduce(0, +)
        return VStack(alignment: .leading, spacing: 4) {
            if !compact { Text("Woche").font(.system(size: 11)).foregroundStyle(MT.muted) }
            if n > 0 {
                Text(Money.usd(net)).font(.system(size: compact ? 9.5 : 14, weight: .semibold)).foregroundStyle(Money.color(net))
                    .lineLimit(1).minimumScaleFactor(0.6)
                if !compact { Text("\(n) Trades").font(.system(size: 11)).foregroundStyle(MT.muted) }
            }
            Spacer(minLength: 0)
        }
        .padding(compact ? 5 : 8)
        .frame(maxWidth: .infinity, minHeight: compact ? 44 : 64, maxHeight: compact ? 44 : .infinity, alignment: .topLeading)
        .overlay(RoundedRectangle(cornerRadius: compact ? 8 : 14).stroke(Color.black.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
    }
}
