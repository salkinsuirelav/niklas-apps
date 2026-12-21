// JournalModel.swift – Journal: Morgen-Check-In, Abend-Reflexion, Notizen. Datenmodell + Speichern + Markdown
//
// Firestore: users/<ID>/journal/<YYYY-MM-DD>   (ein Dokument pro Tag, Dokument-ID = Datum)
//   Morgen: { date, mood 0–5, energy 0–5, sleep (Stunden), good, lesson, gratitude [3], focus, focusDone,
//             wins [Körper, Geist, Seele], answer, done, doneAt }
//   Abend:  { eveningMood 0–5, winsDone [3 Bool], highlight, drained, tomorrow, eveningDone, eveningDoneAt }
//   Über den Tag: { notes }   (freier Text, Schnellnotizen werden als „- HH:mm Text“ angehängt)
//   + updatedAt
// 0 bei mood/energy heißt „noch nicht ausgefüllt“. focusDone gilt für die eine Sache DIESES Tages
// (abends oder am nächsten Morgen beantwortet).

import Foundation
import FirebaseAuth
import FirebaseFirestore

nonisolated struct JournalEntry: Equatable, Sendable {
    var date: String
    var mood = 0
    var energy = 0
    var sleep: Double = 0
    var good = ""                         // Gestern: was lief gut?
    var lesson = ""                       // Gestern: was nehme ich mit?
    var gratitude = ["", "", ""]
    var focus = ""                        // Die eine Sache für heute
    var focusDone: Bool?                  // am nächsten Morgen beantwortet: geschafft?
    var wins = ["", "", ""]               // Körper, Geist, Seele
    var answer = ""                       // Frage des Tages
    var done = false                      // Morgen-Check-In abgeschlossen
    var doneAt: Double?
    // Abend
    var eveningMood = 0
    var winsDone = [false, false, false]
    var highlight = ""                    // Highlight des Tages
    var drained = ""                      // Was hat Energie gekostet?
    var tomorrow = ""                     // Morgen wichtig (wird am nächsten Morgen als Vorschlag gezeigt)
    var eveningDone = false
    var eveningDoneAt: Double?
    // Über den Tag
    var notes = ""

    init(date: String) { self.date = date }

    init(date: String, data d: [String: Any]) {
        self.date = date
        mood = (d["mood"] as? NSNumber)?.intValue ?? 0
        energy = (d["energy"] as? NSNumber)?.intValue ?? 0
        sleep = (d["sleep"] as? NSNumber)?.doubleValue ?? 0
        good = d["good"] as? String ?? ""
        lesson = d["lesson"] as? String ?? ""
        gratitude = Self.three(d["gratitude"])
        focus = d["focus"] as? String ?? ""
        focusDone = d["focusDone"] as? Bool
        wins = Self.three(d["wins"])
        answer = d["answer"] as? String ?? ""
        done = d["done"] as? Bool ?? false
        doneAt = (d["doneAt"] as? NSNumber)?.doubleValue
        eveningMood = (d["eveningMood"] as? NSNumber)?.intValue ?? 0
        let wd = (d["winsDone"] as? [Any]) ?? []
        winsDone = (0..<3).map { $0 < wd.count ? ((wd[$0] as? NSNumber)?.boolValue ?? false) : false }
        highlight = d["highlight"] as? String ?? ""
        drained = d["drained"] as? String ?? ""
        tomorrow = d["tomorrow"] as? String ?? ""
        eveningDone = d["eveningDone"] as? Bool ?? false
        eveningDoneAt = (d["eveningDoneAt"] as? NSNumber)?.doubleValue
        notes = d["notes"] as? String ?? ""
    }

    private static func three(_ v: Any?) -> [String] {
        let a = (v as? [String]) ?? []
        return (0..<3).map { $0 < a.count ? a[$0] : "" }
    }

    var dict: [String: Any] {
        [
            "date": date, "mood": mood, "energy": energy, "sleep": sleep,
            "good": good, "lesson": lesson, "gratitude": gratitude,
            "focus": focus, "focusDone": focusDone ?? NSNull(), "wins": wins, "answer": answer,
            "done": done, "doneAt": doneAt ?? NSNull(),
            "eveningMood": eveningMood, "winsDone": winsDone, "highlight": highlight, "drained": drained,
            "tomorrow": tomorrow, "eveningDone": eveningDone, "eveningDoneAt": eveningDoneAt ?? NSNull(),
            "notes": notes,
        ]
    }

    /// Wie viele der 5 Morgen-Bausteine sind ausgefüllt?
    var steps: [Bool] {
        [
            mood > 0 && energy > 0,
            !good.isEmpty || !lesson.isEmpty,
            gratitude.contains { !$0.isEmpty },
            !focus.isEmpty || wins.contains { !$0.isEmpty },
            !answer.isEmpty,
        ]
    }
    /// Abend-Bausteine
    var eveningSteps: [Bool] {
        [
            eveningMood > 0,
            focusDone != nil || winsDone.contains(true),
            !highlight.isEmpty,
            !tomorrow.isEmpty || !drained.isEmpty,
        ]
    }
    var hasMorning: Bool { steps.contains(true) || sleep > 0 || done }
    var hasEvening: Bool { eveningSteps.contains(true) || eveningDone }
    var hasNotes: Bool { !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var isEmpty: Bool { !hasMorning && !hasEvening && !hasNotes }
    /// Stimmung für Kalender/Verlauf: morgens, sonst abends
    var anyMood: Int { mood > 0 ? mood : eveningMood }
    /// Eine Zeile Vorschau für Listen
    var preview: String {
        [highlight, focus, good, answer, notes].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }?.replacingOccurrences(of: "\n", with: " ") ?? ""
    }
}

