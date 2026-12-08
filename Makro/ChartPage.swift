import SwiftUI
import Charts

/// Seite „Chart“: Kerzen des Futures (Yahoo) mit Zero Gamma, Call Wall und Put Wall.
struct ChartPage: View {
    @Environment(MakroStore.self) private var store
    @AppStorage("chartTf") private var tfRaw = Yahoo.Timeframe.m5.rawValue
    @State private var bars: [Yahoo.Bar] = []
    @State private var error: String?
    @State private var updated: Date?

    private var tf: Yahoo.Timeframe { Yahoo.Timeframe(rawValue: tfRaw) ?? .m5 }

    var body: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            PageTitle(title: "Chart \(store.instrument.rawValue)", sub: error ?? "Yahoo Finance · \(Fmt.ago(updated)) · Levels aus CBOE-Optionen, auf den Future umgerechnet")
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    PillMenu(options: Yahoo.Timeframe.allCases.map { ($0.rawValue, $0.rawValue) }, selection: $tfRaw)
                    Spacer()
                    if let last = bars.last {
                        Text(Fmt.num(last.c, 2)).font(.system(size: 15, weight: .medium)).monospacedDigit()
                    }
                }
                chart
                    .frame(height: chartHeight)
                legend
            }
            .card()
        }
        .task(id: "\(store.instrument.rawValue)-\(tfRaw)") {
            // Lädt sofort und dann alle 10 s neu, solange die Seite offen ist.
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    private var chartHeight: CGFloat {
        #if os(macOS)
        520
        #else
        360
        #endif
    }

    private func load() async {
        do {
            bars = try await Yahoo.bars(store.instrument.future, tf)
            updated = Date()
            error = nil
        } catch {
            self.error = "Kursdaten nicht erreichbar"
        }
    }

    struct Level: Identifiable {
        var id: String { name }
        var name: String
        var value: Double
        var color: Color
    }

    private var levels: [Level] {
        guard let g = store.currentGamma else { return [] }
        var l = [Level(name: "Call Wall", value: g.callWall, color: MT.pos), Level(name: "Put Wall", value: g.putWall, color: MT.neg)]
        if let zg = g.zeroGamma { l.insert(Level(name: "Zero Gamma", value: zg, color: MT.amber), at: 0) }
        return l
    }

    private var yDomain: ClosedRange<Double> {
        let lo = bars.map(\.l).min() ?? 0, hi = bars.map(\.h).max() ?? 1
        // Levels nur einbeziehen, wenn sie nah am Kurs liegen (max. 1,5 % außerhalb).
        let near = levels.map(\.value).filter { $0 > lo * 0.985 && $0 < hi * 1.015 }
        let a = min(lo, near.min() ?? lo), b = max(hi, near.max() ?? hi)
        let pad = (b - a) * 0.05
        return (a - pad)...(b + pad)
    }

    private var chart: some View {
        let width: Double = bars.count > 150 ? 2 : 4
        return Chart {
            ForEach(bars) { b in
                RuleMark(x: .value("Zeit", b.t), yStart: .value("Low", b.l), yEnd: .value("High", b.h))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .foregroundStyle(b.c >= b.o ? MT.pos : MT.neg)
                RectangleMark(x: .value("Zeit", b.t), yStart: .value("Open", min(b.o, b.c)), yEnd: .value("Close", max(b.o, b.c) + 0.0001), width: .fixed(width))
                    .foregroundStyle(b.c >= b.o ? MT.pos : MT.neg)
            }
            ForEach(levels.filter { yDomain.contains($0.value) }) { lv in
                RuleMark(y: .value(lv.name, lv.value))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: lv.name == "Zero Gamma" ? [] : [4, 3]))
                    .foregroundStyle(lv.color)
                    .annotation(position: .top, alignment: .leading) {
                        Text("\(lv.name) \(Fmt.num(lv.value))").font(.system(size: 10, weight: .medium)).foregroundStyle(lv.color)
                    }
            }
        }
        .chartYScale(domain: yDomain)
        .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine().foregroundStyle(MT.line); AxisValueLabel() } }
        .chartXAxis { AxisMarks { _ in AxisGridLine().foregroundStyle(MT.line); AxisValueLabel(format: tf == .h1 ? .dateTime.day().month() : .dateTime.hour().minute()) } }
        .overlay { if bars.isEmpty { Text(error ?? "Lädt …").font(.system(size: 13)).foregroundStyle(MT.muted) } }
    }

    private var legend: some View {
        HStack(spacing: 18) {
            ForEach(levels) { lv in
                HStack(spacing: 6) {
                    Capsule().fill(lv.color).frame(width: 14, height: 3)
                    Text("\(lv.name) \(Fmt.num(lv.value))").font(.system(size: 12)).foregroundStyle(MT.muted)
                }
            }
            if levels.isEmpty {
                Text(store.gammaError ?? "Gamma-Levels werden geladen …").font(.system(size: 12)).foregroundStyle(MT.muted)
            }
        }
    }
}
