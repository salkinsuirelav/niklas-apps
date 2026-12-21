// Models.swift – Projekte und Zeiteinträge (Timer), genau wie in der PWA
//
// Firestore:
//   users/<ID>/projects/<id>  { name, color "#e5484d", icon, archived, createdAt }
//   users/<ID>/entries/<id>   { taskId, projectId, start (ms), end (ms oder null) }

import SwiftUI

nonisolated struct Project: Identifiable, Sendable, Equatable {
    let id: String
    var name: String
    var colorHex: String
    var icon: String?
    var archived: Bool
    var createdAt: Double
    var goal: String = ""
    var notes: String = ""
    var areaId: String?          // gehört zu welchem Bereich (Area, z. B. „Finance“) – nil = ohne Bereich
    var mapX: Double?            // eigene Position in der Mindmap (nil = automatisch)
    var mapY: Double?

    static let colors = ["#e5484d", "#f76b15", "#e2a336", "#30a46c", "#12a594", "#0090ff", "#6e56cf", "#d6409f", "#8d8d86"]
    static let icons = ["folder", "briefcase", "coins", "code", "book", "dumbbell", "heart", "home", "plane", "star"]

    init(id: String, data d: [String: Any]) {
        self.id = id
        goal = d["goal"] as? String ?? ""
        notes = d["notes"] as? String ?? ""
        name = d["name"] as? String ?? "Projekt"
        colorHex = d["color"] as? String ?? "#8d8d86"
        icon = d["icon"] as? String
        archived = d["archived"] as? Bool ?? false
        createdAt = (d["createdAt"] as? NSNumber)?.doubleValue ?? 0
        areaId = d["areaId"] as? String
        mapX = (d["mapX"] as? NSNumber)?.doubleValue
        mapY = (d["mapY"] as? NSNumber)?.doubleValue
    }

    var color: Color { Color(hex: colorHex) }

    /// PWA-Icon-Namen → passende Apple-Symbole (SF Symbols)
    var symbol: String { Self.symbol(for: icon) }
    static func symbol(for icon: String?) -> String {
        switch icon {
        case "briefcase": "briefcase"
        case "coins": "dollarsign.circle"
        case "code": "chevron.left.forwardslash.chevron.right"
        case "book": "book.closed"
        case "dumbbell": "dumbbell"
        case "heart": "heart"
        case "home": "house"
        case "plane": "airplane"
        case "star": "star"
        default: "folder"
        }
    }
}

/// Ein Stück erfasste Zeit. end == nil heißt: Timer läuft gerade.
nonisolated struct TimeEntry: Identifiable, Sendable, Equatable {
    let id: String
    var taskId: String?
    var projectId: String?
    var routineDay: String?    // nur Routinen: Tag des Termins (ursprünglicher Tag), damit nur dieser als laufend gilt
    var start: Double          // Millisekunden
    var end: Double?

    init(id: String, data d: [String: Any]) {
        self.id = id
        taskId = d["taskId"] as? String
        projectId = d["projectId"] as? String
        routineDay = d["routineDay"] as? String
        start = (d["start"] as? NSNumber)?.doubleValue ?? 0
        end = (d["end"] as? NSNumber)?.doubleValue
    }

    var isRunning: Bool { end == nil }

    /// Dauer in Millisekunden (läuft er noch: bis jetzt)
    func ms(now: Double = Clock.nowMs()) -> Double { (end ?? now) - start }

    /// Anteil, der in [from, to) liegt
    func ms(from: Double, to: Double, now: Double = Clock.nowMs()) -> Double {
        max(0, min(end ?? now, to) - max(start, from))
    }
}

/// Gesperrte Zeit (z. B. Schlaf, Arbeit), Firestore users/<ID>/blocks: { label, start "HH:MM", end "HH:MM", date, repeat }
nonisolated struct TimeBlock: Identifiable, Sendable, Equatable {
    let id: String
    var label: String
    var start: String
    var end: String
    var date: String
    var repeatRule: String

    init(id: String, data d: [String: Any]) {
        self.id = id
        label = d["label"] as? String ?? ""
        start = d["start"] as? String ?? "00:00"
        end = d["end"] as? String ?? "00:00"
        date = d["date"] as? String ?? ""
        repeatRule = d["repeat"] as? String ?? ""
    }

    /// Gilt die Sperrzeit an diesem Tag? (wie blocksOn() in model.js)
    func applies(on day: String) -> Bool {
        if date == day { return true }
        if repeatRule.isEmpty || day < date { return false }
        if let days = RepeatRule.days(repeatRule) { return days.contains(DateText.weekday(day)) }
        switch repeatRule {
        case "daily": return true
        case "weekdays": return DateText.weekday(day) < 5
        case "weekly": return DateText.weekday(day) == DateText.weekday(date)
        default: return false
        }
    }
}

nonisolated enum Clock {
    static func nowMs() -> Double { (Date().timeIntervalSince1970 * 1000).rounded() }
    /// Mitternacht eines "YYYY-MM-DD" in Millisekunden
    static func ms(of day: String) -> Double {
        (DateText.date(from: day)?.timeIntervalSince1970 ?? 0) * 1000
    }
}

// MARK: - Zahlen wie in der PWA formatieren (util.js)

nonisolated enum Fmt {
    /// "2,7h", "16h"
    static func hours(_ ms: Double) -> String {
        let h = ms / 3_600_000
        if h >= 10 || h == 0 { return "\(Int(h.rounded()))h" }
        let one = (h * 10).rounded() / 10
        if one == one.rounded() { return "\(Int(one))h" }
        return String(format: "%.1fh", one).replacingOccurrences(of: ".", with: ",")
    }
    /// "0m", "45m", "1h 05m"
    static func dur(_ ms: Double) -> String {
        let total = Int((ms / 60_000).rounded())
        let h = total / 60, m = total % 60
        return h == 0 ? "\(m)m" : String(format: "%dh %02dm", h, m)
    }
    /// Minuten wie fmtMinutes(): "45m", "4h", "4h 30m"
    static func minutes(_ min: Int) -> String {
        min >= 60 ? "\(min / 60)h" + (min % 60 > 0 ? " \(min % 60)m" : "") : "\(min)m"
    }
    /// Laufende Uhr: "12:05" bzw. "1:02:09"
    static func clock(_ ms: Double) -> String {
        let s = max(0, Int(ms / 1000))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
    }
}

// MARK: - Farben aus "#rrggbb"

extension Color {
    nonisolated init(hex: String) {
        let v = UInt64(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x8d8d86
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}
