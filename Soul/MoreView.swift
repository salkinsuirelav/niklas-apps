// MoreView.swift – "Mehr": alle Bereiche, die nicht in der Leiste stehen, + Einstellungen
// (wie das Mehr-Blatt in der PWA)

import SwiftUI

struct MoreView: View {
    let store: TaskStore
    let sections: [AppSection]

    var body: some View {
        NavigationStack {
            List {
                if !sections.isEmpty {
                    Section {
                        ForEach(sections) { s in
                            NavigationLink {
                                s.content(store: store).environment(\.inMore, true)
                            } label: {
                                Label(s.title, systemImage: s.symbol)
                            }
                        }
                    }
                }
                Section {
                    NavigationLink { SettingsView(store: store) } label: {
                        Label("Einstellungen", systemImage: "gearshape")
                    }
                    NavigationLink { TabBarEditor() } label: {
                        Label("Leiste anpassen", systemImage: "list.bullet")
                    }
                }
            }
            .navigationTitle("Mehr")
        }
    }
}
