// MacRootView.swift – Mac: genau wie die PWA am Desktop (v0.25 „Glas-Look“)
//
//   ┌──────────────┬────────────────────────────────────────────┐
//   │ Seitenleiste │ ⊟ ‹ ›  [Plan ×] [Kalender] [Rückblick]  +   │  ← Tab-Leiste
//   │  (durch-     │ ┌────────────────────────────────────────┐ │
//   │  sichtig auf │ │  Inhalt als Karte (Ecken 14)           │ │
//   │  Farbverlauf)│ └────────────────────────────────────────┘ │
//   └──────────────┴────────────────────────────────────────────┘
//
// Wie in der PWA (js/tabs.js): mehrere Tabs, jeder merkt sich seine Seite und hat einen eigenen
// Zurück/Vor-Verlauf. Klick in der Seitenleiste öffnet die Seite im aktiven Tab.
// Gespeichert nur auf diesem Mac (UserDefaults).
//
// Kürzel: ⌘T neuer Tab · ⌘[ zurück · ⌘] vor · ⌘0 Seitenleiste

#if os(macOS)
import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Tabs + Verlauf (wie js/tabs.js)

@Observable
final class MacRouter {
    nonisolated struct TabState: Codable, Identifiable, Equatable {
        var id: String
        var route: String          // "today", "plan", …, "settings", "project:<id>"
        var back: [String] = []
        var fwd: [String] = []
    }
    private nonisolated struct Saved: Codable {
        var tabs: [TabState]
        var active: String
    }

    var tabs: [TabState]
    var activeID: String
    static let maxTabs = 12
    static let key = "macTabs"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let s = try? JSONDecoder().decode(Saved.self, from: data), !s.tabs.isEmpty {
            tabs = s.tabs
            activeID = s.tabs.contains { $0.id == s.active } ? s.active : s.tabs[0].id
        } else {
            let t = TabState(id: UUID().uuidString, route: "today")
            tabs = [t]
            activeID = t.id
        }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(Saved(tabs: tabs, active: activeID)) {
            UserDefaults.standard.set(d, forKey: Self.key)
        }
    }

    var activeIndex: Int { tabs.firstIndex { $0.id == activeID } ?? 0 }
    var route: String { tabs[activeIndex].route }
    var canBack: Bool { !tabs[activeIndex].back.isEmpty }
    var canForward: Bool { !tabs[activeIndex].fwd.isEmpty }

    /// Seite im aktiven Tab öffnen (neuer Eintrag im Verlauf)
    func open(_ r: String) {
        let i = activeIndex
        guard tabs[i].route != r else { return }
        tabs[i].back.append(tabs[i].route)
        if tabs[i].back.count > 50 { tabs[i].back.removeFirst() }
        tabs[i].fwd = []
        tabs[i].route = r
        save()
    }
    func select(_ id: String) {
        guard activeID != id else { return }
        activeID = id
        save()
    }
    /// Neuer Tab rechts neben dem aktiven
    func newTab(_ r: String = "today") {
        guard tabs.count < Self.maxTabs else { return }
        let t = TabState(id: UUID().uuidString, route: r)
        tabs.insert(t, at: activeIndex + 1)
        activeID = t.id
        save()
    }
    /// Tab schließen. Der letzte Tab bleibt und springt auf Heute.
    func close(_ id: String) {
        guard let i = tabs.firstIndex(where: { $0.id == id }) else { return }
        if tabs.count == 1 { open("today"); return }
        tabs.remove(at: i)
        if activeID == id { activeID = tabs[min(i, tabs.count - 1)].id }
        save()
    }
    /// Tab `id` an die Stelle von Tab `target` schieben (Ziehen in der Tab-Leiste)
    func move(_ id: String, to target: String) {
        guard id != target, let from = tabs.firstIndex(where: { $0.id == id }),
              let to = tabs.firstIndex(where: { $0.id == target }) else { return }
        let t = tabs.remove(at: from)
        tabs.insert(t, at: to)
        save()
    }
    func back() {
        let i = activeIndex
        guard let r = tabs[i].back.popLast() else { return }
        tabs[i].fwd.append(tabs[i].route)
        tabs[i].route = r
        save()
    }
    func forward() {
        let i = activeIndex
        guard let r = tabs[i].fwd.popLast() else { return }
        tabs[i].back.append(tabs[i].route)
        tabs[i].route = r
        save()
    }
}

