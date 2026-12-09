import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
typealias PlatformImage = NSImage
#else
import UIKit
typealias PlatformImage = UIImage
#endif

/// Seite „Journal“: Tagesplan (mit Levels aus Mood), Trades mit Review, Strategien.
struct JournalPage: View {
    @Environment(JournalStore.self) private var journal
    @AppStorage("journalTab") private var tab = "Plan"

    var body: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            PageTitle(title: "Journal", sub: subtitle)
            HStack {
                PillMenu(options: [("Plan", "Plan"), ("Trades", "Trades"), ("Strategien", "Strategien")], selection: $tab).fixedSize()
                Spacer()
                if let e = journal.error { Text(e).font(.system(size: 12)).foregroundStyle(MT.neg).lineLimit(2) }
            }
            if journal.folder == nil {
                FolderMissingCard()
            } else {
                switch tab {
                case "Trades": TradesView()
                case "Strategien": StrategiesView()
                default: PlanView()
                }
            }
        }
        .task {
            while !Task.isCancelled {
                await journal.load()
                let s = Pref.refreshSeconds
                try? await Task.sleep(for: .seconds(max(s, 30)))
            }
        }
    }

    private var subtitle: String {
        guard journal.folder != nil else { return "Kein Journal-Ordner gewählt" }
        return "Ordner „\(journal.folderName)“ · \(journal.trades.count) Trades vom ATAS-Indikator · \(Fmt.ago(journal.loaded))"
    }
}

private struct FolderMissingCard: View {
    @Environment(JournalStore.self) private var journal
    @State private var picking = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "Journal-Ordner verbinden")
            Text("Wähle den iCloud-Ordner, in den der ATAS-Indikator schreibt (iCloud Drive → 03 Ressources → Trading Journal).")
                .font(.system(size: 13)).foregroundStyle(MT.muted)
            Button("Ordner wählen") { picking = true }.buttonStyle(.borderedProminent).tint(MT.ink)
        }
        .card()
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { r in
            if case let .success(url) = r { journal.choose(url) }
        }
    }
}

// MARK: - Bausteine

/// Feld mit Titel und mehrzeiligem Text.
struct JField: View {
    var title: String
    @Binding var text: String
    var minHeight: CGFloat = 60
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 11.5, weight: .medium)).foregroundStyle(MT.muted)
            TextEditor(text: $text)
                .font(.system(size: 13.5))
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(minHeight: minHeight)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.035)))
        }
    }
}

/// Auswahl-Chips (einzeln oder mehrfach).
struct Chips: View {
    var options: [String]
    var selected: Set<String>
    var tint: Color = MT.ink
    var toggle: (String) -> Void
    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(options, id: \.self) { o in
                let on = selected.contains(o)
                Button { withAnimation(.snappy(duration: 0.2)) { toggle(o) } } label: {
                    Text(o).font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(Capsule().fill(on ? tint : Color.black.opacity(0.05)))
                        .foregroundStyle(on ? Color.white : MT.ink)
                }
                .buttonStyle(.soft)
            }
        }
    }
}

/// Einfacher Zeilenumbruch-Layout für Chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 600
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += row + spacing; row = 0 }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            row = max(row, size.height)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + row)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += row + spacing; row = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            row = max(row, size.height)
        }
    }
}

/// Bild aus dem Journal-Ordner (lädt im Hintergrund).
struct JournalImage: View {
    var url: URL?
    var height: CGFloat = 220
    @State private var image: PlatformImage?
    @State private var full = false

    var body: some View {
        Group {
            if let image {
                #if os(macOS)
                Image(nsImage: image).resizable().scaledToFit()
                #else
                Image(uiImage: image).resizable().scaledToFit()
                #endif
            } else {
                RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.04))
                    .overlay { Image(systemName: "photo").foregroundStyle(MT.muted) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: height)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .contentShape(Rectangle())
        .onTapGesture { if image != nil { full = true } }
        .task(id: url) { image = await Self.load(url) }
        .sheet(isPresented: $full) {
            VStack {
                if let image {
                    #if os(macOS)
                    Image(nsImage: image).resizable().scaledToFit()
                    #else
                    Image(uiImage: image).resizable().scaledToFit()
                    #endif
                }
                Button("Schließen") { full = false }.padding(.bottom, 12)
            }
            #if os(macOS)
            .frame(minWidth: 1100, minHeight: 700)
            #endif
        }
    }

