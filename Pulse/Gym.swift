// Gym.swift – Training, Pläne, Timer, Sport-Kalender (die Logik aus gym/app.js)
//
// Alles hier sind Abfragen und Änderungen auf dem PulseStore. Die Ansichten rufen nur diese Funktionen auf.

import Foundation

// MARK: - Erfassungsarten

/// Eingabefelder je Art: (Feld, Einheit, Dezimal?, Pflicht)
struct FormField: Hashable { let key: String; let unit: String; let decimal: Bool; let required: Bool }
enum SetForm {
    static func fields(_ k: Kind) -> [FormField] {
        switch k {
        case .weight: return [FormField(key: "w", unit: "kg", decimal: true, required: true), FormField(key: "r", unit: "Wdh", decimal: false, required: true)]
        case .reps: return [FormField(key: "r", unit: "Wdh", decimal: false, required: true), FormField(key: "w", unit: "+kg", decimal: true, required: false)]
        case .time: return [FormField(key: "sec", unit: "Sek", decimal: false, required: true), FormField(key: "w", unit: "+kg", decimal: true, required: false)]
        case .cardio: return [FormField(key: "min", unit: "min", decimal: true, required: true), FormField(key: "lvl", unit: "Stufe", decimal: true, required: false)]
        }
    }
}

/// Epley-Formel: geschätztes 1-Wiederholungs-Maximum
func e1rm(_ w: Double, _ r: Double) -> Double { r <= 1 ? w : w * (1 + r / 30) }

private let repsNames = ["Liegestütze", "Dips", "Klimmzüge", "Klimmzüge im Untergriff", "Bankdips", "Hyperextensions", "Nordic Curls", "Sissy Squat",
    "Glute Bridge", "Crunches", "Hängendes Beinheben", "Knieheben am Dip-Barren", "Beinheben liegend", "Russian Twists", "Ab Wheel", "Sit-ups", "Burpees"].map(Search.norm)
private let timeNames = ["Plank", "Seitstütz", "Dead Hang", "Farmer's Walk"].map(Search.norm)
private let cardioNames = ExerciseLibrary.all.filter { $0.group == "Cardio" }.map { Search.norm($0.name) }

func kindOfName(_ name: String) -> Kind {
    let n = Search.norm(name)
    if cardioNames.contains(n) { return .cardio }
    if timeNames.contains(n) { return .time }
    if repsNames.contains(n) { return .reps }
    return .weight
}

/// Eine Trainingseinheit einer Übung (alle Sätze eines Tages)
struct Session: Hashable { let date: String; let sets: [GymSet] }
extension GymSet: Hashable { func hash(into h: inout Hasher) { h.combine(id) } }

// MARK: - Sportarten

struct Sport: Identifiable, Hashable { let id: String; let icon: String; let name: String }
let sports: [Sport] = [
    ("gym", "🏋️", "Gym"), ("fussball", "⚽", "Fußball"), ("laufen", "🏃", "Laufen"), ("rad", "🚴", "Radfahren"),
    ("schwimmen", "🏊", "Schwimmen"), ("tennis", "🎾", "Tennis"), ("basketball", "🏀", "Basketball"), ("wandern", "🥾", "Wandern"),
    ("spazieren", "🚶", "Spazieren"), ("yoga", "🧘", "Yoga"), ("kampfsport", "🥊", "Kampfsport"), ("sex", "❤️", "Sex"), ("sonst", "⭐", "Sonstiges"),
].map { Sport(id: $0.0, icon: $0.1, name: $0.2) }
func sport(_ id: String) -> Sport { sports.first { $0.id == id } ?? sports[sports.count - 1] }

// MARK: - Abfragen