// MARK: - Fenster verschieben nur über freie Flächen

/// Schaltet das automatische Verschieben über die (unsichtbare) Titelleiste ab.
/// Sonst zieht ein Klick auf einen Tab das ganze Fenster mit, und Tabs lassen sich nicht umsortieren.
struct WindowLock: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { v.window?.isMovable = false }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {
        DispatchQueue.main.async { v.window?.isMovable = false }
    }
}

/// Fenster von Hand verschieben (freie Fläche der Tab-Leiste, Logo-Zeile). Doppelklick = Zoomen wie bei der Titelleiste.
struct WindowMover: ViewModifier {
    @State private var start: (mouse: NSPoint, origin: NSPoint)?
    func body(content: Content) -> some View {
        content
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { _ in
                        guard let w = NSApp.keyWindow ?? NSApp.mainWindow else { return }
                        let m = NSEvent.mouseLocation
                        if start == nil { start = (m, w.frame.origin) }
                        if let s = start {
                            w.setFrameOrigin(NSPoint(x: s.origin.x + m.x - s.mouse.x, y: s.origin.y + m.y - s.mouse.y))
                        }
                    }
                    .onEnded { _ in start = nil }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { (NSApp.keyWindow ?? NSApp.mainWindow)?.zoom(nil) })
    }
}

extension View {
    func windowMover() -> some View { modifier(WindowMover()) }
}

// MARK: - Farben vom Glas-Look (app.css v0.25)

enum Glass {
    static let item = dyn(light: NSColor(white: 1, alpha: 0.55), dark: NSColor(white: 1, alpha: 0.12))       // --glass-item
    static let itemHover = dyn(light: NSColor(white: 1, alpha: 0.35), dark: NSColor(white: 1, alpha: 0.07))  // --glass-item-hover

    static func dyn(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
    }
}

/// Farbverlauf hinter Seitenleiste + Tabs (--glass-bg + --glass-wash)
struct GlassBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                Color(hex: dark ? "#121218" : "#f3e4ee")
                blob(dark ? "#1e3a5f" : "#8fd3f4", x: 0, y: 0, rx: 0.60 * w, ry: 0.70 * h)
                blob(dark ? "#4a1f45" : "#f7c6d9", x: w, y: 0, rx: 0.55 * w, ry: 0.60 * h)
                blob(dark ? "#5a2a14" : "#f9b98a", x: 0, y: h, rx: 0.60 * w, ry: 0.70 * h)
                blob(dark ? "#3b2a10" : "#fbd38d", x: w, y: h, rx: 0.60 * w, ry: 0.70 * h)
                // Schleier darüber, damit Schrift gut lesbar bleibt
                dark ? Color(red: 10 / 255, green: 10 / 255, blue: 14 / 255).opacity(0.55) : Color.white.opacity(0.42)
            }
        }
    }

    /// radial-gradient(rx ry at x y, Farbe 0%, transparent 70%)
    func blob(_ hex: String, x: CGFloat, y: CGFloat, rx: CGFloat, ry: CGFloat) -> some View {
        let c = Color(hex: hex)
        let r = max(1, rx)
        return RadialGradient(colors: [c, c.opacity(0)], center: .center, startRadius: 0, endRadius: r * 0.7)
            .frame(width: r * 2, height: r * 2)
            .scaleEffect(x: 1, y: max(1, ry) / r)
            .position(x: x, y: y)
    }
}

// MARK: - Seiten (Adresse → Titel, Symbol, Inhalt)

extension TaskStore {
    func macTitle(_ route: String) -> String {
        if let s = AppSection(rawValue: route) { return s.title }
        if route == "settings" { return "Einstellungen" }
        if route.hasPrefix("project:") { return project(String(route.dropFirst(8)))?.name ?? "Projekt" }
        return "Heute"
    }
}

