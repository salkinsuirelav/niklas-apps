// TaskStore.swift – das "Gehirn" der App
//
//   1. Login mit deinem bestehenden Tasks-Konto (dasselbe wie in der Web-App)
//   2. LIVE-Verbindung zu Firestore: ändert sich am Mac/in der PWA etwas, ist es sofort hier
//   3. Abhaken, Anlegen, Bearbeiten, Löschen – schreibt im selben Format wie die PWA
//   4. Nach jeder Änderung: Erinnerungen neu planen (Reminders.swift)

import Foundation
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore

@MainActor
@Observable
final class TaskStore {
    var userEmail: String? = nil
    var tasks: [TaskItem] = []
    var error: String? = nil
    var isLoading = false
    var plannedCount = 0

    private var listener: ListenerRegistration?   // die Live-Verbindung (zum Beenden beim Abmelden)

    init() {
        if FirebaseApp.app() == nil { FirebaseApp.configure() }
        userEmail = Auth.auth().currentUser?.email
        startListening()
    }

    // MARK: Listen für die Ansicht

    var open: [TaskItem] { tasks.filter { !$0.isDone }.sorted { $0.sortKey < $1.sortKey } }
    /// Heute + überfällig (wie "Heute" in der PWA)
    var today: [TaskItem] { open.filter { ($0.date ?? "9999") <= DateText.today() } }
    /// Alles mit Datum in der Zukunft
    var upcoming: [TaskItem] { open.filter { ($0.date ?? "0000") > DateText.today() && $0.date != nil } }
    /// Eingang: ohne Datum
    var inbox: [TaskItem] { open.filter { $0.date == nil } }

    // MARK: Login

    func login(email: String, password: String) async {
        do {
            userEmail = try await Self.signIn(email: email, password: password)
            error = nil
            startListening()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func logout() {
        listener?.remove()
        listener = nil
        try? Auth.auth().signOut()
        tasks = []
        userEmail = nil
    }

    // MARK: Live-Verbindung

    /// Firestore meldet sich bei JEDER Änderung von selbst (wie onSnapshot in store.js).
    func startListening() {
        guard listener == nil, let uid = Auth.auth().currentUser?.uid else { return }
        isLoading = true
        listener = Self.tasksRef(uid).addSnapshotListener { [weak self] snap, err in
            // Dieser Block läuft bei jeder Änderung. Erst Daten übersetzen, dann auf dem Haupt-Thread übernehmen.
            let items = snap?.documents.map { TaskItem(id: $0.documentID, data: $0.data()) }
            let message = err?.localizedDescription
            Task { @MainActor in
                guard let self else { return }
                self.isLoading = false
                if let items { self.tasks = items; self.error = nil }
                if let message { self.error = message }
                await self.replanReminders()
            }
        }
    }

    /// Erinnerungen neu planen – mit deinem Standard-Vorlauf aus der Web-App
    func replanReminders() async {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        let lead: Int?
        do { lead = try await Self.fetchDefaultLead(uid: uid) } catch { lead = 10 }   // offline → Standard 10 Min
        plannedCount = await Reminders.reschedule(tasks: tasks, defaultLead: lead)
    }

    // MARK: Schreiben (gleiches Format wie die PWA)

    /// Neuer Task. Felder exakt wie addTask() in model.js.
    func add(title: String, date: String?, time: String?, repeatRule: String = "") {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let uid = Auth.auth().currentUser?.uid else { return }
        let id = Self.newID()
        let now = Self.nowMs()
        let doc: [String: Any] = [
            "id": id, "title": title, "notes": "", "projectId": NSNull(),
            "date": date ?? NSNull(), "time": (date == nil ? nil : time) ?? NSNull(),
            "duration": 60, "priority": "", "status": "todo", "repeat": repeatRule, "ai": false,
            "createdAt": now, "updatedAt": now,
        ]
        Self.tasksRef(uid).document(id).setData(doc) { [weak self] err in
            if let err { Task { @MainActor in self?.error = err.localizedDescription } }
        }
    }

    /// Titel, Datum, Uhrzeit, Wiederholung, Notizen ändern. Nur diese Felder – alles andere bleibt, wie es ist.
    func update(_ t: TaskItem) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        Self.tasksRef(uid).document(t.id).updateData([
            "title": t.title, "notes": t.notes,
            "date": t.date ?? NSNull(), "time": (t.date == nil ? nil : t.time) ?? NSNull(),
            "repeat": t.repeatRule, "updatedAt": Self.nowMs(),
        ])
    }

    /// Abhaken / wieder öffnen. Bei Wiederholung entsteht – wie in der PWA – der nächste Termin als neuer Task.
    func toggleDone(_ t: TaskItem) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        let ref = Self.tasksRef(uid).document(t.id)
        let now = Self.nowMs()
        if t.isDone {
            ref.updateData(["status": "todo", "doneAt": NSNull(), "updatedAt": now])
            return
        }
        ref.updateData(["status": "done", "doneAt": now, "updatedAt": now])
        if !t.repeatRule.isEmpty {
            Task { await Self.createNextOccurrence(uid: uid, taskID: t.id) }
        }
    }

