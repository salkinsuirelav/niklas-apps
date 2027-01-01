// Steps.swift – Schritte aus Apple Health (iPhone zählt selbst, eine Watch käme automatisch dazu)
//
// Nur lesen, nichts schreiben, nichts nach Firebase. Geladen werden die letzten 7 Tage als Tagessummen;
// Health rechnet doppelte Quellen selbst heraus. Aktualisiert beim Öffnen der Übersicht und der App.
// Braucht: Entitlement com.apple.developer.healthkit + Info.plist NSHealthShareUsageDescription (Projektdatei).
// iOS verrät nicht, ob das Lesen erlaubt wurde. „Keine Daten“ kann also auch „abgelehnt“ heißen.

import Foundation
import HealthKit
import Observation

@Observable
final class StepCounter {
    static let shared = StepCounter()
    static let goal = 10_000

    /// "YYYY-MM-DD" → Schritte (Tage ohne Daten fehlen)
    private(set) var byDay: [String: Int] = [:]
    private(set) var loaded = false

    @ObservationIgnored private let health = HKHealthStore()
    @ObservationIgnored private var busy = false

    private init() {}

    func refresh() async {
        // Ohne den Info.plist-Text würde iOS die App bei der Anfrage beenden
        guard !busy, HKHealthStore.isHealthDataAvailable(),
              Bundle.main.object(forInfoDictionaryKey: "NSHealthShareUsageDescription") != nil else { return }
        busy = true
        defer { busy = false }
        let type = HKQuantityType(.stepCount)
        let start = Day.date(Day.add(Day.today(), -6))
        do {
            try await health.requestAuthorization(toShare: [], read: [type])   // fragt nur beim ersten Mal
            let query = HKStatisticsCollectionQueryDescriptor(
                predicate: .quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: nil)),
                options: .cumulativeSum,
                anchorDate: start,
                intervalComponents: DateComponents(day: 1))
            var out: [String: Int] = [:]
            for s in try await query.result(for: health).statistics() {
                if let n = s.sumQuantity()?.doubleValue(for: .count()) { out[Day.key(s.startDate)] = Int(n.rounded()) }
            }
            if out != byDay { byDay = out }
        } catch {
            // z. B. iPhone gesperrt: alte Werte stehen lassen
        }
        loaded = true
    }
}
