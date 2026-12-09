import SwiftUI
import Charts
#if os(macOS)
import AppKit
#endif

/// Seite „Chart“: Kerzen des Futures (Yahoo) mit allen Mood-Levels.
/// Eigener Ausschnitt statt chartScrollableAxes, damit Ziehen, Pinch, Scrollrad und Lupe zuverlässig zusammenspielen:
/// Ziehen = verschieben, Pinch/Scrollen hoch-runter/Lupe = zoomen, Doppelklick = zurücksetzen.
struct ChartPage: View {
    @Environment(MakroStore.self) private var store
    @AppStorage("chartTf") private var tfRaw = Yahoo.Timeframe.m5.rawValue
    @AppStorage(ChartLevel.storageKey) private var levelsOff = ""
    @AppStorage(Pref.gammaMode) private var gMode = GammaCalc.Mode.all.rawValue
    @AppStorage(Pref.gammaWeight) private var gWeight = GammaCalc.Weight.oi.rawValue
    @State private var bars: [Yahoo.Bar] = []
    @State private var daily: [Yahoo.Bar] = []
    @State private var error: String?
    @State private var updated: Date?
    @State private var endX: Date = .now          // rechter Rand des Ausschnitts
    @State private var window: Double = 0         // Sekunden im Ausschnitt, 0 = Standard
    @State private var dragBase: Date?
    @State private var yManual: ClosedRange<Double>?   // nil = Preisachse automatisch
    @State private var yBase: ClosedRange<Double>?
    @State private var xAxisBase: Double?
    @State private var pinchBase: Double?
    @State private var hoverBar: Yahoo.Bar?
    @State private var box = Box()

    /// Werte, die Gesten und Scrollrad brauchen, ohne die Ansicht neu zu zeichnen.
    final class Box {
        var plotWidth: CGFloat = 600
        var hoverFraction: Double?
        #if os(macOS)
        var monitor: Any?
        #endif
    }

    @AppStorage("chartRenkoTicks") private var renkoTicks = 40
    private var isRenko: Bool { tfRaw == "renko" }
    /// Renko wird aus 1-Minuten-Kerzen gebaut.
    private var tf: Yahoo.Timeframe { isRenko ? .m1 : (Yahoo.Timeframe(rawValue: tfRaw) ?? .m5) }
    private var step: Double {
        switch tf { case .m1: 60; case .m5: 300; case .m15: 900; case .h1: 3600 }
    }
    private var win: Double { window > 0 ? window : step * 90 }
    private var startX: Date { endX.addingTimeInterval(-win) }
    private var gamma: GammaLevels? {
        store.gamma(store.instrument, GammaCalc.Mode(rawValue: gMode) ?? .all, GammaCalc.Weight(rawValue: gWeight) ?? .oi)
    }
    private func on(_ l: ChartLevel) -> Bool { ChartLevel.isOn(l, levelsOff) }

