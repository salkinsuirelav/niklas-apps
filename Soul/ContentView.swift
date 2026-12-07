// ContentView.swift – entscheidet nur: Login zeigen oder die App
//
// Der eigentliche Inhalt steckt in eigenen Dateien:
//   LoginView.swift     – Anmelden
//   RootView.swift      – Leiste Heute · Plan · Kalender · Rückblick · Mehr
//   TaskEditor.swift    – Task anlegen + bearbeiten

import SwiftUI

struct ContentView: View {
    let store: TaskStore   // kommt aus SoulApp.swift – es gibt nur EIN Gehirn für die ganze App
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if store.userEmail == nil {
                LoginView(store: store)
            } else {
                RootView(store: store)
            }
        }
        // Tageswechsel auch merken, wenn die App einfach offen bleibt (Mac über Nacht):
        // jede halbe Minute prüfen, ob „heute“ noch stimmt – sonst Heute/Erledigt neu einteilen.
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                store.refreshDayIfNeeded()
            }
        }
        // Zurück in die App → Erinnerungen frisch planen (die Liste selbst ist ja live)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.refreshDayIfNeeded()
                #if os(iOS)
                Task { await store.replanReminders(force: true) }
                #else
                // Am Mac wird die App bei jedem Fensterwechsel „aktiv“ – dort nur neu planen,
                // wenn sich Termine geändert haben (sonst jedes Mal 60 Mitteilungen neu anlegen).
                Task { await store.replanReminders() }
                #endif
            }
        }
    }
}
