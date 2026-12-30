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
    var error: String? = nil
    var isLoading = false
    var plannedCount = 0
    /// Aufgabe im Fokus-Modus (ganzer Bildschirm, liegt über der ganzen App – wie ui.focusTask in der PWA)
    var focusTaskId: String? = nil
    /// Nur wenn im Fokus eine Routine ist: Tag des Termins (alle Termine einer Routine teilen sich die ID)
    var focusRoutineDay: String? = nil
    var blocks: [TimeBlock] = []
    /// Wiederholung, für die gerade „Nur zukünftige / Ganze Serie löschen“ gefragt wird (SeriesDelete.swift)
    var seriesToDelete: TaskItem? = nil

    // Rohdaten aus Firestore. Nur über setTasks/setProjects/setEntries ändern,
    // damit die fertigen Listen darunter mitgerechnet werden.
    private(set) var tasks: [TaskItem] = []
    private(set) var projects: [Project] = []
    /// Bereiche (Areas) über den Projekten, z. B. Finance / Health / Social (Areas.swift)
    private(set) var areas: [Area] = []
    /// Routinen (Routines.swift): wiederkehrend, mit Streak statt „erledigt“
    private(set) var routines: [Routine] = []
    private(set) var entries: [TimeEntry] = []

    private var listener: ListenerRegistration?   // die Live-Verbindung (zum Beenden beim Abmelden)
    private var otherListeners: [ListenerRegistration] = []
    private var reminderSignature = ""

    init() {
        if FirebaseApp.app() == nil { FirebaseApp.configure() }
        userEmail = Auth.auth().currentUser?.email
        startListening()
    }

    // MARK: Fertige Listen
    //
    // WICHTIG für die Geschwindigkeit: Diese Listen werden EINMAL ausgerechnet, wenn neue Daten
    // kommen – nicht bei jedem Neuzeichnen. Früher waren das "computed properties": jede Karte hat
    // dann z. B. alle Zeiteinträge durchsucht, und das bei jedem Tippen.

    /// Offene Aufgaben (Termine sind nichts zum Abarbeiten und stehen hier nicht)
    private(set) var open: [TaskItem] = []
    /// Heute + überfällig (wie "Heute" in der PWA)
    private(set) var today: [TaskItem] = []
    /// Alles mit Datum in der Zukunft
    private(set) var upcoming: [TaskItem] = []
    /// Eingang: ohne Datum
    private(set) var inbox: [TaskItem] = []
    /// Offene Tasks mit Datum heute/überfällig, OHNE feste Uhrzeit. Eigene Reihenfolge zuerst.
    private(set) var todayList: [TaskItem] = []
    /// Projekt-Aufgaben = Tasks mit (existierendem) Projekt, Sonstiges = Rest
    private(set) var todayProjectTasks: [TaskItem] = []
    private(set) var todayOtherTasks: [TaskItem] = []
    /// Termine heute (mit Uhrzeit)
    private(set) var appointmentsToday: [TaskItem] = []
    private(set) var doneToday: [TaskItem] = []
    private(set) var activeProjects: [Project] = []
    /// Nachschlagen in einem Schritt statt Liste durchsuchen
    private(set) var tasksByDate: [String: [TaskItem]] = [:]
    /// Offene Aufgaben mit Wiederholung (für die Vorschau im Plan)
    private(set) var repeating: [TaskItem] = []
    private(set) var running: TimeEntry? = nil          // zuletzt gestarteter Timer
    private(set) var runningAll: [TimeEntry] = []       // alle laufenden Timer (mehrere gleichzeitig möglich), neuester zuerst
    /// Aufgaben, an denen Claude gerade arbeitet (ClaudeJobs.swift)
    var aiBusy: Set<String> = []
    private var tasksById: [String: TaskItem] = [:]
    private var projectsById: [String: Project] = [:]
    private var openEntries: [TimeEntry] = []
    private var closedMsByTask: [String: Double] = [:]
    private var derivedDay = ""

    func setTasks(_ new: [TaskItem]) {
        tasks = new
        rebuildTasks()
    }
    func setProjects(_ new: [Project]) {
        projects = new
        projectsById = Dictionary(new.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        assign(\.activeProjects, new.filter { !$0.archived }.sorted { $0.createdAt < $1.createdAt })
        rebuildTasks()   // Projekt-Aufgaben vs. Sonstiges hängt an den Projekten
    }
    func setAreas(_ new: [Area]) {
        let sorted = new.sorted { ($0.order, $0.createdAt) < ($1.order, $1.createdAt) }
        if sorted != areas { areas = sorted }
    }
    func setRoutines(_ new: [Routine]) {
        let sorted = new.sorted { ($0.order, $0.createdAt) < ($1.order, $1.createdAt) }
        if sorted != routines { routines = sorted }
    }
    func setEntries(_ new: [TimeEntry]) {
        entries = new
        var closed: [String: Double] = [:], live: [TimeEntry] = []
        for e in new {
            if e.end == nil { live.append(e) } else if let id = e.taskId { closed[id, default: 0] += e.ms() }
        }
        closedMsByTask = closed
        openEntries = live
        assign(\.running, live.max { $0.start < $1.start })
        assign(\.runningAll, live.sorted { $0.start > $1.start })
    }

    /// Nach Mitternacht oder beim Zurückkehren in die App: "Heute" neu einteilen
    func refreshDayIfNeeded() {
        if DateText.today() != derivedDay { rebuildTasks() }
    }

    private func rebuildTasks() {
        let t0 = DateText.today()
        derivedDay = t0
        tasksById = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var byDate: [String: [TaskItem]] = [:]
        for t in tasks { if let d = t.date { byDate[d, default: []].append(t) } }
        tasksByDate = byDate

        let openList = tasks.filter { !$0.isDone }.sorted {
            ($0.date ?? "9999-99-99", $0.time ?? "99:99", $0.createdAt) < ($1.date ?? "9999-99-99", $1.time ?? "99:99", $1.createdAt)
        }
        assign(\.open, openList.filter { !$0.isEvent })
        assign(\.today, openList.filter { !$0.isEvent && ($0.date ?? "9999") <= t0 })
        assign(\.upcoming, openList.filter { ($0.date ?? "0000") > t0 && $0.date != nil })
        assign(\.inbox, openList.filter { $0.date == nil })
        assign(\.repeating, openList.filter { !$0.repeatRule.isEmpty })

        let list = tasks
            .filter { !$0.isDone && $0.time == nil && ($0.date ?? "9999") <= t0 }
            .sorted { a, b in
                let oa = a.order ?? 1e15, ob = b.order ?? 1e15
                return oa != ob ? oa < ob : Prio.byPrio(a, b)
            }
        assign(\.todayList, list)
        assign(\.todayProjectTasks, list.filter { project($0.projectId) != nil })
        assign(\.todayOtherTasks, list.filter { project($0.projectId) == nil })
        // Dazu Termin-Serien, die heute stattfinden (ihr Datum bleibt beim ersten Termin stehen)
        let seriesToday = repeating.filter { $0.isEvent && $0.repeats(on: t0) }
        assign(\.appointmentsToday, ((byDate[t0] ?? []).filter { $0.time != nil } + seriesToday).sorted { ($0.time ?? "") < ($1.time ?? "") })
        let a = Clock.ms(of: t0)
        assign(\.doneToday, tasks.filter { $0.isDone && ($0.doneAt ?? 0) >= a }.sorted { ($0.doneAt ?? 0) > ($1.doneAt ?? 0) })
        WidgetSync.push(self)   // Home-Bildschirm-Widget mit den neuen Listen versorgen
        GoogleCalendarSync.shared.schedule(self)   // Termine in den Google-Kalender „Soul“ spiegeln (falls verbunden)
    }

    /// Nur zuweisen, wenn sich wirklich etwas geändert hat – sonst würden alle Ansichten,
    /// die diese Liste zeigen, umsonst neu gezeichnet.
    private func assign<T: Equatable>(_ kp: ReferenceWritableKeyPath<TaskStore, T>, _ value: T) {
        if self[keyPath: kp] != value { self[keyPath: kp] = value }
    }

    func project(_ id: String?) -> Project? { id.flatMap { projectsById[$0] } }

    // MARK: Zeiterfassung

    func task(_ id: String?) -> TaskItem? { id.flatMap { tasksById[$0] } }
    func tracked(task id: String, now: Double = Clock.nowMs()) -> Double {
        openEntries.reduce(closedMsByTask[id] ?? 0) { $1.taskId == id ? $0 + $1.ms(now: now) : $0 }
    }
    /// Erfasste Zeit zwischen zwei Tagen (bis exklusiv), optional nur für ein Projekt
    func tracked(from: String, to: String, project pid: String?? = nil, now: Double = Clock.nowMs()) -> Double {
        let a = Clock.ms(of: from), b = Clock.ms(of: to)
        var sum = 0.0
        for e in entries {
            if let pid, entryProject(e) != pid { continue }
            sum += e.ms(from: a, to: b, now: now)
        }
        return sum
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
        setTasks([])
        setProjects([])
        setAreas([])
        setRoutines([])
        setEntries([])
        blocks = []
        aiBusy = []
        reminderSignature = ""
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
                Task { @MainActor in if let items { self?.setProjects(items) } }
            },
            base.collection("entries").addSnapshotListener { [weak self] snap, _ in
                let items = snap?.documents.map { TimeEntry(id: $0.documentID, data: $0.data()) }
                Task { @MainActor in if let items { self?.setEntries(items) } }
            },
            base.collection("routines").addSnapshotListener { [weak self] snap, _ in
                let items = snap?.documents.map { Routine(id: $0.documentID, data: $0.data()) }
                Task { @MainActor in if let items { self?.setRoutines(items) } }
            },
            base.collection("areas").addSnapshotListener { [weak self] snap, _ in
                let items = snap?.documents.map { Area(id: $0.documentID, data: $0.data()) }
                Task { @MainActor in if let items { self?.setAreas(items) } }
            },
            base.collection("blocks").addSnapshotListener { [weak self] snap, _ in
                let items = snap?.documents.map { TimeBlock(id: $0.documentID, data: $0.data()) }
                Task { @MainActor in if let items { self?.blocks = items } }
            },
        ]
        otherListeners.append(listenToJobs(uid: uid))
        isLoading = true
        listener = Self.tasksRef(uid).addSnapshotListener { [weak self] snap, err in
            // Dieser Block läuft bei jeder Änderung. Erst Daten übersetzen, dann auf dem Haupt-Thread übernehmen.
            let items = snap?.documents.map { TaskItem(id: $0.documentID, data: $0.data()) }
            let message = err?.localizedDescription
            Task { @MainActor in
                guard let self else { return }
                self.isLoading = false
                if let items { self.setTasks(items); self.error = nil }
                if let message { self.error = message }
                await self.replanReminders()
            }
        }
    }

    /// Erinnerungen neu planen – mit deinem Standard-Vorlauf aus der Web-App.
    /// Ohne `force` nur, wenn sich an Terminen (Datum, Uhrzeit, Titel, Erinnerung) etwas geändert hat –
    /// sonst würde jedes Abhaken alle Erinnerungen löschen und neu anlegen.
    func replanReminders(force: Bool = false) async {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        let sig = tasks.compactMap { t -> String? in
            guard !t.isDone, let d = t.date, let tm = t.time else { return nil }
            // Termin-Serien: jeden Tag neu planen, damit die nächsten Termine nachrücken
            let series = t.isEvent && !t.repeatRule.isEmpty ? "\(t.repeatRule)|\(t.skip.joined(separator: ","))|\(t.repeatUntil ?? "")|\(DateText.today())" : ""
            return "\(t.id)|\(d)|\(tm)|\(t.remind ?? -2)|\(t.title)|\(series)"
        }.sorted().joined(separator: "\n")
        guard force || sig != reminderSignature else { return }
        reminderSignature = sig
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
            "remind": t.remind ?? NSNull(), "doneAt": t.isDone ? now : NSNull(), "ai": false, "kind": t.kind,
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

    /// Läuft für diese Aufgabe gerade ein Timer?
    func isLive(_ taskId: String?) -> Bool { taskId != nil && runningAll.contains { $0.taskId == taskId } }
    func liveEntry(_ taskId: String?) -> TimeEntry? { taskId == nil ? nil : runningAll.first { $0.taskId == taskId } }

    /// Timer starten: neuen Eintrag anlegen, Task auf "doing". Andere laufende Timer laufen weiter
    /// (Niklas arbeitet oft an mehreren Aufgaben gleichzeitig, 07.12.).
    func startTimer(_ t: TaskItem) {
        guard let uid = Auth.auth().currentUser?.uid, !isLive(t.id) else { return }
        let db = Firestore.firestore().collection("users").document(uid)
        let now = Self.nowMs()
        let batch = Firestore.firestore().batch()
        let id = Self.newID()
        batch.setData(["id": id, "taskId": t.id, "projectId": t.projectId ?? NSNull(), "start": now, "end": NSNull(),
                       "createdAt": now, "updatedAt": now], forDocument: db.collection("entries").document(id))
        if t.status == "todo" {
            batch.updateData(["status": "doing", "updatedAt": now], forDocument: db.collection("tasks").document(t.id))
        }
        batch.commit()
    }

    /// Timer stoppen: nur den dieser Aufgabe (taskId) oder – ohne Angabe – alle
    func stopTimer(_ taskId: String? = nil) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        let now = Self.nowMs()
        for e in entries where e.isRunning && (taskId == nil || e.taskId == taskId) {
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
            "duration": t.duration, "remind": t.remind ?? NSNull(), "kind": t.kind,
            "repeatUntil": t.repeatUntil ?? NSNull(), "updatedAt": now,
        ]
        let becameDone = t.isDone && old?.isDone == false
        if becameDone { data["doneAt"] = now }
        if !t.isDone && old?.isDone == true { data["doneAt"] = NSNull() }
        if becameDone && isLive(t.id) { stopTimer(t.id) }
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
        var changed: [String: Double] = [:]
        for (k, x) in list.enumerated() where x.order != Double(k) {
            changed[x.id] = Double(k)
            Self.tasksRef(uid).document(x.id).updateData(["order": k, "updatedAt": now])
        }
        // Sofort lokal übernehmen, damit die Liste beim Loslassen nicht kurz zurückspringt
        if !changed.isEmpty {
            setTasks(tasks.map { t in var t = t; if let o = changed[t.id] { t.order = o }; return t })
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
        if isLive(t.id) { stopTimer(t.id) }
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
        // Anhänge der Aufgabe auch aus iCloud entfernen – außer ein anderer Eintrag nutzt dieselbe Datei
        // (bei Wiederholungen teilen sich die erledigten Einträge die Anhänge mit dem offenen)
        let shared = Set(tasks.filter { $0.id != t.id }.flatMap(\.attachments).map(\.id))
        for a in t.attachments where !shared.contains(a.id) { Task { await AttachmentStore.deleteFile(a) } }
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
        guard var next = RepeatRule.next(after: date, rule: rule) else { return }
        // Einzeln gelöschte oder verschobene Termine überspringen
        let skipped = Set(d["skip"] as? [String] ?? [])
        while skipped.contains(next), let after = RepeatRule.next(after: next, rule: rule) { next = after }
        if let until = d["repeatUntil"] as? String, next > until { return }   // Serie ist beendet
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
