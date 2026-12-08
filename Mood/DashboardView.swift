import SwiftUI

struct DashboardView: View {
    @Environment(MakroStore.self) private var store
    var openChart: () -> Void
    var openMacro: () -> Void
    var openClaude: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            Hero()
            #if os(macOS)
            HStack(spacing: MT.gap) {
                RiskCard()
                BiasCard(action: openMacro)
                CotCard(action: openMacro)
                GammaCard(action: openChart)
            }
            .frame(height: 300)
            HStack(alignment: .top, spacing: MT.gap) {
                EventsCard(openClaude: openClaude)
                    .frame(maxWidth: .infinity)
                HeadlinesCard()
                    .frame(width: 330)
            }
            .frame(minHeight: 340)
            #else
            HStack(spacing: MT.gap) {
                RiskCard()
                BiasCard(action: openMacro)
            }
            .frame(height: 200)
            GammaCard(action: openChart)
            TodayCard(action: openMacro)
            HeadlinesCard()
            #endif
        }
    }
}

// MARK: - Überschrift

struct Hero: View {
    @Environment(MakroStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            #if os(macOS)
            (Text(dateText + " ").foregroundStyle(MT.faint) + Text(store.headline).foregroundStyle(MT.ink))
                .font(.system(size: 44, weight: .medium)).tracking(-1.8)
                .frame(maxWidth: 820, alignment: .leading)
            #else
            VStack(alignment: .leading, spacing: 0) {
                Text(dateText).foregroundStyle(MT.faint)
                Text(store.headline).foregroundStyle(MT.ink)
            }
            .font(.system(size: 30, weight: .medium)).tracking(-1.2)
            #endif
            Text(quoteLine).font(.system(size: 12.5)).foregroundStyle(MT.muted)
        }
        .padding(.top, 26).padding(.bottom, 8)
    }

    private var dateText: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        #if os(macOS)
        f.dateFormat = "EEEE, d. MMMM."
        #else
        f.dateFormat = "EEEE, d. MMM"
        #endif
        return f.string(from: Date())
    }

    private var quoteLine: String {
        Instrument.allCases.compactMap { sym in
            store.quotes[sym].map { "\(sym.rawValue) \(Fmt.num($0.price, 2)) \(Fmt.pct($0.change))" }
        }.joined(separator: " · ") + (store.vix.map { " · VIX \(Fmt.num($0.price, 2))" } ?? "")
            + (store.quotesError.map { " · " + $0 } ?? "")
    }
}

// MARK: - Risk Tone

struct RiskCard: View {
    @Environment(MakroStore.self) private var store
    @State private var showParts = false

    var body: some View {
        let r = store.risk
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                CardHeader(title: "Risk Tone")
                Button { withAnimation(.smooth(duration: 0.3)) { showParts.toggle() } } label: {
                    Image(systemName: showParts ? "gauge.with.needle" : "list.bullet")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 30, height: 30).background(Circle().fill(Color.white.opacity(0.7)))
                }
                .buttonStyle(.soft)
                .help(showParts ? "Tacho" : "Bausteine anzeigen")
            }
            if showParts {
                parts(r).transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else {
                gauge(r).transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .card(.glass)
    }

    /// Einzelne Bausteine mit Gewicht und Balken (wie die Listen-Ansicht im Aenigma-Board).
    private func parts(_ r: RiskTone) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                ForEach(r.parts) { p in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(p.label).font(.system(size: 11.5, weight: .medium))
                            Text("\(Int(p.weight * 100)) %").font(.system(size: 10.5)).foregroundStyle(MT.muted)
                            Spacer()
                            Text(Fmt.signed(p.value * 100)).font(.system(size: 12, weight: .medium)).foregroundStyle(p.value < 0 ? MT.neg : MT.ink)
                        }
                        GeometryReader { geo in
                            let w = geo.size.width / 2 * CGFloat(abs(p.value))
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.black.opacity(0.06))
                                Capsule().fill(p.value < 0 ? MT.neg : MT.lime).frame(width: w)
                                    .offset(x: p.value < 0 ? geo.size.width / 2 - w : geo.size.width / 2)
                            }
                        }
                        .frame(height: 4)
                        Text(p.text).font(.system(size: 10.5)).foregroundStyle(MT.muted).lineLimit(1)
                    }
                }
            }
            .padding(.top, 10)
        }
        .scrollIndicators(.never)
    }

    @ViewBuilder private func gauge(_ r: RiskTone) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 0)
            ZStack(alignment: .bottom) {
                GaugeArc(value: Double(r.value) / 100)
                    .animation(.smooth(duration: 0.8), value: r.value)
                VStack(spacing: 2) {
                    Text(Fmt.signed(Double(r.value))).font(.system(size: compact ? 28 : 38, weight: .medium)).tracking(-1.2)
                        .numeric(Double(r.value))
                    Text(r.label).font(.system(size: 12)).foregroundStyle(MT.muted)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: compact ? 90 : 130)
            Spacer(minLength: 0)
            #if os(macOS)
            HStack {
                stat("VIX", store.vix.map { Fmt.num($0.price, 2) } ?? "–")
                stat("Aktien", equities.map { Fmt.signed($0, 1) + " %" } ?? "–")
                stat("Gold", store.gold.map { Fmt.signed($0.change, 1) + " %" } ?? "–")
                stat("Gamma", gammaSide)
            }
            #endif
        }
    }

    private var equities: Double? {
        guard let es = store.quotes[.es], let nq = store.quotes[.nq] else { return nil }
        return (es.change + nq.change) / 2
    }

    private var gammaSide: String {
        guard let g = store.gamma(.es, .all, .oi), let zg = g.zeroGamma else { return "–" }
        return g.spot >= zg ? "über ZG" : "unter ZG"
    }

    private var compact: Bool {
        #if os(macOS)
        false
        #else
        true
        #endif
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 11)).foregroundStyle(MT.muted)
            Text(value).font(.system(size: 13, weight: .medium))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Halbkreis: grauer Grundbogen, Lime vom linken Ende bis zum Wert, schwarzer Marker am Wert.