    @concurrent nonisolated static func load(_ url: URL?) async -> PlatformImage? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return PlatformImage(data: data)
    }
}

/// Speichert ein Dokument verzögert (0,8 s nach der letzten Änderung).
struct Debounce {
    static let delay: Duration = .milliseconds(800)
}

extension Dictionary where Key == String, Value == Any {
    func str(_ k: String) -> String { self[k] as? String ?? "" }
    func strs(_ k: String) -> [String] { self[k] as? [String] ?? [] }
}

// MARK: - Plan

private struct PlanView: View {
    @Environment(JournalStore.self) private var journal
    @Environment(MakroStore.self) private var store
    @State private var date = JournalStore.nyDate()
    @State private var doc: JournalStore.Doc = [:]
    @State private var rev = 0
    @State private var loadedFor = ""

    var body: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            dayBar
            #if os(macOS)
            HStack(alignment: .top, spacing: MT.gap) {
                VStack(spacing: MT.gap) { biasCard; scenariosCard; focusCard }.frame(maxWidth: .infinity)
                VStack(spacing: MT.gap) { moodCard; levelsCard; reviewCard }.frame(maxWidth: .infinity)
            }
            #else
            moodCard; biasCard; levelsCard; scenariosCard; focusCard; reviewCard
            #endif
        }
        .onAppear { reload() }
        .onChange(of: date) { reload() }
        .onChange(of: journal.loaded) { if rev == 0 { reload() } }
        .task(id: rev) {
            guard rev > 0 else { return }
            try? await Task.sleep(for: Debounce.delay)
            guard !Task.isCancelled else { return }
            journal.saveDay(date, doc)
        }
    }

    private func reload() {
        guard loadedFor != date || rev == 0 else { return }
        doc = journal.days[date] ?? ["bias": "", "scenarios": [["if": "", "then": ""]], "levels": [Any](), "images": [String]()]
        loadedFor = date
    }

    private func set(_ k: String, _ v: Any) { doc[k] = v; rev += 1 }
    private func text(_ k: String) -> Binding<String> {
        Binding(get: { doc.str(k) }, set: { set(k, $0) })
    }

    private var dayBar: some View {
        HStack(spacing: 10) {
            CircleIcon("chevron.left") { shift(-1) }
            Text(dayLabel).font(.system(size: 15, weight: .semibold)).frame(minWidth: 150)
            CircleIcon("chevron.right") { shift(1) }
            if date != JournalStore.nyDate() {
                Button("Heute") { date = JournalStore.nyDate() }.buttonStyle(.soft).font(.system(size: 12.5, weight: .medium))
            }
            Spacer()
            Text(journal.days[date] == nil && rev == 0 ? "noch kein Plan" : "wird automatisch gespeichert")
                .font(.system(size: 11.5)).foregroundStyle(MT.muted)
        }
    }

    private var dayLabel: String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: date) else { return date }
        let o = DateFormatter(); o.locale = Locale(identifier: "de_DE"); o.dateFormat = "EEEE, d. MMMM"
        return o.string(from: d)
    }

    private func shift(_ n: Int) {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: date), let n2 = Calendar.current.date(byAdding: .day, value: n, to: d) else { return }
        rev = 0
        date = f.string(from: n2)
    }

    private var biasCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Bias")
            PillMenu(options: [("long", "Long"), ("neutral", "Neutral"), ("short", "Short")],
                     selection: Binding(get: { doc.str("bias") }, set: { set("bias", $0) })).fixedSize()
            JField(title: "Warum? (Daily, H1, Kontext)", text: text("biasWhy"), minHeight: 110)
            JField(title: "Invalidierung", text: text("invalidation"), minHeight: 44)
            HStack {
                Text("Danach Flip zu").font(.system(size: 11.5, weight: .medium)).foregroundStyle(MT.muted)
                PillMenu(options: [("long", "Long"), ("neutral", "Neutral"), ("short", "Short")],
                         selection: Binding(get: { doc.str("flip") }, set: { set("flip", $0) })).fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var scenarios: [[String: String]] {
        (doc["scenarios"] as? [[String: Any]] ?? []).map { ["if": $0["if"] as? String ?? "", "then": $0["then"] as? String ?? ""] }
    }

    private var scenariosCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                CardHeader(title: "Szenarien")
                Button { set("scenarios", scenarios + [["if": "", "then": ""]]) } label: { Image(systemName: "plus") }.buttonStyle(.soft)
            }
            ForEach(scenarios.indices, id: \.self) { i in
                HStack(alignment: .top, spacing: 8) {
                    Text("Wenn").font(.system(size: 11.5, weight: .medium)).foregroundStyle(MT.muted).frame(width: 38, alignment: .leading).padding(.top, 8)
                    plainField("z. B. 27.613 hält", scenarios[i]["if"] ?? "") { v in var s = scenarios; s[i]["if"] = v; set("scenarios", s) }
                    Text("dann").font(.system(size: 11.5, weight: .medium)).foregroundStyle(MT.muted).padding(.top, 8)
                    plainField("Short bis …", scenarios[i]["then"] ?? "") { v in var s = scenarios; s[i]["then"] = v; set("scenarios", s) }
                    Button { var s = scenarios; s.remove(at: i); set("scenarios", s) } label: {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(MT.muted)
                    }
                    .buttonStyle(.soft).padding(.top, 8)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func plainField(_ prompt: String, _ value: String, _ onSet: @escaping (String) -> Void) -> some View {
        TextField(prompt, text: Binding(get: { value }, set: onSet), axis: .vertical)
            .textFieldStyle(.plain).font(.system(size: 13.5))
            .padding(8).background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.035)))
    }

    private var focusCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Plan & Fokus")
            JField(title: "Plan (News, Zeiten, was ich heute will)", text: text("plan"), minHeight: 70)
            JField(title: "Fokus / Regeln für heute", text: text("focus"), minHeight: 70)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // Mood-Kontext: Bias, Risk Tone, Gamma-Levels, Termine – mit einem Klick in die Levels.
    private var moodLevels: [(String, Double)] {
        guard let g = store.currentGamma else { return [] }
        var l: [(String, Double)] = []
        if let zg = g.zeroGamma { l.append(("Zero Gamma", zg)) }
        l.append(("Call Wall", g.callWall))
        l.append(("Put Wall", g.putWall))
        if let v = g.majorPos { l.append(("Major +", v)) }
        if let v = g.majorNeg { l.append(("Major −", v)) }
        if let m = g.move1 { l.append(("1T +", g.spot + m)); l.append(("1T −", g.spot - m)) }
        return l
    }

    private var moodCard: some View {
        let b = store.bias[store.instrument]
        let events = store.events(in: .today, minStars: 3)
        return VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "Mood · \(store.instrument.rawValue)", dark: true)
            HStack(spacing: 18) {
                stat("Makro-Bias", b.map { "\($0.label) \(Fmt.signed(Double($0.total)))" } ?? "–")
                stat("Risk Tone", "\(Fmt.signed(Double(store.risk.value)))")
                stat("Termine ★★★", events.isEmpty ? "keine" : "\(events.count)")
            }
            ForEach(events.prefix(3)) { e in
                Text("\(Fmt.time(e.date))  \(e.name)").font(.system(size: 12)).foregroundStyle(MT.darkMuted).lineLimit(1)
            }
            if !moodLevels.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(moodLevels.indices, id: \.self) { i in
                        Text("\(moodLevels[i].0) \(Fmt.num(moodLevels[i].1))").font(.system(size: 11.5, weight: .medium))
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(Capsule().fill(Color.white.opacity(0.1))).foregroundStyle(.white)
                    }
                }
                Button {
                    var lv = levels.filter { $0["source"] as? String != "mood" }
                    lv += moodLevels.map { ["label": $0.0, "price": ($0.1 * 4).rounded() / 4, "source": "mood"] as [String: Any] }
                    set("levels", lv)
                    if doc.str("bias").isEmpty, let b { set("bias", b.label.lowercased()) }
                } label: {
                    Label("In den Plan übernehmen", systemImage: "arrow.down.doc")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Capsule().fill(MT.lime)).foregroundStyle(MT.dark)
                }
                .buttonStyle(.soft)
            } else {
                Text(store.gammaError ?? "Gamma-Levels laden …").font(.system(size: 12)).foregroundStyle(MT.darkMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(.dark)
    }

    private func stat(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(t).font(.system(size: 11)).foregroundStyle(MT.darkMuted)
            Text(v).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
        }
    }

    private var levels: [[String: Any]] { doc["levels"] as? [[String: Any]] ?? [] }

    private var levelsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                CardHeader(title: "Levels")
                Button { set("levels", levels + [["label": "", "price": 0.0]]) } label: { Image(systemName: "plus") }.buttonStyle(.soft)
            }
            if levels.isEmpty {
                Text("Noch keine Levels. Oben „In den Plan übernehmen“ oder eigene mit + anlegen.")
                    .font(.system(size: 12.5)).foregroundStyle(MT.muted)
            }
            ForEach(levels.indices, id: \.self) { i in
                HStack(spacing: 8) {
                    plainField("Name", levels[i]["label"] as? String ?? "") { v in var l = levels; l[i]["label"] = v; set("levels", l) }
                    TextField("Preis", value: Binding(get: { (levels[i]["price"] as? NSNumber)?.doubleValue ?? 0 },
                                                       set: { v in var l = levels; l[i]["price"] = v; set("levels", l) }),
                              format: .number.precision(.fractionLength(0...2)))
                        .textFieldStyle(.plain).font(.system(size: 13.5, weight: .medium)).monospacedDigit()
                        .frame(width: 100)
                        .padding(8).background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.035)))
                    if levels[i]["source"] as? String == "mood" {
                        Image(systemName: "sparkle").font(.system(size: 10)).foregroundStyle(MT.muted).help("aus Mood")
                    }
                    Button { var l = levels; l.remove(at: i); set("levels", l) } label: {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(MT.muted)
                    }
                    .buttonStyle(.soft)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var reviewCard: some View {
        let today = journal.trades.filter { $0.dateNy == date }
        let net = today.map(\.netUsd).reduce(0, +)
        return VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Nach der Session")
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Trades").font(.system(size: 11)).foregroundStyle(MT.muted)
                    Text("\(today.count)\(journal.maxTradesPerDay.map { " / \($0)" } ?? "")").font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(journal.maxTradesPerDay.map { today.count > $0 } == true ? MT.neg : MT.ink)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Netto").font(.system(size: 11)).foregroundStyle(MT.muted)
                    Text("\(Fmt.signed(net, 2)) $").font(.system(size: 17, weight: .semibold)).foregroundStyle(net < 0 ? MT.neg : MT.pos)
                }
                Spacer()
            }
            HStack {
                Text("Plan befolgt").font(.system(size: 11.5, weight: .medium)).foregroundStyle(MT.muted)
                PillMenu(options: [("ja", "Ja"), ("teilweise", "Teilweise"), ("nein", "Nein")],
                         selection: Binding(get: { doc.str("followed") }, set: { set("followed", $0) })).fixedSize()
            }
            HStack {
                Text("Bias war").font(.system(size: 11.5, weight: .medium)).foregroundStyle(MT.muted)
                PillMenu(options: [("richtig", "Richtig"), ("falsch", "Falsch")],
                         selection: Binding(get: { doc.str("biasResult") }, set: { set("biasResult", $0) })).fixedSize()
            }
            JField(title: "Review", text: text("review"), minHeight: 90)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

