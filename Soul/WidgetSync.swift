// WidgetSync.swift – gibt dem Home-Bildschirm-Widget die Aufgaben von heute
//
// Ein Widget ist ein eigenes kleines Programm (Widget Extension). Es darf nicht selbst mit Firebase
// reden, sondern liest nur, was die App ihm hinlegt. Der „Briefkasten“ dafür ist eine App Group:
// ein gemeinsamer Speicher von App und Widget (group.com.niklasvalerius.soul).
//
// Ablauf: Neue Daten aus Firestore → TaskStore rechnet die Listen → push() legt die Aufgaben von
// heute (und morgen, für die Zeit nach Mitternacht) in den Briefkasten → Widget wird neu gezeichnet.
// Reihenfolge = genau wie in der Heute-Spalte im Plan. Erledigte kommen gar nicht erst rein.

import Foundation
#if os(iOS)
import WidgetKit
#endif

/// Eine Zeile im Widget. Gleiche Felder wie in SoulWidget.swift (dort steht eine Kopie).
nonisolated struct WidgetTask: Codable, Sendable, Equatable {
    let id: String
    let title: String
    let time: String?
    let overdue: Bool
    let repeating: Bool
    var event: Bool? = nil      // Termin: ohne Kreis (optional, damit alte Daten im Briefkasten lesbar bleiben)
}

/// Inhalt des Briefkastens: pro Tag ("YYYY-MM-DD") die offenen Aufgaben in Plan-Reihenfolge
nonisolated struct WidgetSnapshot: Codable, Sendable, Equatable {
    let days: [String: [WidgetTask]]
}

enum WidgetSync {
    nonisolated static let group = "group.com.niklasvalerius.soul"
    nonisolated static let snapshotKey = "widgetSnapshot"
    /// Einstellung „Wiederkehrende im Widget ausblenden“ – liegt im Briefkasten, damit das Widget sie lesen kann
    nonisolated static let hideRepeatKey = "widgetHideRepeat"
    nonisolated static let kind = "SoulToday"

    nonisolated(unsafe) static let defaults = UserDefaults(suiteName: group)
    private static var lastData: Data?

    /// Aufgaben für das Widget neu hinlegen – nur wenn sich etwas geändert hat
    /// (iOS erlaubt nur eine begrenzte Zahl Widget-Aktualisierungen pro Tag).
    static func push(_ store: TaskStore) {
        #if os(iOS)
        let t0 = DateText.today(), t1 = DateText.addDays(t0, 1)
        let mode = PlanSort.from(UserDefaults.standard.string(forKey: "sortMode") ?? "")

        func row(_ t: TaskItem, overdue: Bool) -> WidgetTask {
            WidgetTask(id: t.id, title: t.title, time: t.time, overdue: overdue, repeating: !t.repeatRule.isEmpty, event: t.isEvent)
        }
        // Heute: Überfälliges zuerst (wie die Überfällig-Spalte links im Plan), dann die Heute-Spalte
        let overdue = store.overdue.map { row($0, overdue: true) }
        let todayTasks = store.planEntries(t0, mode).filter { !$0.preview || $0.task.isEvent }.map(\.task)
        let today = overdue + todayTasks.map { row($0, overdue: false) }

        // Morgen (falls die App über Mitternacht nicht geöffnet wird): was heute offen bleibt, ist dann überfällig
        let carried = overdue + todayTasks.filter { !$0.isEvent }.map { row($0, overdue: true) }
        let carriedIds = Set(carried.map(\.id))
        let tomorrow = carried + store.planEntries(t1, mode)
            .filter { !carriedIds.contains($0.task.id) }
            .map { row($0.task, overdue: false) }

        guard let data = try? JSONEncoder().encode(WidgetSnapshot(days: [t0: today, t1: tomorrow])),
              data != lastData else { return }
        lastData = data
        defaults?.set(data, forKey: snapshotKey)
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
        #endif
    }

    /// Nach Änderung der Widget-Einstellung neu zeichnen
    static func reload() {
        #if os(iOS)
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
        #endif
    }
}
