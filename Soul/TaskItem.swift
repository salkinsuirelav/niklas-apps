// TaskItem.swift – was ist ein Task? (Datenmodell)
//
// Genau dieselben Felder wie in der Web-App (Firestore: users/<ID>/tasks/<task-ID>).
// Datum = Text "2026-12-05", Uhrzeit = Text "14:30" – so speichert es auch die PWA.

import Foundation

nonisolated struct TaskItem: Identifiable, Sendable, Equatable {
    let id: String
    var title: String
    var notes: String = ""
    var date: String?          // "YYYY-MM-DD" oder nil
    var time: String?          // "HH:MM" oder nil
    var status: String = "todo" // "todo" | "done" | "waiting"
    var remind: Int?           // Minuten vorher. nil = Standard, -1 = keine
    var repeatRule: String = "" // "", "daily", "weekly", "monthly", "weekdays", "days:0,2"
    var priority: String = ""
    var projectId: String?     // gehört zu welchem Projekt (nil = Sonstiges)
    var order: Double?         // eigene Reihenfolge in "Heute"
    var duration: Int = 60     // geschätzte Dauer in Minuten
    var doneAt: Double?        // wann erledigt (Millisekunden)
    var skip: [String] = []    // einzeln verschobene Termine einer Wiederholung
    var createdAt: Double = 0  // Millisekunden seit 1970 (wie Date.now() in JavaScript)

    var isDone: Bool { status == "done" }

    /// Aus einem Firestore-Dokument (Wörterbuch) einen TaskItem machen
    init(id: String, data d: [String: Any]) {
        self.id = id
        title = d["title"] as? String ?? "(ohne Titel)"
        notes = d["notes"] as? String ?? ""
        date = d["date"] as? String
        time = d["time"] as? String
        status = d["status"] as? String ?? "todo"
        remind = (d["remind"] as? NSNumber)?.intValue
        repeatRule = d["repeat"] as? String ?? ""
        priority = d["priority"] as? String ?? ""
        projectId = d["projectId"] as? String
        order = (d["order"] as? NSNumber)?.doubleValue
        duration = (d["duration"] as? NSNumber)?.intValue ?? 60
        doneAt = (d["doneAt"] as? NSNumber)?.doubleValue
        skip = d["skip"] as? [String] ?? []
        createdAt = (d["createdAt"] as? NSNumber)?.doubleValue ?? 0
    }

    init(id: String, title: String, date: String? = nil, time: String? = nil) {
        self.id = id
        self.title = title
        self.date = date
        self.time = time
    }

    // --- Anzeige ---

    /// z. B. "Heute · 14:30", "Morgen", "Mo., 8. Dez."
    var whenText: String? {
        guard let date else { return nil }
        let day = DateText.label(date)
        return time.map { "\(day) · \($0)" } ?? day
    }

    var isOverdue: Bool {
        guard let date, !isDone else { return false }
        return date < DateText.today()
    }

    /// Zum Sortieren: erst Datum, dann Uhrzeit, dann wann angelegt
    var sortKey: String { (date ?? "9999-99-99") + (time ?? "99:99") + String(format: "%015.0f", createdAt) }
}

// MARK: - Datums-Helfer (wie util.js in der PWA)

nonisolated enum DateText {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }()

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.calendar = calendar
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = format
        return f
    }

    static func string(from date: Date) -> String { formatter("yyyy-MM-dd").string(from: date) }
    static func date(from s: String) -> Date? { formatter("yyyy-MM-dd").date(from: s) }
    static func timeString(from date: Date) -> String { formatter("HH:mm").string(from: date) }
    static func time(from s: String) -> Date? { formatter("HH:mm").date(from: s) }

    static func today() -> String { string(from: Date()) }

    static func addDays(_ s: String, _ n: Int) -> String {
        guard let d = date(from: s), let r = calendar.date(byAdding: .day, value: n, to: d) else { return s }
        return string(from: r)
    }
    static func addMonths(_ s: String, _ n: Int) -> String {
        guard let d = date(from: s), let r = calendar.date(byAdding: .month, value: n, to: d) else { return s }
        return string(from: r)
    }
    /// 0 = Montag … 6 = Sonntag (wie in der PWA)
    static func weekday(_ s: String) -> Int {
        guard let d = date(from: s) else { return 0 }
        return (calendar.component(.weekday, from: d) + 5) % 7   // Apple: 1 = Sonntag
    }

    static func label(_ s: String) -> String {
        let t = today()
        if s == t { return "Heute" }
        if s == addDays(t, 1) { return "Morgen" }
        if s == addDays(t, -1) { return "Gestern" }
        guard let d = date(from: s) else { return s }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.setLocalizedDateFormatFromTemplate("EEE d MMM")
        return f.string(from: d)
    }
}

// MARK: - Wiederholungen (wie nextDate() in model.js)

nonisolated enum RepeatRule {
    /// Eigene Wochentage: "days:1,3" → [1, 3]
    static func days(_ rule: String) -> [Int]? {
        guard rule.hasPrefix("days:") else { return nil }
        return rule.dropFirst(5).split(separator: ",").compactMap { Int($0) }
    }

    /// Nächster Termin nach `date` für diese Regel – oder nil, wenn keine Wiederholung
    static func next(after date: String?, rule: String) -> String? {
        let base = date ?? DateText.today()
        if let days = days(rule) {
            if days.isEmpty { return nil }
            var d = DateText.addDays(base, 1)
            for _ in 0..<7 where !days.contains(DateText.weekday(d)) { d = DateText.addDays(d, 1) }
            return d
        }
        switch rule {
        case "daily": return DateText.addDays(base, 1)
        case "weekly": return DateText.addDays(base, 7)
        case "monthly": return DateText.addMonths(base, 1)
        case "weekdays":
            var d = DateText.addDays(base, 1)
            while DateText.weekday(d) > 4 { d = DateText.addDays(d, 1) }
            return d
        default: return nil
        }
    }

    struct Option: Identifiable, Hashable, Sendable {
        let id: String
        let label: String
    }
    static let options: [Option] = [
        Option(id: "", label: "Nie"), Option(id: "daily", label: "Täglich"), Option(id: "weekdays", label: "Werktags"),
        Option(id: "weekly", label: "Wöchentlich"), Option(id: "monthly", label: "Monatlich"),
    ]
}
