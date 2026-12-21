// PulseStore.swift – das "Gehirn" der App (wie gym/store.js)
//
//   1. Login mit deinem Tasks-Konto (dasselbe wie in der PWA und in Soul)
//   2. LIVE-Verbindung zu allen gym_*- und nut_*-Sammlungen: Änderungen in der PWA sind sofort hier
//   3. Schreiben im selben Format wie die PWA: jedes Dokument hat id, createdAt, updatedAt
//
// Firestore merkt sich alles auch offline auf dem iPhone und lädt Änderungen später hoch.
// Neue Daten kommen über die Listener rein – auch die eigenen (sofort, noch vor dem Server).
//
// Die Logik für Training, Pläne, Ernährung steht in Extensions (Gym.swift, Nutrition.swift).

import Foundation
import SwiftUI
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore

struct Toast: Equatable {
    let id = UUID()
    var text: String
    var hasUndo = false
    static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
}

@MainActor
@Observable
final class PulseStore {
    var userEmail: String? = nil
    var error: String? = nil
    var online = true
    var toast: Toast? = nil
    /// zuletzt hinzugefügter Satz / Eintrag – kurz hervorheben (wie flash() in der PWA)
    var flashId: String? = nil
    var rest: RestState? = nil                                   // laufende Satzpause (Rest.swift)

    // MARK: Rohdaten (nur über apply… setzen)
    private(set) var exercisesById: [String: Exercise] = [:]
    private(set) var sets: [GymSet] = []
    private(set) var days: [String: GymDay] = [:]
    private(set) var plans: [GymPlan] = []
    private(set) var activities: [Activity] = []
    private(set) var settings = GymSettings(nil)
    private(set) var foods: [String: Food] = [:]
    private(set) var log: [LogEntry] = []
    private(set) var weights: [Weight] = []
    private(set) var jobs: [Job] = []
    private(set) var coachJobs: [Job] = []                       // Coach-Chat (Coach.swift), alt → neu
    private(set) var helper: HelperInfo? = nil
    private(set) var tasks: [String: TaskLite] = [:]
    private(set) var entries: [Entry] = []
    private(set) var projects: [ProjectLite] = []

    // MARK: Fertige Nachschlage-Listen (einmal pro Snapshot gerechnet, nicht bei jedem Zeichnen)
    private(set) var exercises: [Exercise] = []                 // aktiv, sortiert
    private(set) var setsByDate: [String: [GymSet]] = [:]       // nach t sortiert
    private(set) var setsByEx: [String: [GymSet]] = [:]         // nach t sortiert
    private(set) var logByDate: [String: [LogEntry]] = [:]
    private(set) var activitiesByDate: [String: [Activity]] = [:]
    private(set) var trainingDates: [String] = []               // Tage mit Sätzen, neueste zuerst
    private(set) var sessionsByEx: [String: [Session]] = [:]    // Einheiten je Übung, neueste zuerst
    private(set) var prIds: Set<String> = []                    // Sätze, die eine Bestleistung waren
    private(set) var bestE1rmByEx: [String: Double] = [:]
    private(set) var kindById: [String: Kind] = [:]

    private var listeners: [ListenerRegistration] = []

    init() {
        if FirebaseApp.app() == nil { FirebaseApp.configure() }
        userEmail = Auth.auth().currentUser?.email
        startListening()
    }

    // MARK: Login