extension PulseStore {
    func exercise(_ id: String) -> Exercise? { exercisesById[id] }
    func exName(_ id: String) -> String { exercisesById[id]?.name ?? "?" }
    func plan(_ id: String?) -> GymPlan? { id.flatMap { pid in plans.first { $0.id == pid } } }
    func planOfWeekday(_ wd: Int) -> GymPlan? { plans.first { $0.days.contains(wd) } }
    func setsOf(_ exId: String, date: String? = nil) -> [GymSet] {
        let all = setsByEx[exId] ?? []
        return date.map { d in all.filter { $0.date == d } } ?? all
    }
    func setsOfDay(_ date: String) -> [GymSet] { setsByDate[date] ?? [] }

    /// Plan eines Tages: fest gewählter (gym_days.planId) oder – ab heute, solange der Tag leer ist – der des Wochentags
    func planOfDate(_ date: String) -> GymPlan? {
        if let d = days[date] { return plan(d.planId) }
        if date >= Day.today() && setsOfDay(date).isEmpty { return planOfWeekday(Day.weekday(date)) }
        return nil
    }
    func exIdsOfDay(_ date: String) -> [String] {
        var ids = days[date]?.exIds ?? (planOfDate(date)?.items.map(\.exId) ?? [])
        for s in setsOfDay(date) where !ids.contains(s.exId) { ids.append(s.exId) }
        return ids.filter { exercisesById[$0] != nil }
    }
    func targetOf(_ date: String, _ exId: String) -> PlanItem? {
        guard let items = planOfDate(date)?.items else { return nil }
        if let t = items.first(where: { $0.exId == exId }) { return t }
        if let orig = days[date]?.alt[exId], let t = items.first(where: { $0.exId == orig }) { return t }   // Ersatzübung
        // Gleiche Übung, aber andere ID (z. B. doppelt angelegt): über den Namen finden
        let n = Search.norm(exName(exId))
        return items.first { Search.norm(exName($0.exId)) == n }
    }

    /// Tag speichern (gym_days) – wie saveDay() in der PWA
    func saveDay(_ date: String, exIds: [String]? = nil, planId: String?? = nil, taskId: String? = nil) {
        var f: [String: Any] = ["exIds": exIds ?? exIdsOfDay(date)]
        let pid: String? = planId ?? (days[date].map { $0.planId } ?? planOfDate(date)?.id)
        f["planId"] = pid ?? NSNull()
        if let taskId { f["taskId"] = taskId }
        if days[date] == nil { create("gym_days", date, f) } else { put("gym_days", date, f) }
    }

    func sessions(_ exId: String) -> [Session] { sessionsByEx[exId] ?? [] }
    func lastSession(_ exId: String, before: String) -> Session? { sessions(exId).first { $0.date < before } }

    func kindOf(_ exId: String) -> Kind {
        if let k = kindById[exId] { return k }
        guard let ex = exercisesById[exId] else { return .weight }
        return ex.kind ?? kindOfName(ex.name)
    }
    func lvlLabel(_ exId: String) -> String { exName(exId).range(of: "laufband", options: .caseInsensitive) != nil ? "km/h" : "Stufe" }

    func sameType(_ k: Kind) -> (GymSet) -> Bool {
        switch k { case .cardio: return { $0.isCardio }; case .time: return { $0.isTime }; default: return { $0.isRep } }
    }
    func cardioMin(_ sets: [GymSet]) -> Double { sets.filter(\.isCardio).reduce(0) { $0 + ($1.min ?? 0) } }
    func weightSets(_ sets: [GymSet]) -> [GymSet] { sets.filter(\.isRep) }
    func bestE1rm(_ exId: String) -> Double { bestE1rmByEx[exId] ?? 0 }
    func isPR(_ s: GymSet) -> Bool { prIds.contains(s.id) }

