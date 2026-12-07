// EntryEditor.swift – einen Zeiteintrag (Timer/Gym) bearbeiten: Beginn, Ende, löschen
//
// Geöffnet aus dem Kalender (Eintrag antippen) und aus dem Aufgaben-Blatt (Zeiterfassung → Eintrag).
// Gym-Einträge aus Pulse sind ganz normale Einträge (users/<uid>/entries) und lassen sich genauso ändern.

import SwiftUI
import FirebaseFirestore
import FirebaseAuth

struct EntryEditor: View {
    let store: TaskStore
    let entry: TimeEntry
    @State private var start: Date
    @State private var end: Date
    @State private var running: Bool
    @Environment(\.dismiss) private var dismiss

    init(store: TaskStore, entry: TimeEntry) {
        self.store = store
        self.entry = entry
        _start = State(initialValue: Date(timeIntervalSince1970: entry.start / 1000))
        _end = State(initialValue: Date(timeIntervalSince1970: (entry.end ?? Clock.nowMs()) / 1000))
        _running = State(initialValue: entry.isRunning)
    }

    var title: String { store.task(entry.taskId)?.title ?? "Gelöschte Aufgabe" }
    var valid: Bool { running || end > start }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Aufgabe", value: title)
                    if let p = store.project(store.entryProject(entry)) {
                        LabeledContent("Projekt") { Label(p.name, systemImage: p.symbol).foregroundStyle(p.color) }
                    }
                }
                Section {
                    DatePicker("Beginn", selection: $start, displayedComponents: [.date, .hourAndMinute])
                    if running {
                        LabeledContent("Ende", value: "läuft noch")
                    } else {
                        DatePicker("Ende", selection: $end, displayedComponents: [.date, .hourAndMinute])
                    }
                    LabeledContent("Dauer", value: Fmt.dur(((running ? Date() : end).timeIntervalSince(start)) * 1000))
                } footer: {
                    if !valid { Text("Das Ende muss nach dem Beginn liegen.").foregroundStyle(.red) }
                }
                Section {
                    if running {
                        Button("Jetzt stoppen") { running = false; end = Date() }
                    }
                    Button("Eintrag löschen", role: .destructive) { store.deleteEntry(entry); dismiss() }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Zeiteintrag")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") { save(); dismiss() }.disabled(!valid)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 340)
        #endif
    }

    func save() {
        let s = (start.timeIntervalSince1970 * 1000).rounded()
        let e: Double? = running ? nil : (end.timeIntervalSince1970 * 1000).rounded()
        store.updateEntry(entry.id, start: s, end: e)
    }
}

extension TaskStore {
    /// Beginn/Ende eines Zeiteintrags ändern (end nil = läuft weiter)
    func updateEntry(_ id: String, start: Double, end: Double?) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        Firestore.firestore().collection("users").document(uid).collection("entries").document(id)
            .updateData(["start": start, "end": end ?? NSNull(), "updatedAt": Self.nowMs()])
    }

    /// Alle Einträge einer Aufgabe, neueste zuerst
    func taskEntries(_ id: String) -> [TimeEntry] {
        entries.filter { $0.taskId == id }.sorted { $0.start > $1.start }
    }
}

/// Eine Zeile „Mo., 7. Dez. · 18:10–20:03   1h 53m“ (antippen = bearbeiten)
struct EntryLine: View {
    let entry: TimeEntry
    var body: some View {
        let st = Date(timeIntervalSince1970: entry.start / 1000)
        let endText = entry.end.map { DateText.timeString(from: Date(timeIntervalSince1970: $0 / 1000)) } ?? "jetzt"
        HStack(spacing: 8) {
            Text(DateText.label(DateText.string(from: st)) + " · " + DateText.timeString(from: st) + "–" + endText)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(Fmt.dur(entry.ms())).monospacedDigit()
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
        }
        .font(.small)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}
