// Strain.swift – Belastung eines Tages auf der Whoop-Skala 0–21
//
// Whoops Formel ist nicht öffentlich. Hier: Trainingslast nach Edwards (Minuten × Pulszone 1–5),
// danach logarithmisch auf 0–21, damit es wie bei Whoop nach oben immer schwerer wird.
//   Mit Puls vom Band:  jede Minute ab 50 % Maximalpuls zählt mit ihrer Zone
//   Ohne (genug) Puls:  Schätzung aus Sätzen, Sport-Minuten und Schritten
// Es gilt der höhere Wert, weil der Puls nur für die Zeit da ist, in der das Band Daten geliefert hat.

import Foundation

struct Strain {
    let value: Double       // 0…21
    let fromPulse: Bool     // false = geschätzt

    static let maxHR = 197.0   // 220 − 23 Jahre

    static func of(_ d: String, store: PulseStore, minutes: [Int: Int], steps: Int) -> Strain {
        let pulse = pulseLoad(d, minutes), guess = guessLoad(d, store, steps)
        return Strain(value: scale(max(pulse, guess)), fromPulse: pulse > guess)
    }

    /// 7200 = 24 h in Zone 5 → 21
    private static func scale(_ load: Double) -> Double { min(21, 21 * log(load + 1) / log(7201)) }

    private static func pulseLoad(_ d: String, _ minutes: [Int: Int]) -> Double {
        let from = Int(Day.date(d).timeIntervalSince1970) / 60
        let to = Int(Day.date(Day.add(d, 1)).timeIntervalSince1970) / 60
        var load = 0.0
        for m in from..<to {
            guard let bpm = minutes[m] else { continue }
            let k = Double(bpm) / maxHR
            if k >= 0.5 { load += min(5, (k * 10).rounded(.down) - 4) }
        }
        return load
    }

    private static func guessLoad(_ d: String, _ store: PulseStore, _ steps: Int) -> Double {
        var load = Double(steps) / 200                                       // ~100 Schritte/min, halbe Zone 1
        for s in store.setsOfDay(d) { load += s.isCardio ? (s.min ?? 0) * 3 : 5 }   // Satz + Pause ≈ 2,5 min Zone 2
        for a in store.activitiesOf(d) where a.type != "sex" { load += (a.min ?? 30) * 3 }   // ohne Dauer: 30 min
        return load
    }
}
