import SwiftUI
import Charts
#if os(macOS)
import AppKit
#endif

/// Interaktiver Trade-Chart: ATAS-Kerzen aus dem Trade oder Yahoo-Kerzen (1m/5m/15m) bzw. Renko mit eigener Range.
/// Die x-Achse zählt Kerzen statt Zeit, damit Renko und Lücken (Nacht, Wochenende) sauber aussehen.
struct TradeChartView: View {
    var trade: JournalStore.Trade
    @AppStorage("tradeChartSource") private var source = "atas"
    @AppStorage("tradeRenkoTicks") private var renkoTicks = 40
    @State private var raw: [Yahoo.Bar] = []          // 1m von Yahoo (Basis für Zeitrahmen und Renko)
    @State private var rawKey = ""
    @State private var loading = false
    @State private var error: String?

    typealias CBar = IndexChart.CBar
    static let sources: [(String, String)] = [("atas", "ATAS"), ("1m", "1m"), ("5m", "5m"), ("15m", "15m"), ("renko", "Renko")]

    private var bars: [CBar] {
        switch source {
        case "atas":
            return trade.bars.enumerated().map { i, b in CBar(id: i, t: b.t, o: b.o, h: b.h, l: b.l, c: b.c) }
        case "renko":
            return IndexChart.renko(raw, box: Double(max(renkoTicks, 1)) * IndexChart.tick)
        default:
            return IndexChart.aggregate(raw, minutes: Double(Int(source.dropLast()) ?? 1))
        }
    }

    private var symbol: String {
        let i = trade.instrument.uppercased()
        for (k, v) in [("NQ", "NQ=F"), ("ES", "ES=F"), ("YM", "YM=F"), ("RTY", "RTY=F"), ("GC", "GC=F"), ("CL", "CL=F")] where i.hasSuffix(k) { return v }
        return i + "=F"
    }

    private func loadYahoo() async {
        guard source != "atas", let open = trade.open else { return }
        let close = trade.close ?? open
        let old = Date().timeIntervalSince(open) > 28 * 86400
        let key = "\(trade.id)|\(old ? "5m" : "1m")"
        guard rawKey != key else { return }
        loading = true; error = nil
        defer { loading = false }
        do {
            let r = try await Yahoo.bars(symbol, interval: old ? "5m" : "1m",
                                         from: open.addingTimeInterval(-3 * 3600), to: close.addingTimeInterval(90 * 60))
            raw = r; rawKey = key
            if r.isEmpty { error = "Yahoo liefert für diesen Tag keine Kerzen." }
            if old { error = "Trade älter als 28 Tage: Yahoo hat nur noch 5-Minuten-Kerzen." }
        } catch {
            self.error = "Kerzen von Yahoo nicht erreichbar."
        }
    }

    private func defaultWindow(_ b: [CBar]) -> (Double, Double) {
        guard !b.isEmpty else { return (0, 10) }
        if b.count <= 120 { return (-1, Double(b.count) + 3) }
        let e = IndexChart.index(of: trade.open, in: b) ?? b.count - 1
        let x = IndexChart.index(of: trade.close, in: b) ?? e
        let c = max(Double(x - e) + 80, 60)
        return (max(Double(e) - c * 0.55, -1), c)
    }

