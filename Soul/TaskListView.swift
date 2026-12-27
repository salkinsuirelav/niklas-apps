// TaskListView.swift – einfache Listen (Eingang, Demnächst) + die Zeile TaskRow

import SwiftUI

/// Liste mit Abhaken, Wischen und Bearbeiten – für "Eingang" und "Demnächst" unter "Mehr"
struct SimpleTaskList: View {
    let store: TaskStore
    let title: String
    let tasks: [TaskItem]
    let empty: String
    var newDate: String? = nil
    @State private var editing: TaskItem?
    @State private var showNew = false

    var body: some View {
        List {
            ForEach(tasks) { task in
                TaskRow(task: task) { store.toggleDone(task) }
                    .contentShape(Rectangle())
                    .onTapGesture { editing = task }
                    .swipeActions(edge: .leading) {
                        if !task.isEvent {
                            Button { store.toggleDone(task) } label: { Label("Erledigt", systemImage: "checkmark") }
                                .tint(.green)
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        // Serien fragen erst nach → ohne destructive, sonst verschwindet die Zeile schon vor der Antwort
                        Button(role: task.isOpenSeries ? nil : .destructive) { store.requestDelete(task) } label: { Label("Löschen", systemImage: "trash") }
                            .tint(.red)
                    }
            }
        }
        .overlay { if tasks.isEmpty { ContentUnavailableView(empty, systemImage: "checkmark.circle") } }
        .navigationTitle(title)
        .toolbar {
            Button { showNew = true } label: { Label("Neu", systemImage: "plus") }
        }
        .sheet(isPresented: $showNew) {
            TaskEditor(store: store, task: TaskItem(id: "", title: "", date: newDate), projects: store.activeProjects) { new in
                store.add(new)
            }
        }
        .sheet(item: $editing) { task in
            TaskEditor(store: store, task: task, projects: store.activeProjects, onSave: { store.update($0) }, onDelete: { store.delete(task) })
        }
    }
}

/// Eine Zeile: Kreis zum Abhaken, Titel, darunter Datum/Uhrzeit
struct TaskRow: View {
    let task: TaskItem
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            if task.isEvent {
                EventMark()
            } else {
                Button(action: onToggle) {
                    Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20, weight: .light))
                        .foregroundStyle(task.isDone ? .green : .secondary)
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .strikethrough(task.isDone)
                HStack(spacing: 6) {
                    if let when = task.whenText {
                        Text(when).foregroundStyle(task.isOverdue ? .red : .secondary)
                    }
                    if !task.repeatRule.isEmpty {
                        Image(systemName: "repeat").foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }
}
