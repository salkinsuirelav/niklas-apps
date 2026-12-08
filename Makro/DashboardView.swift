import SwiftUI

struct DashboardView: View {
    @Environment(MakroStore.self) private var store
    var openChart: () -> Void
    var openMacro: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            Hero()
            #if os(macOS)
            HStack(spacing: MT.gap) {
                RiskCard()
                BiasCard(action: openMacro)
                TodayCard(action: openMacro)
                GammaCard(action: openChart)
            }
            .frame(height: 300)
            HStack(alignment: .top, spacing: MT.gap) {
                EventsTableCard()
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
        }.joined(separator: " · ") + " · VIX \(Fmt.num(store.vix.price, 2))"
    }
}

// MARK: - Risk Tone

struct RiskCard: View {
    @Environment(MakroStore.self) private var store

    var body: some View {
        let r = store.risk
        VStack(alignment: .leading, spacing: 0) {
            CardHeader(title: "Risk Tone")
            Spacer(minLength: 0)
            ZStack(alignment: .bottom) {
                GaugeArc(value: Double(r.value) / 100)
                VStack(spacing: 2) {
                    Text(Fmt.signed(Double(r.value))).font(.system(size: compact ? 28 : 38, weight: .medium)).tracking(-1.2)
                    Text(r.label).font(.system(size: 12)).foregroundStyle(MT.muted)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: compact ? 90 : 130)
            Spacer(minLength: 0)
            #if os(macOS)
            HStack {
                stat("VIX", Fmt.num(r.vix, 2))
                stat("Aktien", Fmt.signed(r.equities, 1) + " %")
                stat("Gold", Fmt.signed(r.gold, 1) + " %")
                stat("Gamma", r.aboveZeroGamma ? "über ZG" : "unter ZG")
            }
            #endif
        }
        .card(.glass)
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
                    .buttonStyle(.plain)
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
    var action: () -> Void

    var body: some View {
        let list = store.todaysEvents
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
                        Text(e.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute())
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

// MARK: - Zero Gamma (dunkle Karte)

struct GammaCard: View {
    @Environment(MakroStore.self) private var store
    var action: () -> Void

    var body: some View {
        if let g = store.currentGamma {
            #if os(macOS)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    LiveLabel(text: "Live · vor 1 min")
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
                Text(Fmt.num(g.zeroGamma)).font(.system(size: 40, weight: .medium)).tracking(-1.6).padding(.top, 14)
                Text(spotText(g)).font(.system(size: 12)).foregroundStyle(MT.darkMuted).padding(.top, 4)
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(g.profile.enumerated()), id: \.offset) { _, v in
                        Capsule().fill(v >= 0 ? MT.lime : Color(red: 1, green: 0.54, blue: 0.48))
                            .frame(width: max(14, 200 * abs(v)), height: 5)
                    }
                }
                .padding(.top, 14)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Button(action: action) {
                        Text("Chart öffnen").frame(maxWidth: .infinity).padding(.vertical, 10)
                            .background(Capsule().fill(Color.white)).foregroundStyle(MT.ink)
                    }
                    Button(action: action) {
                        Text("Levels").frame(maxWidth: .infinity).padding(.vertical, 10)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .medium))
            }
            .card(.dark)
            #else
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    LiveLabel(text: "Zero Gamma \(store.instrument.rawValue) · Live")
                    Text(Fmt.num(g.zeroGamma)).font(.system(size: 34, weight: .medium)).tracking(-1.4)
                    Text(spotText(g)).font(.system(size: 11)).foregroundStyle(MT.darkMuted)
                }
                Spacer()
                Button(action: action) {
                    Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold))
                        .frame(width: 40, height: 40).background(Circle().fill(MT.lime)).foregroundStyle(MT.ink)
                }
                .buttonStyle(.plain)
            }
            .card(.dark)
            #endif
        }
    }

    private func spotText(_ g: GammaLevels) -> String {
        let diff = g.spot - g.zeroGamma
        let where_ = abs(diff) / g.spot < 0.002 ? (diff >= 0 ? "knapp darüber" : "knapp darunter") : (diff >= 0 ? "darüber" : "darunter")
        return "Spot \(Fmt.num(g.spot)) · \(where_)"
    }
}

// MARK: - Headlines (dunkle Karte)

