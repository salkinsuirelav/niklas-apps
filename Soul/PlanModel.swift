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
    /// Kopie ohne Wiederholung am neuen Tag anlegen, in der Serie diesen Termin auslassen.
    func moveOccurrence(_ id: String, occ: String, to day: String) {
        guard let uid = currentUID, let t = task(id), !occ.isEmpty, occ != day else { return }
        var copy = t
        copy.repeatRule = ""
        copy.date = day
        copy.status = "todo"
        add(copy)
        let now = Self.nowMs()
        if occ == t.date, let next = RepeatRule.next(after: t.date, rule: t.repeatRule) {
            Self.tasksRef(uid).document(id).updateData(["date": next, "skip": t.skip.filter { $0 > next }, "updatedAt": now])
        } else {
            let start = t.date ?? ""
            Self.tasksRef(uid).document(id).updateData(["skip": (t.skip + [occ]).filter { $0 > start }, "updatedAt": now])
        }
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
