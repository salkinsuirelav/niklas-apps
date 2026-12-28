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
    var status: String = "todo" // "todo" | "doing" | "done" (altes "waiting" = offen)
    var remind: Int?           // Minuten vorher. nil = Standard, -1 = keine
    var repeatRule: String = "" // "", "daily", "weekly", "monthly", "weekdays", "days:0,2"
    var priority: String = ""
    var projectId: String?     // gehört zu welchem Projekt (nil = Sonstiges)
    var order: Double?         // eigene Reihenfolge in "Heute"
    var duration: Int = 60     // geschätzte Dauer in Minuten
    var doneAt: Double?        // wann erledigt (Millisekunden)
    var skip: [String] = []    // einzeln verschobene Termine einer Wiederholung
    var repeatUntil: String?   // letzter möglicher Tag der Serie (nil = läuft endlos)
    var occOrder: [String: Double] = [:]   // Plan: Position einzelner künftiger Termine dieser Serie, pro Tag
    var createdAt: Double = 0  // Millisekunden seit 1970 (wie Date.now() in JavaScript)
    var attachments: [Attachment] = []   // Dateien/Fotos in iCloud (Attachments.swift)

    var kind: String = ""      // "" = Aufgabe, "event" = Termin (steht nur im Kalender, wird nicht abgehakt)

    /// Nur in der App, nicht gespeichert: angetippter Tag einer Serie, wenn es nicht der erste ist (für „Nur diesen löschen“)
    var occ: String? = nil
    func at(_ day: String?) -> TaskItem { var t = self; t.occ = day == date ? nil : day; return t }

    var isDone: Bool { status == "done" }
    /// Termin statt Aufgabe: kein Haken, nie überfällig. Ohne Tag oder Uhrzeit zählt der Eintrag wieder als Aufgabe.
    var isEvent: Bool { kind == "event" && date != nil && time != nil }

    /// Fällt eine offene Wiederholung an diesem Tag an? Nur Tage NACH ihrem Datum.
    func repeats(on day: String) -> Bool {
        guard !repeatRule.isEmpty, let start = date, !isDone, day > start, !skip.contains(day) else { return false }
        if let repeatUntil, day > repeatUntil { return false }
        if let days = RepeatRule.days(repeatRule) { return days.contains(DateText.weekday(day)) }
        switch repeatRule {
        case "daily": return true
        case "weekdays": return DateText.weekday(day) < 5
        case "weekly": return DateText.weekday(day) == DateText.weekday(start)
        case "monthly": return day.suffix(2) == start.suffix(2)
        default: return false
        }
    }

    /// Alle Tage von `from` bis `to` (inklusive), an denen dieser Eintrag stattfindet.
    /// Nur Termine laufen als Serie von selbst weiter – Aufgaben rücken erst beim Abhaken vor.
    func occurrences(from: String, to: String) -> [String] {
        guard let date else { return [] }
        var out = date >= from && date <= to ? [date] : []
        guard isEvent, !repeatRule.isEmpty else { return out }
        var d = max(DateText.addDays(date, 1), from)
        while d <= to {
            if repeats(on: d) { out.append(d) }
            d = DateText.addDays(d, 1)
        }
        return out
    }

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
        repeatUntil = d["repeatUntil"] as? String
        occOrder = (d["occOrder"] as? [String: Any])?.compactMapValues { ($0 as? NSNumber)?.doubleValue } ?? [:]
        createdAt = (d["createdAt"] as? NSNumber)?.doubleValue ?? 0
        kind = d["kind"] as? String ?? ""
        attachments = (d["attachments"] as? [[String: Any]])?.compactMap(Attachment.init) ?? []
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
        guard let date, !isDone, !isEvent else { return false }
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

    // Schnell: Datum als Text "YYYY-MM-DD" direkt mit Ganzzahlen rechnen (kein DateFormatter).
    // Ein DateFormatter pro Aufruf war die große Bremse: Plan und Kalender rechnen tausende Daten pro Bildschirm.

    /// "2026-12-05" → (2026, 12, 5)
    static func parts(_ s: String) -> (y: Int, m: Int, d: Int)? {
        let u = Array(s.utf8)
        guard u.count == 10, u[4] == 45, u[7] == 45 else { return nil }   // 45 = "-"
        func num(_ r: Range<Int>) -> Int? {
            var v = 0
            for i in r { let c = Int(u[i]) - 48; guard c >= 0 && c <= 9 else { return nil }; v = v * 10 + c }
            return v
        }
        guard let y = num(0..<4), let m = num(5..<7), let d = num(8..<10), (1...12).contains(m) else { return nil }
        return (y, m, d)
    }
    static func make(_ y: Int, _ m: Int, _ d: Int) -> String {
        let pad = { (v: Int) in v < 10 ? "0\(v)" : "\(v)" }
        return "\(y)-\(pad(m))-\(pad(d))"
    }
    /// Tage seit 1970-01-01 (Algorithmus von Howard Hinnant)
    static func dayNumber(_ y0: Int, _ m: Int, _ d: Int) -> Int {
        let y = m <= 2 ? y0 - 1 : y0
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
    }
    static func civil(_ z0: Int) -> (Int, Int, Int) {
        let z = z0 + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp + (mp < 10 ? 3 : -9)
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }

    static func string(from date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return make(c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }
    static func date(from s: String) -> Date? {
        guard let p = parts(s) else { return nil }
        return calendar.date(from: DateComponents(year: p.y, month: p.m, day: p.d))
    }
    static func timeString(from date: Date) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    static func time(from s: String) -> Date? {
        let p = s.split(separator: ":")
        guard p.count == 2, let h = Int(p[0]), let m = Int(p[1]) else { return nil }
        return calendar.date(bySettingHour: h, minute: m, second: 0, of: Date())
    }

    static func today() -> String { string(from: Date()) }

    static func addDays(_ s: String, _ n: Int) -> String {
        guard let p = parts(s) else { return s }
        let (y, m, d) = civil(dayNumber(p.y, p.m, p.d) + n)
        return make(y, m, d)
    }
    static func addMonths(_ s: String, _ n: Int) -> String {
        guard let d = date(from: s), let r = calendar.date(byAdding: .month, value: n, to: d) else { return s }
        return string(from: r)
    }
    /// 0 = Montag … 6 = Sonntag (wie in der PWA). 1970-01-01 war ein Donnerstag (= 3).
    static func weekday(_ s: String) -> Int {
        guard let p = parts(s) else { return 0 }
        return ((dayNumber(p.y, p.m, p.d) % 7) + 7 + 3) % 7
    }

    nonisolated(unsafe) private static let labelFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.setLocalizedDateFormatFromTemplate("EEE d MMM")
        return f
    }()

    static func label(_ s: String) -> String {
        let t = today()
        if s == t { return "Heute" }
        if s == addDays(t, 1) { return "Morgen" }
        if s == addDays(t, -1) { return "Gestern" }
        guard let d = date(from: s) else { return s }
        return labelFormatter.string(from: d)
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