/// Strich-Symbol aus der PWA (js/icons.js, als Vektor-Bild im Asset-Katalog "pwa-<name>")
struct PWAIcon: View {
    let name: String
    var size: CGFloat = 18
    var body: some View {
        Image("pwa-" + name)
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

extension AppSection {
    /// Name des PWA-Symbols (NAV in js/nav.js)
    var pwaIcon: String {
        switch self {
        case .today: "sun"
        case .mail: "mail"
        case .plan: "board"
        case .calendar: "calendar"
        case .projects: "folder"
        case .review: "chart"
        case .finance: "wallet"
        }
    }
}

/// Symbol einer Seite (Projekte in ihrer Farbe)
struct RouteIcon: View {
    let store: TaskStore
    let route: String
    var size: CGFloat = 15

    var body: some View {
        if route.hasPrefix("project:"), let p = store.project(String(route.dropFirst(8))) {
            Image(systemName: p.symbol).font(.system(size: size)).foregroundStyle(p.color)
        } else {
            PWAIcon(name: AppSection(rawValue: route)?.pwaIcon ?? (route == "settings" ? "gear" : "sun"), size: size + 2)
        }
    }
}

// MARK: - Fenster

struct MacRootView: View {
    let store: TaskStore
    @State private var router = MacRouter()
    @AppStorage("navCollapsed") private var collapsed = false

    var body: some View {
        HStack(spacing: 0) {
            MacSidebar(store: store, router: router, collapsed: collapsed)
                .frame(width: collapsed ? 64 : 224)
                .focusEffectDisabled()
            VStack(spacing: 0) {
                MacTabStrip(store: store, router: router, collapsed: $collapsed)
                    .focusEffectDisabled()
                page
                    .id(router.activeID + "|" + router.route)   // jeder Tab/jede Seite fängt frisch an
                    .environment(\.inMore, true)                // kein eigener NavigationStack pro Seite
                    .environment(router)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.background)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.black.opacity(0.05)))
                    .shadow(color: .black.opacity(0.08), radius: 15, y: 10)
                    .padding(.trailing, 10)
                    .padding(.bottom, 10)
            }
        }
        .background(GlassBackground())
        .background(WindowLock())
        .focusEffectDisabled()             // keine blauen Fokus-Rahmen um Knöpfe (Mac-Standard, passt nicht zum PWA-Look)
        .focusLayer(store)                 // Fokus-Modus über das ganze Fenster + Timer unten rechts
        .ignoresSafeArea()                 // bis ganz oben – die Titelleiste ist ausgeblendet (SoulApp)
        .frame(minWidth: 900, minHeight: 560)
        .animation(.snappy(duration: 0.2), value: collapsed)
        // Projekt gelöscht, während es offen war → zurück zu „Projekte“
        .onChange(of: store.projects.map(\.id)) { _, ids in
            let r = router.route
            if r.hasPrefix("project:"), !ids.isEmpty, !ids.contains(String(r.dropFirst(8))) { router.open("projects") }
        }
    }

    @ViewBuilder var page: some View {
        let r = router.route
        if let s = AppSection(rawValue: r) {
            s.content(store: store)
        } else if r == "settings" {
            SettingsView(store: store, showHeader: true)
        } else if r.hasPrefix("project:") {
            ProjectDetailView(store: store, projectId: String(r.dropFirst(8)))
        } else {
            TodayView(store: store)
        }
    }
}

// MARK: - Seitenleiste (renderNav() in app.js, Maße aus hero.css)

struct MacSidebar: View {
    let store: TaskStore
    let router: MacRouter
    let collapsed: Bool
    @AppStorage("tabOrder") private var orderRaw = AppSection.defaultOrder
    @AppStorage("navProjHidden") private var projectsHidden = false

