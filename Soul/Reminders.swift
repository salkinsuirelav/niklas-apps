// Reminders.swift – plant die Erinnerungen auf dem Gerät (iPhone und Mac)
//
// Idee: Das iPhone selbst merkt sich Zeitpunkte und klingelt – auch wenn die App zu ist,
// auch ohne Internet. Kein Server nötig.
//
// Ablauf bei jedem Laden:
//   1. alte geplante Erinnerungen löschen
//   2. für jeden offenen Task mit Datum + Uhrzeit den Zeitpunkt ausrechnen (Uhrzeit minus Vorlauf)
//   3. die nächsten 60 davon beim iPhone anmelden (iOS erlaubt max. 64 pro App)

import Foundation
import UserNotifications

nonisolated enum Reminders {

    /// Plant alles neu und gibt zurück, wie viele Erinnerungen jetzt geplant sind.
    static func reschedule(tasks: [TaskItem], defaultLead: Int?) async -> Int {
        let center = UNUserNotificationCenter.current()

        // Erlaubnis: fragt nur beim allerersten Mal mit Popup, danach sofort Antwort
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted else { return 0 }

        center.removeAllPendingNotificationRequests()

        let now = Date()
        let upcoming = tasks
            .flatMap { task in plans(for: task, defaultLead: defaultLead) }
            .filter { $0.fireAt > now }                 // Vergangenes ignorieren
            .sorted { $0.fireAt < $1.fireAt }           // die nächsten zuerst
            .prefix(60)

        for item in upcoming {
            let content = UNMutableNotificationContent()
            content.title = item.task.title
            content.body = item.lead > 0 ? "In \(item.lead) Min · \(item.task.time ?? "")"
                                         : "Jetzt · \(item.task.time ?? "")"
            content.sound = .default

            // Kalender-Trigger: "an genau diesem Tag um genau diese Uhrzeit"
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: item.fireAt)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            let request = UNNotificationRequest(identifier: item.id, content: content, trigger: trigger)
            try? await center.add(request)
        }
        return upcoming.count
    }

    // Ein geplanter Zeitpunkt für einen Task
    nonisolated struct Planned {
        let id: String
        let task: TaskItem
        let fireAt: Date
        let lead: Int
    }

    /// Termin-Serien rücken nicht durch Abhaken vor → die nächsten 14 Tage einzeln planen. Sonst genau ein Zeitpunkt.
    static func plans(for task: TaskItem, defaultLead: Int?) -> [Planned] {
        guard task.isEvent, !task.repeatRule.isEmpty else {
            return plan(for: task, on: task.date, defaultLead: defaultLead).map { [$0] } ?? []
        }
        let today = DateText.today()
        return task.occurrences(from: today, to: DateText.addDays(today, 14))
            .compactMap { plan(for: task, on: $0, defaultLead: defaultLead) }
    }

    /// Rechnet aus, wann für diesen Task an diesem Tag erinnert wird – oder nil, wenn gar nicht.
    static func plan(for task: TaskItem, on date: String?, defaultLead: Int?) -> Planned? {
        guard !task.isDone, let date, let time = task.time else { return nil }

        // Vorlauf bestimmen: eigene Einstellung am Task, sonst Standard aus der Web-App
        let lead: Int
        if let r = task.remind {
            if r < 0 { return nil }      // -1 = "Keine"
            lead = r
        } else if let d = defaultLead {
            lead = d
        } else {
            return nil                   // Erinnerungen in der Web-App ausgeschaltet
        }

        // "2026-12-04" + "14:30" → echtes Datum in deiner Zeitzone
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = .current
        fmt.dateFormat = "yyyy-MM-dd HH:mm"
        guard let start = fmt.date(from: "\(date) \(time)") else { return nil }

        return Planned(id: date == task.date ? task.id : "\(task.id)|\(date)", task: task, fireAt: start.addingTimeInterval(TimeInterval(-lead * 60)), lead: lead)
    }
}
