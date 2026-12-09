import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
typealias PlatformImage = NSImage
#else
import UIKit
typealias PlatformImage = UIImage
#endif

/// Seite „Journal“: Dashboard, Tagesplan, Trades (Tabelle + Review), Kalender, Statistik, Strategien.
struct JournalPage: View {
    @Environment(JournalStore.self) private var journal
    @AppStorage("journalTab") private var tab = "Dashboard"
    @AppStorage("journalRange") private var range = JournalRange.all.rawValue
    @AppStorage("journalAccount") private var account = ""
    @AppStorage("journalFrom") private var from = JournalStore.nyDate()
    @AppStorage("journalTo") private var to = JournalStore.nyDate()
    @State private var pickRange = false

    private static let tabs: [(String, String)] = [
        ("Dashboard", "Dashboard"), ("Plan", "Plan"), ("Trades", "Trades"),
        ("Kalender", "Kalender"), ("Statistik", "Statistik"), ("Strategien", "Strategien"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            PageTitle(title: "Journal", sub: subtitle)
            toolbar
            if let e = journal.error { Text(e).font(.system(size: 12)).foregroundStyle(MT.neg).lineLimit(2) }
            if journal.folder == nil {
                FolderMissingCard()
            } else {
                content
            }
        }
        .environment(\.cardLift, false)
        .task {
            while !Task.isCancelled {
                await journal.load()
                try? await Task.sleep(for: .seconds(max(Pref.refreshSeconds, 30)))
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch tab {
        case "Plan": PlanView()
        case "Trades":
            if let id = journal.openTrade, let t = journal.trades.first(where: { $0.id == id }) {
                TradeDetail(trade: t).id(t.id)
            } else {
                TradesTable(trades: filtered)
            }
        case "Kalender":
            #if os(macOS)
            // Füllt das Fenster bis unten, ohne dass die Seite scrollt (Kopf, Tabs und Abstände abgezogen).
            MonthGrid(stats: stats, openDay: openDay)
                .containerRelativeFrame(.vertical, alignment: .top) { h, _ in max(h - 196, 470) }
            #else
            MonthGrid(stats: stats, compact: true, openDay: openDay)
            #endif
        case "Statistik": JournalStatistics(stats: stats, openDay: openDay)
        case "Strategien": StrategiesView()
        default: JournalDashboard(stats: stats)
        }
    }

    private func openDay(_ day: String) {
        journal.planDate = day
        withAnimation(.snappy(duration: 0.2)) { tab = "Plan" }
    }

    // MARK: Filter

    private var showsFilter: Bool { ["Dashboard", "Trades", "Kalender", "Statistik"].contains(tab) && journal.openTrade == nil }

    private var toolbar: some View {
        #if os(macOS)
        HStack(spacing: 10) {
            PillMenu(options: Self.tabs, selection: $tab).fixedSize()
            Spacer(minLength: 0)
            if showsFilter { filters }
        }
        #else
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal) { PillMenu(options: Self.tabs, selection: $tab).fixedSize() }
                .scrollIndicators(.never)
            if showsFilter { ScrollView(.horizontal) { HStack(spacing: 8) { filters } }.scrollIndicators(.never) }
        }
        #endif
    }

    @ViewBuilder private var filters: some View {
        if stats.openReviews > 0 {
            Text("\(stats.openReviews) Reviews offen")
                .font(.system(size: 11.5, weight: .semibold))
                .padding(.horizontal, 10).frame(height: 30)
                .background(Capsule().fill(MT.amber.opacity(0.22)))
                .foregroundStyle(MT.ink)
        }
        rangeMenu
        accountMenu
    }

