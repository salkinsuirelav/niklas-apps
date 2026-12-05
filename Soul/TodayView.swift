// TodayView.swift – "Heute": Liste abarbeiten statt Zeiten planen (wie viewToday() in views.js)
//
// Aufbau von oben nach unten:
//   Kopf · Stunden heute / Woche · Projekt-Aufgaben · Sonstiges · Termine heute · Erledigt heute

import SwiftUI

struct TodayView: View {
    let store: TaskStore
    @AppStorage("weeklyGoal") private var weeklyGoal = 20
    @AppStorage("todayDur") private var newDuration = 60
    @AppStorage("todayProj") private var newProjectId = ""
    @AppStorage("hideOther") private var hideOther = false
    @AppStorage("hideDone") private var hideDone = false
    @State private var projectTitle = ""
    @State private var otherTitle = ""
    @State private var editing: TaskItem?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    PageHeader(title: "Heute", subtitle: "\(longDate) · \(store.doneToday.count) erledigt")
                    statsCard
                    if let live = liveOutsideList { TaskCard(store: store, task: live) { editing = live } }

                    sectionHead("Projekt-Aufgaben", count: store.todayProjectTasks.count)
                    if store.activeProjects.isEmpty {
                        Text("Noch kein Projekt. Leg eins in der Web-App an, dann landen hier deine Projekt-Aufgaben.")
                            .font(.callout).foregroundStyle(.secondary).card()
                    } else {
                        CaptureCard(placeholder: "Aufgabe für ein Projekt…", title: $projectTitle,
                                    duration: $newDuration, projects: store.activeProjects,
                                    projectId: selectedProjectBinding) { addProjectTask() }
                    }
                    ForEach(store.todayProjectTasks) { t in TaskCard(store: store, task: t) { editing = t } }

                    sectionHead("Sonstiges", count: store.todayOtherTasks.count) {
                        Button { hideOther.toggle() } label: { Image(systemName: hideOther ? "eye.slash" : "eye") }
                            .buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                    if !hideOther {
                        CaptureCard(placeholder: "Sonstiges: Einkaufen, Mails, Haushalt…", title: $otherTitle,
                                    duration: $newDuration, projects: [], projectId: .constant(nil)) {
                            store.addToday(title: otherTitle, projectId: nil, duration: newDuration)
                            otherTitle = ""
                        }
                        ForEach(store.todayOtherTasks) { t in TaskCard(store: store, task: t) { editing = t } }
                    }

                    if !store.appointmentsToday.isEmpty {
                        sectionHead("Termine heute", count: store.appointmentsToday.count)
                        VStack(spacing: 0) {
                            ForEach(store.appointmentsToday) { t in
                                HStack {
                                    Text(t.time ?? "").monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
                                    Text(t.title).strikethrough(t.isDone)
                                    Spacer()
                                }
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                                .onTapGesture { editing = t }
                            }
                        }
                        .card()
                    }

                    if !store.doneToday.isEmpty {
                        sectionHead("Erledigt heute", count: store.doneToday.count) {
                            Button { hideDone.toggle() } label: { Image(systemName: hideDone ? "eye.slash" : "eye") }
                                .buttonStyle(.plain).foregroundStyle(.secondary)
                        }
                        if !hideDone {
                            VStack(spacing: 0) {
                                ForEach(store.doneToday) { t in
                                    TaskRow(task: t) { store.toggleDone(t) }
                                        .padding(.vertical, 6)
                                        .opacity(0.6)
                                }
                            }
                            .card()
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .sheet(item: $editing) { t in
                TaskEditor(task: t, projects: store.activeProjects,
                           onSave: { store.update($0) }, onDelete: { store.delete(t) })
            }
        }
    }

    // MARK: Teile

    /// "2,2h heute   16h / 20h diese Woche" + Balken. TimelineView = jede Minute neu zeichnen (Timer läuft weiter).
    var statsCard: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            let t0 = DateText.today(), ws = TaskStore.weekStart(t0)
            let todayMs = store.tracked(from: t0, to: DateText.addDays(t0, 1))
            let weekMs = store.tracked(from: ws, to: DateText.addDays(ws, 7))
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 28) {
                    (Text(Fmt.hours(todayMs)).bold() + Text(" heute").foregroundColor(.secondary))
                    (Text(Fmt.hours(weekMs)).bold() + Text(" / \(weeklyGoal)h diese Woche").foregroundColor(.secondary))
                }
                .font(.title3)
                ProgressBar(value: weekMs / 3_600_000 / Double(max(1, weeklyGoal)))
            }
            .card()
        }
    }

    func sectionHead(_ title: String, count: Int) -> some View {
        sectionHead(title, count: count) { EmptyView() }
    }

    func sectionHead<Extra: View>(_ title: String, count: Int, @ViewBuilder extra: () -> Extra) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.title2.bold())
            Text("\(count)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(Theme.field, in: Capsule())
            Spacer()
            extra()
        }
        .padding(.top, 8)
    }

    /// Läuft ein Timer für etwas, das nicht in der Heute-Liste steht? Dann oben extra anzeigen.
    var liveOutsideList: TaskItem? {
        guard let r = store.running, let t = store.task(r.taskId) else { return nil }
        return store.todayList.contains { $0.id == t.id } ? nil : t
    }

    var selectedProjectBinding: Binding<String?> {
        Binding(
            get: { store.activeProjects.first { $0.id == newProjectId }?.id ?? store.activeProjects.first?.id },
            set: { newProjectId = $0 ?? "" }
        )
    }

    func addProjectTask() {
        store.addToday(title: projectTitle, projectId: selectedProjectBinding.wrappedValue, duration: newDuration)
        projectTitle = ""
    }

    var longDate: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.setLocalizedDateFormatFromTemplate("EEEE d MMMM")
        return f.string(from: Date())
    }
}