struct GaugeArc: View {
    var value: Double   // −1…+1

    var body: some View {
        GeometryReader { geo in
            let w = min(geo.size.width, geo.size.height * 2)
            let lw = w * 0.09
            let t = (value + 1) / 2   // 0…1
            ZStack {
                ArcShape(from: 0, to: 1).stroke(Color.black.opacity(0.08), lineWidth: lw)
                ArcShape(from: 0, to: t).stroke(MT.lime, lineWidth: lw)
                ArcShape(from: max(0, t - 0.04), to: t).stroke(MT.ink, lineWidth: lw)
            }
            .frame(width: w - lw, height: (w - lw) / 2)
            .position(x: geo.size.width / 2, y: geo.size.height - (w - lw) / 4)
        }
    }
}

struct ArcShape: Shape {
    var from: Double
    var to: Double
    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(from, to) }
        set { from = newValue.first; to = newValue.second }
    }
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: rect.midX, y: rect.maxY)
        let r = min(rect.width / 2, rect.height)
        p.addArc(center: c, radius: r, startAngle: .degrees(180 + 180 * from), endAngle: .degrees(180 + 180 * to), clockwise: false)
        return p
    }
}

// MARK: - Makro-Bias

struct BiasCard: View {
    @Environment(MakroStore.self) private var store
    var action: () -> Void

    var body: some View {
        let b = store.currentBias
        VStack(alignment: .leading, spacing: 0) {
            #if os(macOS)
            CardHeader(title: "Makro-Bias", action: action)
            HStack(spacing: 18) {
                ForEach(Instrument.allCases) { sym in
                    Button { store.instrument = sym } label: {
                        VStack(spacing: 7) {
                            Text(sym.rawValue).font(.system(size: 12.5, weight: store.instrument == sym ? .semibold : .regular))
                                .foregroundStyle(store.instrument == sym ? MT.ink : MT.muted)
                            Rectangle().fill(store.instrument == sym ? MT.ink : .clear).frame(height: 2)
                        }
                        .fixedSize()
                    }
                    .buttonStyle(.soft)
                }
                Spacer()
            }
            .padding(.top, 14)
            .overlay(alignment: .bottom) { Rectangle().fill(MT.line).frame(height: 1) }
            #else
            CardHeader(title: "Makro-Bias \(store.instrument.rawValue)")
            #endif
            Text(Fmt.signed(Double(b.total)))
                .font(.system(size: big, weight: .medium)).tracking(-big * 0.045)
                .numeric(Double(b.total))
                .padding(.top, 18)
            Text("\(b.label) · Konfidenz \(b.confidence) %").font(.system(size: 12.5)).foregroundStyle(MT.muted)
                .padding(.top, 6)
            Spacer(minLength: 0)
            #if os(macOS)
            Divider().overlay(MT.line)
            HStack {
                stat(Fmt.signed(Double(b.week1)), "Woche 1")
                stat(Fmt.signed(Double(b.week2)), "Woche 2")
                stat(Fmt.signed(Double(b.cot)), "COT", color: b.cot < 0 ? MT.neg : MT.ink)
            }
            .padding(.top, 12)
            #endif
        }
        .card()
    }

    private var big: CGFloat {
        #if os(macOS)
        64
        #else
        46
        #endif
    }