    var body: some View {
        let b = bars
        let ei = IndexChart.index(of: trade.open, in: b)
        let xi = IndexChart.index(of: trade.close, in: b)
        var lines = [IndexChart.Line(name: "Einstieg", value: trade.entry, color: MT.ink.opacity(0.75), dash: [4, 3]),
                     IndexChart.Line(name: "Ausstieg", value: trade.exit, color: Money.color(trade.netUsd), dash: [4, 3])]
        if let st = trade.stop { lines.append(IndexChart.Line(name: "Stop", value: st, color: MT.neg, dash: [2, 2])) }
        var marks: [IndexChart.Marker] = []
        if let ei { marks.append(IndexChart.Marker(index: ei, price: trade.entry, color: trade.long ? MT.pos : MT.amber, entry: true)) }
        if let xi { marks.append(IndexChart.Marker(index: xi, price: trade.exit, color: Money.color(trade.netUsd), entry: false)) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                PillMenu(options: Self.sources, selection: $source).fixedSize()
                if source == "renko" { RenkoTicksField(ticks: $renkoTicks) }
                Spacer(minLength: 0)
            }
            IndexChart(bars: b, lines: lines, markers: marks,
                       shade: (ei != nil && xi != nil && xi! > ei!) ? (ei!, xi!, Money.color(trade.netUsd)) : nil,
                       defaultWindow: defaultWindow(b), resetKey: "\(source)|\(renkoTicks)|\(b.count > 0)",
                       timeZone: TimeZone(identifier: "America/New_York")!,
                       empty: loading ? "Lädt …" : (source == "atas" ? "Keine Kerzen im Trade gespeichert. Wähle 1m, 5m oder Renko." : (error ?? "Keine Kerzen")),
                       height: chartHeight)
            Text(status(b)).font(.system(size: 11)).foregroundStyle(MT.muted)
        }
        .task(id: source) { await loadYahoo() }
    }

    private var chartHeight: CGFloat {
        #if os(macOS)
        420
        #else
        300
        #endif
    }

    private func status(_ b: [CBar]) -> String {
        if loading { return "Kerzen werden geladen …" }
        if let error, source != "atas" { return error }
        if source == "atas" {
            let f = trade.chartType.isEmpty ? "" : " · \(trade.chartType) \(trade.chartFrame)"
            return "Vom ATAS-Indikator gespeichert\(f) · \(b.count) Kerzen"
        }
        return "Yahoo \(symbol) · \(b.count) \(source == "renko" ? "Bricks" : "Kerzen")"
    }
}

/// Eingabe der Renko-Range in Ticks (gemeinsam für Trade-Chart und Chart-Seite).
struct RenkoTicksField: View {
    @Binding var ticks: Int
    @State private var text = ""
    var body: some View {
        HStack(spacing: 6) {
            Text("Range").font(.system(size: 11.5, weight: .medium)).foregroundStyle(MT.muted)
            TextField("40", text: $text)
                .textFieldStyle(.plain).font(.system(size: 12.5, weight: .medium)).monospacedDigit()
                .multilineTextAlignment(.center)
                .frame(width: 44).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.05)))
                .onSubmit(apply)
                .onChange(of: text) { apply() }
            Text("Ticks").font(.system(size: 11.5)).foregroundStyle(MT.muted)
        }
        .onAppear { text = "\(ticks)" }
    }
    private func apply() {
        if let v = Int(text.filter(\.isNumber)), v > 0, v <= 400, v != ticks { ticks = v }
    }
}

/// Kerzen-Chart mit Index-x-Achse (Renko, Lücken), Zoom/Pan/Crosshair, Preislinien und Markern.
struct IndexChart: View {
    struct CBar: Identifiable {
        var id: Int
        var t: Date
        var o: Double, h: Double, l: Double, c: Double
    }
    struct Line: Identifiable {
        var id: String { name }
        var name: String
        var value: Double
        var color: Color
        var dash: [CGFloat] = []
        var width: CGFloat = 1
        var label = true
    }
    struct Marker: Identifiable {
        var id: String { "\(index)|\(entry)" }
        var index: Int
        var price: Double
        var color: Color
        var entry: Bool
    }

    var bars: [CBar]
    var lines: [Line] = []
    var markers: [Marker] = []
    var shade: (Int, Int, Color)? = nil
    var defaultWindow: (Double, Double)
    var resetKey: String
    var timeZone: TimeZone = .current
    var empty = "Keine Kerzen"
    var height: CGFloat = 400
    /// Weit entfernte Linien nicht in die automatische Preisachse aufnehmen.
    var linesReach: Double = 1

