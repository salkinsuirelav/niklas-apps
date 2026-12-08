import SwiftUI

// Makro Terminal – natives Makro-Dashboard für ES/NQ (Mac + iPhone).
// Schritt 1: Gerüst mit Testdaten. Die echten Datenquellen kommen Stück für Stück dazu.
@main
struct MakroApp: App {
    @State private var store = MakroStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .task { await store.refresh() }
        }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        #endif
    }
}