struct CircleIcon: View {
    var name: String
    var action: () -> Void
    init(_ name: String, action: @escaping () -> Void) { self.name = name; self.action = action }
    var body: some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 11.5, weight: .semibold))
                .frame(width: 28, height: 28).background(Circle().fill(Color.black.opacity(0.05)))
        }
        .buttonStyle(.soft)
    }
}

// MARK: - Trades

private struct TradesView: View {
    @Environment(JournalStore.self) private var journal
    @State private var selected: String?

    var body: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            StatsStrip()
            #if os(macOS)
            HStack(alignment: .top, spacing: MT.gap) {
                list.frame(width: 460)
                if let id = selected ?? journal.trades.first?.id, let t = journal.trades.first(where: { $0.id == id }) {
                    TradeDetail(trade: t).id(t.id)
                } else {
                    Text("Noch keine Trades. Der ATAS-Indikator legt sie automatisch an.")
                        .font(.system(size: 13)).foregroundStyle(MT.muted).frame(maxWidth: .infinity).card()
                }
            }
            #else
            list
            #endif
        }
        #if os(iOS)
        .sheet(item: Binding(get: { selected.map { SelectedId(id: $0) } }, set: { selected = $0?.id })) { s in
            if let t = journal.trades.first(where: { $0.id == s.id }) {
                ScrollView { TradeDetail(trade: t).padding(16) }.background(AppBackground())
            }
        }
        #endif
    }

    struct SelectedId: Identifiable { var id: String }

    private var list: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            ForEach(journal.tradesByDay.prefix(30)) { group in
                VStack(alignment: .leading, spacing: 4) {
                    dayHeader(group.day, group.trades)
                    ForEach(group.trades) { t in row(t) }
                }
                .card()
            }
        }
    }

    private func dayHeader(_ day: String, _ trades: [JournalStore.Trade]) -> some View {
        let net = trades.map(\.netUsd).reduce(0, +)
        let wins = trades.filter { $0.netUsd > 0 }.count
        let tooMany = journal.maxTradesPerDay.map { trades.count > $0 } ?? false
        let limitHit = journal.dailyLossLimit.map { net <= -$0 } ?? false
        return HStack(spacing: 8) {
            Text(day).font(.system(size: 14, weight: .semibold))
            if tooMany { tag("zu viele Trades") }
            if limitHit { tag("Verlustlimit") }
            Spacer()
            Text("\(trades.count) · \(wins * 100 / max(trades.count, 1)) %").font(.system(size: 12)).foregroundStyle(MT.muted)
            Text("\(Fmt.signed(net, 0)) $").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(net < 0 ? MT.neg : MT.pos)
        }
        .padding(.bottom, 4)
    }

    private func tag(_ t: String) -> some View {
        Text(t).font(.system(size: 10.5, weight: .semibold)).padding(.horizontal, 7).padding(.vertical, 3)
            .background(Capsule().fill(MT.neg.opacity(0.12))).foregroundStyle(MT.neg)
    }

    private func row(_ t: JournalStore.Trade) -> some View {
        let note = journal.notes[t.id] ?? [:]
        let isSel = (selected ?? journal.trades.first?.id) == t.id
        return Button { selected = t.id } label: {
            HStack(spacing: 10) {
                Text(String(t.timeNy.prefix(5))).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(MT.muted)
                Text(t.long ? "Long" : "Short").font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill((t.long ? MT.pos : MT.neg).opacity(0.12)))
                    .foregroundStyle(t.long ? MT.pos : MT.neg)
                Text(note.str("setup").isEmpty ? "ohne Review" : note.str("setup"))
                    .font(.system(size: 12.5)).foregroundStyle(note.str("setup").isEmpty ? MT.muted : MT.ink).lineLimit(1)
                if !note.str("grade").isEmpty {
                    Text(note.str("grade")).font(.system(size: 11, weight: .bold)).frame(width: 20, height: 20)
                        .background(Circle().fill(Color.black.opacity(0.06)))
                }
                Spacer()
                Text("\(Fmt.signed(t.points, 2)) P").font(.system(size: 12)).monospacedDigit().foregroundStyle(MT.muted)
                Text("\(Fmt.signed(t.netUsd, 0)) $").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(t.netUsd < 0 ? MT.neg : MT.pos).frame(width: 64, alignment: .trailing)
            }
            .padding(.vertical, 7).padding(.horizontal, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(isSel ? Color.black.opacity(0.05) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.soft)
    }
}