    @State private var start: Double = 0
    @State private var count: Double = 0              // 0 = Standard-Ausschnitt
    @State private var yManual: ClosedRange<Double>?
    @State private var dragBase: (Double, ClosedRange<Double>?)?
    @State private var yBase: ClosedRange<Double>?
    @State private var pinchBase: Double?
    @State private var hover: Int?
    @State private var box = Box()

    final class Box {
        var plotWidth: CGFloat = 600
        var hoverFraction: Double?
        #if os(macOS)
        var monitor: Any?
        #endif
    }

    static let tick = 0.25

    static func index(of d: Date?, in b: [CBar]) -> Int? {
        guard let d, !b.isEmpty else { return nil }
        return b.lastIndex { $0.t <= d } ?? 0
    }

    static func aggregate(_ raw: [Yahoo.Bar], minutes: Double) -> [CBar] {
        guard minutes > 1 else { return raw.enumerated().map { i, b in CBar(id: i, t: b.t, o: b.o, h: b.h, l: b.l, c: b.c) } }
        let step = minutes * 60
        var out: [CBar] = []
        var bucket = -1.0
        for b in raw {
            let k = (b.t.timeIntervalSince1970 / step).rounded(.down)
            if k == bucket, var last = out.popLast() {
                last.h = max(last.h, b.h); last.l = min(last.l, b.l); last.c = b.c
                out.append(last)
            } else {
                bucket = k
                out.append(CBar(id: out.count, t: Date(timeIntervalSince1970: k * step), o: b.o, h: b.h, l: b.l, c: b.c))
            }
        }
        return out
    }

    /// Renko aus 1-Minuten-Kerzen (Weg je Kerze: O → L → H → C bzw. O → H → L → C), Dochte aus den Extremen.
    static func renko(_ raw: [Yahoo.Bar], box: Double) -> [CBar] {
        guard let first = raw.first, box > 0 else { return [] }
        var out: [CBar] = []
        var top = (first.o / box).rounded() * box
        var bottom = top
        var hi = first.o, lo = first.o
        for b in raw {
            let path = b.c >= b.o ? [b.o, b.l, b.h, b.c] : [b.o, b.h, b.l, b.c]
            for p in path {
                hi = max(hi, p); lo = min(lo, p)
                while p >= top + box {
                    out.append(CBar(id: out.count, t: b.t, o: top, h: max(top + box, hi), l: min(top, lo), c: top + box))
                    bottom = top; top += box; hi = p; lo = p
                }
                while p <= bottom - box {
                    out.append(CBar(id: out.count, t: b.t, o: bottom, h: max(bottom, hi), l: min(bottom - box, lo), c: bottom - box))
                    top = bottom; bottom -= box; hi = p; lo = p
                }
            }
        }
        return out
    }

    private var window: (Double, Double) { count > 0 ? (start, count) : defaultWindow }

    private func zoom(by f: Double, anchor: Double = 0.5) {
        let w = window
        let pivot = w.0 + anchor * w.1
        let n = min(max(w.1 * f, 8), Double(max(bars.count, 10)) + 20)
        start = pivot - anchor * n
        count = n
    }

    private func pin() { if count == 0 { start = defaultWindow.0; count = defaultWindow.1 } }

    private func reset() {
        withAnimation(.smooth(duration: 0.25)) { count = 0; yManual = nil }
    }