    var body: some View {
        // Offene Aufgaben pro Projekt – einmal zählen statt pro Zeile
        let counts = Dictionary(grouping: store.open.compactMap(\.projectId), by: { $0 }).mapValues(\.count)
        let route = router.route
        VStack(alignment: collapsed ? .center : .leading, spacing: 2) {
            brand
            ScrollView(showsIndicators: false) {
                VStack(alignment: collapsed ? .center : .leading, spacing: 2) {
                    ForEach(AppSection.order(from: orderRaw)) { s in
                        NavRow(title: s.title, active: route == s.rawValue, collapsed: collapsed) {
                            PWAIcon(name: s.pwaIcon, size: 18).foregroundStyle(Color.primary.opacity(0.75))
                        } action: { router.open(s.rawValue) }
                    }
                    if !store.activeProjects.isEmpty {
                        projectsLabel
                        if !projectsHidden || collapsed {
                            ForEach(store.activeProjects) { p in
                                NavRow(title: p.name, count: counts[p.id], active: route == "project:\(p.id)", collapsed: collapsed) {
                                    Image(systemName: p.symbol).font(.system(size: 14)).foregroundStyle(p.color)
                                } action: { router.open("project:\(p.id)") }
                            }
                        }
                    }
                }
            }
            footer
        }
        .padding(.horizontal, collapsed ? 12 : 12)
        .padding(.top, 40)        // Platz für die Fenster-Knöpfe (rot/gelb/grün)
        .padding(.bottom, 14)
    }

    var brand: some View {
        HStack(spacing: 10) {
            // Logo wie in der PWA (favicon.svg, .brand-logo 28×28, Ecken 8)
            Image("BrandLogo")
                .resizable()
                .interpolation(.high)
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            if !collapsed {
                Text("Soul").font(.system(size: 15, weight: .semibold)).kerning(-0.15)
            }
        }
        .padding(.leading, collapsed ? 0 : 6)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
        .contentShape(Rectangle())
        .windowMover()
    }

    var projectsLabel: some View {
        Button { projectsHidden.toggle() } label: {
            HStack(spacing: 4) {
                if !collapsed {
                    Text("Projekte")
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(projectsHidden ? 0 : 90))
                } else {
                    Rectangle().fill(Color.secondary.opacity(0.3)).frame(width: 18, height: 1)
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(.leading, collapsed ? 0 : 10)
            .padding(.top, 16).padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(projectsHidden ? "Projekte einblenden" : "Projekte ausblenden")
    }

    /// Unten: Sync-Status + Zahnrad (v0.25: nur Zahnrad neben dem Sync)
    var footer: some View {
        let (color, text): (Color, String) = store.error != nil ? (Color(hex: "#e5484d"), "Sync-Fehler")
            : store.isLoading ? (Color(hex: "#e2a336"), "Verbinde…") : (Color(hex: "#30a46c"), "Synchronisiert")
        return HStack(spacing: 4) {
            if !collapsed {
                HStack(spacing: 10) {
                    Circle().fill(color).frame(width: 8, height: 8).padding(.horizontal, 5)
                    Text(text).font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(.leading, 10)
                .help(store.error ?? text)
                Spacer(minLength: 0)
            }
            NavRow(title: "Einstellungen", active: router.route == "settings", collapsed: true) {
                PWAIcon(name: "gear", size: 18).foregroundStyle(Color.primary.opacity(0.75))
            } action: { router.open("settings") }
        }
        .padding(.top, 8)
    }
}

/// Eine Zeile in der Seitenleiste (.nav-item: 34 hoch, Ecken 10, Schrift 13)
struct NavRow<Icon: View>: View {
    let title: String
    var count: Int? = nil
    let active: Bool
    let collapsed: Bool
    @ViewBuilder var icon: Icon
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                icon.frame(width: 18, height: 18)
                if !collapsed {
                    Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Spacer(minLength: 4)
                    if let count, count > 0 {
                        Text("\(count)")
                            .font(.system(size: 13, weight: .medium).monospacedDigit())
                            .foregroundStyle(active ? Color.primary : Color.secondary)
                            .frame(minWidth: 24)
                    }
                }
            }
            .padding(.leading, collapsed ? 0 : 10)
            .padding(.trailing, collapsed ? 0 : 8)
            .frame(width: collapsed ? 40 : nil, height: 34)
            .frame(maxWidth: collapsed ? nil : .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(active ? Glass.item : (hover ? Glass.itemHover : Color.clear))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(title)
    }
}

// MARK: - Tab-Leiste (renderTabs() in app.js, .ts-* in app.css)

struct MacTabStrip: View {
    let store: TaskStore
    let router: MacRouter
    @Binding var collapsed: Bool
    @State private var dragging: String?

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                StripButton(symbol: "sidebar.left", help: collapsed ? "Seitenleiste ausklappen (⌘0)" : "Seitenleiste einklappen (⌘0)") { collapsed.toggle() }
                    .keyboardShortcut("0", modifiers: .command)
                StripButton(symbol: "chevron.left", help: "Zurück (⌘[)", disabled: !router.canBack) { router.back() }
                    .keyboardShortcut("[", modifiers: .command)
                StripButton(symbol: "chevron.right", help: "Vor (⌘])", disabled: !router.canForward) { router.forward() }
                    .keyboardShortcut("]", modifiers: .command)
            }
            .padding(.trailing, 8)

            HStack(spacing: 2) {
                ForEach(router.tabs) { t in
                    TabChip(store: store, tab: t, active: t.id == router.activeID,
                            onSelect: { dragging = nil; router.select(t.id) }, onClose: { router.close(t.id) })
                        .opacity(dragging == t.id ? 0.4 : 1)
                        // Halten und ziehen: Tabs umsortieren (wie im Browser)
                        .onDrag {
                            dragging = t.id
                            return NSItemProvider(object: t.id as NSString)
                        }
                        .onDrop(of: [.text], delegate: TabDropDelegate(target: t.id, router: router, dragging: $dragging))
                }
            }
            StripButton(symbol: "plus", help: "Neuer Tab (⌘T)", disabled: router.tabs.count >= MacRouter.maxTabs) { router.newTab() }
                .keyboardShortcut("t", modifiers: .command)
            Spacer(minLength: 0)
        }
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .padding(.top, 6)
        .frame(height: 46)
        // Loslassen neben den Tabs beendet das Ziehen auch
        .onDrop(of: [.text], isTargeted: nil) { _ in dragging = nil; return true }
        // Freie Fläche: Fenster verschieben wie an der Titelleiste
        .background(Color.clear.contentShape(Rectangle()).windowMover())
    }
}

