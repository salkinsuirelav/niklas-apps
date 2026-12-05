// TaskListView.swift – die Hauptansicht
//
// iPhone: Tabs unten (Heute / Demnächst / Eingang), wie die Leiste in der PWA.
// Mac:    dieselben Tabs oben – SwiftUI passt das automatisch an.

import SwiftUI

struct TaskListView: View {
    let store: TaskStore

    var body: some View {
        TabView {
            Tab("Heute", systemImage: "sun.max") {
                TaskSection(store: store, title: "Heute", tasks: store.today,
                            empty: "Nichts mehr für heute 🎉", newDate: DateText.today())
            }
            .badge(store.today.count)
            Tab("Demnächst", systemImage: "calendar") {
                TaskSection(store: store, title: "Demnächst", tasks: store.upcoming,
                            empty: "Nichts geplant", newDate: DateText.addDays(DateText.today(), 1))
            }
            Tab("Eingang", systemImage: "tray") {
                TaskSection(store: store, title: "Eingang", tasks: store.inbox,
                            empty: "Eingang leer", newDate: nil)
            }
        }
    }
}

/// Eine Liste mit Titel, Neu-Button und Bearbeiten-Fenster. Wird für alle drei Tabs benutzt.
struct TaskSection: View {
    let store: TaskStore
    let title: String
    let tasks: [TaskItem]
    let empty: String
    let newDate: String?          // Datum, das ein neuer Task in diesem Tab bekommt
    @State private var editing: TaskItem?
    @State private var showNew = false

    var body: some View {
        NavigationStack {
            List {
                if let error = store.error {
                    Text(error).foregroundStyle(.red)
                }
                ForEach(tasks) { task in
                    TaskRow(task: task) { store.toggleDone(task) }
                        .contentShape(Rectangle())
                        .onTapGesture { editing = task }
                        // Nach rechts wischen = erledigt (wie in Erinnerungen/Things)
                        .swipeActions(edge: .leading) {
                            Button { store.toggleDone(task) } label: { Label("Erledigt", systemImage: "checkmark") }
                                .tint(.green)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { store.delete(task) } label: { Label("Löschen", systemImage: "trash") }
                        }
                }
            }
            .overlay {
                if store.isLoading && store.tasks.isEmpty {
                    ProgressView()
                } else if tasks.isEmpty {
                    ContentUnavailableView(empty, systemImage: "checkmark.circle")
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showNew = true } label: { Label("Neu", systemImage: "plus") }
                        .keyboardShortcut("n", modifiers: .command)   // Mac: ⌘N
                }
                ToolbarItem(placement: .secondaryAction) {
                    Menu {
                        Label("\(store.plannedCount) Erinnerungen geplant", systemImage: "bell.badge")
                        Button("Abmelden", role: .destructive) { store.logout() }
                    } label: { Label("Mehr", systemImage: "ellipsis.circle") }
                }
            }
            .sheet(isPresented: $showNew) {
                TaskEditor(task: TaskItem(id: "", title: "", date: newDate)) { new in
                    store.add(title: new.title, date: new.date, time: new.time, repeatRule: new.repeatRule)
                }
            }
            .sheet(item: $editing) { task in
                TaskEditor(task: task, onSave: { store.update($0) }, onDelete: { store.delete(task) })
            }
        }
    }
}

/// Eine Zeile: Kreis zum Abhaken, Titel, darunter Datum/Uhrzeit
struct TaskRow: View {
    let task: TaskItem
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onToggle) {
                Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(task.isDone ? .green : .secondary)
            }
            .buttonStyle(.plain)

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