    func login(email: String, password: String) async {
        error = nil
        do {
            let result = try await Auth.auth().signIn(withEmail: email.trimmingCharacters(in: .whitespaces), password: password)
            userEmail = result.user.email
            startListening()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func logout() {
        listeners.forEach { $0.remove() }
        listeners = []
        try? Auth.auth().signOut()
        userEmail = nil
        exercisesById = [:]; sets = []; days = [:]; plans = []; activities = []; foods = [:]; log = []
        weights = []; jobs = []; coachJobs = []; tasks = [:]; entries = []; projects = []; helper = nil
        rebuildGym(); rebuildNutrition()
    }

    // MARK: Live-Verbindung

    private var uid: String? { Auth.auth().currentUser?.uid }
    private func ref(_ c: String) -> CollectionReference? {
        guard let uid else { return nil }
        return Firestore.firestore().collection("users").document(uid).collection(c)
    }

    /// Eine Sammlung beobachten. `apply` bekommt alle Dokumente als (id, Daten).
    private func listen(_ c: String, _ apply: @escaping @MainActor (PulseStore, [(String, [String: Any])]) -> Void) {
        guard let r = ref(c) else { return }
        listeners.append(r.addSnapshotListener(includeMetadataChanges: true) { [weak self] snap, err in
            let docs: [(String, [String: Any])]? = snap?.documents.map { ($0.documentID, $0.data()) }
            let fromCache = snap?.metadata.isFromCache ?? false
            let message = err?.localizedDescription
            Task { @MainActor in
                guard let self else { return }
                if let docs { apply(self, docs); self.online = !fromCache }
                if let message { self.error = message }
            }
        })
    }

    func startListening() {
        guard listeners.isEmpty, uid != nil else { return }
        listen("gym_exercises") { s, d in s.exercisesById = Dictionary(d.map { ($0.0, Exercise(id: $0.0, data: $0.1)) }, uniquingKeysWith: { a, _ in a }); s.rebuildGym() }
        listen("gym_sets") { s, d in s.sets = d.map { GymSet(id: $0.0, data: $0.1) }; s.rebuildGym() }
        listen("gym_days") { s, d in s.days = Dictionary(d.map { ($0.0, GymDay(id: $0.0, data: $0.1)) }, uniquingKeysWith: { a, _ in a }) }
        listen("gym_plans") { s, d in s.plans = d.map { GymPlan(id: $0.0, data: $0.1) }.sorted(by: PulseStore.planOrder) }
        listen("gym_activities") { s, d in
            s.activities = d.map { Activity(id: $0.0, data: $0.1) }
            s.activitiesByDate = Dictionary(grouping: s.activities, by: \.date).mapValues { $0.sorted { $0.t < $1.t } }
            PulseWidgetSync.push(s)
        }
        listen("gym_meta") { s, d in s.settings = GymSettings(d.first { $0.0 == "settings" }?.1) }
        listen("nut_foods") { s, d in s.foods = Dictionary(d.map { ($0.0, Food(id: $0.0, data: $0.1)) }, uniquingKeysWith: { a, _ in a }) }
        listen("nut_log") { s, d in s.log = d.map { LogEntry(id: $0.0, data: $0.1) }; s.rebuildNutrition() }
        listen("nut_weight") { s, d in s.weights = d.map { Weight(id: $0.0, data: $0.1) }.sorted { $0.id < $1.id } }
        listen("jobs") { s, d in
            let all = d.map { Job(id: $0.0, data: $0.1) }.sorted { $0.createdAt < $1.createdAt }
            s.jobs = all.filter { $0.type == "nutrition" }
            s.coachJobs = all.filter { $0.type == "coach" }
        }
        listen("meta") { s, d in s.helper = d.first { $0.0 == "helper" }.map { HelperInfo($0.1) } }
        listen("tasks") { s, d in s.tasks = Dictionary(d.map { ($0.0, TaskLite(id: $0.0, data: $0.1)) }, uniquingKeysWith: { a, _ in a }) }
        listen("entries") { s, d in s.entries = d.map { Entry(id: $0.0, data: $0.1) }; PulseWidgetSync.push(s) }
        listen("projects") { s, d in s.projects = d.map { ProjectLite(id: $0.0, data: $0.1) } }
    }

    /// Reihenfolge der Pläne: nach erstem Wochentag, dann Name (wie plans() in der PWA)
    static func planOrder(_ a: GymPlan, _ b: GymPlan) -> Bool {
        let da = a.days.min() ?? 7, db = b.days.min() ?? 7
        return da != db ? da < db : a.name.localizedCompare(b.name) == .orderedAscending
    }

    private func rebuildGym() {
        exercises = exercisesById.values.filter { !$0.archived }.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        let sorted = sets.sorted { $0.t < $1.t }
        setsByDate = Dictionary(grouping: sorted, by: \.date)
        setsByEx = Dictionary(grouping: sorted, by: \.exId)
        trainingDates = setsByDate.keys.sorted(by: >)

        // Alles, was die Karten sonst bei jedem Zeichnen neu durchsuchen würden, EINMAL hier rechnen
        kindById = exercisesById.mapValues { $0.kind ?? kindOfName($0.name) }
        var ses: [String: [Session]] = [:], prs: Set<String> = [], best: [String: Double] = [:]
        for (exId, list) in setsByEx {
            ses[exId] = Dictionary(grouping: list, by: \.date).map { Session(date: $0.key, sets: $0.value) }.sorted { $0.date > $1.date }
            let isWeight = (kindById[exId] ?? .weight) == .weight
            var maxSoFar = 0.0, hadEarlier = false
            for s in list {   // list ist nach Zeit sortiert
                if s.isRep {
                    let v = e1rm(s.w ?? 0, s.r ?? 0)
                    if isWeight && hadEarlier && v > maxSoFar { prs.insert(s.id) }
                    maxSoFar = max(maxSoFar, v)
                    hadEarlier = true
                }
            }
            best[exId] = maxSoFar
        }
        sessionsByEx = ses; prIds = prs; bestE1rmByEx = best
        PulseWidgetSync.push(self)   // Home-Bildschirm-Widget mit den Sport-Tagen versorgen
    }

    private func rebuildNutrition() {
        logByDate = Dictionary(grouping: log, by: \.date).mapValues { $0.sorted { $0.t < $1.t } }
    }

    // MARK: Schreiben (gleiches Format wie S.put / S.patch / S.remove in store.js)

    /// Dokument anlegen oder ändern. Nur die übergebenen Felder ändern sich (merge),
    /// dazu kommen id, updatedAt und – beim ersten Mal – createdAt.
    @discardableResult
    func put(_ c: String, _ id: String? = nil, _ fields: [String: Any], createdAt: Double? = nil) -> String {
        let id = id ?? newId()
        let now = Clock.now()
        var doc = fields
        doc["id"] = id
        doc["updatedAt"] = now
        if let createdAt { doc["createdAt"] = createdAt }
        guard let r = ref(c) else { return id }
        r.document(id).setData(doc, merge: true) { [weak self] err in
            if let err { Task { @MainActor in self?.error = err.localizedDescription } }
        }
        return id
    }
    /// Neues Dokument: createdAt = jetzt
    @discardableResult
    func create(_ c: String, _ id: String? = nil, _ fields: [String: Any]) -> String {
        put(c, id, fields, createdAt: Clock.now())
    }
    func remove(_ c: String, _ id: String) {
        ref(c)?.document(id).delete()
    }

    // MARK: Hinweise unten (Toast)

    private var undoAction: (() -> Void)? = nil
    func showToast(_ text: String, undo: (() -> Void)? = nil) {
        undoAction = undo
        let t = Toast(text: text, hasUndo: undo != nil)
        withAnimation(.spring(duration: 0.3)) { toast = t }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(undo == nil ? 1.8 : 4))
            if self.toast == t { withAnimation { self.toast = nil }; self.undoAction = nil }
        }
    }
    func runUndo() {
        undoAction?()
        undoAction = nil
        withAnimation { toast = nil }
    }
    func flash(_ id: String) {
        flashId = id
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            if self.flashId == id { self.flashId = nil }
        }
    }
}