    private func stat(_ value: String, _ label: String, color: Color = MT.ink) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 17, weight: .medium)).foregroundStyle(color)
            Text(label).font(.system(size: 11)).foregroundStyle(MT.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Heute

struct TodayCard: View {
    @Environment(MakroStore.self) private var store
    @AppStorage("calMinStars") private var minStars = 2
    var action: () -> Void

    var body: some View {
        let list = store.events(in: .today, minStars: minStars)
        VStack(alignment: .leading, spacing: 0) {
            CardHeader(title: "Heute", accent: "\(list.count) Termine", action: action)
            VStack(spacing: 0) {
                ForEach(Array(list.prefix(3).enumerated()), id: \.element.id) { i, e in
                    HStack(alignment: .top, spacing: 10) {
                        Circle().fill(e.importance >= 3 ? MT.neg : MT.amber).frame(width: 7, height: 7).padding(.top, 6)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.name).font(.system(size: 13.5, weight: .medium))
                            Text("Prognose \(e.forecast) · Vorher \(e.previous)").font(.system(size: 11)).foregroundStyle(MT.muted)
                        }
                        Spacer()
                        Text(Fmt.time(e.date)).monospacedDigit()
                            .font(.system(size: 11.5)).foregroundStyle(MT.muted)
                    }
                    .padding(.vertical, 11)
                    .overlay(alignment: .bottom) {
                        if i < min(list.count, 3) - 1 { Rectangle().fill(MT.line).frame(height: 1) }
                    }
                }
                if list.isEmpty {
                    Text("Heute keine Termine.").font(.system(size: 13)).foregroundStyle(MT.muted).padding(.vertical, 12)
                }
            }
            .padding(.top, 6)
        }
        .card(.warm)
    }
}

// MARK: - COT (Mac, statt doppelter Termine)

struct CotCard: View {
    @Environment(MakroStore.self) private var store
    var action: () -> Void

    var body: some View {
        let a = Cot.analyze(store.cot[store.instrument] ?? [])
        VStack(alignment: .leading, spacing: 0) {
            CardHeader(title: "COT · \(store.instrument.rawValue)", action: action)
            if let a {
                Text(Fmt.signed(a.current.net / 1000, 1) + " K")
                    .font(.system(size: 40, weight: .medium)).tracking(-1.6)
                    .padding(.top, 18)
                Text("Non-Commercials netto · \(Fmt.day(Cot.date(a.current.date)))").font(.system(size: 12)).foregroundStyle(MT.muted)
                    .padding(.top, 4)
                CotBars(reports: Array((store.cot[store.instrument] ?? []).suffix(26)))
                    .frame(height: 54).padding(.top, 14)
                Spacer(minLength: 0)
                HStack {
                    stat(Fmt.signed(a.change2w / 1000, 1) + " K", "2 Wochen")
                    stat("\(Int(a.index52w.rounded()))", "52W-Index")
                    stat(Fmt.signed(Double(store.currentBias.cot)), "Score", color: store.currentBias.cot < 0 ? MT.neg : MT.ink)
                }
            } else {
                Spacer()
                Text(store.cotError ?? "COT wird geladen …").font(.system(size: 13)).foregroundStyle(MT.muted)
                Spacer()
            }
        }
        .card(.warm)
    }

    private func stat(_ value: String, _ label: String, color: Color = MT.ink) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 15, weight: .medium)).foregroundStyle(color)
            Text(label).font(.system(size: 11)).foregroundStyle(MT.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Netto-Positionen als kleine Balken (positiv dunkel, negativ rot).
struct CotBars: View {
    var reports: [Cot.Report]
    var body: some View {
        GeometryReader { geo in
            let m = max(1, reports.map { abs($0.net) }.max() ?? 1)
            let w = geo.size.width / CGFloat(max(1, reports.count))
            HStack(alignment: .center, spacing: 0) {
                ForEach(reports) { r in
                    let h = CGFloat(abs(r.net) / m) * geo.size.height / 2
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        RoundedRectangle(cornerRadius: 1.5).fill(r.net >= 0 ? MT.ink : MT.neg)
                            .frame(width: max(2, w - 3), height: max(1, h))
                            .offset(y: r.net >= 0 ? -h / 2 : h / 2)
                        Spacer(minLength: 0)
                    }
                    .frame(width: w)
                }
            }
        }
    }
}

// MARK: - Zero Gamma (dunkle Karte)

struct GammaCard: View {
    @Environment(MakroStore.self) private var store
    @AppStorage(Pref.gammaMode) private var gMode = GammaCalc.Mode.all.rawValue
    @AppStorage(Pref.gammaWeight) private var gWeight = GammaCalc.Weight.oi.rawValue
    var action: () -> Void