    func delete(_ t: TaskItem) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        Self.tasksRef(uid).document(t.id).delete()
    }

    // MARK: Netzwerk-Helfer (laufen im Hintergrund)

    nonisolated static func tasksRef(_ uid: String) -> CollectionReference {
        Firestore.firestore().collection("users").document(uid).collection("tasks")
    }

    /// Gleiche ID-Art wie uid() in util.js: Zeit (Basis 36) + 6 Zufallszeichen
    nonisolated static func newID() -> String {
        let time = String(Int(Date().timeIntervalSince1970 * 1000), radix: 36)
        let chars = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        return time + String((0..<6).map { _ in chars.randomElement()! })
    }

    nonisolated static func nowMs() -> Double { (Date().timeIntervalSince1970 * 1000).rounded() }

    /// Kopie des Tasks mit nächstem Datum anlegen (alle anderen Felder bleiben gleich, wie in toggleDone der PWA)
    nonisolated static func createNextOccurrence(uid: String, taskID: String) async {
        guard let snap = try? await tasksRef(uid).document(taskID).getDocument(),
              var d = snap.data() else { return }
        let rule = d["repeat"] as? String ?? ""
        let date = d["date"] as? String
        guard let next = RepeatRule.next(after: date, rule: rule) else { return }
        let id = newID(), now = nowMs()
        d["id"] = id
        d["status"] = "todo"
        d["date"] = next
        d["createdAt"] = now
        d["updatedAt"] = now
        d.removeValue(forKey: "doneAt")
        if let skip = d["skip"] as? [String], let date { d["skip"] = skip.filter { $0 > date } }
        try? await tasksRef(uid).document(id).setData(d)
    }

    nonisolated static func signIn(email: String, password: String) async throws -> String? {
        try await Auth.auth().signIn(withEmail: email, password: password).user.email
    }

    /// Für die Hintergrund-Aktualisierung (SoulApp.swift): einmal alles laden
    nonisolated static func fetchTasks(uid: String) async throws -> [TaskItem] {
        try await tasksRef(uid).getDocuments().documents.map { TaskItem(id: $0.documentID, data: $0.data()) }
    }

    /// "Erinnerung X Min vorher" aus der Web-App (users/<ID>/meta/pushprefs). nil = ausgeschaltet.
    nonisolated static func fetchDefaultLead(uid: String) async throws -> Int? {
        let d = try await Firestore.firestore()
            .collection("users").document(uid)
            .collection("meta").document("pushprefs")
            .getDocument().data() ?? [:]
        let enabled = d["enabled"] as? Bool ?? true
        let lead = (d["lead"] as? NSNumber)?.intValue ?? 10
        return enabled && lead >= 0 ? lead : nil
    }
}