/// Kennzahlen über alle Trades im Ordner, plus Netto je Setup.
private struct StatsStrip: View {
    @Environment(JournalStore.self) private var journal
    var body: some View {
        let t = journal.trades
        let net = t.map(\.netUsd).reduce(0, +)
        let wins = t.filter { $0.netUsd > 0 }
        let losses = t.filter { $0.netUsd < 0 }
        let avgWin = wins.isEmpty ? 0 : wins.map(\.netUsd).reduce(0, +) / Double(wins.count)
        let avgLoss = losses.isEmpty ? 0 : losses.map(\.netUsd).reduce(0, +) / Double(losses.count)
        let reviewed = t.filter { !(journal.notes[$0.id]?.str("setup").isEmpty ?? true) }.count
        var bySetup: [String: Double] = [:]
        for x in t { bySetup[journal.notes[x.id]?.str("setup") ?? "", default: 0] += x.netUsd }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 28) {
                kpi("Netto", "\(Fmt.signed(net, 0)) $", net < 0 ? MT.neg : MT.pos)
                kpi("Trades", "\(t.count)", MT.ink)
                kpi("Trefferquote", "\(wins.count * 100 / max(t.count, 1)) %", MT.ink)
                kpi("Ø Gewinn / Verlust", "\(Fmt.num(avgWin)) / \(Fmt.num(abs(avgLoss))) $", MT.ink)
                kpi("Reviewt", "\(reviewed) / \(t.count)", reviewed < t.count ? MT.amber : MT.pos)
                Spacer()
            }
            if bySetup.count > 1 {
                FlowLayout(spacing: 6) {
                    let rows = bySetup.sorted { $0.value > $1.value }
                    ForEach(rows.indices, id: \.self) { i in
                        let k = rows[i].key, v = rows[i].value
                        Text("\(k.isEmpty ? "ohne Setup" : k) \(Fmt.signed(v, 0)) $").font(.system(size: 11.5, weight: .medium))
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(Capsule().fill((v < 0 ? MT.neg : MT.pos).opacity(0.1)))
                            .foregroundStyle(v < 0 ? MT.neg : MT.pos)
                    }
                }
            }
        }
        .card()
    }

    private func kpi(_ t: String, _ v: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(t).font(.system(size: 11)).foregroundStyle(MT.muted)
            Text(v).font(.system(size: 18, weight: .semibold)).foregroundStyle(c).monospacedDigit()
        }
    }
}

