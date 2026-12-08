import SwiftUI
import Charts

/// Seite „Chart“: Kerzen des Futures (Yahoo) mit Zero Gamma, Walls und Open-Interest-Levels.
/// Ziehen = verschieben, Pinch/Knöpfe = zoomen, am Mac zeigt ein Fadenkreuz die Kerze unter dem Zeiger.
struct ChartPage: View {
    @Environment(MakroStore.self) private var store
    @AppStorage("chartTf") private var tfRaw = Yahoo.Timeframe.m5.rawValue
    @AppStorage("chartOi") private var showOi = true
    @AppStorage(Pref.gammaMode) private var gMode = GammaCalc.Mode.all.rawValue
    @AppStorage(Pref.gammaWeight) private var gWeight = GammaCalc.Weight.oi.rawValue
    @State private var bars: [Yahoo.Bar] = []
    @State private var error: String?
    @State private var updated: Date?
    @State private var scrollX: Date = .now
    @State private var visible: Double = 0         // Sekunden im Sichtfenster, 0 = Standard
    @State private var pinchBase: Double?
    @State private var hoverBar: Yahoo.Bar?
    @State private var proxyBox = ProxyBox()

    /// Hält den ChartProxy für das Fadenkreuz (Hover am Mac), ohne die Ansicht neu zu zeichnen.
    final class ProxyBox { var proxy: ChartProxy? }

