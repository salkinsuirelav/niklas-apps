import SwiftUI
import Charts

/// Seite „Makro & COT“: Bias beider Instrumente, gewertete Termine, COT-Verlauf, Kalender.
struct MacroPage: View {
    @Environment(MakroStore.self) private var store
    var openClaude: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            PageTitle(title: "Makro & COT", sub: "Bias = 50 % Wirtschaftsdaten (Woche 1: 40 %, Woche 2: 60 %) + 50 % COT")
            #if os(macOS)
            HStack(alignment: .top, spacing: MT.gap) {
                ForEach(Instrument.allCases) { BiasDetailCard(sym: $0) }
            }
            HStack(alignment: .top, spacing: MT.gap) {
                SentimentCard().frame(maxWidth: .infinity)
                CotHistoryCard().frame(maxWidth: .infinity)
            }
            HStack(alignment: .top, spacing: MT.gap) {
                ScoredCard().frame(maxWidth: .infinity)
                CotTableCard().frame(maxWidth: .infinity)
            }
            #else
            ForEach(Instrument.allCases) { BiasDetailCard(sym: $0) }
            SentimentCard()
            CotHistoryCard()
            CotTableCard()
            ScoredCard()
            #endif
            EventsCard(openClaude: openClaude)
        }
    }
}

struct PageTitle: View {
    var title: String
    var sub: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 30, weight: .medium)).tracking(-1)
            Text(sub).font(.system(size: 12.5)).foregroundStyle(MT.muted)
        }
        .padding(.top, 22).padding(.bottom, 4)
    }
}

struct BiasDetailCard: View {
    @Environment(MakroStore.self) private var store
    var sym: Instrument

    var body: some View {
        let b = store.bias[sym] ?? Bias(total: 0, week1: 0, week2: 0, cot: 0, confidence: 0)
        VStack(alignment: .leading, spacing: 0) {
            CardHeader(title: "\(sym.rawValue) · \(sym.name)")
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Fmt.signed(Double(b.total))).font(.system(size: 52, weight: .medium)).tracking(-2)
                Text("\(b.label) · Konfidenz \(b.confidence) %").font(.system(size: 12.5)).foregroundStyle(MT.muted)
            }
            .padding(.top, 12)
            HStack {
                bar("Woche 1", b.week1)
                bar("Woche 2", b.week2)
                bar("COT", b.cot)
            }
            .padding(.top, 16)
            Divider().overlay(MT.line).padding(.vertical, 14)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(assessment.indices, id: \.self) { i in
                    let (title, text) = assessment[i]
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(MT.muted).frame(width: 52, alignment: .leading)
                        Text(text).font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .card()
    }

    /// Einschätzung in Worten (wie die „Future Opportunities“-Karten im Aenigma-Board).
    private var assessment: [(String, String)] {
        var out: [(String, String)] = []
        if let m = store.macro[sym] {
            let top = m.past.max { abs($0.contrib) < abs($1.contrib) }
            var t = "Score \(Fmt.signed(m.macro * 100)) (W1 \(Fmt.signed(m.week1 * 100)) → W2 \(Fmt.signed(m.week2 * 100))): Datenlage "
            t += m.macro > 0.1 ? "unterstützend" : m.macro < -0.1 ? "belastend" : "gemischt"
            t += " aus \(m.past.count) Daten."
            if let top { t += " Treiber: \(top.row.name) \(top.row.actual) vs. \(top.row.forecast)." }
            out.append(("Makro", t))
        }
        if let a = Cot.analyze(store.cot[sym] ?? []) {
            var t = "Non-Commercials netto \(Fmt.signed(a.current.net)), \(a.change2w >= 0 ? "Aufbau" : "Abbau") von \(Fmt.num(abs(a.change2w))) in 2 Wochen, \(Int(a.index52w.rounded())) % der 52W-Spanne"
            t += a.index52w > 85 ? " (gedrängt)." : a.index52w < 15 ? " (extrem wenig Longs)." : "."
            out.append(("COT", t))
        }
        if let g = store.gamma(sym, .all, .oi), let zg = g.zeroGamma {
            let above = g.spot >= zg
            out.append(("Gamma", "Spot \(Fmt.num(g.spot)) \(above ? "über" : "unter") Zero Gamma \(Fmt.num(zg)): \(above ? "positives Gamma dämpft Bewegungen" : "negatives Gamma verstärkt Bewegungen"). Call Wall \(Fmt.num(g.callWall)), Put Wall \(Fmt.num(g.putWall))."))
        }
        return out
    }

