// RootView.swift – iPhone: die Leiste unten. Mac: Seitenleiste links (MacRootView.swift).
//
// Die Leiste ist anpassbar (wie „Leiste anpassen“ in der PWA):
//   Alle Bereiche stehen in einer Reihenfolge (@AppStorage "tabOrder").
//   iPhone: die ersten 4 kommen in die Leiste, der Rest steht unter „Mehr“.
//   Mac: alle Bereiche in dieser Reihenfolge in der Seitenleiste.

import SwiftUI

/// Alle Bereiche der App
enum AppSection: String, CaseIterable, Identifiable {
    case today, journal, plan, calendar, dreams, review, projects, mail, finance
    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: "Heute"
        case .journal: "Journal"
        case .plan: "Plan"
        case .calendar: "Kalender"
        case .dreams: "Horizont"
        case .review: "Rückblick"
        case .projects: "Projekte"
        case .mail: "Mail"
        case .finance: "Finanzen"
        }
    }
    var symbol: String {
        switch self {
        case .today: "sun.max"
        case .journal: "book.closed"
        case .plan: "rectangle.split.3x1"
        case .calendar: "calendar"
        case .dreams: "sun.horizon"
        case .review: "chart.bar"
        case .projects: "folder"
        case .mail: "envelope"
        case .finance: "wallet.bifold"
        }
    }

    /// Asset-Name des PWA-Symbols (Linien-Icons wie in der PWA und der Mac-Seitenleiste)
    var pwaAsset: String { "pwa-" + pwaIcon }

    static let barCount = 4
    static let defaultOrder = AppSection.allCases.map(\.rawValue).joined(separator: ",")

    /// Gespeicherte Reihenfolge lesen; unbekannte Einträge weg, neue Bereiche hinten dran
    static func order(from raw: String) -> [AppSection] {
        var seen = Set<AppSection>()
        var out = raw.split(separator: ",").compactMap { AppSection(rawValue: String($0)) }.filter { seen.insert($0).inserted }
        out += allCases.filter { !seen.contains($0) }
        return out
    }

    /// Inhalt des Bereichs. Projekte/Mail/Finanzen bringen keinen eigenen NavigationStack mit,
    /// in der Leiste brauchen sie einen; unter „Mehr“ nicht (dort gibt es schon einen).
    @ViewBuilder
    func content(store: TaskStore) -> some View {
        switch self {
        case .today: TodayView(store: store)
        case .journal: JournalView(store: store)
        case .plan: PlanView(store: store)
        case .calendar: CalendarView(store: store)
        case .dreams: DreamsView()
        case .review: ReviewView(store: store)
        case .projects: ProjectsView(store: store)
        case .mail: MailView()
        case .finance: FinanceView(store: store)
        }
    }

    @ViewBuilder
    func tab(store: TaskStore) -> some View {
        switch self {
        case .projects, .mail, .finance: NavigationStack { content(store: store) }
        default: content(store: store)
        }
    }
}

struct RootView: View {
    let store: TaskStore
    @AppStorage("tabOrder") private var orderRaw = AppSection.defaultOrder
    @State private var selection = AppSection.today.rawValue
    // Aus dem Widget geöffnet: neue Aufgabe anlegen bzw. eine Aufgabe bearbeiten
    @State private var linkNew: TaskItem?
    @State private var linkEdit: TaskItem?
    @State private var pendingTaskId: String?

    var body: some View {
        Group {
            #if os(macOS)
            MacRootView(store: store)
            #else
            tabs
            #endif
        }
        .onOpenURL { open($0) }
        // Kaltstart über das Widget: Aufgaben sind evtl. noch nicht geladen → öffnen, sobald sie da sind
        .onChange(of: store.tasks.count) {
            if let id = pendingTaskId, let t = store.task(id) { pendingTaskId = nil; linkEdit = forToday(t) }
        }
        .sheet(item: $linkNew) { t in
            TaskEditor(store: store, task: t, projects: store.activeProjects) { store.add($0) }
        }
        .sheet(item: $linkEdit) { t in
            TaskEditor(store: store, task: t, projects: store.activeProjects,
                       onSave: { store.update($0) }, onDelete: { store.delete(t) })
        }
        .modifier(SeriesDeleteAlert(task: Binding(get: { store.seriesToDelete }, set: { store.seriesToDelete = $0 }),
                                    onThis: { store.deleteOccurrence($0) }, onFuture: { store.deleteFuture($0) }, onAll: { store.delete($0) }))
        // Grundschrift wie die PWA (15 pt) und nicht größer als "Standard", auch wenn
        // am iPhone eine größere Textgröße eingestellt ist – sonst wird alles riesig.
        .font(.body15)
        .dynamicTypeSize(...DynamicTypeSize.large)
        #if os(iOS)
        .focusLayer(store)
        #endif
    }

    /// Das Widget zeigt heute → bei einer Serie ist der heutige Termin gemeint
    func forToday(_ t: TaskItem) -> TaskItem { t.repeats(on: DateText.today()) && t.isEvent ? t.at(DateText.today()) : t }