    private var tf: Yahoo.Timeframe { Yahoo.Timeframe(rawValue: tfRaw) ?? .m5 }
    private var step: Double {
        switch tf { case .m1: 60; case .m5: 300; case .m15: 900; case .h1: 3600 }
    }
    private var window: Double { visible > 0 ? visible : step * 90 }
    private var gamma: GammaLevels? {
        store.gamma(store.instrument, GammaCalc.Mode(rawValue: gMode) ?? .all, GammaCalc.Weight(rawValue: gWeight) ?? .oi)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            PageTitle(title: "Chart \(store.instrument.rawValue)", sub: error ?? "Yahoo Finance · \(Fmt.ago(updated)) · Levels aus CBOE-Optionen, auf den Future umgerechnet")
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    PillMenu(options: Yahoo.Timeframe.allCases.map { ($0.rawValue, $0.rawValue) }, selection: $tfRaw)
                    zoomButtons
                    Toggle("OI-Levels", isOn: $showOi).toggleStyle(.switch).controlSize(.mini).font(.system(size: 11.5))
                    Spacer()
                    if let b = hoverBar ?? bars.last {
                        ohlc(b)
                    }
                }
                chart.frame(height: chartHeight)
                legend
            }
            .card()
            #if os(macOS)
            HStack(alignment: .top, spacing: MT.gap) {
                ProfileCard(gamma: gamma).frame(maxWidth: .infinity)
                HistoryCard(points: store.history(store.instrument, GammaCalc.Mode(rawValue: gMode) ?? .all, GammaCalc.Weight(rawValue: gWeight) ?? .oi))
                    .frame(maxWidth: .infinity)
            }
            #else
            ProfileCard(gamma: gamma)
            HistoryCard(points: store.history(store.instrument, GammaCalc.Mode(rawValue: gMode) ?? .all, GammaCalc.Weight(rawValue: gWeight) ?? .oi))
            #endif
        }
        .task(id: "\(store.instrument.rawValue)-\(tfRaw)") {
            visible = 0
            bars = []
            var first = true
            while !Task.isCancelled {
                await load(jumpToEnd: first)
                first = false
                let secs = Pref.refreshSeconds
                try? await Task.sleep(for: .seconds(secs > 0 ? secs : 30))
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

    private func load(jumpToEnd: Bool) async {
        do {
            let new = try await Yahoo.bars(store.instrument.future, tf)
            // Am rechten Rand mitlaufen, sonst die Ansicht dort lassen, wo der Nutzer hingezogen hat.
            let atEnd = jumpToEnd || (bars.last.map { scrollX.addingTimeInterval(window) >= $0.t.addingTimeInterval(-step * 2) } ?? true)
            bars = new
            if atEnd, let last = new.last { scrollX = last.t.addingTimeInterval(-window + step * 3) }
            updated = Date()
            error = nil
        } catch {
            self.error = "Kursdaten nicht erreichbar"
        }
    }

    // MARK: Zoom

    private var zoomButtons: some View {
        HStack(spacing: 4) {
            iconButton("minus.magnifyingglass") { zoom(by: 1.5) }.help("Herauszoomen")
            iconButton("plus.magnifyingglass") { zoom(by: 1 / 1.5) }.help("Hineinzoomen")
            iconButton("arrow.right.to.line") {
                withAnimation(.smooth) { if let last = bars.last { scrollX = last.t.addingTimeInterval(-window + step * 3) } }
            }.help("Zum aktuellen Kurs")
        }
    }

    private func iconButton(_ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 11.5, weight: .medium))
                .frame(width: 28, height: 28).background(Circle().fill(Color.black.opacity(0.04)))
        }
        .buttonStyle(.soft)
    }

    private func zoom(by f: Double) {
        let center = scrollX.addingTimeInterval(window / 2)
        let new = min(max(window * f, step * 20), step * 300)
        withAnimation(.smooth(duration: 0.25)) {
            visible = new
            scrollX = center.addingTimeInterval(-new / 2)
        }
    }

    // MARK: Levels

    struct Level: Identifiable {
        var id: String { name }
        var name: String
        var value: Double
        var color: Color
        var dashed: Bool
        var width: CGFloat = 1
    }

    private var levels: [Level] {
        guard let g = gamma else { return [] }
        var l = [Level(name: "Call Wall", value: g.callWall, color: MT.pos, dashed: true),
                 Level(name: "Put Wall", value: g.putWall, color: MT.neg, dashed: true)]
        if let zg = g.zeroGamma { l.insert(Level(name: "Zero Gamma", value: zg, color: MT.amber, dashed: false, width: 1.5), at: 0) }
        return l
    }

    /// Top-Open-Interest-Strikes (wie /api/oi der Vorlage): grün = Call-lastig, rot = Put-lastig.
    private var oiLevels: [Level] {
        guard showOi, let g = gamma else { return [] }
        let m = max(1, g.oi.map { $0.call + $0.put }.max() ?? 1)
        return g.oi.prefix(8).map { o in
            let share = o.call / max(1, o.call + o.put)
            let color = share >= 0.6 ? MT.pos : share <= 0.4 ? MT.neg : MT.muted
            return Level(name: "OI \(Fmt.num(o.strike))", value: o.strike, color: color.opacity(0.25 + 0.5 * (o.call + o.put) / m), dashed: true, width: 0.8)
        }
    }

    private var visibleBars: [Yahoo.Bar] {
        let end = scrollX.addingTimeInterval(window)
        let v = bars.filter { $0.t >= scrollX && $0.t <= end }
        return v.isEmpty ? bars : v
    }

    private var yDomain: ClosedRange<Double> {
        let vb = visibleBars
        let lo = vb.map(\.l).min() ?? 0, hi = vb.map(\.h).max() ?? 1
        let near = levels.map(\.value).filter { $0 > lo * 0.993 && $0 < hi * 1.007 }
        let a = min(lo, near.min() ?? lo), b = max(hi, near.max() ?? hi)
        let pad = max((b - a) * 0.06, 1)
        return (a - pad)...(b + pad)
    }

    private var chart: some View {
        let bodyW: Double = window / step > 150 ? 2 : window / step > 80 ? 4 : 6
        let dom = yDomain
        return Chart {
            ForEach(oiLevels.filter { dom.contains($0.value) }) { lv in
                RuleMark(y: .value("OI", lv.value))
                    .lineStyle(StrokeStyle(lineWidth: lv.width, dash: [2, 3]))
                    .foregroundStyle(lv.color)
            }
            ForEach(bars) { b in
                RuleMark(x: .value("Zeit", b.t), yStart: .value("Low", b.l), yEnd: .value("High", b.h))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .foregroundStyle(b.c >= b.o ? MT.pos : MT.neg)
                RectangleMark(x: .value("Zeit", b.t), yStart: .value("Open", min(b.o, b.c)), yEnd: .value("Close", max(b.o, b.c) + 0.0001), width: .fixed(bodyW))
                    .foregroundStyle(b.c >= b.o ? MT.pos : MT.neg)
            }
            ForEach(levels.filter { dom.contains($0.value) }) { lv in
                RuleMark(y: .value(lv.name, lv.value))
                    .lineStyle(StrokeStyle(lineWidth: lv.width, dash: lv.dashed ? [4, 3] : []))
                    .foregroundStyle(lv.color)
                    .annotation(position: .top, alignment: .trailing) {
                        Text("\(lv.name) \(Fmt.num(lv.value))").font(.system(size: 10, weight: .medium)).foregroundStyle(lv.color)
                    }
            }
            if let h = hoverBar {
                RuleMark(x: .value("Zeit", h.t)).foregroundStyle(MT.ink.opacity(0.25)).lineStyle(StrokeStyle(lineWidth: 1))
                RuleMark(y: .value("Kurs", h.c)).foregroundStyle(MT.ink.opacity(0.25)).lineStyle(StrokeStyle(lineWidth: 1))
            }
        }
        .chartYScale(domain: dom)
        .chartScrollableAxes(.horizontal)
        .chartXVisibleDomain(length: window)
        .chartScrollPosition(x: $scrollX)
        .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine().foregroundStyle(MT.line); AxisValueLabel() } }
        .chartXAxis { AxisMarks { _ in AxisGridLine().foregroundStyle(MT.line); AxisValueLabel(format: tf == .h1 ? .dateTime.day().month() : .dateTime.hour().minute()) } }
        .chartOverlay { proxy in
            let _ = (proxyBox.proxy = proxy)
            Color.clear
        }
        #if os(macOS)
        .onContinuousHover { phase in
            switch phase {
            case let .active(pt):
                if let t = proxyBox.proxy?.value(atX: pt.x, as: Date.self) { hoverBar = nearest(t) }
            case .ended: hoverBar = nil
            }
        }
        #endif
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { v in
                    if pinchBase == nil { pinchBase = window }
                    visible = min(max((pinchBase ?? window) / v.magnification, step * 20), step * 300)
                }
                .onEnded { _ in pinchBase = nil }
        )
        .overlay { if bars.isEmpty { Text(error ?? "Lädt …").font(.system(size: 13)).foregroundStyle(MT.muted) } }
        .animation(.smooth(duration: 0.3), value: dom.lowerBound)
    }

    private func nearest(_ t: Date) -> Yahoo.Bar? {
        bars.min { abs($0.t.timeIntervalSince(t)) < abs($1.t.timeIntervalSince(t)) }
    }

    private func ohlc(_ b: Yahoo.Bar) -> some View {
        HStack(spacing: 8) {
            Text(Fmt.time(b.t)).foregroundStyle(MT.muted)
            Text("O \(Fmt.num(b.o, 2))")
            Text("H \(Fmt.num(b.h, 2))")
            Text("L \(Fmt.num(b.l, 2))")
            Text("C \(Fmt.num(b.c, 2))").fontWeight(.semibold).foregroundStyle(b.c >= b.o ? MT.pos : MT.neg)
        }
        .font(.system(size: 11.5, weight: .medium)).monospacedDigit()
    }

    private var legend: some View {
        HStack(spacing: 18) {
            ForEach(levels) { lv in
                HStack(spacing: 6) {
                    Capsule().fill(lv.color).frame(width: 14, height: 3)
                    Text("\(lv.name) \(Fmt.num(lv.value))").font(.system(size: 12)).foregroundStyle(MT.muted)
                }
            }
            if showOi && !oiLevels.isEmpty {
                Text("gepunktet: größte Open-Interest-Strikes").font(.system(size: 12)).foregroundStyle(MT.muted)
            }
            if levels.isEmpty {
                Text(store.gammaError ?? "Gamma-Levels werden geladen …").font(.system(size: 12)).foregroundStyle(MT.muted)
            }
            Spacer()
            Text("Ziehen zum Verschieben · Pinch oder Lupe zum Zoomen").font(.system(size: 11)).foregroundStyle(MT.muted)
        }
    }
}

