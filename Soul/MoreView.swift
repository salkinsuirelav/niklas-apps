// MoreView.swift – "Mehr": Eingang, Demnächst, Einstellungen (wie das Mehr-Blatt in der PWA)

import SwiftUI

struct MoreView: View {
    let store: TaskStore

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        SimpleTaskList(store: store, title: "Eingang", tasks: store.inbox, empty: "Eingang leer")
                    } label: {
                        row("Eingang", "tray", count: store.inbox.count)
                    }
                    NavigationLink {
                        SimpleTaskList(store: store, title: "Demnächst", tasks: store.upcoming, empty: "Nichts geplant",
                                       newDate: DateText.addDays(DateText.today(), 1))
                    } label: {
                        row("Demnächst", "calendar.badge.clock", count: store.upcoming.count)
                    }
                }
                Section {
                    NavigationLink { ProjectsView(store: store) } label: {
                        row("Projekte", "folder", count: store.activeProjects.count)
                    }
                    NavigationLink { SettingsView(store: store) } label: {
                        Label("Einstellungen", systemImage: "gearshape")
                    }
                }
                Section {
                    NavigationLink { FinanceView() } label: { Label("Finanzen", systemImage: "wallet.bifold") }
                }
                Section("Kommt noch") {
                    Label("Mail", systemImage: "envelope").foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Mehr")
        }
    }

    func row(_ title: String, _ symbol: String, count: Int) -> some View {
        HStack {
            Label(title, systemImage: symbol)
            Spacer()
            Text("\(count)").foregroundStyle(.secondary).monospacedDigit()
        }
    }
}