    /// Satz als kurzer Text: „80×8“, „12 Wdh“, „1:30 min“, „20 min · 8 km/h“
    func setText(_ s: GymSet) -> String {
        if s.isCardio {
            let lvl = s.lvl.map { lvlLabel(s.exId) == "km/h" ? " · \(Num.kg($0)) km/h" : " · Stufe \(Num.kg($0))" } ?? ""
            return "\(Num.kg(s.min ?? 0)) min\(lvl)"
        }
        if s.isTime { return Num.sec(s.sec ?? 0) + ((s.w ?? 0) > 0 ? " +\(Num.kg(s.w ?? 0)) kg" : "") }
        let r = Int(s.r ?? 0)
        guard let w = s.w, w != 0 else { return "\(r) Wdh" }
        return kindOf(s.exId) == .reps ? "+\(Num.kg(w))×\(r)" : "\(Num.kg(w))×\(r)"
    }
    func setsLine(_ sets: [GymSet]) -> String { sets.map(setText).joined(separator: " · ") }
    func targetLine(_ t: PlanItem?, _ exId: String) -> String {
        guard let t else { return "" }
        let k = kindOf(exId)
        if k == .cardio { return "\(t.reps ?? "?") min" }
        return "\(t.sets.map(String.init) ?? "?") × \(t.reps ?? "?")\(k == .time ? " s" : "")"
    }

    // MARK: - Training ändern

    /// Satz speichern. values = Feld → Text aus den Eingabefeldern. Gibt eine Fehlermeldung zurück oder nil.
    func addSet(exId: String, date: String, values: [String: String]) -> String? {
        let kind = kindOf(exId)
        var set: [String: Any] = ["exId": exId, "date": date, "t": Clock.now()]
        for f in SetForm.fields(kind) {
            var v = Num.parse(values[f.key] ?? "")
            if let x = v, x < 0 { v = nil }
            if f.required && (v == nil || (f.key != "w" && (v ?? 0) <= 0)) {
                return ["w": "Gewicht", "r": "Wiederholungen", "sec": "Sekunden", "min": "Minuten"][f.key, default: "Wert"] + " eintragen"
            }
            if f.key == "r" || f.key == "sec" { v = v.map { $0.rounded() } }
            if f.key == "w" && kind == .reps { v = v ?? 0 }   // Körpergewicht: w = Zusatzgewicht
            if let v { set[f.key] = v }
        }
        let before = bestE1rm(exId), hadSets = !setsOf(exId).isEmpty
        if days[date] == nil { saveDay(date) }   // Plan des Tages festhalten, bevor der erste Satz kommt
        let id = newId()
        flash(id)
        create("gym_sets", id, set)
        if !(days[date]?.exIds.contains(exId) ?? false) {
            var ids = exIdsOfDay(date)
            if !ids.contains(exId) { ids.insert(exId, at: 0) }
            saveDay(date, exIds: ids)
        }
        if kind == .weight, hadSets, let w = set["w"] as? Double, let r = set["r"] as? Double, e1rm(w, r) > before {
            showToast("Neue Bestleistung! 💪")
        }
        return nil
    }

    func deleteSet(_ s: GymSet) {
        remove("gym_sets", s.id)
        var back: [String: Any] = ["exId": s.exId, "date": s.date, "t": s.t]
        for (k, v) in [("w", s.w), ("r", s.r), ("sec", s.sec), ("min", s.min), ("lvl", s.lvl)] { if let v { back[k] = v } }
        showToast("Satz gelöscht") { [weak self] in self?.create("gym_sets", s.id, back) }
    }

    func addToDay(_ date: String, _ exId: String) {
        let ids = exIdsOfDay(date)
        if !ids.contains(exId) { saveDay(date, exIds: [exId] + ids) }   // neueste oben
    }
    func moveEx(_ date: String, _ exId: String, _ dir: Int) {
        var ids = exIdsOfDay(date)
        guard let i = ids.firstIndex(of: exId), ids.indices.contains(i + dir) else { return }
        ids.remove(at: i)
        ids.insert(exId, at: i + dir)
        saveDay(date, exIds: ids)
    }
    func removeEx(_ date: String, _ exId: String) {
        setsOf(exId, date: date).forEach { remove("gym_sets", $0.id) }
        saveDay(date, exIds: exIdsOfDay(date).filter { $0 != exId })
    }
    func setKind(_ exId: String, _ k: Kind) { put("gym_exercises", exId, ["kind": k.rawValue]) }
    func renameExercise(_ exId: String, _ name: String) { put("gym_exercises", exId, ["name": name]) }

