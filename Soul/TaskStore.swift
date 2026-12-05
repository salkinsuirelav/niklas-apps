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
    var projects: [Project] = []
    var entries: [TimeEntry] = []
    var blocks: [TimeBlock] = []

    private var listener: ListenerRegistration?   // die Live-Verbindung (zum Beenden beim Abmelden)
    private var otherListeners: [ListenerRegistration] = []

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

    // MARK: Heute (wie todayList() in model.js)

    /// Offene Tasks mit Datum heute/überfällig, OHNE feste Uhrzeit, nicht "wartet". Eigene Reihenfolge zuerst.
    var todayList: [TaskItem] {
        let t0 = DateText.today()
        return tasks
            .filter { !$0.isDone && $0.status != "waiting" && $0.time == nil && ($0.date ?? "9999") <= t0 }
            .sorted { a, b in
                let oa = a.order ?? 1e15, ob = b.order ?? 1e15
                return oa != ob ? oa < ob : Prio.byPrio(a, b)
            }
    }
    var activeProjects: [Project] { projects.filter { !$0.archived }.sorted { $0.createdAt < $1.createdAt } }
    func project(_ id: String?) -> Project? { id.flatMap { pid in projects.first { $0.id == pid } } }

    /// Projekt-Aufgaben = Tasks mit (existierendem) Projekt, Sonstiges = Rest
    var todayProjectTasks: [TaskItem] { todayList.filter { project($0.projectId) != nil } }
    var todayOtherTasks: [TaskItem] { todayList.filter { project($0.projectId) == nil } }
    /// Termine heute (mit Uhrzeit)
    var appointmentsToday: [TaskItem] {
        tasks.filter { $0.time != nil && $0.date == DateText.today() }.sorted { ($0.time ?? "") < ($1.time ?? "") }
    }
    var doneToday: [TaskItem] {
        let a = Clock.ms(of: DateText.today())
        return tasks.filter { $0.isDone && ($0.doneAt ?? 0) >= a }.sorted { ($0.doneAt ?? 0) > ($1.doneAt ?? 0) }
    }

    // MARK: Zeiterfassung

    var running: TimeEntry? { entries.filter(\.isRunning).max { $0.start < $1.start } }
    func task(_ id: String?) -> TaskItem? { id.flatMap { tid in tasks.first { $0.id == tid } } }
    func tracked(task id: String, now: Double = Clock.nowMs()) -> Double {
        entries.filter { $0.taskId == id }.reduce(0) { $0 + $1.ms(now: now) }
    }
    /// Erfasste Zeit zwischen zwei Tagen (bis exklusiv), optional nur für ein Projekt
    func tracked(from: String, to: String, project pid: String?? = nil, now: Double = Clock.nowMs()) -> Double {
        let a = Clock.ms(of: from), b = Clock.ms(of: to)
        return entries.filter { e in
            guard let pid else { return true }
            return entryProject(e) == pid
        }.reduce(0) { $0 + $1.ms(from: a, to: b, now: now) }
    }
    /// Projekt eines Eintrags: das aktuelle Projekt seines Tasks, sonst das gespeicherte
    func entryProject(_ e: TimeEntry) -> String? { task(e.taskId)?.projectId ?? e.projectId }

    /// Wochenstart (Montag) für ein Datum
    static func weekStart(_ day: String) -> String { DateText.addDays(day, -DateText.weekday(day)) }

    var currentUID: String? { Auth.auth().currentUser?.uid }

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
        otherListeners.forEach { $0.remove() }
        otherListeners = []
        try? Auth.auth().signOut()
        tasks = []
        projects = []
        entries = []
        blocks = []
        userEmail = nil
    }

    // MARK: Live-Verbindung

    /// Firestore meldet sich bei JEDER Änderung von selbst (wie onSnapshot in store.js).
    func startListening() {
        guard listener == nil, let uid = Auth.auth().currentUser?.uid else { return }
        let base = Firestore.firestore().collection("users").document(uid)
        otherListeners = [
            base.collection("projects").addSnapshotListener { [weak self] snap, _ in
                let items = snap?.documents.map { Project(id: $0.documentID, data: $0.data()) }
                Task { @MainActor in if let items { self?.projects = items } }
            },
            base.collection("entries").addSnapshotListener { [weak self] snap, _ in
                let items = snap?.documents.map { TimeEntry(id: $0.documentID, data: $0.data()) }
                Task { @MainActor in if let items { self?.entries = items } }
            },
            base.collection("blocks").addSnapshotListener { [weak self] snap, _ in
                let items = snap?.documents.map { TimeBlock(id: $0.documentID, data: $0.data()) }
                Task { @MainActor in if let items { self?.blocks = items } }
            },
        ]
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
    func add(title: String, date: String?, time: String?, repeatRule: String = "", projectId: String? = nil) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let uid = Auth.auth().currentUser?.uid else { return }
        let id = Self.newID()
        let now = Self.nowMs()
        let doc: [String: Any] = [
            "id": id, "title": title, "notes": "", "projectId": projectId ?? NSNull(),
            "date": date ?? NSNull(), "time": (date == nil ? nil : time) ?? NSNull(),
            "duration": 60, "priority": "", "status": "todo", "repeat": repeatRule, "ai": false,
            "createdAt": now, "updatedAt": now,
        ]
        Self.tasksRef(uid).document(id).setData(doc) { [weak self] err in
            if let err { Task { @MainActor in self?.error = err.localizedDescription } }
        }
    }

    /// Neuer Task mit allen Feldern aus dem Editor (Priorität, Dauer, Status, Erinnerung …)
    func add(_ t: TaskItem) {
        let title = t.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let uid = Auth.auth().currentUser?.uid else { return }
        let id = Self.newID(), now = Self.nowMs()
        Self.tasksRef(uid).document(id).setData([
            "id": id, "title": title, "notes": t.notes, "projectId": t.projectId ?? NSNull(),
            "date": t.date ?? NSNull(), "time": (t.date == nil ? nil : t.time) ?? NSNull(),
            "duration": t.duration, "priority": t.priority, "status": t.status, "repeat": t.repeatRule,
            "remind": t.remind ?? NSNull(), "doneAt": t.isDone ? now : NSNull(), "ai": false,
            "createdAt": now, "updatedAt": now,
        ]) { [weak self] err in
            if let err { Task { @MainActor in self?.error = err.localizedDescription } }
        }
    }

    /// Neue Aufgabe für heute, unten in die Heute-Liste (wie addToday() in model.js)
    func addToday(title: String, projectId: String?, duration: Int) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let uid = Auth.auth().currentUser?.uid else { return }
        let id = Self.newID(), now = Self.nowMs()
        let nextOrder = (todayList.compactMap(\.order).max() ?? Double(todayList.count - 1)) + 1
        Self.tasksRef(uid).document(id).setData([
            "id": id, "title": title, "notes": "", "projectId": projectId ?? NSNull(),
            "date": DateText.today(), "time": NSNull(), "duration": duration, "priority": "",
            "status": "todo", "repeat": "", "ai": false, "order": nextOrder,
            "createdAt": now, "updatedAt": now,
        ])
    }

    /// Timer starten: laufende Einträge beenden, neuen anlegen, Task auf "doing" (wie startTimer())
    func startTimer(_ t: TaskItem) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        let db = Firestore.firestore().collection("users").document(uid)
        let now = Self.nowMs()
        let batch = Firestore.firestore().batch()
        for e in entries where e.isRunning {
            batch.updateData(["end": now, "updatedAt": now], forDocument: db.collection("entries").document(e.id))
        }
        let id = Self.newID()
        batch.setData(["id": id, "taskId": t.id, "projectId": t.projectId ?? NSNull(), "start": now, "end": NSNull(),
                       "createdAt": now, "updatedAt": now], forDocument: db.collection("entries").document(id))
        if t.status == "todo" {
            batch.updateData(["status": "doing", "updatedAt": now], forDocument: db.collection("tasks").document(t.id))
        }
        batch.commit()
    }

    func stopTimer() {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        let now = Self.nowMs()
        for e in entries where e.isRunning {
            Firestore.firestore().collection("users").document(uid).collection("entries").document(e.id)
                .updateData(["end": now, "updatedAt": now])
        }
    }

    /// Alle Felder aus dem Bearbeiten-Fenster speichern (wie die Felder im Sheet der PWA).
    /// Wechselt der Status auf/aus „Erledigt“, wird doneAt gesetzt bzw. gelöscht – wie toggleDone().
    func update(_ t: TaskItem) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        let old = task(t.id)
        let now = Self.nowMs()
        var data: [String: Any] = [
            "title": t.title, "notes": t.notes, "projectId": t.projectId ?? NSNull(),
            "date": t.date ?? NSNull(), "time": (t.date == nil ? nil : t.time) ?? NSNull(),
            "repeat": t.repeatRule, "priority": t.priority, "status": t.status,
            "duration": t.duration, "remind": t.remind ?? NSNull(), "updatedAt": now,
        ]
        let becameDone = t.isDone && old?.isDone == false
        if becameDone { data["doneAt"] = now }
        if !t.isDone && old?.isDone == true { data["doneAt"] = NSNull() }
        if becameDone && running?.taskId == t.id { stopTimer() }
        Self.tasksRef(uid).document(t.id).updateData(data)
        if becameDone && !t.repeatRule.isEmpty {
            Task { await Self.createNextOccurrence(uid: uid, taskID: t.id) }
        }
    }

    /// In „Heute“ umsortieren: id vor `before` schieben (nil = ans Ende) – wie reorderToday() in model.js
    func reorderToday(_ id: String, before: String?) {
        guard let uid = Auth.auth().currentUser?.uid, let moved = task(id) else { return }
        var list = todayList.filter { $0.id != id }
        let j = before.flatMap { b in list.firstIndex { $0.id == b } } ?? list.count
        list.insert(moved, at: j)
        let now = Self.nowMs()
        for (k, x) in list.enumerated() where x.order != Double(k) {
            Self.tasksRef(uid).document(x.id).updateData(["order": k, "updatedAt": now])
        }
    }

    /// Aus „Ohne Datum“ nach heute holen (wie pull-today)
    func pullToday(_ t: TaskItem) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        let nextOrder = (todayList.compactMap(\.order).max() ?? Double(todayList.count - 1)) + 1
        Self.tasksRef(uid).document(t.id).updateData(["date": DateText.today(), "order": nextOrder, "updatedAt": Self.nowMs()])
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
        if running?.taskId == t.id { stopTimer() }
        ref.updateData(["status": "done", "doneAt": now, "updatedAt": now])
        if !t.repeatRule.isEmpty {
            Task { await Self.createNextOccurrence(uid: uid, taskID: t.id) }
        }
    }

    /// Zeiteintrag löschen (Rückblick → Einträge dieser Woche)
    func deleteEntry(_ e: TimeEntry) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        Firestore.firestore().collection("users").document(uid).collection("entries").document(e.id).delete()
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
