// SeriesDelete.swift – Wiederholende Einträge löschen, ohne die alten zu verlieren
//
// Aufgaben: Erledigte Einträge sind eigene Dokumente und bleiben immer. Offen ist nur der aktuelle Eintrag.
// Termine:  Die ganze Serie ist EIN Dokument (Datum = erster Termin). „Nur zukünftige“ setzt deshalb
//           ein Enddatum (repeatUntil), statt das Dokument zu löschen.
// „Nur diesen“: der Tag kommt in `skip`; ist es der erste Tag, rückt die Serie auf den nächsten vor.

import SwiftUI
import FirebaseFirestore

extension TaskItem {
    /// Offener Eintrag mit Wiederholung → beim Löschen nachfragen
    var isOpenSeries: Bool { !repeatRule.isEmpty && !isDone && date != nil }
    /// Läuft die Serie nach heute noch weiter?
    var hasFuture: Bool { isOpenSeries && (repeatUntil.map { $0 > DateText.today() } ?? true) }
    /// Gibt es einen Eintrag bis einschließlich heute, der stehen bleiben kann?
    var hasStarted: Bool { (date ?? "9999") <= DateText.today() }
}

extension TaskStore {
    /// Löschen aus Listen und Menüs: Serien fragen erst nach (Dialog in RootView), alles andere sofort weg
    func requestDelete(_ t: TaskItem) {
        if t.isOpenSeries { seriesToDelete = t } else { delete(t) }
    }

    /// Nur den einen angetippten Eintrag löschen, die Serie läuft weiter
    func deleteOccurrence(_ t: TaskItem) {
        guard let uid = currentUID else { return }
        guard let start = t.date else { delete(t); return }
        let ref = Self.tasksRef(uid).document(t.id), now = Self.nowMs()
        if let day = t.occ, day != start {
            ref.updateData(["skip": (t.skip.filter { $0 != day } + [day]).filter { $0 > start }, "updatedAt": now])
            return
        }
        // Erster Tag: nächsten Termin suchen (monatlich am 31. kann bis zu 2 Monate dauern, 400 Tage reichen immer)
        if let next = (1...400).lazy.map({ DateText.addDays(start, $0) }).first(where: { t.repeats(on: $0) }) {
            ref.updateData(["date": next, "skip": t.skip.filter { $0 > next }, "updatedAt": now])
        } else {
            delete(t)   // es war der letzte
        }
    }

    /// Nur löschen, was nach heute kommt. Alles bis einschließlich heute bleibt.
    func deleteFuture(_ t: TaskItem) {
        guard let uid = currentUID else { return }
        guard let start = t.date else { return }          // ohne Datum gibt es keine Serie mehr
        guard t.hasStarted else { delete(t); return }     // liegt komplett in der Zukunft
        let today = DateText.today()
        var data: [String: Any] = ["updatedAt": Self.nowMs()]
        if t.occurrences(from: DateText.addDays(start, 1), to: today).isEmpty {
            data["repeat"] = ""                // nur dieser eine Eintrag bleibt → normaler Einzeleintrag
        } else {
            data["repeatUntil"] = today        // Termin-Serie: vergangene Termine bleiben im Kalender
        }
        Self.tasksRef(uid).document(t.id).updateData(data)
    }
}

/// Rückfrage „Nur diesen / Nur zukünftige / Ganze Serie“
struct SeriesDeleteAlert: ViewModifier {
    @Binding var task: TaskItem?
    let onThis: (TaskItem) -> Void
    let onFuture: (TaskItem) -> Void
    let onAll: (TaskItem) -> Void

    func body(content: Content) -> some View {
        content.alert("Wiederholung löschen?", isPresented: Binding(get: { task != nil }, set: { if !$0 { task = nil } }), presenting: task) { t in
            Button("Nur diesen löschen (\((t.occ ?? t.date).map(DateText.label) ?? ""))") { onThis(t) }
            if t.hasStarted && t.hasFuture {
                Button("Nur zukünftige löschen") { onFuture(t) }
                Button(t.isEvent ? "Ganze Serie löschen" : "Auch offenen Eintrag löschen", role: .destructive) { onAll(t) }
            } else {
                Button("Serie löschen", role: .destructive) { onAll(t) }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { t in
            Text(Self.message(t))
        }
    }

    static func message(_ t: TaskItem) -> String {
        if !t.isEvent {
            return t.hasStarted && t.hasFuture
                ? "Erledigte Einträge bleiben immer erhalten. Bei „Nur zukünftige“ bleibt auch der offene Eintrag (\(t.date.map(DateText.label) ?? "")) stehen."
                : "Erledigte Einträge bleiben erhalten."
        }
        if !t.hasStarted { return "Die Serie hat noch nicht begonnen, es gibt keine alten Termine." }
        if !t.hasFuture { return "Die Serie ist schon beendet. Damit verschwinden auch die vergangenen Termine." }
        return "Bei „Nur zukünftige“ bleiben alle Termine bis heute im Kalender. „Ganze Serie“ löscht auch die vergangenen."
    }
}
