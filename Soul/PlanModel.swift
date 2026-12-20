// PlanModel.swift – die Rechenlogik hinter "Woche planen" (wie planOrder, dayLoad, reorderDay in model.js)

import Foundation
import FirebaseFirestore

/// Sortierung im Plan: nach Uhrzeit oder eigene Reihenfolge (Prio-Sortierung gibt es nicht mehr –
/// ein alter gespeicherter Wert "prio" wird zu "Zeit").
enum PlanSort: String, CaseIterable, Identifiable {
    case time, manual
    var id: String { rawValue }
    var label: String {
        switch self {
        case .time: "Zeit"
        case .manual: "Eigene"
        }
    }
    static func from(_ raw: String) -> PlanSort { PlanSort(rawValue: raw) ?? .time }
}

/// Wie voll ist ein Tag? Alles in Minuten.
struct DayLoad {
    let planned: Int   // geschätzte Dauer aller Aufgaben ohne Uhrzeit
    let fixed: Int     // Termine innerhalb der Arbeitszeit
    let cap: Int       // freie Arbeitszeit = Arbeitszeit − Termine
    var pct: Double { cap > 0 ? Double(planned) / Double(cap) : (planned > 0 ? .infinity : 0) }
}

nonisolated enum Prio {
    /// frog = 0 (zuerst), high, medium, low, keine = 4
    /// Prioritäten gibt es nicht mehr – alte gespeicherte Werte beeinflussen die Sortierung nicht.
    static func rank(_ p: String) -> Int { 0 }

    static func byPrio(_ a: TaskItem, _ b: TaskItem) -> Bool {
        (rank(a.priority), a.time ?? "99", a.createdAt) < (rank(b.priority), b.time ?? "99", b.createdAt)
    }
    static func byTime(_ a: TaskItem, _ b: TaskItem) -> Bool {
        (a.time ?? "99", rank(a.priority), a.createdAt) < (b.time ?? "99", rank(b.priority), b.createdAt)
    }
}

/// Eine Zeile in einer Plan-Spalte: Aufgabe/Serientermin oder Routine-Termin (origin = ursprünglicher Tag)
nonisolated enum PlanItem: Identifiable, Sendable {
    case task(PlanEntry)
    case routine(Routine, origin: String)
    var id: String {
        switch self {
        case .task(let e): e.id
        case .routine(let r, let o): "rt|\(r.id)|\(o)"
        }
    }
}

/// Ein Eintrag in einer Plan-Spalte: echte Aufgabe oder künftiger Termin einer Wiederholung (occ = Tag)
nonisolated struct PlanEntry: Identifiable, Sendable {
    let task: TaskItem
    let occ: String?
    var preview: Bool { occ != nil }
    /// Gleich wie die Drag-Kennung der Karte
    var id: String { occ.map { "occ|\(task.id)|\($0)" } ?? task.id }
}

extension TaskStore {
    /// Fällt eine offene Wiederholung an diesem Tag an? Nur Tage NACH ihrem Datum.
    func repeatsOn(_ t: TaskItem, _ day: String) -> Bool {
        guard !t.repeatRule.isEmpty, let start = t.date, !t.isDone, day > start, !t.skip.contains(day) else { return false }
        if let days = RepeatRule.days(t.repeatRule) { return days.contains(DateText.weekday(day)) }
        switch t.repeatRule {
        case "daily": return true
        case "weekdays": return DateText.weekday(day) < 5
        case "weekly": return DateText.weekday(day) == DateText.weekday(start)
        case "monthly": return day.suffix(2) == start.suffix(2)
        default: return false
        }
    }

    /// Reihenfolge in einer Spalte. Prio/Zeit: Wiederholungen zuerst. Eigene: frei sortiert (order).
    func planOrder(_ list: [TaskItem], _ mode: PlanSort) -> [TaskItem] {
        switch mode {
        case .manual:
            return list.sorted { a, b in
                let oa = a.order ?? (a.repeatRule.isEmpty ? 1e15 : -1), ob = b.order ?? (b.repeatRule.isEmpty ? 1e15 : -1)
                return oa != ob ? oa < ob : Prio.byPrio(a, b)
            }
        case .time:
            let s = list.sorted(by: Prio.byTime)
            return s.filter { !$0.repeatRule.isEmpty } + s.filter { $0.repeatRule.isEmpty }
        }
    }

    /// Offene Aufgaben eines Tages, sortiert
    func planOpen(_ day: String, _ mode: PlanSort) -> [TaskItem] {
        planOrder((tasksByDate[day] ?? []).filter { !$0.isDone }, mode)
    }
    /// Vorschau: Wiederholungen, die an diesem (künftigen) Tag anfallen
    func planRepeats(_ day: String) -> [TaskItem] {
        day > DateText.today() ? repeating.filter { $0.date != day && repeatsOn($0, day) } : []
    }
    func planDone(_ day: String) -> [TaskItem] { (tasksByDate[day] ?? []).filter(\.isDone) }
    var overdue: [TaskItem] {
        let t0 = DateText.today()
        return today.filter { ($0.date ?? "9999") < t0 }.sorted(by: Prio.byPrio)
    }

