// JournalModel.swift – Journal / Morning Check-In: Datenmodell + Speichern
//
// Firestore: users/<ID>/journal/<YYYY-MM-DD>   (ein Dokument pro Tag, Dokument-ID = Datum)
//   { date, mood 0–5, energy 0–5, sleep (Stunden), good, lesson, gratitude [3], focus, focusDone,
//     wins [Körper, Geist, Seele], answer, done, doneAt, updatedAt }
// 0 bei mood/energy heißt „noch nicht ausgefüllt“.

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
    var done = false
    var doneAt: Double?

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
        ]
    }

    /// Wie viele der 5 Bausteine sind ausgefüllt? (für den Fortschrittsring)
    var steps: [Bool] {
        [
            mood > 0 && energy > 0,
            !good.isEmpty || !lesson.isEmpty,
            gratitude.contains { !$0.isEmpty },
            !focus.isEmpty || wins.contains { !$0.isEmpty },
            !answer.isEmpty,
        ]
    }
    var isEmpty: Bool { !steps.contains(true) && sleep == 0 }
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
