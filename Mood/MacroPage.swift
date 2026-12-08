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
            HStack(spacing: MT.gap) {
                ForEach(Instrument.allCases) { BiasDetailCard(sym: $0) }
            }
            .frame(height: 220)
            HStack(alignment: .top, spacing: MT.gap) {
                ScoredCard().frame(maxWidth: .infinity)
                CotHistoryCard().frame(maxWidth: .infinity)
            }
            #else
            ForEach(Instrument.allCases) { BiasDetailCard(sym: $0) }
            CotHistoryCard()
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
            Spacer(minLength: 10)
            HStack {
                bar("Woche 1", b.week1)
                bar("Woche 2", b.week2)
                bar("COT", b.cot)
            }
        }
        .card()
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