    private func bar(_ label: String, _ v: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(.system(size: 11)).foregroundStyle(MT.muted)
                Spacer()
                Text(Fmt.signed(Double(v))).font(.system(size: 13, weight: .medium)).foregroundStyle(v < 0 ? MT.neg : MT.ink)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.black.opacity(0.06))
                    Capsule().fill(v < 0 ? MT.neg : MT.lime)
                        .frame(width: geo.size.width / 2 * CGFloat(min(100, abs(v))) / 100)
                        .offset(x: v < 0 ? geo.size.width / 2 - geo.size.width / 2 * CGFloat(min(100, abs(v))) / 100 : geo.size.width / 2)
                    Rectangle().fill(MT.ink.opacity(0.3)).frame(width: 1).offset(x: geo.size.width / 2)
                }
            }
            .frame(height: 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.trailing, 12)
    }
}

/// Termine, die in den Bias eingeflossen sind (letzte 14 Tage), mit Beitrag.
struct ScoredCard: View {
    @Environment(MakroStore.self) private var store

    var body: some View {
        let past = (store.macro[store.instrument]?.past ?? []).sorted { $0.row.date > $1.row.date }
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "Gewertete Daten · 14 Tage")
            ForEach(Array(past.prefix(14).enumerated()), id: \.offset) { _, s in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.row.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                        Text("\(Fmt.day(s.row.date)) · \(s.category) · Ist \(s.row.actual) / Prog. \(s.row.forecast)")
                            .font(.system(size: 11)).foregroundStyle(MT.muted).lineLimit(1)
                    }
                    Spacer()
                    Text(Fmt.signed(s.contrib, 2)).font(.system(size: 13, weight: .medium)).monospacedDigit()
                        .foregroundStyle(s.contrib < 0 ? MT.neg : s.contrib > 0 ? MT.pos : MT.muted)
                }
                .padding(.vertical, 4)
            }
            if past.isEmpty {
                Text("Noch keine gewerteten Daten.").font(.system(size: 13)).foregroundStyle(MT.muted)
            }
        }
        .card()
    }
}

/// COT-Verlauf (52 Wochen) als Balken.
struct CotHistoryCard: View {
    @Environment(MakroStore.self) private var store