/// Beim Ziehen über einen anderen Tab rutscht der gezogene Tab sofort an dessen Platz
struct TabDropDelegate: DropDelegate {
    let target: String
    let router: MacRouter
    @Binding var dragging: String?

    func dropEntered(info: DropInfo) {
        guard let d = dragging, d != target else { return }
        withAnimation(.snappy(duration: 0.2)) { router.move(d, to: target) }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

/// Runder Knopf in der Tab-Leiste (28×28)
struct StripButton: View {
    let symbol: String
    let help: String
    var disabled = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover && !disabled ? Glass.itemHover : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)            // kein blauer Fokus-Rahmen (der erste Knopf im Fenster bekam ihn sonst immer)
        .focusEffectDisabled()
        .foregroundStyle(.primary)
        .opacity(disabled ? 0.35 : 1)
        .disabled(disabled)
        .onHover { hover = $0 }
        .help(help)
    }
}

/// Ein Tab (.ts-tab: 32 hoch, bis 180 breit, Ecken 10; aktiv = Karte mit Schatten)
struct TabChip: View {
    let store: TaskStore
    let tab: MacRouter.TabState
    let active: Bool
    let onSelect: () -> Void
    let onClose: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 8) {
            RouteIcon(store: store, route: tab.route, size: 13)
                .frame(width: 16, height: 16)
            Text(store.macTitle(tab.route))
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
            Spacer(minLength: 0)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .frame(width: 18, height: 18)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Glass.itemHover))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .opacity(active || hover ? 1 : 0)
            .help("Tab schließen")
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .frame(minWidth: 64, maxWidth: 180)
        .frame(height: 32)
        .background {
            if active {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.card)
                    .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
            } else if hover {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Glass.itemHover)
            }
        }
        .opacity(active ? 1 : 0.8)
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture(perform: onSelect)
        .onHover { hover = $0 }
    }
}
#endif
