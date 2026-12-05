// MacRootView.swift – Mac: Seitenleiste links wie die PWA am Desktop (statt der iPhone-Leiste oben)
//
// Seitenleiste (wie renderNav() in app.js):
//   alle Bereiche in deiner Reihenfolge („Leiste anpassen“) · Projekte mit Anzahl offener Aufgaben ·
//   Einstellungen
// Rechts daneben steht immer nur der gewählte Bereich – das spart Arbeit gegenüber Tabs,
// die alle im Hintergrund weiterlaufen.

#if os(macOS)
import SwiftUI

/// Was rechts angezeigt wird
enum MacRoute: Hashable {
    case section(AppSection)
    case project(String)
    case settings
}

struct MacRootView: View {
    let store: TaskStore
    @AppStorage("tabOrder") private var orderRaw = AppSection.defaultOrder
    @AppStorage("navProjHidden") private var projectsHidden = false
    @State private var route: MacRoute? = .section(.today)

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 190, ideal: 224, max: 320)
        } detail: {
            detail
                .id(route)   // eigener Verlauf pro Bereich: Wechsel in der Seitenleiste fängt oben an
        }
        .frame(minWidth: 900, minHeight: 560)
        // Projekt gelöscht oder abgeschlossen, während es offen war → zurück zu „Projekte“
        .onChange(of: store.activeProjects.map(\.id)) { _, ids in
            if case .project(let id) = route, !ids.contains(id) { route = .section(.projects) }
        }
    }

    var sidebar: some View {
        // Offene Aufgaben pro Projekt – einmal zählen statt pro Zeile
        let counts = Dictionary(grouping: store.open.compactMap(\.projectId), by: { $0 }).mapValues(\.count)
        return List(selection: $route) {
            Section {
                ForEach(AppSection.order(from: orderRaw)) { s in
                    Label(s.title, systemImage: s.symbol).tag(MacRoute.section(s))
                }
            }
            if !store.activeProjects.isEmpty {
                Section(isExpanded: Binding(get: { !projectsHidden }, set: { projectsHidden = !$0 })) {
                    ForEach(store.activeProjects) { p in
                        HStack(spacing: 6) {
                            Label {
                                Text(p.name).lineLimit(1)
                            } icon: {
                                Image(systemName: p.symbol).foregroundStyle(p.color)
                            }
                            Spacer(minLength: 4)
                            if let n = counts[p.id] {
                                Text("\(n)").font(.meta.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                        .tag(MacRoute.project(p.id))
                    }
                } header: {
                    Text("Projekte")
                }
            }
            Section {
                Label("Einstellungen", systemImage: "gearshape").tag(MacRoute.settings)
            }
        }
        .listStyle(.sidebar)
    }

    @ViewBuilder var detail: some View {
        switch route ?? .section(.today) {
        case .section(let s):
            s.tab(store: store)
        case .project(let id):
            NavigationStack { ProjectDetailView(store: store, projectId: id) }
        case .settings:
            NavigationStack { SettingsView(store: store) }
        }
    }
}
#endif