    var body: some View {
        let reports = Array((store.cot[store.instrument] ?? []).suffix(52))
        let a = Cot.analyze(store.cot[store.instrument] ?? [])
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "COT \(store.instrument.rawValue) · 52 Wochen")
            if let a {
                HStack {
                    stat(Fmt.signed(a.current.net / 1000, 1) + " K", "Netto Non-Comm.")
                    stat(Fmt.signed(a.change2w / 1000, 1) + " K", "2 Wochen")
                    stat("\(Int(a.index52w.rounded()))", "52W-Index")
                    stat(Fmt.signed(a.current.commNet / 1000, 1) + " K", "Commercials")
                }
            }
            Chart(reports) { r in
                BarMark(x: .value("Woche", Cot.date(r.date), unit: .weekOfYear), y: .value("Netto", r.net / 1000))
                    .foregroundStyle(r.net >= 0 ? MT.ink : MT.neg)
            }
            .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine().foregroundStyle(MT.line); AxisValueLabel() } }
            .chartXAxis { AxisMarks(values: .stride(by: .month, count: 2)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated)) } }
            .frame(height: 200)
            Text(store.cotError ?? "Quelle: CFTC, Legacy Futures only · Stand \(a.map { Fmt.day(Cot.date($0.current.date)) } ?? "–")")
                .font(.system(size: 11)).foregroundStyle(MT.muted)
        }
        .card()
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 15, weight: .medium))
            Text(label).font(.system(size: 11)).foregroundStyle(MT.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Makro-Sentiment der letzten 14 Tage: Beitrag je Tag (wie das Diagramm im Aenigma-Board).
struct SentimentCard: View {
    @Environment(MakroStore.self) private var store

    struct Day: Identifiable {
        var id: Date { day }
        var day: Date
        var value: Double
    }

    var body: some View {
        let past = store.macro[store.instrument]?.past ?? []
        let cal = Calendar.current
        let grouped = Dictionary(grouping: past) { cal.startOfDay(for: $0.row.date) }
        let days = grouped.map { Day(day: $0.key, value: $0.value.reduce(0) { $0 + $1.contrib }) }.sorted { $0.day < $1.day }
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Makro-Sentiment \(store.instrument.rawValue) · 2 Wochen")
            if days.isEmpty {
                Text("Noch keine gewerteten Daten.").font(.system(size: 13)).foregroundStyle(MT.muted).frame(height: 200, alignment: .top)
            } else {
                Chart(days) { d in
                    BarMark(x: .value("Tag", d.day, unit: .day), y: .value("Beitrag", d.value))
                        .foregroundStyle(d.value >= 0 ? MT.pos : MT.neg)
                        .cornerRadius(3)
                }
                .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine().foregroundStyle(MT.line); AxisValueLabel() } }
                .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.day().month(.defaultDigits)) } }
                .frame(height: 200)
            }
            Text("Summe der Beiträge je Tag · positiv = gut für \(store.instrument.rawValue)").font(.system(size: 11)).foregroundStyle(MT.muted)
        }
        .card()
    }
}

/// Die letzten drei COT-Reports als Tabelle.
struct CotTableCard: View {
    @Environment(MakroStore.self) private var store

    var body: some View {
        let reports = Array((store.cot[store.instrument] ?? []).suffix(4))
        let rows = Array(zip(reports.dropFirst(), reports).reversed())
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "COT \(store.instrument.rawValue) · letzte 3 Reports")
            HStack {
                Text("Datum").frame(maxWidth: .infinity, alignment: .leading)
                Text("Long").frame(width: 80, alignment: .trailing)
                Text("Short").frame(width: 80, alignment: .trailing)
                Text("Netto").frame(width: 80, alignment: .trailing)
                Text("Δ Woche").frame(width: 80, alignment: .trailing)
            }
            .font(.system(size: 11, weight: .medium)).foregroundStyle(MT.muted)
            ForEach(rows.indices, id: \.self) { i in
                let (cur, prev) = rows[i]
                HStack {
                    Text(Fmt.day(Cot.date(cur.date))).frame(maxWidth: .infinity, alignment: .leading)
                    Text(Fmt.num(cur.long)).frame(width: 80, alignment: .trailing)
                    Text(Fmt.num(cur.short)).frame(width: 80, alignment: .trailing)
                    Text(Fmt.signed(cur.net)).frame(width: 80, alignment: .trailing).foregroundStyle(cur.net < 0 ? MT.neg : MT.ink)
                    Text(Fmt.signed(cur.net - prev.net)).frame(width: 80, alignment: .trailing).foregroundStyle(cur.net - prev.net < 0 ? MT.neg : MT.pos)
                }
                .font(.system(size: 12.5)).monospacedDigit()
                .padding(.vertical, 6)
                .hoverRow()
            }
            if rows.isEmpty { Text(store.cotError ?? "COT wird geladen …").font(.system(size: 13)).foregroundStyle(MT.muted) }
        }
        .card()
    }
}
