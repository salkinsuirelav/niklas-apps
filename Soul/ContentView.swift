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
        // Zurück in die App → Erinnerungen frisch planen (die Liste selbst ist ja live)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.refreshDayIfNeeded()
                Task { await store.replanReminders(force: true) }
            }
        }
    }
}
