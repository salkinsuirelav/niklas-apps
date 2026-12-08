// SoulApp.swift – der Startpunkt der App (iPhone + Mac)
//
//   - Firebase wird direkt beim Start gestartet
//   - Nur iPhone: Hintergrund-Aktualisierung. iOS weckt die App ab und zu,
//     sie lädt die Tasks und plant die Erinnerungen neu.
//     (Auf dem Mac läuft die App ohnehin meist offen – dort reicht die Live-Verbindung.)
//
// "#if os(iOS)" = dieser Teil wird nur für das iPhone eingebaut.

import SwiftUI
import FirebaseCore
import FirebaseAuth
#if os(iOS)
import BackgroundTasks
#else
import AppKit
#endif

@main
struct SoulApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = TaskStore()   // das "Gehirn", einmal für die ganze App
    @AppStorage("appearance") private var appearance = Appearance.system.rawValue

    nonisolated static let refreshID = "com.niklasvalerius.soul.refresh"

    init() {
        #if os(macOS)
        // Nur EIN Soul gleichzeitig: Zwei Instanzen sperren sich gegenseitig den Firebase-Speicher
        // (Absturz „Failed to open DB … LOCK“). Läuft schon eins, holen wir es nach vorne und beenden uns.
        Self.handOverToRunningInstance()
        #endif
        if FirebaseApp.app() == nil { FirebaseApp.configure() }
        DeviceVersions.startReporting(app: "Soul")    // Stand dieses Geräts nach Firebase (Einstellungen → Geräte & Versionen)
        #if os(macOS)
        // Schmale, helle Scroll-Leisten, die nur beim Scrollen erscheinen (wie in der PWA) –
        // auch wenn am Mac „Rollbalken: Immer“ eingestellt ist. Gilt nur für Soul.
        UserDefaults.standard.set("WhenScrolling", forKey: "AppleShowScrollBars")
        #endif
    }

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                #if os(iOS)
                .scrollDismissesKeyboard(.interactively)   // beim Scrollen geht die Tastatur mit runter
                #endif
                // Hell / Dunkel / Auto aus den Einstellungen – beim Start und bei jeder Änderung
                .onAppear {
                    (Appearance(rawValue: appearance) ?? .system).apply()
                    #if os(iOS)
                    DispatchQueue.main.async { KeyboardDismisser.shared.install() }   // daneben tippen = Tastatur zu
                    #endif
                }
                .onChange(of: appearance) { (Appearance(rawValue: appearance) ?? .system).apply() }
        }
        #if os(macOS)
        .defaultSize(width: 1280, height: 820)
        .windowStyle(.hiddenTitleBar)          // wie die PWA: Seitenleiste + Tabs bis ganz oben
        #endif
        #if os(iOS)
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { Self.scheduleRefresh() }
            if phase == .active { KeyboardDismisser.shared.install() }
        }
        .backgroundTask(.appRefresh(Self.refreshID)) {
            Self.scheduleRefresh()
            await Self.refreshReminders()
        }
        #endif
    }

    #if os(macOS)
    static func handOverToRunningInstance() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let me = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .filter { $0.processIdentifier != me && !$0.isTerminated }
        guard let other = others.first else { return }
        other.activate()
        exit(0)
    }
    #endif

    #if os(iOS)
    /// "Weck mich frühestens in 30 Minuten" – wann genau, entscheidet iOS
    nonisolated static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
    #endif

    nonisolated static func refreshReminders() async {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        do {
            let tasks = try await TaskStore.fetchTasks(uid: uid)
            let lead = try await TaskStore.fetchDefaultLead(uid: uid)
            _ = await Reminders.reschedule(tasks: tasks, defaultLead: lead)
        } catch {
            // Kein Internet → alte Erinnerungen bleiben stehen
        }
    }
}