struct HeadlinesCard: View {
    @Environment(MakroStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LiveLabel(text: "Headlines · \(store.headlines.filter { -$0.time.timeIntervalSinceNow < 3600 }.count) neu")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(store.headlines) { h in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(h.title).font(.system(size: 13, weight: .medium)).lineLimit(2)
                        Text("\(h.time.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute())) · \(h.source)")
                            .font(.system(size: 11)).foregroundStyle(MT.darkMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 11)
                    .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1) }
                }
            }
            .padding(.top, 4)
        }
        .card(.dark)
    }
}

// MARK: - Wirtschaftstermine (nur Mac)

#if os(macOS)
struct EventsTableCard: View {
    @Environment(MakroStore.self) private var store

    private var thisWeek: [EconEvent] {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        guard let week = cal.dateInterval(of: .weekOfYear, for: Date()) else { return store.events }
        return store.events.filter { week.contains($0.date) }.sorted { $0.date < $1.date }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Wirtschaftstermine").font(.system(size: 15, weight: .medium))
                if let err = store.calendarError {
                    Text("· " + err).font(.system(size: 12)).foregroundStyle(MT.neg)
                }
                Spacer()
                Text("Diese Woche").font(.system(size: 12)).foregroundStyle(MT.muted)
                    .padding(.horizontal, 14).padding(.vertical, 8).background(Capsule().fill(Color.black.opacity(0.04)))
                Label("Claude-Analyse", systemImage: "sparkle").font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 14).padding(.vertical, 8).background(Capsule().fill(MT.ink)).foregroundStyle(.white)
            }
            VStack(spacing: 0) {
                row(["Tag", "Zeit", "Termin", "Wichtigkeit", "Ist", "Prognose", "Vorher", "Wirkung \(store.instrument.rawValue)"].map {
                    AnyView(Text($0).font(.system(size: 11, weight: .medium)).foregroundStyle(MT.muted))
                })
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.035)))
                ForEach(thisWeek) { e in
                    row([
                        AnyView(Text(e.date, format: .dateTime.weekday(.abbreviated).day().month(.twoDigits).locale(Locale(identifier: "de_DE")))),
                        AnyView(Text(e.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute())),
                        AnyView(Text(e.name).lineLimit(1)),
                        AnyView(HStack(spacing: 3) {
                            ForEach(0..<3, id: \.self) { i in
                                RoundedRectangle(cornerRadius: 2).fill(i < e.importance ? MT.ink : Color.black.opacity(0.12)).frame(width: 6, height: 6)
                            }
                        }),
                        AnyView(Text(e.actual ?? "–").foregroundStyle(e.actual == nil ? MT.muted : MT.ink)),
                        AnyView(Text(e.forecast)),
                        AnyView(Text(e.previous).foregroundStyle(MT.muted)),
                        AnyView(EffectTag(effect: e.effect)),
                    ])
                    .font(.system(size: 13))
                    .padding(.vertical, 10)
                    .overlay(alignment: .bottom) { Rectangle().fill(MT.line).frame(height: 1) }
                }
            }
        }
        .card()
    }
}

/// Spaltenbreiten der Tabelle: Termin dehnt sich, Zahlen rechtsbündig.
private let columns: [(width: CGFloat?, align: Alignment)] = [
    (90, .leading), (52, .leading), (nil, .leading), (90, .leading), (70, .trailing), (80, .trailing), (70, .trailing), (110, .leading),
]

private func row(_ cells: [AnyView]) -> some View {
    HStack(spacing: 14) {
        ForEach(Array(cells.enumerated()), id: \.offset) { i, cell in
            if let w = columns[i].width {
                cell.frame(width: w, alignment: columns[i].align)
            } else {
                cell.frame(maxWidth: .infinity, alignment: columns[i].align)
            }
        }
    }
    .padding(.horizontal, 12)
}

struct EffectTag: View {
    var effect: EconEvent.Effect
    var body: some View {
        let (text, color): (String, Color) = switch effect {
        case .positive: ("positiv", MT.pos)
        case .negative: ("negativ", MT.neg)
        case .inLine: ("in line", MT.muted)
        case .open: ("offen", MT.amber)
        case .none: ("–", MT.muted)
        }
        Text(text).font(.system(size: 11.5, weight: .medium)).foregroundStyle(color)
            .padding(.horizontal, 10).padding(.vertical, 3)
            .overlay(Capsule().stroke(color, lineWidth: 1))
    }
}
#endif
