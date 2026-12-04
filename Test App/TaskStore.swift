// TaskStore.swift – das "Gehirn" der App (Schritt 3b)
// Ersetzt den kompletten Inhalt deiner TaskStore.swift.
//
// Aufgabe dieser Datei:
//   1. Firebase starten
//   2. Mit deinem bestehenden Tasks-Konto einloggen (dasselbe wie in der Web-App)
//   3. Deine Tasks aus Firestore laden: users/<deine-ID>/tasks
//   4. NEU: Erinnerungen planen lassen (siehe Reminders.swift)

import Foundation
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore

// Ein Task, so wie die App ihn braucht. Nur die Felder, die wir gerade nutzen.
// "nonisolated" = darf auch außerhalb des Haupt-Threads benutzt werden (wichtig fürs Laden im Hintergrund).
nonisolated struct TaskItem: Identifiable, Sendable {
    let id: String
    let title: String
    let date: String?      // z. B. "2026-12-04" (genau wie in der Web-App gespeichert)
    let time: String?      // z. B. "14:30"
    let status: String     // "todo" oder "done"
    let remind: Int?       // NEU: Minuten vorher. nil = Standard, -1 = keine Erinnerung

    // Text unter dem Titel, z. B. "04.12. · 14:30"
    var whenText: String? {
        switch (date, time) {
        case let (d?, t?): return "\(Self.german(d)) · \(t)"
        case let (d?, nil): return Self.german(d)
        default: return nil
        }
    }

    // Zum Sortieren: Tasks ohne Datum landen hinten
    var sortKey: String { (date ?? "9999-99-99") + (time ?? "99:99") }

    static func german(_ iso: String) -> String {
        let p = iso.split(separator: "-")
        return p.count == 3 ? "\(p[2]).\(p[1])." : iso
    }
}

// @Observable = wenn sich hier etwas ändert, zeichnet SwiftUI den Bildschirm automatisch neu.
// @MainActor  = alles hier läuft auf dem Haupt-Thread, auf dem auch die Oberfläche läuft.
@MainActor
@Observable
final class TaskStore {
    var userEmail: String? = nil
    var tasks: [TaskItem] = []
    var error: String? = nil
    var isLoading = false
    var plannedCount = 0       // NEU: wie viele Erinnerungen gerade geplant sind

    // Nur offene Tasks, sortiert nach Datum + Uhrzeit
    var openTasks: [TaskItem] {
        tasks.filter { $0.status != "done" }.sorted { $0.sortKey < $1.sortKey }
    }

    init() {
        // Firebase liest seine Einstellungen aus GoogleService-Info.plist
        if FirebaseApp.app() == nil { FirebaseApp.configure() }
        // Schon mal eingeloggt? Firebase merkt sich das, auch nach App-Neustart.
        userEmail = Auth.auth().currentUser?.email
    }

    func login(email: String, password: String) async {
        do {
            userEmail = try await Self.signIn(email: email, password: password)
            error = nil
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func logout() {
        try? Auth.auth().signOut()
        tasks = []
        userEmail = nil
    }

    // Holt alle Tasks einmal frisch vom Server (beim Öffnen + beim Runterziehen der Liste)
    func load() async {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            tasks = try await Self.fetchTasks(uid: uid)
            // NEU: Standard-Vorlauf aus deinen Web-App-Einstellungen holen, dann Erinnerungen planen
            let defaultLead = try await Self.fetchDefaultLead(uid: uid)
            plannedCount = await Reminders.reschedule(tasks: tasks, defaultLead: defaultLead)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    // --- Netzwerk-Teil: läuft im Hintergrund, gibt nur fertige, einfache Daten zurück ---

    nonisolated static func signIn(email: String, password: String) async throws -> String? {
        let result = try await Auth.auth().signIn(withEmail: email, password: password)
        return result.user.email
    }

    nonisolated static func fetchTasks(uid: String) async throws -> [TaskItem] {
        let snap = try await Firestore.firestore()
            .collection("users").document(uid)
            .collection("tasks")
            .getDocuments()
        // Jedes Firestore-Dokument in einen TaskItem übersetzen
        return snap.documents.map { doc in
            let d = doc.data()
            return TaskItem(
                id: doc.documentID,
                title: d["title"] as? String ?? "(ohne Titel)",
                date: d["date"] as? String,
                time: d["time"] as? String,
                status: d["status"] as? String ?? "todo",
                remind: (d["remind"] as? NSNumber)?.intValue
            )
        }
    }

    // NEU: Deine Einstellung "Erinnerung X Min vorher" aus der Web-App (users/<ID>/meta/pushprefs).
    // Gibt nil zurück, wenn Erinnerungen dort ausgeschaltet sind.
    nonisolated static func fetchDefaultLead(uid: String) async throws -> Int? {
        let doc = try await Firestore.firestore()
            .collection("users").document(uid)
            .collection("meta").document("pushprefs")
            .getDocument()
        let d = doc.data() ?? [:]
        let enabled = d["enabled"] as? Bool ?? true            // gleiche Standardwerte wie die Web-App
        let lead = (d["lead"] as? NSNumber)?.intValue ?? 10
        return enabled && lead >= 0 ? lead : nil
    }
}