/// Netto-GEX je Strike (±5 %), Spot und Zero Gamma markiert.
struct ProfileCard: View {
    var gamma: GammaLevels?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Gamma-Profil je Strike")
            if let g = gamma, !g.byStrike.isEmpty {
                Chart {
                    ForEach(g.byStrike) { s in
                        BarMark(x: .value("Strike", s.strike), y: .value("GEX", s.net / 1e9))
                            .foregroundStyle(s.net >= 0 ? MT.pos : MT.neg)
                    }
                    RuleMark(x: .value("Spot", g.spot)).foregroundStyle(MT.ink).lineStyle(StrokeStyle(lineWidth: 1))
                        .annotation(position: .top) { Text("Spot").font(.system(size: 10)).foregroundStyle(MT.muted) }
                    if let zg = g.zeroGamma {
                        RuleMark(x: .value("Zero Gamma", zg)).foregroundStyle(MT.amber).lineStyle(StrokeStyle(lineWidth: 1.5))
                            .annotation(position: .top) { Text("ZG").font(.system(size: 10)).foregroundStyle(MT.amber) }
                    }
                }
                .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine().foregroundStyle(MT.line); AxisValueLabel() } }
                .frame(height: 220)
                Text("Mrd. $ Gamma je 1 % Bewegung · grün dämpft, rot verstärkt").font(.system(size: 11)).foregroundStyle(MT.muted)
            } else {
                Text("Wird geladen …").font(.system(size: 13)).foregroundStyle(MT.muted).frame(height: 220)
            }
        }
        .card()
    }
}

/// Zero-Gamma-Verlauf seit App-Start.
struct HistoryCard: View {
    var points: [ZgPoint]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Zero Gamma · Verlauf")
            if points.count >= 2 {
                Chart(points) { p in
                    LineMark(x: .value("Zeit", p.t), y: .value("ZG", p.zg)).foregroundStyle(MT.amber).interpolationMethod(.monotone)
                    PointMark(x: .value("Zeit", p.t), y: .value("ZG", p.zg)).foregroundStyle(MT.amber).symbolSize(12)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine().foregroundStyle(MT.line); AxisValueLabel() } }
                .frame(height: 220)
            } else {
                Text("Sammelt Werte seit dem App-Start (alle 5 Minuten ein Punkt).")
                    .font(.system(size: 13)).foregroundStyle(MT.muted).frame(height: 220, alignment: .top)
            }
        }
        .card()
    }
}