    var body: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            PageTitle(title: "Chart \(store.instrument.rawValue)", sub: error ?? "Yahoo Finance · \(Fmt.ago(updated)) · Gamma: \(gamma?.source ?? "lädt") auf den Future umgerechnet")
            VStack(alignment: .leading, spacing: 12) {
                if isRenko {
                    HStack(spacing: 10) {
                        tfPicker
                        RenkoTicksField(ticks: $renkoTicks)
                        Spacer(minLength: 0)
                        levelMenu
                    }
                    renkoChart
                } else {
                #if os(macOS)
                HStack(spacing: 10) {
                    tfPicker
                    zoomButtons
                    levelMenu
                    Spacer()
                    if let b = hoverBar ?? bars.last { ohlc(b) }
                }
                #else
                HStack(spacing: 8) {
                    tfPicker
                    Spacer(minLength: 0)
                    zoomButtons
                    levelMenu
                }
                if let b = bars.last { ohlc(b) }
                #endif
                chart.frame(height: chartHeight)
                }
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
            window = 0
            yManual = nil
            bars = []
            daily = []
            var first = true
            while !Task.isCancelled {
                await load(jumpToEnd: first)
                first = false
                let secs = Pref.refreshSeconds
                try? await Task.sleep(for: .seconds(secs > 0 ? secs : 30))
            }
        }
        #if os(macOS)
        .onAppear { installScrollMonitor() }
        .onDisappear { if let m = box.monitor { NSEvent.removeMonitor(m); box.monitor = nil } }
        #endif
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
            if daily.isEmpty || jumpToEnd { daily = (try? await Yahoo.daily(store.instrument.future)) ?? daily }
            // Am rechten Rand mitlaufen, sonst den Ausschnitt lassen, wo der Nutzer hingezogen hat.
            let atEnd = jumpToEnd || isLive
            bars = new
            if atEnd, let last = new.last { endX = last.t.addingTimeInterval(step * 3) }
            updated = Date()
            error = nil
        } catch {
            self.error = "Kursdaten nicht erreichbar"
        }
    }

    private var isLive: Bool {
        guard let last = bars.last else { return true }
        return endX >= last.t.addingTimeInterval(-step * 2)
    }

    // MARK: Ausschnitt

    private var minWindow: Double { step * 12 }
    private var maxWindow: Double {
        guard let f = bars.first, let l = bars.last else { return step * 300 }
        return max(minWindow * 2, l.t.timeIntervalSince(f.t) + step * 10)
    }

    private func clampEnd(_ d: Date) -> Date {
        guard let f = bars.first, let l = bars.last else { return d }
        let lo = f.t.addingTimeInterval(win * 0.3), hi = l.t.addingTimeInterval(win * 0.5)
        return min(max(d, lo), max(lo, hi))
    }

    /// Zoomt um Faktor f; der Zeitpunkt bei `anchor` (0 = links, 1 = rechts) bleibt stehen.
    private func zoom(by f: Double, anchor: Double? = nil, animated: Bool = false) {
        let a = isLive ? 1.0 : (anchor ?? 0.5)
        let pivot = startX.addingTimeInterval(a * win)
        let new = min(max(win * f, minWindow), maxWindow)
        let apply = {
            window = new
            endX = clampEnd(pivot.addingTimeInterval((1 - a) * new))
        }
        if animated { withAnimation(.smooth(duration: 0.25), apply) } else { apply() }
    }

    private func pan(seconds: Double) {
        endX = clampEnd(endX.addingTimeInterval(seconds))
    }

    private func reset() {
        withAnimation(.smooth(duration: 0.3)) {
            window = 0
            yManual = nil
            if let last = bars.last { endX = last.t.addingTimeInterval(step * 3) }
        }
    }

    #if os(macOS)
    /// Scrollrad/Trackpad über dem Chart: hoch/runter = zoomen, seitlich = verschieben.
    private func installScrollMonitor() {
        guard box.monitor == nil else { return }
        let b = box
        box.monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
            guard let frac = b.hoverFraction else { return e }
            let dx = e.scrollingDeltaX, dy = e.scrollingDeltaY
            let precise = e.hasPreciseScrollingDeltas
            if abs(dx) > abs(dy) {
                pan(seconds: -Double(dx) / Double(max(b.plotWidth, 1)) * win * (precise ? 1 : 8))
            } else if dy != 0 {
                zoom(by: exp(-Double(dy) * (precise ? 0.006 : 0.06)), anchor: frac)
            }
            return nil
        }
    }
    #endif

    // MARK: Bedienleiste

    private var tfPicker: some View {
        PillMenu(options: Yahoo.Timeframe.allCases.map { ($0.rawValue, $0.rawValue) } + [("renko", "Renko")], selection: $tfRaw)
            .fixedSize()
    }

    /// Renko aus den 1-Minuten-Kerzen (Range in Ticks), mit denselben Levels wie der Kerzen-Chart.
    private var renkoChart: some View {
        let raw = bars
        let bricks = IndexChart.renko(raw, box: Double(max(renkoTicks, 1)) * IndexChart.tick)
        let lv = levels(session).filter { $0.width > 0 } + oiLevels
        let lines = lv.map { IndexChart.Line(name: $0.name, value: $0.value, color: $0.color, dash: $0.dash, width: $0.width, label: $0.label) }
        let n = Double(bricks.count)
        return IndexChart(bars: bricks, lines: lines, defaultWindow: (max(n - 80, -1), min(max(n, 20), 80) + 4),
                          resetKey: "\(store.instrument.rawValue)|\(renkoTicks)",
                          empty: error ?? "Lädt …", height: chartHeight, linesReach: 0.35)
    }

    private var zoomButtons: some View {
        HStack(spacing: 4) {
            iconButton("minus.magnifyingglass") { zoom(by: 1.5, animated: true) }.help("Herauszoomen")
            iconButton("plus.magnifyingglass") { zoom(by: 1 / 1.5, animated: true) }.help("Hineinzoomen")
            iconButton("arrow.right.to.line") { reset() }.help("Zum aktuellen Kurs")
            if yManual != nil {
                Button { withAnimation(.smooth(duration: 0.25)) { yManual = nil } } label: {
                    Text("Auto").font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 9).frame(height: 28)
                        .background(Capsule().fill(MT.lime)).foregroundStyle(MT.dark)
                }
                .buttonStyle(.soft)
                .help("Preisachse wieder automatisch")
            }
        }
    }

    /// Unsichtbarer Griff über einer Achse, am Mac mit passendem Mauszeiger.
    private func axisHandle(width: CGFloat, height: CGFloat, vertical: Bool) -> some View {
        Rectangle().fill(.clear).contentShape(Rectangle())
            .frame(width: width, height: height)
            #if os(macOS)
            .onHover { inside in
                if inside { (vertical ? NSCursor.resizeUpDown : NSCursor.resizeLeftRight).push() } else { NSCursor.pop() }
            }
            #endif
    }

    private func iconButton(_ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 11.5, weight: .medium))
                .frame(width: 28, height: 28).background(Circle().fill(MT.shade(0.04)))
        }
        .buttonStyle(.soft)
    }

    private var levelMenu: some View {
        Menu {
            ForEach(ChartLevel.allCases) { l in
                Toggle(l.title, isOn: ChartLevel.binding(l, $levelsOff))
            }
            Divider()
            Button("Alle an") { levelsOff = "" }
            Button("Alle aus") { levelsOff = ChartLevel.allCases.map(\.rawValue).joined(separator: ",") }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal.decrease")
                #if os(macOS)
                Text("Levels")
                #endif
            }
            .font(.system(size: 11.5, weight: .medium))
            .padding(.horizontal, 11).frame(height: 28)
            .background(Capsule().fill(MT.shade(0.04)))
        }
        .menuStyle(.button)
        .buttonStyle(.soft)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    // MARK: Levels

    struct Level: Identifiable {
        var id: String { name }
        var name: String
        var value: Double
        var color: Color
        var dash: [CGFloat] = []
        var width: CGFloat = 1
        var label = true
    }

    private static let vwapColor = Color(red: 0.42, green: 0.36, blue: 0.82)
    private static let moveColor = Color(red: 0.16, green: 0.47, blue: 0.75)

    private var session: SessionLevels { SessionLevels.compute(bars: bars, daily: daily) }

    private func levels(_ s: SessionLevels) -> [Level] {
        var l: [Level] = []
        if let g = gamma {
            if on(.zeroGamma), let zg = g.zeroGamma { l.append(Level(name: "Zero Gamma", value: zg, color: MT.amber, width: 1.6)) }
            if on(.walls) {
                l.append(Level(name: "Call Wall", value: g.callWall, color: MT.pos, dash: [5, 3], width: 1.3))
                l.append(Level(name: "Put Wall", value: g.putWall, color: MT.neg, dash: [5, 3], width: 1.3))
            }
        }
        if let g = gamma, on(.major) {
            if let v = g.majorPos { l.append(Level(name: "Major +", value: v, color: MT.pos.opacity(0.8), dash: [1, 2], width: 1.4)) }
            if let v = g.majorNeg { l.append(Level(name: "Major −", value: v, color: MT.neg.opacity(0.8), dash: [1, 2], width: 1.4)) }
        }
        if let g = gamma, on(.implied) {
            // Erwartete Spanne um den Vortagesschluss (sonst um den aktuellen Kurs).
            let base = s.pdc ?? g.spot
            if let m = g.move1 {
                l.append(Level(name: "1T +", value: base + m, color: Self.moveColor, dash: [6, 4]))
                l.append(Level(name: "1T −", value: base - m, color: Self.moveColor, dash: [6, 4]))
            }
            if let m = g.move5 {
                l.append(Level(name: "5T +", value: base + m, color: Self.moveColor.opacity(0.6), dash: [6, 4]))
                l.append(Level(name: "5T −", value: base - m, color: Self.moveColor.opacity(0.6), dash: [6, 4]))
            }
        }
        let grey = MT.ink.opacity(0.55)
        if on(.prevDay) {
            if let v = s.pdh { l.append(Level(name: "Vortag Hoch", value: v, color: grey)) }
            if let v = s.pdl { l.append(Level(name: "Vortag Tief", value: v, color: grey)) }
            if let v = s.pdc { l.append(Level(name: "Vortag Schluss", value: v, color: grey, dash: [5, 3])) }
        }
        if on(.overnight) {
            if let v = s.onh { l.append(Level(name: "ON Hoch", value: v, color: MT.muted, dash: [8, 4])) }
            if let v = s.onl { l.append(Level(name: "ON Tief", value: v, color: MT.muted, dash: [8, 4])) }
        }
        if on(.rthOpen), let v = s.rthOpen { l.append(Level(name: "Cash-Open", value: v, color: MT.ink.opacity(0.7), dash: [1, 3], width: 1.4)) }
        if on(.vwap), let v = s.vwap.last?.v { l.append(Level(name: "VWAP", value: v, color: Self.vwapColor, width: 0, label: true)) }
        return l
    }

    /// Top-Open-Interest-Strikes (wie /api/oi der Vorlage): grün = Call-lastig, rot = Put-lastig.
    private var oiLevels: [Level] {
        guard on(.oi), let g = gamma else { return [] }
        let m = max(1, g.oi.map { $0.call + $0.put }.max() ?? 1)
        return g.oi.prefix(8).map { o in
            let share = o.call / max(1, o.call + o.put)
            let color = share >= 0.6 ? MT.pos : share <= 0.4 ? MT.neg : MT.muted
            return Level(name: "OI \(Fmt.num(o.strike))", value: o.strike, color: color.opacity(0.25 + 0.5 * (o.call + o.put) / m), dash: [2, 3], width: 0.8, label: false)
        }
    }

    private var visibleBars: [Yahoo.Bar] {
        let lo = startX.addingTimeInterval(-step), hi = endX.addingTimeInterval(step)
        return bars.filter { $0.t >= lo && $0.t <= hi }
    }

    private func yDomain(_ vb: [Yahoo.Bar], _ lv: [Level]) -> ClosedRange<Double> {
        let lo = vb.map(\.l).min() ?? bars.last?.l ?? 0, hi = vb.map(\.h).max() ?? bars.last?.h ?? 1
        // Levels knapp außerhalb mit ins Bild nehmen, weit entfernte nicht.
        let reach = max((hi - lo) * 0.35, 1)
        let near = lv.map(\.value).filter { $0 > lo - reach && $0 < hi + reach }
        let a = min(lo, near.min() ?? lo), b = max(hi, near.max() ?? hi)
        let pad = max((b - a) * 0.06, 1)
        return (a - pad)...(b + pad)
    }

    private var chart: some View {
        let s = session
        let lv = levels(s)
        let vb = visibleBars
        let dom = yManual ?? yDomain(vb, lv)
        let barsInView = win / step
        let bodyW: Double = barsInView > 220 ? 1.5 : barsInView > 140 ? 2.5 : barsInView > 80 ? 4 : barsInView > 40 ? 6 : 9
        let vw = on(.vwap) ? s.vwap.filter { $0.t >= startX.addingTimeInterval(-step) && $0.t <= endX } : []
        return Chart {
            ForEach(oiLevels.filter { dom.contains($0.value) }) { l in
                RuleMark(y: .value("OI", l.value))
                    .lineStyle(StrokeStyle(lineWidth: l.width, dash: l.dash))
                    .foregroundStyle(l.color)
            }
            ForEach(vb) { b in
                RuleMark(x: .value("Zeit", b.t), yStart: .value("Low", b.l), yEnd: .value("High", b.h))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .foregroundStyle(b.c >= b.o ? MT.pos : MT.neg)
                RectangleMark(x: .value("Zeit", b.t), yStart: .value("Open", min(b.o, b.c)), yEnd: .value("Close", max(b.o, b.c) + 0.0001), width: .fixed(bodyW))
                    .foregroundStyle(b.c >= b.o ? MT.pos : MT.neg)
            }
            ForEach(vw.indices, id: \.self) { i in
                LineMark(x: .value("Zeit", vw[i].t), y: .value("VWAP", vw[i].v), series: .value("Linie", "VWAP"))
                    .foregroundStyle(Self.vwapColor)
                    .lineStyle(StrokeStyle(lineWidth: 1.4))
            }
            ForEach(lv.filter { $0.width > 0 && dom.contains($0.value) }) { l in
                RuleMark(y: .value(l.name, l.value))
                    .lineStyle(StrokeStyle(lineWidth: l.width, dash: l.dash))
                    .foregroundStyle(l.color)
                    .annotation(position: .top, alignment: .trailing, spacing: 1) {
                        Text("\(l.name) \(Fmt.num(l.value))").font(.system(size: 9.5, weight: .medium)).foregroundStyle(l.color)
                    }
            }
            if let h = hoverBar {
                RuleMark(x: .value("Zeit", h.t)).foregroundStyle(MT.ink.opacity(0.25)).lineStyle(StrokeStyle(lineWidth: 1))
                RuleMark(y: .value("Kurs", h.c)).foregroundStyle(MT.ink.opacity(0.25)).lineStyle(StrokeStyle(lineWidth: 1))
            }
        }
        .chartXScale(domain: startX...endX)
        .chartYScale(domain: dom)
        .chartPlotStyle { $0.clipped() }
        .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine().foregroundStyle(MT.line); AxisValueLabel() } }
        .chartXAxis { AxisMarks { _ in AxisGridLine().foregroundStyle(MT.line); AxisValueLabel(format: win > 86400 * 1.5 ? .dateTime.day().month() : .dateTime.hour().minute()) } }
        .chartOverlay { proxy in
            GeometryReader { geo in
                let plot = proxy.plotFrame.map { geo[$0] } ?? CGRect(origin: .zero, size: geo.size)
                let _ = (box.plotWidth = plot.width)
                ZStack(alignment: .topLeading) {
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 2)
                            .onChanged { v in
                                if dragBase == nil { dragBase = endX; yBase = yManual }
                                let secs = -Double(v.translation.width) / Double(max(plot.width, 1)) * win
                                endX = clampEnd((dragBase ?? endX).addingTimeInterval(secs))
                                // Preisachse fest (nach Ziehen an der Achse): auch senkrecht verschieben.
                                if let b = yBase {
                                    let shift = Double(v.translation.height) / Double(max(plot.height, 1)) * (b.upperBound - b.lowerBound)
                                    yManual = (b.lowerBound + shift)...(b.upperBound + shift)
                                }
                            }
                            .onEnded { _ in dragBase = nil; yBase = nil }
                    )
                    .simultaneousGesture(
                        MagnifyGesture()
                            .onChanged { v in
                                if pinchBase == nil { pinchBase = win }
                                let target = (pinchBase ?? win) / Double(v.magnification)
                                zoom(by: target / win, anchor: Double((v.startLocation.x - plot.minX) / max(plot.width, 1)))
                            }
                            .onEnded { _ in pinchBase = nil }
                    )
                    .onTapGesture(count: 2) { reset() }
                    #if os(macOS)
                    .onContinuousHover { phase in
                        switch phase {
                        case let .active(pt):
                            let x = pt.x - plot.minX
                            box.hoverFraction = min(max(Double(x / max(plot.width, 1)), 0), 1)
                            if let t = proxy.value(atX: x, as: Date.self) { hoverBar = nearest(t) }
                        case .ended:
                            box.hoverFraction = nil
                            hoverBar = nil
                        }
                    }
                    #endif
                // Preisachse ziehen = senkrecht zoomen (wie TradingView), Doppelklick = wieder automatisch.
                axisHandle(width: max(geo.size.width - plot.maxX, 30), height: plot.height, vertical: true)
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { v in
                                if yBase == nil { yBase = dom }
                                guard let b = yBase else { return }
                                let f = exp(Double(v.translation.height) * 0.006)
                                let mid = (b.lowerBound + b.upperBound) / 2, half = (b.upperBound - b.lowerBound) / 2 * f
                                yManual = (mid - half)...(mid + half)
                            }
                            .onEnded { _ in yBase = nil }
                    )
                    .onTapGesture(count: 2) { withAnimation(.smooth(duration: 0.25)) { yManual = nil } }
                    .offset(x: plot.maxX, y: plot.minY)
                // Zeitachse ziehen = waagerecht zoomen.
                axisHandle(width: plot.width, height: max(geo.size.height - plot.maxY, 24), vertical: false)
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { v in
                                if xAxisBase == nil { xAxisBase = win }
                                let target = (xAxisBase ?? win) * exp(-Double(v.translation.width) * 0.006)
                                zoom(by: target / win, anchor: 1)
                            }
                            .onEnded { _ in xAxisBase = nil }
                    )
                    .onTapGesture(count: 2) { reset() }
                    .offset(x: plot.minX, y: plot.maxY)
                }
            }
        }
        .overlay { if bars.isEmpty { Text(error ?? "Lädt …").font(.system(size: 13)).foregroundStyle(MT.muted) } }
    }

    private func nearest(_ t: Date) -> Yahoo.Bar? {
        let lo = t.addingTimeInterval(-step * 2), hi = t.addingTimeInterval(step * 2)
        return bars.filter { $0.t >= lo && $0.t <= hi }.min { abs($0.t.timeIntervalSince(t)) < abs($1.t.timeIntervalSince(t)) }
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
        .lineLimit(1)
        .fixedSize()
    }

    private var legend: some View {
        let lv = levels(session)
        #if os(macOS)
        let stack = AnyLayout(HStackLayout(spacing: 16))
        #else
        let stack = AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        #endif
        return stack {
            ScrollView(.horizontal) {
                HStack(spacing: 16) {
                    ForEach(lv) { l in
                        HStack(spacing: 6) {
                            Capsule().fill(l.color).frame(width: 14, height: 3)
                            Text("\(l.name) \(Fmt.num(l.value))").font(.system(size: 12)).foregroundStyle(MT.muted)
                        }
                    }
                    if !oiLevels.isEmpty {
                        Text("gepunktet: größte OI-Strikes").font(.system(size: 12)).foregroundStyle(MT.muted)
                    }
                    if gamma == nil && (on(.zeroGamma) || on(.walls) || on(.oi) || on(.major) || on(.implied)) {
                        Text(store.gammaError ?? "Gamma-Levels werden geladen …").font(.system(size: 12)).foregroundStyle(MT.muted)
                    }
                }
            }
            .scrollIndicators(.never)
            Text(hint).font(.system(size: 11)).foregroundStyle(MT.muted)
                #if os(macOS)
                .fixedSize()
                #endif
        }
    }

    private var hint: String {
        #if os(macOS)
        "Ziehen verschiebt · Preis- oder Zeitachse ziehen zoomt · Scrollen/Pinch zoomt · Doppelklick setzt zurück"
        #else
        "Ziehen verschiebt · Achsen ziehen oder Pinch zoomt · Doppeltipp setzt zurück"
        #endif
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
                            .annotation(position: .bottom) { Text("ZG").font(.system(size: 10)).foregroundStyle(MT.amber) }
                    }
                }
                .chartXScale(domain: .automatic(includesZero: false))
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
