// Rest.swift – Satzpausen: Empfehlung je Übung + Pausen-Timer nach jedem Satz
//
// Empfehlung (Richtwerte aus der Trainingspraxis, Hypertrophie/Kraft):
//   schwere Grundübungen (Kniebeuge, Kreuzheben, Bankdrücken …)  3:00
//   andere Mehrgelenksübungen (Rudern, Latzug, Schulterdrücken …)  2:00
//   Isolation (Curls, Trizeps, Beinstrecker …)                     1:30
//   kleine Muskeln, Bauch, Waden, Seitheben                         1:00
//   Cardio                                                          keine
// Pro Übung lässt sich die Pause im Karten-Menü ändern (Feld „rest“ in gym_exercises, Sekunden).

import SwiftUI
import UserNotifications

struct RestState: Equatable {
    let exId: String
    let start: Double   // ms
    var total: Double   // Sekunden
    var end: Double { start + total * 1000 }
}

/// Auswahl im Menü
let restChoices: [Int] = [45, 60, 90, 120, 150, 180, 240]

private func has(_ n: String, _ words: [String]) -> Bool { words.contains { n.contains($0) } }

/// Empfohlene Pause in Sekunden nach Name und Art (nil = keine Pause, z. B. Cardio)
func recommendedRest(name: String, kind: Kind) -> Int? {
    if kind == .cardio { return nil }
    let n = Search.norm(name)
    let small = ["waden", "seitheben", "frontheben", "crunch", "bauch", "beinheben", "knieheben", "plank", "seitstutz",
                 "twist", "ab wheel", "sit up", "woodchopper", "shrug", "face pull", "reverse butterfly", "unterarm"]
    if has(n, small) || kind == .time { return 60 }
    let isolation = ["curl", "trizeps", "french press", "kickback", "butterfly", "fliegende", "crossover", "beinstrecker",
                     "beinbeuger", "abduktor", "adduktor", "pullover", "uberzug", "hyperextension", "ruckenstrecker", "sissy", "nordic"]
    if has(n, isolation) { return 90 }
    let heavy = ["kniebeuge", "squat", "kreuzheben", "rack pull", "bankdrucken", "hackenschmidt", "beinpresse"]
    if has(n, heavy) && !has(n, ["goblet", "einbeinig", "split", "sissy"]) { return 180 }
    return 120
}

extension PulseStore {
    /// Pause dieser Übung: eigene Einstellung, sonst Empfehlung
    func restOf(_ exId: String) -> Int? {
        if let r = exercisesById[exId]?.rest { return r > 0 ? r : nil }
        return recommendedRest(name: exName(exId), kind: kindOf(exId))
    }
    func recommendedRestOf(_ exId: String) -> Int? { recommendedRest(name: exName(exId), kind: kindOf(exId)) }
    /// nil = zurück zur Empfehlung, 0 = keine Pause
    func setRest(_ exId: String, _ sec: Int?) { put("gym_exercises", exId, ["rest": sec.map { $0 as Any } ?? NSNull()]) }

    func startRest(_ exId: String) {
        guard let sec = restOf(exId) else { stopRest(); return }
        rest = RestState(exId: exId, start: Clock.now(), total: Double(sec))
        scheduleRestNotification()
    }
    func addRest(_ sec: Double) {
        guard var r = rest else { return }
        r.total = max(5, r.total + sec)
        rest = r
        scheduleRestNotification()
    }
    func stopRest() {
        rest = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["pulse-rest"])
    }

    /// Hinweis, falls Pulse im Hintergrund ist, wenn die Pause vorbei ist
    private func scheduleRestNotification() {
        guard let r = rest else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["pulse-rest"])
        let secs = (r.end - Clock.now()) / 1000
        guard secs > 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Pause vorbei"
        content.body = "Nächster Satz: \(exName(r.exId))"
        content.sound = .default
        let req = UNNotificationRequest(identifier: "pulse-rest", content: content,
                                        trigger: UNTimeIntervalNotificationTrigger(timeInterval: secs, repeats: false))
        Task {
            if (try? await center.requestAuthorization(options: [.alert, .sound])) == true { try? await center.add(req) }
        }
    }
}

/// Leiste unten im Training: läuft nach jedem Satz die empfohlene Pause herunter
struct RestBar: View {
    @Environment(PulseStore.self) private var store
    @State private var finished = false

    var body: some View {
        if let r = store.rest {
            TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                let left = max(0, (r.end - ctx.date.timeIntervalSince1970 * 1000) / 1000)
                let progress = r.total > 0 ? 1 - left / r.total : 1
                HStack(spacing: 12) {
                    ZStack {
                        Circle().stroke(Theme.accent.opacity(0.18), lineWidth: 4)
                        Circle().trim(from: 0, to: progress).stroke(Theme.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 30, height: 30)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(left > 0 ? Num.clock(left.rounded(.up) * 1000) : "Los geht's!")
                            .font(.system(size: 20, weight: .bold).monospacedDigit())
                        Text(left > 0 ? "Pause · \(store.exName(r.exId))" : "Pause vorbei")
                            .font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if left > 0 {
                        IconButton(symbol: "minus", size: 34) { store.addRest(-15) }
                        IconButton(symbol: "plus", size: 34) { store.addRest(15) }
                    }
                    IconButton(symbol: "xmark", size: 34, faint: true) { store.stopRest() }
                }
                .onChange(of: left == 0) { _, done in if done { finished.toggle() } }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Theme.glassFill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.glassLine))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
            .padding(.horizontal, 16).padding(.bottom, 8)
            .sensoryFeedback(.success, trigger: finished)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// Ohne diesen Delegate zeigt iOS Mitteilungen NICHT an, solange Pulse im Vordergrund offen ist.
/// So kommt „Pause vorbei“ auch als Banner mit Ton, wenn du gerade in der App bist.
final class RestNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = RestNotifications()

    func install() { UNUserNotificationCenter.current().delegate = self }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