private struct TradeDetail: View {
    @Environment(JournalStore.self) private var journal
    var trade: JournalStore.Trade
    @State private var doc: JournalStore.Doc = [:]
    @State private var rev = 0

    var body: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(trade.long ? "Long" : "Short") \(trade.instrument)").font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(trade.long ? MT.pos : MT.neg)
                    Text("\(trade.dateNy) · \(trade.timeNy) NY").font(.system(size: 12.5)).foregroundStyle(MT.muted)
                    Spacer()
                    Text("\(Fmt.signed(trade.netUsd, 2)) $").font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(trade.netUsd < 0 ? MT.neg : MT.pos)
                }
                FlowLayout(spacing: 16) {
                    metric("Einstieg → Ausstieg", "\(Fmt.num(trade.entry, 2)) → \(Fmt.num(trade.exit, 2))")
                    metric("Kontrakte", Fmt.num(trade.qty))
                    metric("Punkte", Fmt.signed(trade.points, 2))
                    if let r = trade.r { metric("R", Fmt.signed(r, 2)) }
                    if let v = trade.mae { metric("MAE", Fmt.num(v, 2)) }
                    if let v = trade.mfe { metric("MFE", Fmt.num(v, 2)) }
                    if let v = trade.minSinceOpen { metric("Min. nach Open", Fmt.num(v)) }
                    if let v = trade.vwapSide { metric("VWAP", v) }
                    if let v = trade.rangePos { metric("Tagesrange", "\(Fmt.num(v)) %") }
                }
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Einstieg").font(.system(size: 11)).foregroundStyle(MT.muted)
                        JournalImage(url: trade.shotEntry.flatMap(journal.imageURL))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Ausstieg").font(.system(size: 11)).foregroundStyle(MT.muted)
                        JournalImage(url: trade.shotExit.flatMap(journal.imageURL))
                    }
                }
            }
            .card()

            VStack(alignment: .leading, spacing: 14) {
                CardHeader(title: "Review")
                label("Setup")
                Chips(options: journal.setups, selected: [doc.str("setup")]) { o in set("setup", doc.str("setup") == o ? "" : o) }
                if !checklist.isEmpty {
                    label("Checkliste \(doc.str("setup"))")
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(checklist, id: \.self) { c in
                            let on = doc.strs("checks").contains(c)
                            Button { toggleList("checks", c) } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? MT.pos : MT.muted)
                                    Text(c).font(.system(size: 13)).foregroundStyle(MT.ink)
                                }
                            }
                            .buttonStyle(.soft)
                        }
                    }
                }
                HStack(spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        label("Nach Regeln?")
                        PillMenu(options: [("ja", "Ja"), ("nein", "Nein")], selection: binding("rule")).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        label("Note")
                        PillMenu(options: ["A", "B", "C", "D"].map { ($0, $0) }, selection: binding("grade")).fixedSize()
                    }
                }
                label("Emotion")
                Chips(options: journal.emotions, selected: [doc.str("emotion")], tint: MT.amber) { o in set("emotion", doc.str("emotion") == o ? "" : o) }
                label("Fehler")
                Chips(options: journal.mistakes, selected: Set(doc.strs("mistakes")), tint: MT.neg) { o in toggleList("mistakes", o) }
                JField(title: "These: Warum bin ich rein?", text: binding("thesis"), minHeight: 60)
                JField(title: "Lektion", text: binding("lesson"), minHeight: 60)
            }
            .card()
        }
        .onAppear { doc = journal.notes[trade.id] ?? [:] }
        .task(id: rev) {
            guard rev > 0 else { return }
            try? await Task.sleep(for: Debounce.delay)
            guard !Task.isCancelled else { return }
            journal.saveNote(trade.id, doc)
        }
    }

    private var checklist: [String] { journal.checklist(for: doc.str("setup")) }

    private func set(_ k: String, _ v: Any) { doc[k] = v; rev += 1 }
    private func binding(_ k: String) -> Binding<String> { Binding(get: { doc.str(k) }, set: { set(k, $0) }) }
    private func toggleList(_ k: String, _ v: String) {
        var l = doc.strs(k)
        if let i = l.firstIndex(of: v) { l.remove(at: i) } else { l.append(v) }
        set(k, l)
    }
    private func label(_ t: String) -> some View { Text(t).font(.system(size: 11.5, weight: .medium)).foregroundStyle(MT.muted) }
    private func metric(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.system(size: 11)).foregroundStyle(MT.muted)
            Text(v).font(.system(size: 13.5, weight: .medium)).monospacedDigit()
        }
    }
}