    /// Plan für einen Tag wählen. Übungen mit geloggten Sätzen bleiben.
    func setPlan(_ date: String, _ planId: String?) {
        let p = plan(planId)
        var ids = p?.items.map(\.exId) ?? []
        for id in exIdsOfDay(date) where !setsOf(id, date: date).isEmpty && !ids.contains(id) { ids.append(id) }
        saveDay(date, exIds: ids, planId: .some(p?.id))
    }

    /// Übung nach Namen finden oder neu anlegen → ID
    func pickNew(_ name: String) -> String {
        if let ex = exercisesById.values.first(where: { $0.name.lowercased() == name.lowercased() }) {
            if ex.archived { put("gym_exercises", ex.id, ["archived": false]) }
            return ex.id
        }
        return create("gym_exercises", nil, ["name": name])
    }

    // MARK: - Pläne

    func newPlan(weekday: Int?) -> String {
        let used = Set(plans.map(\.name))
        var name = "Neuer Plan", n = 2
        while used.contains(name) { name = "Neuer Plan \(n)"; n += 1 }
        let days = weekday.map { [$0] } ?? []
        days.forEach { clearDayFromOthers($0, keep: nil) }
        return create("gym_plans", nil, ["name": name, "days": days, "items": [Any]()])
    }
    /// Ein Wochentag gehört immer nur zu einem Plan
    func clearDayFromOthers(_ wd: Int, keep: String?) {
        for p in plans where p.id != keep && p.days.contains(wd) { put("gym_plans", p.id, ["days": p.days.filter { $0 != wd }]) }
    }
    func toggleDay(_ p: GymPlan, _ wd: Int) {
        let on = p.days.contains(wd)
        if !on { clearDayFromOthers(wd, keep: p.id) }
        put("gym_plans", p.id, ["days": on ? p.days.filter { $0 != wd } : p.days + [wd]])
    }
    func renamePlan(_ p: GymPlan, _ name: String) { put("gym_plans", p.id, ["name": name]) }
    func setItems(_ p: GymPlan, _ items: [PlanItem]) { put("gym_plans", p.id, ["items": items.map(\.dict)]) }
    func addPlanItem(_ p: GymPlan, _ exId: String) {
        let k = kindOf(exId)
        let last = p.items.last { kindOf($0.exId) == .weight }
        let item: PlanItem = k == .cardio ? PlanItem(exId: exId, sets: 1, reps: "20")
            : k == .time ? PlanItem(exId: exId, sets: 3, reps: "30")
            : PlanItem(exId: exId, sets: last?.sets ?? 3, reps: last?.reps ?? "8–10")
        setItems(p, p.items + [item])
    }
    func deletePlan(_ p: GymPlan) { remove("gym_plans", p.id) }

    // MARK: - Trainings-Timer → Kalender der Task-App
    //
    // Start: eigene Aufgabe „Gym – <Plan>“ für den Tag (gym: true), Timer darauf starten.
    // Andere Aufgaben werden nie angefasst – außer, dass ein laufender Timer gestoppt wird.

