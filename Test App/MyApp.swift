// MyApp.swift – der Startpunkt der App (Schritt 3c)
// Ersetzt den KOMPLETTEN Inhalt deiner Datei "MyApp" (die mit @main).
//
// Neu hier:
//   - Firebase wird direkt beim App-Start gestartet (auch wenn iOS die App nur im Hintergrund weckt)
//   - Hintergrund-Aktualisierung: iOS weckt die App ab und zu kurz, sie lädt die Tasks
//     und plant die Erinnerungen neu – ohne dass du sie öffnest.

import SwiftUI
import BackgroundTasks
import FirebaseCore
import FirebaseAuth

@main
struct TestApp: App {
    @Environment(\.scenePhase) private var scenePhase   // aktiv / inaktiv / Hintergrund

    // Name unseres Hintergrund-Jobs. Muss GENAU so auch in den Info-Einstellungen stehen (siehe Anleitung).
    nonisolated static let refreshID = "com.niklasvalerius.testapp.refresh"

    init() {
        if FirebaseApp.app() == nil { FirebaseApp.configure() }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        // Sobald du die App verlässt: bei iOS den nächsten Hintergrund-Job anmelden
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { Self.scheduleRefresh() }
        }
        // Das passiert, wenn iOS die App im Hintergrund weckt
        .backgroundTask(.appRefresh(Self.refreshID)) {
            Self.scheduleRefresh()            // gleich den nächsten Job anmelden (Kette)
            await Self.refreshReminders()
        }
    }

    // "Weck mich frühestens in 30 Minuten" – wann genau, entscheidet iOS selbst
    nonisolated static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    // Tasks laden + Erinnerungen neu planen – dieselben Funktionen wie beim Öffnen der App
    nonisolated static func refreshReminders() async {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        do {
            let tasks = try await TaskStore.fetchTasks(uid: uid)
            let lead = try await TaskStore.fetchDefaultLead(uid: uid)
            _ = await Reminders.reschedule(tasks: tasks, defaultLead: lead)
        } catch {
            // Kein Internet o. Ä. → alte Erinnerungen bleiben einfach stehen
        }
    }
}