    private func timeText(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; f.timeZone = timeZone
        return f.string(from: d)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let h = hover, bars.indices.contains(h) { ohlc(bars[h]) } else if let l = bars.last { ohlc(l) }
                Spacer(minLength: 0)
                iconButton("minus.magnifyingglass") { withAnimation(.smooth(duration: 0.2)) { zoom(by: 1.5) } }
                iconButton("plus.magnifyingglass") { withAnimation(.smooth(duration: 0.2)) { zoom(by: 1 / 1.5) } }
                iconButton("arrow.counterclockwise") { reset() }
            }
            chart.frame(height: height)
            Text(hint).font(.system(size: 11)).foregroundStyle(MT.muted)
        }
        .onChange(of: resetKey) { count = 0; yManual = nil }
        #if os(macOS)
        .onAppear { installScrollMonitor() }
        .onDisappear { if let m = box.monitor { NSEvent.removeMonitor(m); box.monitor = nil } }
        #endif
    }

    private var hint: String {
        #if os(macOS)
        "Ziehen verschiebt · Scrollen oder Preisachse ziehen zoomt · Doppelklick setzt zurück"
        #else
        "Ziehen verschiebt · Pinch zoomt · Doppeltipp setzt zurück"
        #endif
    }

    private func iconButton(_ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 11.5, weight: .medium))
                .frame(width: 28, height: 28).background(Circle().fill(Color.black.opacity(0.05)))
        }
        .buttonStyle(.soft)
    }

    private func ohlc(_ b: CBar) -> some View {
        HStack(spacing: 8) {
            Text(timeText(b.t)).foregroundStyle(MT.muted)
            Text("O \(Fmt.num(b.o, 2))")
            Text("H \(Fmt.num(b.h, 2))")
            Text("L \(Fmt.num(b.l, 2))")
            Text("C \(Fmt.num(b.c, 2))").fontWeight(.semibold).foregroundStyle(b.c >= b.o ? MT.pos : MT.neg)
        }
        .font(.system(size: 11, weight: .medium)).monospacedDigit().lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func yDomain(_ vis: [CBar]) -> ClosedRange<Double> {
        var lo = vis.map(\.l).min() ?? (lines.map(\.value).min() ?? 0)
        var hi = vis.map(\.h).max() ?? (lines.map(\.value).max() ?? 1)
        let reach = max(hi - lo, 1) * linesReach
        for l in lines where l.value > lo - reach && l.value < hi + reach {
            lo = min(lo, l.value); hi = max(hi, l.value)
        }
        let pad = max((hi - lo) * 0.08, 1)
        return (lo - pad)...(hi + pad)
    }

    private var chart: some View {
        let b = bars
        let w = window
        let s = w.0, c = w.1
        let vis = b.filter { Double($0.id) >= s - 1 && Double($0.id) <= s + c + 1 }
        let dom = yManual ?? yDomain(vis)
        let bodyW = max(min(Double(box.plotWidth) / max(c, 1) * 0.68, 14), 1.2)
        let shown = lines.filter { dom.contains($0.value) }
        return Chart {
            if let sh = shade {
                RectangleMark(xStart: .value("a", Double(sh.0)), xEnd: .value("b", Double(sh.1)))
                    .foregroundStyle(sh.2.opacity(0.06))
            }
            ForEach(vis) { k in
                RuleMark(x: .value("i", Double(k.id)), yStart: .value("L", k.l), yEnd: .value("H", k.h))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .foregroundStyle(k.c >= k.o ? MT.pos : MT.neg)
                RectangleMark(x: .value("i", Double(k.id)), yStart: .value("O", min(k.o, k.c)), yEnd: .value("C", max(k.o, k.c) + 0.0001), width: .fixed(bodyW))
                    .foregroundStyle(k.c >= k.o ? MT.pos : MT.neg)
            }
            ForEach(shown) { l in
                RuleMark(y: .value(l.name, l.value))
                    .lineStyle(StrokeStyle(lineWidth: l.width, dash: l.dash))
                    .foregroundStyle(l.color)
                    .annotation(position: .top, alignment: .trailing, spacing: 1) {
                        if l.label {
                            Text("\(l.name) \(Fmt.num(l.value, 2))").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(l.color)
                        }
                    }
            }
            ForEach(markers) { m in
                PointMark(x: .value("i", Double(m.index)), y: .value("Preis", m.price))
                    .symbol(m.entry ? BasicChartSymbolShape.triangle : BasicChartSymbolShape.circle)
                    .symbolSize(m.entry ? 90 : 70).foregroundStyle(m.color)
            }
            if let h = hover, b.indices.contains(h) {
                RuleMark(x: .value("i", Double(h))).foregroundStyle(MT.ink.opacity(0.25)).lineStyle(StrokeStyle(lineWidth: 1))
                RuleMark(y: .value("Kurs", b[h].c)).foregroundStyle(MT.ink.opacity(0.25)).lineStyle(StrokeStyle(lineWidth: 1))
            }
        }
        .chartXScale(domain: (s - 0.5)...(s + c + 0.5))
        .chartYScale(domain: dom)
        .chartPlotStyle { $0.clipped() }
        .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine().foregroundStyle(MT.line); AxisValueLabel() } }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 7)) { v in
                AxisGridLine().foregroundStyle(MT.line)
                AxisValueLabel {
                    if let d = v.as(Double.self), b.indices.contains(Int(d.rounded())) {
                        Text(timeText(b[Int(d.rounded())].t))
                    }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                let plot = proxy.plotFrame.map { geo[$0] } ?? CGRect(origin: .zero, size: geo.size)
                let _ = (box.plotWidth = plot.width)
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 2)
                                .onChanged { g in
                                    if dragBase == nil { pin(); dragBase = (start, yManual) }
                                    guard let base = dragBase else { return }
                                    start = base.0 - Double(g.translation.width) / Double(max(plot.width, 1)) * count
                                    if let yb = base.1 {
                                        let shift = Double(g.translation.height) / Double(max(plot.height, 1)) * (yb.upperBound - yb.lowerBound)
                                        yManual = (yb.lowerBound + shift)...(yb.upperBound + shift)
                                    }
                                }
                                .onEnded { _ in dragBase = nil }
                        )
                        .simultaneousGesture(
                            MagnifyGesture()
                                .onChanged { g in
                                    if pinchBase == nil { pinchBase = window.1 }
                                    let target = (pinchBase ?? c) / Double(g.magnification)
                                    zoom(by: target / window.1, anchor: Double((g.startLocation.x - plot.minX) / max(plot.width, 1)))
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
                                if let v = proxy.value(atX: x, as: Double.self) {
                                    let i = Int(v.rounded())
                                    hover = b.indices.contains(i) ? i : nil
                                }
                            case .ended:
                                box.hoverFraction = nil
                                hover = nil
                            }
                        }
                        #endif
                    // Preisachse ziehen = senkrecht zoomen.
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .frame(width: max(geo.size.width - plot.maxX, 30), height: plot.height)
                        #if os(macOS)
                        .onHover { inside in if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() } }
                        #endif
                        .gesture(
                            DragGesture(minimumDistance: 1)
                                .onChanged { g in
                                    if yBase == nil { yBase = dom }
                                    guard let yb = yBase else { return }
                                    let f = exp(Double(g.translation.height) * 0.006)
                                    let mid = (yb.lowerBound + yb.upperBound) / 2, half = (yb.upperBound - yb.lowerBound) / 2 * f
                                    yManual = (mid - half)...(mid + half)
                                }
                                .onEnded { _ in yBase = nil }
                        )
                        .onTapGesture(count: 2) { withAnimation(.smooth(duration: 0.2)) { yManual = nil } }
                        .offset(x: plot.maxX, y: plot.minY)
                }
            }
        }
        .overlay {
            if b.isEmpty { Text(empty).font(.system(size: 13)).foregroundStyle(MT.muted) }
        }
    }

    #if os(macOS)
    /// Scrollrad/Trackpad: hoch/runter = zoomen, seitlich = verschieben.
    private func installScrollMonitor() {
        guard box.monitor == nil else { return }
        let bx = box
        box.monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
            guard let frac = bx.hoverFraction else { return e }
            let dx = e.scrollingDeltaX, dy = e.scrollingDeltaY
            let precise = e.hasPreciseScrollingDeltas
            pin()
            if abs(dx) > abs(dy) {
                start -= Double(dx) / Double(max(bx.plotWidth, 1)) * count * (precise ? 1 : 8)
            } else if dy != 0 {
                zoom(by: exp(-Double(dy) * (precise ? 0.006 : 0.06)), anchor: frac)
            }
            return nil
        }
    }
    #endif
}