    private func pill(_ icon: String, _ text: String, active: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold))
            Text(text).lineLimit(1)
            Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).opacity(0.5)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 12).frame(height: 30)
        .background(Capsule().fill(active ? MT.ink : Color.white.opacity(0.7)))
        .foregroundStyle(active ? Color.white : MT.ink)
    }

    private var rangeMenu: some View {
        Menu {
            ForEach(JournalRange.groups.indices, id: \.self) { g in
                ForEach(JournalRange.groups[g]) { r in
                    Button {
                        if r == .custom { pickRange = true }
                        range = r.rawValue
                    } label: {
                        if r.rawValue == range { Label(r.rawValue, systemImage: "checkmark") } else { Text(r.rawValue) }
                    }
                }
                if g < JournalRange.groups.count - 1 { Divider() }
            }
        } label: {
            pill("calendar", rangeLabel, active: range != JournalRange.all.rawValue)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .popover(isPresented: $pickRange) { customRange }
    }

    private var customRange: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Eigener Zeitraum (NY-Datum)").font(.system(size: 13, weight: .semibold))
            DatePicker("Von", selection: dayBinding($from), displayedComponents: .date)
            DatePicker("Bis", selection: dayBinding($to), displayedComponents: .date)
            Button("Fertig") { pickRange = false }.buttonStyle(.borderedProminent).tint(MT.ink)
        }
        .padding(16)
        .frame(minWidth: 260)
        .presentationCompactAdaptation(.popover)
    }

    private func dayBinding(_ s: Binding<String>) -> Binding<Date> {
        Binding(get: { JournalStats.day(s.wrappedValue) ?? Date() },
                set: { s.wrappedValue = JournalStats.dayF.string(from: $0) })
    }

    private var accountMenu: some View {
        Menu {
            Button { account = "" } label: {
                if account.isEmpty { Label("Alle Konten", systemImage: "checkmark") } else { Text("Alle Konten") }
            }
            Divider()
            ForEach(accounts, id: \.self) { a in
                Button { account = a } label: {
                    if account == a { Label(a, systemImage: "checkmark") } else { Text(a) }
                }
            }
        } label: {
            pill("person.crop.circle", account.isEmpty ? "Alle Konten" : account, active: !account.isEmpty)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }

    private var currentRange: JournalRange { JournalRange(rawValue: range) ?? .all }

    private var bounds: (String, String)? {
        let last = journal.trades.filter { account.isEmpty || $0.account == account }.map(\.dateNy).max()
        return currentRange.bounds(lastSession: last, from: from, to: to)
    }

    private var rangeLabel: String {
        guard let b = bounds, currentRange != .all else { return "Alles" }
        let a = TradesTable.dayText(b.0).0, z = TradesTable.dayText(b.1).0
        switch currentRange {
        case .today, .last, .yesterday: return "\(currentRange.rawValue) · \(a)"
        case .custom: return a == z ? a : "\(a) – \(z)"
        default: return currentRange.rawValue
        }
    }

    private var accounts: [String] {
        Array(Set(journal.trades.map(\.account).filter { !$0.isEmpty })).sorted()
    }

    private var filtered: [JournalStore.Trade] {
        let b = bounds
        return journal.trades.filter { t in
            (b.map { t.dateNy >= $0.0 && t.dateNy <= $0.1 } ?? true) && (account.isEmpty || t.account == account)
        }
    }

    private var stats: JournalStats {
        JournalStats(trades: filtered, notes: journal.notes, lossLimit: journal.dailyLossLimit, maxTrades: journal.maxTradesPerDay)
    }

    private var subtitle: String {
        guard journal.folder != nil else { return "Kein Journal-Ordner gewählt" }
        if journal.loaded == nil { return "Lädt aus iCloud … beim ersten Mal kann das etwas dauern" }
        return "\(journal.trades.count) Trades vom ATAS-Indikator · \(Fmt.ago(journal.loaded))"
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
                .scrollIndicators(.never)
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
    @State private var doc: JournalStore.Doc = [:]
    @State private var rev = 0
    @State private var loadedFor = ""
    @State private var pickImage = false

    private var date: String { journal.planDate }
    private var isToday: Bool { date == JournalStore.nyDate() }

    var body: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            dayBar
            #if os(macOS)
            HStack(alignment: .top, spacing: MT.gap) {
                VStack(spacing: MT.gap) { biasCard; scenariosCard; focusCard; imagesCard }
                    .frame(maxWidth: .infinity, alignment: .top)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: MT.gap) { moodCard; levelsCard; reviewCard }
                    .frame(maxWidth: .infinity, alignment: .top)
                    .fixedSize(horizontal: false, vertical: true)
            }
            #else
            moodCard; biasCard; levelsCard; scenariosCard; focusCard; imagesCard; reviewCard
            #endif
        }
        .onAppear { reload(force: true) }
        .onChange(of: date) { reload(force: true) }
        .onChange(of: journal.loaded) { if rev == 0 { reload(force: true) } }
        .task(id: moodKey) { fillMoodLevels() }
        .task(id: rev) {
            guard rev > 0 else { return }
            try? await Task.sleep(for: Debounce.delay)
            guard !Task.isCancelled else { return }
            journal.saveDay(date, doc)
        }
    }

    private func reload(force: Bool) {
        guard force || loadedFor != date else { return }
        doc = journal.days[date] ?? ["bias": "", "scenarios": [["if": "", "then": ""]], "levels": [Any](), "images": [String]()]
        loadedFor = date
        fillMoodLevels()
    }

    private func set(_ k: String, _ v: Any) { doc[k] = v; rev += 1 }
    private func text(_ k: String) -> Binding<String> {
        Binding(get: { doc.str(k) }, set: { set(k, $0) })
    }

    // MARK: Tag wählen

    private var dayBar: some View {
        HStack(spacing: 10) {
            CircleIcon("chevron.left") { shift(-1) }
            Text(dayLabel).font(.system(size: 15, weight: .semibold)).frame(minWidth: 150)
            CircleIcon("chevron.right") { shift(1) }
            if !isToday {
                Button("Heute") { rev = 0; journal.planDate = JournalStore.nyDate() }
                    .buttonStyle(.soft).font(.system(size: 12.5, weight: .medium))
            }
            Spacer()
            Text(journal.days[date] == nil && rev == 0 ? "noch kein Plan" : "wird automatisch gespeichert")
                .font(.system(size: 11.5)).foregroundStyle(MT.muted)
        }
    }

    private var dayLabel: String {
        guard let d = JournalStats.day(date) else { return date }
        let o = DateFormatter(); o.locale = Locale(identifier: "de_DE"); o.timeZone = TimeZone(identifier: "UTC")
        o.dateFormat = "EEEE, d. MMMM"
        return o.string(from: d)
    }

    private func shift(_ n: Int) {
        guard let d = JournalStats.day(date), let n2 = Calendar.current.date(byAdding: .day, value: n, to: d) else { return }
        rev = 0
        journal.planDate = JournalStats.dayF.string(from: n2)
    }

    // MARK: Bias, Szenarien, Fokus

    private var biasCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Bias")
            PillMenu(options: [("long", "Long"), ("neutral", "Neutral"), ("short", "Short")],
                     selection: Binding(get: { doc.str("bias") }, set: { set("bias", $0) })).fixedSize()
            JField(title: "Warum? (Daily, H1, Kontext)", text: text("biasWhy"), minHeight: 90)
            JField(title: "Invalidierung", text: text("invalidation"), minHeight: 44)
            HStack(spacing: 10) {
                Text("Danach Flip zu").font(.system(size: 11.5, weight: .medium)).foregroundStyle(MT.muted)
                PillMenu(options: [("long", "Long"), ("neutral", "Neutral"), ("short", "Short")],
                         selection: Binding(get: { doc.str("flip") }, set: { set("flip", $0) })).fixedSize()
                Spacer(minLength: 0)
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
                addButton { set("scenarios", scenarios + [["if": "", "then": ""]]) }
            }
            if scenarios.isEmpty { hint("Noch keine Szenarien. Mit + anlegen.") }
            ForEach(scenarios.indices, id: \.self) { i in
                HStack(alignment: .center, spacing: 8) {
                    label("Wenn", width: 38)
                    plainField("z. B. 27.613 hält", scenarios[i]["if"] ?? "") { v in var s = scenarios; s[i]["if"] = v; set("scenarios", s) }
                    label("dann", width: 32)
                    plainField("Long bis …", scenarios[i]["then"] ?? "") { v in var s = scenarios; s[i]["then"] = v; set("scenarios", s) }
                    removeButton { var s = scenarios; s.remove(at: i); set("scenarios", s) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var focusCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Plan & Fokus")
            JField(title: "Plan (Zeiten, was ich heute will)", text: text("plan"), minHeight: 70)
            JField(title: "Fokus / Regeln für heute", text: text("focus"), minHeight: 70)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // MARK: Bilder (liegen in screenshots/, wie in der PWA)

    private var images: [String] { doc.strs("images") }

    private var imagesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                CardHeader(title: "Bilder")
                Button { pasteImage() } label: {
                    Label("Einfügen", systemImage: "doc.on.clipboard").font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 10).frame(height: 26)
                        .background(Capsule().fill(Color.black.opacity(0.05)))
                }
                .buttonStyle(.soft)
                addButton { pickImage = true }
            }
            if images.isEmpty {
                #if os(macOS)
                hint("Chart-Screenshots mit + auswählen, hier hineinziehen oder aus der Zwischenablage einfügen.")
                #else
                hint("Chart-Screenshots mit + auswählen oder aus der Zwischenablage einfügen.")
                #endif
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 10)], spacing: 10) {
                ForEach(images, id: \.self) { n in
                    ZStack(alignment: .topTrailing) {
                        JournalImage(url: journal.imageURL(n), height: 160)
                        Button { set("images", images.filter { $0 != n }) } label: {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(MT.ink)
                                .frame(width: 22, height: 22).background(Circle().fill(Color.white.opacity(0.9)))
                        }
                        .buttonStyle(.plain).padding(6)
                        .help("Aus dem Plan entfernen (Datei bleibt im Ordner)")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .fileImporter(isPresented: $pickImage, allowedContentTypes: [.image], allowsMultipleSelection: true) { r in
            if case let .success(urls) = r { for u in urls { addFile(u) } }
        }
        .dropDestination(for: URL.self) { urls, _ in
            for u in urls { addFile(u) }
            return !urls.isEmpty
        }
    }

    private func addFile(_ u: URL) {
        let scoped = u.startAccessingSecurityScopedResource()
        defer { if scoped { u.stopAccessingSecurityScopedResource() } }
        guard let d = try? Data(contentsOf: u) else { return }
        addData(d, ext: u.pathExtension)
    }

    private func addData(_ d: Data, ext: String) {
        if let n = journal.saveImage(d, ext: ext, prefix: "Plan \(date)") { set("images", images + [n]) }
    }

    private func pasteImage() {
        #if os(macOS)
        let pb = NSPasteboard.general
        if let d = pb.data(forType: .png) { addData(d, ext: "png"); return }
        if let img = NSImage(pasteboard: pb), let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
            addData(png, ext: "png")
        }
        #else
        if let png = UIPasteboard.general.image?.pngData() { addData(png, ext: "png") }
        #endif
    }

    // MARK: Mood-Kontext (klein): Bias, Risk Tone, Termine

    private var moodCard: some View {
        let b = store.bias[store.instrument]
        let events = isToday ? store.events(in: .today, minStars: 2) : []
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Mood · \(store.instrument.rawValue)").font(.system(size: 13, weight: .medium)).foregroundStyle(MT.darkMuted)
                Spacer()
                if let g = store.currentGamma, let zg = g.zeroGamma {
                    Text(g.spot >= zg ? "über Zero Gamma" : "unter Zero Gamma")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(g.spot >= zg ? MT.lime : Color.white.opacity(0.14)))
                        .foregroundStyle(g.spot >= zg ? MT.dark : .white)
                }
            }
            HStack(alignment: .top, spacing: 22) {
                stat("Makro-Bias", b?.label ?? "–", b.map { Fmt.signed(Double($0.total)) })
                stat("Risk Tone", store.risk.label, Fmt.signed(Double(store.risk.value)))
                Spacer(minLength: 0)
            }
            if isToday {
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                if events.isEmpty {
                    Text("Heute keine Termine ★★ oder ★★★").font(.system(size: 12)).foregroundStyle(MT.darkMuted)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(events.prefix(6)) { e in
                            HStack(spacing: 8) {
                                Text(Fmt.time(e.date)).font(.system(size: 12, weight: .medium)).monospacedDigit()
                                    .foregroundStyle(.white).frame(width: 42, alignment: .leading)
                                StarRating(count: e.importance)
                                Text(e.name).font(.system(size: 12)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(.dark)
    }

    private func stat(_ t: String, _ v: String, _ sub: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(t).font(.system(size: 11)).foregroundStyle(MT.darkMuted)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(v).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                if let sub { Text(sub).font(.system(size: 11.5)).foregroundStyle(MT.darkMuted).monospacedDigit() }
            }
        }
    }

    // MARK: Levels: Mood automatisch, eigene separat

    private var levels: [[String: Any]] { doc["levels"] as? [[String: Any]] ?? [] }
    private var moodStored: [[String: Any]] { levels.filter { $0["source"] as? String == "mood" } }
    private var ownIdx: [Int] { levels.indices.filter { levels[$0]["source"] as? String != "mood" } }

    /// Aktuelle Mood-Levels (nur für heute sinnvoll), auf Viertelpunkte gerundet.
    private var moodLevels: [(String, Double)] {
        guard isToday, let g = store.currentGamma else { return [] }
        var l: [(String, Double)] = []
        if let zg = g.zeroGamma { l.append(("Zero Gamma", zg)) }
        l.append(("Call Wall", g.callWall))
        l.append(("Put Wall", g.putWall))
        if let v = g.majorPos { l.append(("Major +", v)) }
        if let v = g.majorNeg { l.append(("Major −", v)) }
        if let m = g.move1 { l.append(("Move 1T +", g.spot + m)); l.append(("Move 1T −", g.spot - m)) }
        return l.map { ($0.0, ($0.1 * 4).rounded() / 4) }
    }

    private var moodKey: String { moodLevels.map { "\($0.0)=\($0.1)" }.joined(separator: "|") + "@" + date }

    /// Trägt die Mood-Levels automatisch ein (ersetzt nur Einträge mit source = mood).
    private func fillMoodLevels() {
        let fresh = moodLevels
        guard !fresh.isEmpty, loadedFor == date else { return }
        let old = moodStored.map { "\($0["label"] as? String ?? "")=\((($0["price"] as? NSNumber)?.doubleValue ?? 0))" }
        guard old != fresh.map({ "\($0.0)=\($0.1)" }) else { return }
        let own = levels.filter { $0["source"] as? String != "mood" }
        set("levels", fresh.map { ["label": $0.0, "price": $0.1, "source": "mood"] as [String: Any] } + own)
        if doc.str("bias").isEmpty, let b = store.bias[store.instrument] { set("bias", b.label.lowercased()) }
    }

    private var levelsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Levels")
            // Mood
            VStack(alignment: .leading, spacing: 6) {
                label("Aus Mood · automatisch", width: nil)
                if moodStored.isEmpty {
                    hint(isToday ? (store.gammaError ?? "Gamma-Levels laden …") : "Für diesen Tag wurden keine Mood-Levels gespeichert.")
                } else {
                    ForEach(moodStored.indices, id: \.self) { i in
                        levelRow(moodStored[i]["label"] as? String ?? "", (moodStored[i]["price"] as? NSNumber)?.doubleValue ?? 0)
                    }
                }
            }
            Rectangle().fill(MT.line).frame(height: 1)
            // Eigene
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    label("Eigene", width: nil)
                    Spacer()
                    addButton { set("levels", levels + [["label": "", "price": 0.0]]) }
                }
                if ownIdx.isEmpty { hint("Eigene Levels (PDH, VAH, POC …) mit + hinzufügen.") }
                ForEach(ownIdx, id: \.self) { i in
                    HStack(spacing: 8) {
                        plainField("Name", levels[i]["label"] as? String ?? "") { v in var l = levels; l[i]["label"] = v; set("levels", l) }
                        TextField("Preis", value: Binding(get: { (levels[i]["price"] as? NSNumber)?.doubleValue ?? 0 },
                                                           set: { v in var l = levels; l[i]["price"] = v; set("levels", l) }),
                                  format: .number.precision(.fractionLength(0...2)))
                            .textFieldStyle(.plain).font(.system(size: 13.5, weight: .medium)).monospacedDigit()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 96)
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.035)))
                        removeButton { var l = levels; l.remove(at: i); set("levels", l) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func levelRow(_ name: String, _ price: Double) -> some View {
        let spot = isToday ? store.currentGamma?.spot : nil
        return HStack(spacing: 8) {
            Circle().fill(MT.lime).frame(width: 6, height: 6)
            Text(name).font(.system(size: 13))
            Spacer()
            if let spot {
                Text(Fmt.signed(price - spot, 0)).font(.system(size: 11.5)).foregroundStyle(MT.muted).monospacedDigit()
            }
            Text(Fmt.num(price, 2)).font(.system(size: 13.5, weight: .medium)).monospacedDigit()
                .frame(minWidth: 80, alignment: .trailing)
        }
        .padding(.vertical, 2)
    }

    // MARK: Nach der Session

    private var reviewCard: some View {
        let today = journal.trades.filter { $0.dateNy == date }
        let net = today.map(\.netUsd).reduce(0, +)
        return VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Nach der Session")
            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Trades").font(.system(size: 11)).foregroundStyle(MT.muted)
                    Text("\(today.count)\(journal.maxTradesPerDay.map { " / \($0)" } ?? "")").font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(journal.maxTradesPerDay.map { today.count > $0 } == true ? MT.neg : MT.ink)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Netto").font(.system(size: 11)).foregroundStyle(MT.muted)
                    Text(Money.usd(net, 2)).font(.system(size: 17, weight: .semibold)).foregroundStyle(Money.color(net))
                }
                Spacer()
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    label("Plan befolgt", width: nil)
                    PillMenu(options: [("ja", "Ja"), ("teilweise", "Teilweise"), ("nein", "Nein")],
                             selection: Binding(get: { doc.str("followed") }, set: { set("followed", $0) })).fixedSize()
                }
                GridRow {
                    label("Bias war", width: nil)
                    PillMenu(options: [("richtig", "Richtig"), ("falsch", "Falsch")],
                             selection: Binding(get: { doc.str("biasResult") }, set: { set("biasResult", $0) })).fixedSize()
                }
            }
            JField(title: "Review", text: text("review"), minHeight: 90)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // MARK: Kleine Bausteine

    private func label(_ t: String, width: CGFloat?) -> some View {
        Text(t).font(.system(size: 11.5, weight: .medium)).foregroundStyle(MT.muted)
            .frame(width: width, alignment: .leading)
    }

    private func hint(_ t: String) -> some View {
        Text(t).font(.system(size: 12.5)).foregroundStyle(MT.muted)
    }

    private func addButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                .frame(width: 26, height: 26).background(Circle().fill(Color.black.opacity(0.05)))
        }
        .buttonStyle(.soft)
    }

    private func removeButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(MT.muted)
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.soft)
    }

    private func plainField(_ prompt: String, _ value: String, _ onSet: @escaping (String) -> Void) -> some View {
        TextField(prompt, text: Binding(get: { value }, set: onSet), axis: .vertical)
            .textFieldStyle(.plain).font(.system(size: 13.5))
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.035)))
    }
}

/// Wichtigkeit eines Termins: immer drei Sterne, gefüllt bis zur Wichtigkeit (★★★ in Lime).
struct StarRating: View {
    var count: Int
    var body: some View {
        HStack(spacing: 1.5) {
            ForEach(0..<3, id: \.self) { i in
                Image(systemName: "star.fill")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(i < count ? (count >= 3 ? MT.lime : Color.white.opacity(0.85)) : Color.white.opacity(0.18))
            }
        }
        .fixedSize()
        .frame(width: 34, alignment: .leading)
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
