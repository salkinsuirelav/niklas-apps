// PulseWidgetSync.swift – gibt dem Home-Bildschirm-Widget „Pulse – Aktivität“ die Sport-Tage
//
// Das Widget ist ein eigenes kleines Programm und redet nicht selbst mit Firebase. Es liest nur,
// was die App in den gemeinsamen „Briefkasten“ legt: die App Group group.com.niklasvalerius.pulse.
//
// Inhalt: pro Tag der letzten ~7 Monate eine Stufe 0–4 (wie die grünen Kästchen bei GitHub).
//   Jede Sportart am Tag = 1 Punkt (Sex zählt nicht, wie bei der Serie)
//   + 1, wenn Gym mit mindestens 12 Sätzen oder eine Sportart mit mindestens 60 Minuten
// Neu geschrieben wird nur, wenn sich etwas geändert hat (iOS begrenzt die Widget-Updates pro Tag).

import Foundation
import WidgetKit

/// Inhalt des Briefkastens. Gleiche Felder wie in PulseWidget.swift (dort steht eine Kopie).
nonisolated struct ActivitySnapshot: Codable, Sendable, Equatable {
    let levels: [String: Int]   // "YYYY-MM-DD" → 1…4 (Tage ohne Sport fehlen)
}

enum PulseWidgetSync {
    nonisolated static let group = "group.com.niklasvalerius.pulse"
    nonisolated static let key = "activitySnapshot"
    nonisolated static let kind = "PulseActivity"
    nonisolated static let days = 31 * 7

    private static var lastData: Data?

    static func push(_ store: PulseStore) {
        let today = Day.today()
        var levels: [String: Int] = [:]
        for i in 0..<days {
            let d = Day.add(today, -i)
            let level = level(store, d)
            if level > 0 { levels[d] = level }
        }
        guard let data = try? JSONEncoder().encode(ActivitySnapshot(levels: levels)),
              data != lastData else { return }
        lastData = data
        UserDefaults(suiteName: group)?.set(data, forKey: key)
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
    }

    /// Stufe 0–4 eines Tages (auch für die Übersicht)
    static func level(_ store: PulseStore, _ d: String) -> Int {
        let acts = store.activitiesOf(d).filter { $0.type != "sex" }
        let gymSets = store.setsOfDay(d).count
        let gym = gymSets > 0 || !store.gymEntries(d).isEmpty
        if !gym && acts.isEmpty { return 0 }
        var score = (gym ? 1 : 0) + Set(acts.map(\.type)).count
        if gymSets >= 12 || acts.contains(where: { ($0.min ?? 0) >= 60 }) { score += 1 }
        return min(4, score)
    }
}