// MARK: - Eingabe-Karte: Textfeld + Dauer + (Projekt) + blauer Plus-Knopf

struct CaptureCard: View {
    let placeholder: String
    @Binding var title: String
    @Binding var duration: Int
    let projects: [Project]
    @Binding var projectId: String?
    let onAdd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField(placeholder, text: $title)
                .textFieldStyle(.plain)
                .font(.title3)
                .onSubmit(add)
            HStack(spacing: 10) {
                Picker("Dauer", selection: $duration) {
                    Text("30m").tag(30)
                    Text("1h").tag(60)
                    Text("1,5h").tag(90)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 200)
                .labelsHidden()

                if !projects.isEmpty {
                    Menu {
                        ForEach(projects) { p in
                            Button { projectId = p.id } label: { Label(p.name, systemImage: p.symbol) }
                        }
                    } label: {
                        HStack {
                            Text(projects.first { $0.id == projectId }?.name ?? "Projekt").lineLimit(1)
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.down").font(.caption)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Theme.field, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
                Button(action: add) {
                    Image(systemName: "plus")
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                        .frame(width: 46, height: 46)
                        .background(Theme.accent, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .card()
    }

    func add() {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        onAdd()
    }
}

// MARK: - Aufgaben-Karte: Farbbalken · Kreis · Titel + Chips · Zeit · ▶/■

struct TaskCard: View {
    let store: TaskStore
    let task: TaskItem
    let onOpen: () -> Void

    var body: some View {
        let p = store.project(task.projectId)
        let isLive = store.running?.taskId == task.id
        HStack(alignment: .center, spacing: 14) {
            RoundedRectangle(cornerRadius: 2).fill(p?.color ?? Color.secondary.opacity(0.4)).frame(width: 4)
            Button { store.toggleDone(task) } label: {
                Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(task.isDone ? Theme.accent : .secondary)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 6) {
                Text(task.title).font(.title3)
                HStack(spacing: 6) {
                    if let p { ProjectChip(project: p) }
                    if task.isOverdue, let when = task.whenText {
                        Text(when).font(.caption).foregroundStyle(.red)
                    }
                    if !task.repeatRule.isEmpty {
                        Image(systemName: "repeat").font(.caption)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Theme.field, in: Capsule())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 4)

            // Erfasste Zeit: läuft der Timer, jede Sekunde neu
            TimelineView(.periodic(from: .now, by: isLive ? 1 : 60)) { _ in
                let ms = store.tracked(task: task.id)
                Text(isLive ? Fmt.clock(ms) : Fmt.dur(ms))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(isLive ? Theme.accent : (ms > 0 ? .primary : .secondary))
            }
            Button { isLive ? store.stopTimer() : store.startTimer(task) } label: {
                Image(systemName: isLive ? "stop.fill" : "play")
                    .font(.title3)
                    .foregroundStyle(isLive ? .white : .secondary)
                    .frame(width: 38, height: 38)
                    .background(isLive ? Theme.accent : .clear, in: Circle())
            }
            .buttonStyle(.plain)
        }
        .fixedSize(horizontal: false, vertical: true)
        .card()
        .overlay {
            if isLive {
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).stroke(Theme.accent, lineWidth: 2)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .contextMenu {
            Button { store.toggleDone(task) } label: { Label("Erledigt", systemImage: "checkmark") }
            Button(role: .destructive) { store.delete(task) } label: { Label("Löschen", systemImage: "trash") }
        }
    }
}
