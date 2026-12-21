// PulseApp.swift – der Startpunkt von Pulse (native Version der Health-PWA)
//
//   - Firebase starten (eigene GoogleService-Info.plist für com.niklasvalerius.pulse)
//   - Ein PulseStore für die ganze App
//   - Tastatur schließt, wenn man daneben tippt

import SwiftUI
import FirebaseCore

@main
struct PulseApp: App {
    @State private var store: PulseStore

    init() {
        if FirebaseApp.app() == nil { FirebaseApp.configure() }
        DeviceVersions.startReporting(app: "Pulse")   // Stand dieses Geräts nach Firebase (Mehr → Geräte & Versionen)
        _store = State(initialValue: PulseStore())
        RestNotifications.shared.install()   // Pausen-Mitteilung auch bei offener App zeigen
    }

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                .onAppear { DispatchQueue.main.async { KeyboardDismisser.shared.install() } }
        }
    }
}