    var openEntries: [Entry] { entries.filter { $0.end == nil }.sorted { $0.start > $1.start } }
    var runningEntry: Entry? { openEntries.first }
    func gymTaskOf(_ date: String) -> TaskLite? {
        guard let id = days[date]?.taskId, let t = tasks[id], t.gym else { return nil }
        return t
    }
    func gymEntries(_ date: String) -> [Entry] {
        guard let t = gymTaskOf(date) else { return [] }
        let a = Day.ms(date), b = a + 864e5
        return entries.filter { $0.taskId == t.id && $0.start >= a && $0.start < b }.sorted { $0.start < $1.start }
    }
    var taskProjects: [ProjectLite] { projects.filter { !$0.archived }.sorted { $0.createdAt < $1.createdAt } }
    /// Projekt der Gym-Aufgabe: in „Mehr“ gewählt, sonst automatisch „Health“
    var gymProjectId: String? {
        if let set = settings.projectId {
            guard let set, projects.contains(where: { $0.id == set }) else { return nil }
            return set
        }
        return taskProjects.first { $0.name.range(of: "health|gesundheit", options: [.regularExpression, .caseInsensitive]) != nil }?.id
    }
    func setGymProject(_ id: String?) {
        put("gym_meta", "settings", ["projectId": id ?? NSNull()])
        if let t = gymTaskOf(Day.today()) { applyProject(t, pid: id) }
        showToast("Projekt gespeichert")
    }
    private func applyProject(_ task: TaskLite, pid: String?) {
        guard task.projectId != pid else { return }
        for e in entries where e.taskId == task.id { put("entries", e.id, ["projectId": pid ?? NSNull()]) }
        put("tasks", task.id, ["projectId": pid ?? NSNull()])
    }

    func startWorkout() {
        let d = Day.today(), pid = gymProjectId
        let taskId: String
        if let t = gymTaskOf(d) {
            taskId = t.id
            applyProject(t, pid: pid)
        } else {
            taskId = create("tasks", nil, ["title": "Gym – \(planOfDate(d)?.name ?? "Training")", "notes": "", "projectId": pid ?? NSNull(),
                "date": d, "time": NSNull(), "duration": 60, "priority": "", "status": "todo", "repeat": "", "ai": false, "gym": true])
        }
        let now = Clock.now()
        openEntries.forEach { put("entries", $0.id, ["end": now]) }   // alle laufenden Timer stoppen
        create("entries", nil, ["taskId": taskId, "projectId": pid ?? NSNull(), "start": now, "end": NSNull()])
        if tasks[taskId]?.status != "doing" { put("tasks", taskId, ["status": "doing", "doneAt": NSNull()]) }
        saveDay(d, taskId: taskId)
        showToast("Training läuft – viel Erfolg! 💪")
    }

    func stopWorkout() {
        let d = Day.today(), now = Clock.now()
        guard let t = gymTaskOf(d) else { return }
        applyProject(t, pid: gymProjectId)
        var ms = 0.0
        for e in gymEntries(d) { ms += (e.end ?? now) - e.start }
        for e in openEntries where e.taskId == t.id { put("entries", e.id, ["end": now]) }
        if t.status != "done" { put("tasks", t.id, ["status": "done", "doneAt": now]) }
        showToast("Training gespeichert: \(Num.dur(ms))")
    }

    // MARK: - Sport-Kalender

    func activitiesOf(_ date: String) -> [Activity] { activitiesByDate[date] ?? [] }
    func isGymDay(_ date: String) -> Bool { !setsOfDay(date).isEmpty || !gymEntries(date).isEmpty }
    /// Sportarten eines Tages (Gym zuerst)
    func sportsOf(_ date: String) -> [String] { (isGymDay(date) ? ["gym"] : []) + activitiesOf(date).map(\.type) }
    /// Wochen in Folge mit mindestens einem Sport-Tag (Sex zählt nicht mit)
    func weekStreak() -> Int {
        func has(_ monday: String) -> Bool { (0..<7).contains { sportsOf(Day.add(monday, $0)).contains { $0 != "sex" } } }
        var w = Day.monday(Day.today()), n = 0
        if !has(w) { w = Day.add(w, -7) }
        while has(w) && n < 520 { n += 1; w = Day.add(w, -7) }
        return n
    }
    func addActivity(date: String, type: String, min: Double?, note: String) {
        create("gym_activities", nil, ["date": date, "type": type, "min": min.map { $0 as Any } ?? NSNull(), "note": note, "t": Clock.now()])
        showToast("\(sport(type).icon) \(sport(type).name) eingetragen")
    }
}