    /// soul://new → neue Aufgabe für heute, soul://task/<id> → diese Aufgabe öffnen
    func open(_ url: URL) {
        guard url.scheme == "soul" else { return }
        switch url.host() {
        case "new":
            linkEdit = nil
            linkNew = TaskItem(id: "", title: "", date: DateText.today())
        case "task":
            let id = url.lastPathComponent
            linkNew = nil
            if let t = store.task(id) { linkEdit = forToday(t) } else { pendingTaskId = id }
        default: break
        }
    }

    var tabs: some View {
        let order = AppSection.order(from: orderRaw)
        let bar = Array(order.prefix(AppSection.barCount))
        return TabView(selection: $selection) {
            ForEach(bar) { s in
                Tab(s.title, image: s.pwaAsset, value: s.rawValue) { s.tab(store: store) }
            }
            Tab("Mehr", systemImage: "square.grid.2x2", value: "more") {
                MoreView(store: store, sections: Array(order.dropFirst(AppSection.barCount)))
            }
        }
        // Wurde der gerade offene Bereich aus der Leiste genommen → zu „Mehr“ wechseln
        .onChange(of: orderRaw) {
            let now = AppSection.order(from: orderRaw).prefix(AppSection.barCount)
            if selection != "more", !now.contains(where: { $0.rawValue == selection }) { selection = "more" }
        }
    }
}

// MARK: - Unter „Mehr“ geöffnet?

private nonisolated struct InMoreKey: EnvironmentKey {
    static let defaultValue = false
}
extension EnvironmentValues {
    /// true, wenn eine Seite unter „Mehr“ geöffnet wurde (dann gibt es schon einen NavigationStack + Zurück-Knopf)
    nonisolated var inMore: Bool {
        get { self[InMoreKey.self] }
        set { self[InMoreKey.self] = newValue }
    }
}

/// NavigationStack nur, wenn die Seite direkt in der Leiste steht
struct MaybeStack<Content: View>: View {
    @Environment(\.inMore) private var inMore
    @ViewBuilder var content: Content
    var body: some View {
        if inMore { content } else { NavigationStack { content } }
    }
}

/// Eigene Seiten haben einen großen Kopf und blenden die Navigationsleiste aus –
/// außer unter „Mehr“, da braucht es den Zurück-Knopf.
struct HideBarUnlessPushed: ViewModifier {
    @Environment(\.inMore) private var inMore
    func body(content: Content) -> some View {
        #if os(iOS)
        if inMore {
            content.navigationBarTitleDisplayMode(.inline)
        } else {
            content.toolbar(.hidden, for: .navigationBar)
        }
        #else
        content
        #endif
    }
}
extension View {
    func hideBarUnlessPushed() -> some View { modifier(HideBarUnlessPushed()) }
}

// MARK: - Leiste anpassen

struct TabBarEditor: View {
    @AppStorage("tabOrder") private var orderRaw = AppSection.defaultOrder
    #if os(macOS)
    static let title = "Seitenleiste sortieren"
    #else
    static let title = "Leiste anpassen"
    #endif

    var body: some View {
        let order = AppSection.order(from: orderRaw)
        List {
            Section {
                ForEach(Array(order.enumerated()), id: \.element) { i, s in
                    HStack(spacing: 12) {
                        Image(s.pwaAsset).renderingMode(.template).resizable().scaledToFit().frame(width: 20, height: 20).frame(width: 24).foregroundStyle(Theme.accent)
                        Text(s.title)
                        Spacer()
                        #if os(iOS)
                        Text(i < AppSection.barCount ? "Leiste" : "Mehr")
                            .font(.meta.weight(.medium))
                            .foregroundStyle(i < AppSection.barCount ? Theme.accent : Color.secondary)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(i < AppSection.barCount ? Theme.accent.opacity(0.12) : Theme.field, in: Capsule())
                        #endif
                    }
                }
                .onMove { from, to in
                    var o = order
                    o.move(fromOffsets: from, toOffset: to)
                    orderRaw = o.map(\.rawValue).joined(separator: ",")
                }
            } footer: {
                #if os(macOS)
                Text("Ziehen zum Sortieren. So stehen die Bereiche in der Seitenleiste.")
                #else
                Text("Ziehen zum Sortieren. Die ersten \(AppSection.barCount) stehen unten in der Leiste, der Rest unter „Mehr“.")
                #endif
            }
            Section {
                Button("Standard wiederherstellen") { orderRaw = AppSection.defaultOrder }
            }
        }
        #if os(iOS)
        .environment(\.editMode, .constant(.active))
        #endif
        .navigationTitle(TabBarEditor.title)
    }
}

extension AppSection {
    /// Name des PWA-Symbols (NAV in js/nav.js)
    var pwaIcon: String {
        switch self {
        case .today: "sun"
        case .journal: "journal"
        case .mail: "mail"
        case .plan: "board"
        case .calendar: "calendar"
        case .dreams: "horizon"
        case .projects: "folder"
        case .review: "chart"
        case .finance: "wallet"
        }
    }
}