// MARK: - Strategien

private struct StrategiesView: View {
    @Environment(JournalStore.self) private var journal
    @State private var editing: JournalStore.Doc?

    var body: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            HStack {
                Text("Deine Setups mit Checkliste. Die Checkliste erscheint im Review jedes Trades.")
                    .font(.system(size: 12.5)).foregroundStyle(MT.muted)
                Spacer()
                Button { editing = journal.newStrategy() } label: {
                    Label("Neue Strategie", systemImage: "plus").font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Capsule().fill(MT.ink)).foregroundStyle(.white)
                }
                .buttonStyle(.soft)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: MT.gap, alignment: .top)], spacing: MT.gap) {
                ForEach(journal.strategies.indices, id: \.self) { i in
                    let s = journal.strategies[i]
                    Button { editing = s } label: { card(s) }.buttonStyle(.soft)
                }
            }
        }
        .sheet(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            if let e = editing { StrategyEditor(doc: e) }
        }
    }

    private func card(_ s: JournalStore.Doc) -> some View {
        let trades = journal.trades.filter { journal.notes[$0.id]?.str("setup") == s.str("name") }
        let net = trades.map(\.netUsd).reduce(0, +)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(s.str("name")).font(.system(size: 16, weight: .semibold))
                Spacer()
                Text(s.str("status")).font(.system(size: 11, weight: .medium)).padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(Color.black.opacity(0.05)))
            }
            if !s.str("market").isEmpty { Text(s.str("market")).font(.system(size: 12.5)).foregroundStyle(MT.muted).lineLimit(2) }
            ForEach(s.strs("checklist"), id: \.self) { c in
                Label(c, systemImage: "checkmark").font(.system(size: 12.5)).foregroundStyle(MT.ink)
            }
            Divider().padding(.vertical, 2)
            HStack {
                Text("\(trades.count) Trades").font(.system(size: 12)).foregroundStyle(MT.muted)
                Spacer()
                Text("\(Fmt.signed(net, 0)) $").font(.system(size: 13, weight: .semibold)).foregroundStyle(net < 0 ? MT.neg : MT.pos)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
        .foregroundStyle(MT.ink)
        .card()
    }
}

