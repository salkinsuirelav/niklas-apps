// MoreView.swift – "Mehr": Eingang, Demnächst, Einstellungen (wie das Mehr-Blatt in der PWA)

import SwiftUI

struct MoreView: View {
    let store: TaskStore
    @AppStorage("weeklyGoal") private var weeklyGoal = 20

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
                Section("Kommt noch") {
                    Label("Projekte", systemImage: "folder").foregroundStyle(.secondary)
                    Label("Mail", systemImage: "envelope").foregroundStyle(.secondary)
                    Label("Finanzen", systemImage: "wallet.bifold").foregroundStyle(.secondary)
                }
                Section("Einstellungen") {
                    Stepper("Wochenziel: \(weeklyGoal) h", value: $weeklyGoal, in: 1...80)
                    Label("\(store.plannedCount) Erinnerungen geplant", systemImage: "bell.badge")
                    if let mail = store.userEmail {
                        LabeledContent("Angemeldet als", value: mail)
                    }
                    Button("Abmelden", role: .destructive) { store.logout() }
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
