import SwiftUI

// Mood – natives Makro-Dashboard für ES/NQ (Mac + iPhone).
// Alle Daten sind echt und aktualisieren sich selbst (siehe MakroStore.run).
@main
struct MoodApp: App {
    @State private var store = MakroStore()
    @State private var journal = JournalStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(journal)
                .task { await store.run() }
        }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        #endif
        #if os(macOS)
        Settings { SettingsView().environment(store).environment(journal) }
        #endif
    }
}