/// Stimmung: 1 = mies … 5 = super
nonisolated enum Mood {
    static let faces = ["😫", "😕", "😐", "🙂", "😄"]
    static let labels = ["Mies", "Naja", "Okay", "Gut", "Super"]
    static let colors = ["#e5484d", "#f76b15", "#e2a336", "#46a758", "#0090ff"]
}

/// Jeden Tag eine andere Frage (rotiert nach Datum, gleiche Frage auf allen Geräten)
nonisolated enum DailyPrompt {
    static let all = [
        "Was würde den heutigen Tag großartig machen?",
        "Wovor drückst du dich gerade – und was ist der kleinste erste Schritt?",
        "Worauf freust du dich heute?",
        "Was würde dein Ich in 5 Jahren dir heute raten?",
        "Welche Gewohnheit bringt dich gerade am meisten weiter?",
        "Was hast du diese Woche über dich gelernt?",
        "Wem könntest du heute eine Freude machen?",
        "Was ist heute wirklich wichtig – und was nur laut?",
        "Wann hast du dich zuletzt richtig frei gefühlt?",
        "Was willst du heute bewusst NICHT tun?",
        "Welche Entscheidung schiebst du auf?",
        "Was würdest du heute tun, wenn du keine Angst hättest?",
        "Wofür bist du stolz auf dich, obwohl es keiner gesehen hat?",
        "Was bringt dich deinem Einkommensziel heute einen Schritt näher?",
        "Was hast du in Seoul diese Woche Neues entdeckt?",
        "Was gibt dir gerade Energie – und was zieht sie ab?",
    ]
    static func of(_ day: String) -> String {
        guard let p = DateText.parts(day) else { return all[0] }
        return all[abs(DateText.dayNumber(p.y, p.m, p.d)) % all.count]
    }
}

@MainActor
@Observable
final class JournalStore {
    private(set) var entries: [String: JournalEntry] = [:]
    private(set) var loaded = false
    private var listener: ListenerRegistration?

    func start() {
        guard listener == nil, let r = ref() else { return }
        listener = r.addSnapshotListener { [weak self] snap, _ in
            let items = snap?.documents.map { JournalEntry(date: $0.documentID, data: $0.data()) }
            Task { @MainActor in
                guard let self, let items else { return }
                self.entries = Dictionary(items.map { ($0.date, $0) }, uniquingKeysWith: { a, _ in a })
                self.loaded = true
            }
        }
    }

    func entry(_ day: String) -> JournalEntry { entries[day] ?? JournalEntry(date: day) }

    /// Schnellnotiz mit Uhrzeit an die Notizen des Tages hängen
    func addNote(_ text: String, day: String = DateText.today()) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        var e = entry(day)
        let line = "- \(DateText.timeString(from: Date())) \(t)"
        let base = e.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        e.notes = base.isEmpty ? line : base + "\n" + line
        save(e)
    }

    /// Ganzen Tag löschen (nach Rückfrage in der Oberfläche)
    func delete(_ day: String) {
        guard let r = ref() else { return }
        entries[day] = nil
        r.document(day).delete()
    }

    /// Einträge mit Inhalt im Zeitraum (beide Grenzen inklusive), älteste zuerst
    func inRange(from a: String, to b: String) -> [JournalEntry] {
        entries.values.filter { !$0.isEmpty && $0.date >= a && $0.date <= b }.sorted { $0.date < $1.date }
    }

    func save(_ e: JournalEntry) {
        guard let r = ref() else { return }
        entries[e.date] = e                       // sofort lokal, Firestore kommt hinterher
        var d = e.dict
        d["updatedAt"] = TaskStore.nowMs()
        r.document(e.date).setData(d, merge: true)
    }

    /// Abgeschlossene Check-Ins am Stück (heute zählt mit, wenn erledigt; sonst ab gestern)
    func streak(today t0: String = DateText.today()) -> Int {
        var day = entries[t0]?.done == true ? t0 : DateText.addDays(t0, -1)
        var n = 0
        while entries[day]?.done == true { n += 1; day = DateText.addDays(day, -1) }
        return n
    }

    /// Die letzten Einträge mit Inhalt, neueste zuerst
    func recent(_ n: Int, before day: String? = nil) -> [JournalEntry] {
        entries.values.filter { !$0.isEmpty && (day == nil || $0.date < day!) }
            .sorted { $0.date > $1.date }
            .prefix(n).map { $0 }
    }

    private func ref() -> CollectionReference? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        return Firestore.firestore().collection("users").document(uid).collection("journal")
    }
}