private struct StrategyEditor: View {
    @Environment(JournalStore.self) private var journal
    @Environment(\.dismiss) private var dismiss
    @State var doc: JournalStore.Doc
    @State private var newCheck = ""

    static let fields: [(String, String)] = [
        ("market", "Markt & Zeit"), ("context", "Kontext"), ("location", "Location"), ("trigger", "Trigger"),
        ("entry", "Einstieg"), ("stop", "Stop"), ("target", "Ziel & Breakeven"), ("risk", "Risiko"), ("noTrade", "Kein Trade wenn …"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Name", text: binding("name")).textFieldStyle(.plain).font(.system(size: 22, weight: .semibold))
                PillMenu(options: [("aktiv", "Aktiv"), ("test", "Im Test"), ("inaktiv", "Inaktiv")], selection: binding("status")).fixedSize()
                Button("Fertig") { journal.saveStrategy(doc); dismiss() }.buttonStyle(.borderedProminent).tint(MT.ink)
            }
            .padding(20)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Checkliste").font(.system(size: 11.5, weight: .medium)).foregroundStyle(MT.muted)
                    ForEach(doc.strs("checklist"), id: \.self) { c in
                        HStack {
                            Image(systemName: "checkmark").foregroundStyle(MT.pos)
                            Text(c).font(.system(size: 13.5))
                            Spacer()
                            Button { doc["checklist"] = doc.strs("checklist").filter { $0 != c } } label: {
                                Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(MT.muted)
                            }
                            .buttonStyle(.soft)
                        }
                    }
                    HStack {
                        TextField("Punkt hinzufügen", text: $newCheck).textFieldStyle(.plain)
                            .padding(8).background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.035)))
                            .onSubmit(addCheck)
                        Button("Hinzufügen", action: addCheck).disabled(newCheck.isEmpty)
                    }
                    ForEach(Self.fields.indices, id: \.self) { i in
                        JField(title: Self.fields[i].1, text: binding(Self.fields[i].0), minHeight: 64)
                    }
                    let imgs = doc.strs("images")
                    if !imgs.isEmpty {
                        Text("Beispiele").font(.system(size: 11.5, weight: .medium)).foregroundStyle(MT.muted)
                        ForEach(imgs, id: \.self) { JournalImage(url: journal.imageURL($0), height: 320) }
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 20)
            }
        }
        #if os(macOS)
        .frame(minWidth: 720, minHeight: 640)
        #endif
        .background(MT.bg)
    }

    private func binding(_ k: String) -> Binding<String> { Binding(get: { doc.str(k) }, set: { doc[k] = $0 }) }
    private func addCheck() {
        let c = newCheck.trimmingCharacters(in: .whitespaces)
        guard !c.isEmpty else { return }
        doc["checklist"] = doc.strs("checklist") + [c]
        newCheck = ""
    }
}
