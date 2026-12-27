// SeriesDelete.swift – Wiederholende Einträge löschen, ohne die alten zu verlieren
//
// Aufgaben: Erledigte Einträge sind eigene Dokumente und bleiben immer. Offen ist nur der aktuelle Eintrag.
// Termine:  Die ganze Serie ist EIN Dokument (Datum = erster Termin). „Nur zukünftige“ setzt deshalb
//           ein Enddatum (repeatUntil), statt das Dokument zu löschen.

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

/// Rückfrage „Nur zukünftige / Ganze Serie“
struct SeriesDeleteAlert: ViewModifier {
    @Binding var task: TaskItem?
    let onFuture: (TaskItem) -> Void
    let onAll: (TaskItem) -> Void

    func body(content: Content) -> some View {
        content.alert("Wiederholung löschen?", isPresented: Binding(get: { task != nil }, set: { if !$0 { task = nil } }), presenting: task) { t in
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