    /// Geplant gegen freie Arbeitszeit (Termine werden abgezogen)
    func dayLoad(_ day: String, workStart: Int, workEnd: Int) -> DayLoad {
        let w0 = workStart * 60, w1 = max(workEnd * 60, w0)
        let onDay = tasksByDate[day] ?? []
        let rep = repeating.filter { $0.date != day && repeatsOn($0, day) }
        let planned = (onDay + rep)
            .filter { $0.time == nil }
            .reduce(0) { $0 + $1.duration }
        // Termine des Tages als Zeitspannen, auf die Arbeitszeit zugeschnitten, Überlappungen nur einmal
        let spans = (onDay + rep)
            .filter { $0.time != nil }
            .compactMap { t -> (Int, Int)? in
                guard let m = Self.minutes(t.time) else { return nil }
                let s = max(w0, m), e = min(w1, m + (t.duration > 0 ? t.duration : 30))
                return e > s ? (s, e) : nil
            }
            .sorted { $0.0 < $1.0 }
        var fixed = 0, end = -1
        for (s, e) in spans where e > end {
            fixed += e - max(s, end)
            end = e
        }
        return DayLoad(planned: planned, fixed: fixed, cap: max(0, w1 - w0 - fixed))
    }

    nonisolated static func minutes(_ hhmm: String?) -> Int? {
        guard let p = hhmm?.split(separator: ":"), p.count == 2, let h = Int(p[0]), let m = Int(p[1]) else { return nil }
        return h * 60 + m
    }

    // MARK: Schreiben

    /// Neue Aufgabe für einen Tag (Feld "+ Aufgabe" in der Spalte)
    func addOn(day: String, title: String) {
        add(title: title, date: day, time: nil)
    }

    /// Aufgabe auf einen anderen Tag legen. Mit `before` (nur bei "Eigene"): an diese Stelle einsortieren.
    /// Einen einzelnen Termin einer Serie verschieben (wie moveOneOccurrence() in der PWA):
    /// Kopie ohne Wiederholung am neuen Tag anlegen, in der Serie diesen Termin auslassen. Gibt die neue ID zurück.
    @discardableResult
    func moveOccurrence(_ id: String, occ: String, to day: String, done: Bool = false) -> String? {
        guard let uid = currentUID, let t = task(id), !occ.isEmpty, done || occ != day else { return nil }
        let ref = Self.tasksRef(uid)
        let nid = Self.newID(), now = Self.nowMs()
        ref.document(nid).setData([
            "id": nid, "title": t.title, "notes": t.notes, "projectId": t.projectId ?? NSNull(),
            "date": day, "time": t.time ?? NSNull(), "duration": t.duration, "priority": t.priority,
            "status": done ? "done" : "todo", "repeat": "", "seriesId": t.id, "remind": t.remind ?? NSNull(),
            "doneAt": done ? now : NSNull(), "ai": false, "createdAt": now, "updatedAt": now,
        ])
        if occ == t.date, let next = RepeatRule.next(after: t.date, rule: t.repeatRule) {
            ref.document(id).updateData(["date": next, "skip": t.skip.filter { $0 > next }, "updatedAt": now])
        } else {
            let start = t.date ?? ""
            ref.document(id).updateData(["skip": (t.skip + [occ]).filter { $0 > start }, "updatedAt": now])
        }
        return nid
    }

    /// Einen künftigen Termin einer Serie abhaken: erledigte Kopie für diesen Tag, Serie überspringt ihn
    func completeOccurrence(_ id: String, occ: String) {
        _ = moveOccurrence(id, occ: occ, to: occ, done: true)
    }

    /// Alles, was in einer Plan-Spalte offen steht: echte Aufgaben + künftige Termine von Wiederholungen,
    /// in EINER Reihenfolge (damit man alles frei nach oben/unten ziehen kann)
    func planEntries(_ day: String, _ mode: PlanSort) -> [PlanEntry] {
        let all = (tasksByDate[day] ?? []).filter { !$0.isDone }.map { PlanEntry(task: $0, occ: nil) }
            + planRepeats(day).map { PlanEntry(task: $0, occ: day) }
        switch mode {
        case .manual:
            func key(_ e: PlanEntry) -> Double {
                if e.occ != nil { return e.task.occOrder[day] ?? -1 }
                return e.task.order ?? (e.task.repeatRule.isEmpty ? 1e15 : -1)
            }
            return all.sorted { a, b in
                let ka = key(a), kb = key(b)
                return ka != kb ? ka < kb : Prio.byTime(a.task, b.task)
            }
        case .time:
            let s = all.sorted { Prio.byTime($0.task, $1.task) }
            return s.filter { !$0.task.repeatRule.isEmpty } + s.filter { $0.task.repeatRule.isEmpty }
        }
    }