    var body: some View {
        let g = store.gamma(store.instrument, GammaCalc.Mode(rawValue: gMode) ?? .all, GammaCalc.Weight(rawValue: gWeight) ?? .oi)
        #if os(macOS)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                LiveLabel(text: g == nil ? (store.gammaError ?? "lädt …") : "\(g?.source ?? "") · \(gMode == GammaCalc.Mode.next.rawValue ? "0DTE" : "≤45 T") · \(Fmt.ago(g?.updated))")
                Spacer()
                CardHeader(title: "", dark: true, action: action).frame(width: 40)
            }
            HStack(spacing: 6) {
                Text("Zero Gamma").font(.system(size: 15, weight: .medium))
                Text(store.instrument.rawValue).font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(MT.lime.opacity(0.15))).foregroundStyle(MT.lime)
            }
            .padding(.top, 8)
            Text(g?.zeroGamma.map { Fmt.num($0) } ?? "–").font(.system(size: 40, weight: .medium)).tracking(-1.6).padding(.top, 14)
                .numeric(g?.zeroGamma ?? 0)
            Text(g.map(spotText) ?? " ").font(.system(size: 12)).foregroundStyle(MT.darkMuted).padding(.top, 4)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array((g?.profile ?? []).enumerated()), id: \.offset) { _, v in
                    Capsule().fill(v >= 0 ? MT.lime : Color(red: 1, green: 0.54, blue: 0.48))
                        .frame(width: max(14, 200 * abs(v)), height: 5)
                }
            }
            .padding(.top, 14)
            Spacer(minLength: 0)
            if let g {
                HStack {
                    level("Call Wall", g.callWall)
                    level("Put Wall", g.putWall)
                }
                .padding(.bottom, 12)
            }
            Button(action: action) {
                Text("Chart öffnen").frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(Capsule().fill(Color.white)).foregroundStyle(MT.ink)
            }
            .buttonStyle(.soft)
            .font(.system(size: 12.5, weight: .medium))
        }
        .card(.dark)
        #else
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                LiveLabel(text: "Zero Gamma \(store.instrument.rawValue) · \(g == nil ? (store.gammaError ?? "lädt …") : Fmt.ago(g?.updated))")
                Text(g?.zeroGamma.map { Fmt.num($0) } ?? "–").font(.system(size: 34, weight: .medium)).tracking(-1.4)
                Text(g.map(spotText) ?? " ").font(.system(size: 11)).foregroundStyle(MT.darkMuted)
            }
            Spacer()
            Button(action: action) {
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold))
                    .frame(width: 40, height: 40).background(Circle().fill(MT.lime)).foregroundStyle(MT.ink)
            }
            .buttonStyle(.soft)
        }
        .card(.dark)
        #endif
    }

    private func level(_ label: String, _ v: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 11)).foregroundStyle(MT.darkMuted)
            Text(Fmt.num(v)).font(.system(size: 14, weight: .medium))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func spotText(_ g: GammaLevels) -> String {
        guard let zg = g.zeroGamma else { return "Spot \(Fmt.num(g.spot)) · kein Nulldurchgang" }
        let diff = g.spot - zg
        let where_ = abs(diff) / g.spot < 0.002 ? (diff >= 0 ? "knapp darüber" : "knapp darunter") : (diff >= 0 ? "darüber" : "darunter")
        return "Spot \(Fmt.num(g.spot)) · \(where_)"
    }
}

// MARK: - Headlines (dunkle Karte)

struct HeadlinesCard: View {
    @Environment(MakroStore.self) private var store
    @Environment(\.openURL) private var openURL
    var limit = 6

    var body: some View {
        let list = Array(store.currentHeadlines.prefix(limit))
        VStack(alignment: .leading, spacing: 0) {
            LiveLabel(text: store.newsError ?? "Headlines · \(store.currentHeadlines.filter { -$0.time.timeIntervalSinceNow < 3600 }.count) neu in 1 h")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(list) { h in
                    Button { if let u = URL(string: h.link) { openURL(u) } } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(h.title).font(.system(size: 13, weight: .medium)).lineLimit(2).multilineTextAlignment(.leading)
                            Text("\(Fmt.time(h.time)) · \(h.source)\(h.direct ? "" : " · Makro")")
                                .font(.system(size: 11)).foregroundStyle(MT.darkMuted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.soft)
                    .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1) }
                }
                if list.isEmpty {
                    Text("Headlines werden geladen …").font(.system(size: 13)).foregroundStyle(MT.darkMuted).padding(.vertical, 12)
                }
            }
            .padding(.top, 4)
        }
        .card(.dark)
    }
}
