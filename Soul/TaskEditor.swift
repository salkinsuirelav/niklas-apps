// TaskEditor.swift – Fenster zum Anlegen und Bearbeiten
//
// Wir arbeiten auf einer KOPIE des Tasks (draft). Erst bei "Sichern" geht sie an den TaskStore.

import SwiftUI

struct TaskEditor: View {
    @State private var draft: TaskItem
    @State private var hasDate: Bool
    @State private var hasTime: Bool
    @State private var day: Date
    @State private var clock: Date
    var projects: [Project] = []
    let onSave: (TaskItem) -> Void
    var onDelete: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    init(task: TaskItem, projects: [Project] = [], onSave: @escaping (TaskItem) -> Void, onDelete: (() -> Void)? = nil) {
        _draft = State(initialValue: task)
        _hasDate = State(initialValue: task.date != nil)
        _hasTime = State(initialValue: task.time != nil)
        _day = State(initialValue: task.date.flatMap(DateText.date(from:)) ?? Date())
        // Ohne Uhrzeit: nächste volle Stunde vorschlagen
        let nextHour = DateText.calendar.nextDate(after: Date(), matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? Date()
        _clock = State(initialValue: task.time.flatMap(DateText.time(from:)) ?? nextHour)
        self.projects = projects
        self.onSave = onSave
        self.onDelete = onDelete
    }

    var isNew: Bool { draft.id.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Was ist zu tun?", text: $draft.title)
                    TextField("Notizen", text: $draft.notes, axis: .vertical)
                        .lineLimit(1...6)
                }
                if !projects.isEmpty {
                    Section {
                        Picker("Projekt", selection: $draft.projectId) {
                            Text("Ohne Projekt (Sonstiges)").tag(String?.none)
                            ForEach(projects) { p in
                                Label(p.name, systemImage: p.symbol).tag(String?.some(p.id))
                            }
                        }
                    }
                }
                Section {
                    Toggle("Datum", isOn: $hasDate.animation())
                    if hasDate {
                        DatePicker("Tag", selection: $day, displayedComponents: .date)
                        Toggle("Uhrzeit", isOn: $hasTime.animation())
                        if hasTime {
                            DatePicker("Uhrzeit", selection: $clock, displayedComponents: .hourAndMinute)
                        }
                        Picker("Wiederholen", selection: $draft.repeatRule) {
                            ForEach(RepeatRule.options) { Text($0.label).tag($0.id) }
                            // Eigene Wochentage aus der PWA anzeigen, auch wenn wir sie hier (noch) nicht einstellen
                            if RepeatRule.days(draft.repeatRule) != nil {
                                Text("Eigene Tage").tag(draft.repeatRule)
                            }
                        }
                    }
                }
                if let onDelete, !isNew {
                    Section {
                        Button("Löschen", role: .destructive) { onDelete(); dismiss() }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isNew ? "Neuer Task" : "Bearbeiten")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") { save() }
                        .disabled(draft.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 380)
        #endif
    }

    func save() {
        var t = draft
        t.date = hasDate ? DateText.string(from: day) : nil
        t.time = hasDate && hasTime ? DateText.timeString(from: clock) : nil
        if !hasDate { t.repeatRule = "" }   // Wiederholung braucht ein Datum
        onSave(t)
        dismiss()
    }
}
