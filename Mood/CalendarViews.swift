import SwiftUI

/// Filter der Wirtschaftstermine. Beides bleibt gespeichert (@AppStorage).
struct CalendarFilterBar: View {
    @AppStorage("calMinStars") private var minStars = 2
    @AppStorage("calRange") private var range = CalRange.week.rawValue

    var body: some View {
        HStack(spacing: 8) {
            PillMenu(options: CalRange.allCases.map { ($0.rawValue, $0.rawValue) }, selection: $range)
            PillMenu(options: [(1, "★ ab 1"), (2, "★★ ab 2"), (3, "★★★ nur 3")], selection: $minStars)
        }
    }
}

/// Kleine Segment-Pillen im Stil der Kopfzeile.
struct PillMenu<V: Hashable>: View {
    var options: [(V, String)]
    @Binding var selection: V
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { i in
                let (value, label) = options[i]
                Button { withAnimation(.snappy(duration: 0.25)) { selection = value } } label: {
                    Text(label).font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background {
                            if selection == value { Capsule().fill(MT.ink).matchedGeometryEffect(id: "sel", in: ns) }
                        }
                        .foregroundStyle(selection == value ? Color.white : MT.muted)
                }
                .buttonStyle(.soft)
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.black.opacity(0.04)))
    }
}

struct Stars: View {
    var count: Int
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2).fill(i < count ? MT.ink : Color.black.opacity(0.12)).frame(width: 6, height: 6)
            }
        }
    }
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

/// Wirtschaftstermine mit Filter. Mac: Tabelle, iPhone: Liste.
struct EventsCard: View {
    @Environment(MakroStore.self) private var store
    @AppStorage("calMinStars") private var minStars = 2
    @AppStorage("calRange") private var range = CalRange.week.rawValue
    var openClaude: (() -> Void)? = nil

    private var list: [EconEvent] { store.events(in: CalRange(rawValue: range) ?? .week, minStars: minStars) }
    /// Nächster offener Termin (goldene Markierung wie im Aenigma-Board).
    private var nextId: String? { list.first { $0.actual == nil && $0.date > Date() }?.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            #if os(macOS)
            HStack(spacing: 10) {
                Text("Wirtschaftstermine").font(.system(size: 15, weight: .medium))
                if let err = store.calendarError {
                    Text("· " + err).font(.system(size: 12)).foregroundStyle(MT.neg)
                } else {
                    Text("· \(Fmt.ago(store.calendarUpdated))").font(.system(size: 12)).foregroundStyle(MT.muted)
                }
                Spacer()
                CalendarFilterBar()
                if let openClaude {
                    Button(action: openClaude) {
                        Label("Claude-Analyse", systemImage: "sparkle").font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 14).padding(.vertical, 8).background(Capsule().fill(MT.ink)).foregroundStyle(.white)
                    }
                    .buttonStyle(.soft)
                }
            }
            table
            #else
            Text("Wirtschaftstermine").font(.system(size: 15, weight: .medium))
            ScrollView(.horizontal) { CalendarFilterBar() }.scrollIndicators(.never)
            phoneList
            #endif
        }
        .card()
    }

    #if os(macOS)
    private var table: some View {
        VStack(spacing: 0) {
            row(["Tag", "Zeit", "Termin", "Wichtigkeit", "Ist", "Prognose", "Vorher", "Wirkung"].map {
                AnyView(Text($0).font(.system(size: 11, weight: .medium)).foregroundStyle(MT.muted))
            })
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.035)))
            ForEach(list) { e in
                row([
                    AnyView(Text(Fmt.day(e.date))),
                    AnyView(Text(Fmt.time(e.date)).monospacedDigit()),
                    AnyView(Text(e.name).lineLimit(1)),
                    AnyView(Stars(count: e.importance)),
                    AnyView(Text(e.actual ?? "–").foregroundStyle(e.actual == nil ? MT.muted : MT.ink)),
                    AnyView(Text(e.forecast)),
                    AnyView(Text(e.previous).foregroundStyle(MT.muted)),
                    AnyView(EffectTag(effect: e.effect)),
                ])
                .font(.system(size: 13))
                .padding(.vertical, 10)
                .opacity(e.date < Date() && e.actual == nil ? 0.6 : 1)
                .hoverRow()
                .overlay(alignment: .bottom) { Rectangle().fill(MT.line).frame(height: 1) }
                .overlay(alignment: .leading) {
                    if e.id == nextId { Capsule().fill(MT.amber).frame(width: 3).padding(.vertical, 8) }
                }
            }
            if list.isEmpty { empty }
        }
    }

    private static let columns: [(width: CGFloat?, align: Alignment)] = [
        (80, .leading), (50, .leading), (nil, .leading), (84, .leading), (76, .trailing), (80, .trailing), (76, .trailing), (90, .leading),
    ]

    private func row(_ cells: [AnyView]) -> some View {
        HStack(spacing: 14) {
            ForEach(Array(cells.enumerated()), id: \.offset) { i, cell in
                if let w = Self.columns[i].width {
                    cell.frame(width: w, alignment: Self.columns[i].align)
                } else {
                    cell.frame(maxWidth: .infinity, alignment: Self.columns[i].align)
                }
            }
        }
        .padding(.horizontal, 12)
    }
    #endif

    private var phoneList: some View {
        VStack(spacing: 0) {
            ForEach(list) { e in
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Fmt.day(e.date)).font(.system(size: 11)).foregroundStyle(MT.muted)
                        Text(Fmt.time(e.date)).font(.system(size: 13, weight: .medium)).monospacedDigit()
                    }
                    .frame(width: 52, alignment: .leading)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(e.name).font(.system(size: 13.5, weight: .medium))
                        HStack(spacing: 8) {
                            Stars(count: e.importance)
                            Text("Ist \(e.actual ?? "–") · Prog. \(e.forecast) · Vorh. \(e.previous)")
                                .font(.system(size: 11)).foregroundStyle(MT.muted)
                        }
                    }
                    Spacer(minLength: 4)
                    EffectTag(effect: e.effect)
                }
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) { Rectangle().fill(MT.line).frame(height: 1) }
            }
            if list.isEmpty { empty }
        }
    }

    private var empty: some View {
        Text(store.calendarUpdated == nil ? "Termine werden geladen …" : "Keine Termine für diesen Filter.")
            .font(.system(size: 13)).foregroundStyle(MT.muted).padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