    /// Aufgaben + Routinen einer Spalte in einer Reihenfolge. Routinen ohne eigene Position stehen oben.
    func planItems(_ day: String, _ mode: PlanSort, hideRepeat: Bool = false) -> [PlanItem] {
        var tasks = planEntries(day, mode)
        if hideRepeat { tasks = tasks.filter { $0.task.repeatRule.isEmpty } }
        var rts: [(Routine, String)] = hideRepeat ? [] : routines
            .sorted { ($0.order, $0.name) < ($1.order, $1.name) }
            .flatMap { r in r.origins(showingOn: day).map { (r, $0) } }
        if mode == .manual {
            rts = rts.enumerated().sorted { a, b in
                let ka = a.element.0.dayOrder[day] ?? -2, kb = b.element.0.dayOrder[day] ?? -2
                return ka != kb ? ka < kb : a.offset < b.offset
            }.map(\.element)
        }
        guard mode == .manual else {
            return rts.map { PlanItem.routine($0.0, origin: $0.1) } + tasks.map { PlanItem.task($0) }
        }
        func key(_ e: PlanEntry) -> Double {
            if e.occ != nil { return e.task.occOrder[day] ?? -1 }
            return e.task.order ?? (e.task.repeatRule.isEmpty ? 1e15 : -1)
        }
        // Stabil mischen: beide Listen sind schon sortiert, nach Schlüssel zusammenführen
        var out: [PlanItem] = []
        var i = 0, j = 0
        while i < rts.count || j < tasks.count {
            let rk = i < rts.count ? (rts[i].0.dayOrder[day] ?? -2) : .infinity
            let tk = j < tasks.count ? key(tasks[j]) : .infinity
            if rk <= tk { out.append(.routine(rts[i].0, origin: rts[i].1)); i += 1 } else { out.append(.task(tasks[j])); j += 1 }
        }
        return out
    }

    /// Neue Reihenfolge einer Spalte schreiben: `moving` (Aufgaben-ID oder "occ|id|tag") vor `before` einsortieren.
    /// Echte Aufgaben bekommen "order", künftige Termine "occOrder.<tag>" an ihrer Serie. Nur Geändertes wird geschrieben.
    /// `mode`: Reihenfolge, die gerade zu sehen ist (beim Umschalten von „Zeit“ auf „Eigene“ springt so nichts).
    func reorderPlan(_ day: String, moving: String, before: String?, mode: PlanSort = .manual) {
        guard let uid = currentUID else { return }
        var keys = planItems(day, mode).map(\.id).filter { $0 != moving }
        let j = before.flatMap { b in keys.firstIndex(of: b) } ?? keys.count
        keys.insert(moving, at: j)
        let ref = Self.tasksRef(uid), now = Self.nowMs()
        for (k, key) in keys.enumerated() {
            let parts = key.split(separator: "|").map(String.init)
            if parts.count == 3, parts[0] == "rt" {
                guard routine(parts[1])?.dayOrder[day] != Double(k) else { continue }
                let fields: [AnyHashable: Any] = [FieldPath(["dayOrder", day]): k, "updatedAt": now]
                Self.routinesRef(uid).document(parts[1]).updateData(fields)
            } else if parts.count == 3, parts[0] == "occ" {
                guard task(parts[1])?.occOrder[day] != Double(k) else { continue }
                let fields: [AnyHashable: Any] = [FieldPath(["occOrder", day]): k, "updatedAt": now]
                ref.document(parts[1]).updateData(fields)
            } else {
                guard task(key)?.order != Double(k) || task(key) == nil else { continue }
                ref.document(key).updateData(["order": k, "updatedAt": now])
            }
        }
    }

    /// In die Inbox: ohne Tag und ohne Uhrzeit
    func moveToInbox(_ t: TaskItem) {
        guard let uid = currentUID else { return }
        Self.tasksRef(uid).document(t.id).updateData(["date": NSNull(), "time": NSNull(), "updatedAt": Self.nowMs()])
    }

    func move(_ id: String, to day: String?, before: String? = nil, manual: Bool) {
        guard let uid = currentUID, let t = task(id) else { return }
        let now = Self.nowMs()
        let ref = Self.tasksRef(uid)
        if t.date != day {
            ref.document(id).updateData(["date": day ?? NSNull(), "updatedAt": now])
        }
        guard manual, let day else { return }
        // Neue Reihenfolge der Spalte ausrechnen und nur geänderte order-Werte schreiben (wie reorderDay())
        var list = planOpen(day, .manual).filter { $0.id != id }
        let j = before.flatMap { b in list.firstIndex { $0.id == b } } ?? list.count
        var moved = t
        moved.date = day
        list.insert(moved, at: j)
        for (k, x) in list.enumerated() where x.order != Double(k) {
            ref.document(x.id).updateData(["order": k, "updatedAt": now])
        }
    }
}
