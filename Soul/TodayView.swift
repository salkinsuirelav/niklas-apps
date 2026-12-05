// TodayView.swift – "Heute": Liste abarbeiten statt Zeiten planen (wie viewToday() in views.js)
//
// Aufbau von oben nach unten:
//   Kopf (+ Zahnrad) · Stunden heute / Woche · Projekt-Aufgaben · Sonstiges · Termine heute ·
//   Erledigt heute · Ohne Datum
// Karten lassen sich lange drücken und ziehen: auf eine andere Karte fallen lassen = davor einsortieren.

import SwiftUI

struct TodayView: View {
    let store: TaskStore
    @AppStorage("weeklyGoal") private var weeklyGoal = 20
    @AppStorage("todayDur") private var newDuration = 60
    @AppStorage("todayProj") private var newProjectId = ""
    @AppStorage("hideOther") private var hideOther = false
    @AppStorage("hideApps") private var hideApps = false
    @AppStorage("hideDone") private var hideDone = false
    @State private var projectTitle = ""
    @State private var otherTitle = ""
    @State private var editing: TaskItem?
    @State private var creating: TaskItem?
    @State private var focusing: TaskItem?
    @State private var showSettings = false
    @State private var showPull = false

    var body: some View {
        MaybeStack {
            content
                .background(Theme.background)
                .hideBarUnlessPushed()
                .sheet(item: $editing) { t in
                    TaskEditor(store: store, task: t, projects: store.activeProjects,
                               onSave: { store.update($0) }, onDelete: { store.delete(t) })
                }
                .sheet(item: $creating) { t in
                    TaskEditor(store: store, task: t, projects: store.activeProjects) { new in store.add(new) }
                }
                .sheet(isPresented: $showSettings) {
                    NavigationStack {
                        SettingsView(store: store)
                            .toolbar { Button("Fertig") { showSettings = false } }
                    }
                    #if os(macOS)
                    .frame(minWidth: 460, minHeight: 520)
                    #endif
                }
                #if os(iOS)
                .fullScreenCover(item: $focusing) { t in focusCover(t) }
                #else
                .sheet(item: $focusing) { t in focusCover(t).frame(minWidth: 480, minHeight: 420) }
                #endif
        }
    }

    // Abstände – überall gleich:
    //   Gap.section (20) zwischen Blöcken (Kopf, Stunden-Karte, jeder Abschnitt)
    //   Gap.head    (10) von der Überschrift zum ersten Element
    //   Gap.item     (8) zwischen Karten
    @ViewBuilder var content: some View {
        #if os(macOS)
        // Mac wie die PWA am Desktop (.today-grid): Liste links, „Kalender heute“ rechts (300 pt).
        // Der Kopf bleibt stehen, beide Spalten scrollen für sich.
        VStack(alignment: .leading, spacing: Gap.section) {
            header.page()
            HStack(alignment: .top, spacing: 24) {
                ScrollView {
                    mainColumn.padding(.leading, Gap.page).padding(.bottom, 40)
                }
                VStack(alignment: .leading, spacing: Gap.head) {
                    Text("Kalender heute").font(.sectionTitle)
                    CalendarGrid(store: store, days: [DateText.today()], onOpen: { editing = $0 }, onCreate: { creating = $0 })
                }
                .frame(width: 300)
                .padding(.trailing, Gap.page)
                .padding(.bottom, 16)
            }
        }
        #else
        ScrollView {
            VStack(alignment: .leading, spacing: Gap.section) {
                header
                mainColumn
            }
            .page()
            .padding(.bottom, 40)
        }
        #endif
    }

    var header: some View {
        PageHeader(title: "Heute", subtitle: "\(longDate) · \(store.doneToday.count) erledigt") {
            Button { showSettings = true } label: {
                Image(systemName: "gearshape").font(.system(size: 17)).foregroundStyle(.secondary)
                    .frame(width: 36, height: 36)
                    .background(Theme.card, in: Circle())
                    .shadow(color: .black.opacity(0.06), radius: 4, y: 1)
            }
            .buttonStyle(.plain)
        }
    }

    /// Stunden-Karte + alle Abschnitte
    var mainColumn: some View {
        VStack(alignment: .leading, spacing: Gap.section) {
            statsCard
            if let live = liveOutsideList { card(live) }

            section("Projekt-Aufgaben", count: store.todayProjectTasks.count) {
                if store.activeProjects.isEmpty {
                    Text("Noch kein Projekt. Leg eins unter Mehr → Projekte an, dann landen hier deine Projekt-Aufgaben.")
                        .font(.small).foregroundStyle(.secondary).card()
                } else {
                    CaptureCard(placeholder: "Aufgabe für ein Projekt…", title: $projectTitle,
                                duration: $newDuration, projects: store.activeProjects,
                                projectId: selectedProjectBinding) { addProjectTask() }
                }
                ForEach(store.todayProjectTasks) { t in card(t) }
            }

            section("Sonstiges", count: store.todayOtherTasks.count, extra: { eye($hideOther) }) {
                if hideOther {
                    Text(store.todayOtherTasks.isEmpty ? "Ausgeblendet" : "\(store.todayOtherTasks.count) ausgeblendet")
                        .font(.small).foregroundStyle(.secondary)
                } else {
                    CaptureCard(placeholder: "Sonstiges: Einkaufen, Mails, Haushalt…", title: $otherTitle,
                                duration: $newDuration, projects: [], projectId: .constant(nil)) {
                        store.addToday(title: otherTitle, projectId: nil, duration: newDuration)
                        otherTitle = ""
                    }
                    ForEach(store.todayOtherTasks) { t in card(t) }
                }
            }

            if !store.appointmentsToday.isEmpty {
                section("Termine heute", count: store.appointmentsToday.count, extra: { eye($hideApps) }) {
                    if !hideApps { appointments }
                }
            }

            if !store.doneToday.isEmpty {
                section("Erledigt heute", count: store.doneToday.count, extra: { eye($hideDone) }) {
                    if !hideDone { doneList }
                }
            }

            let undated = store.inbox.sorted(by: Prio.byPrio)
            if !undated.isEmpty { pullSection(undated) }
        }
    }

    // MARK: Teile

    func card(_ t: TaskItem) -> some View {
        TaskCard(store: store, task: t, onOpen: { editing = t }, onFocus: { focusing = t })
            .draggable(t.id)
            .dropDestination(for: String.self) { ids, _ in
                guard let id = ids.first, id != t.id else { return false }
                store.reorderToday(id, before: t.id)
                return true
            }
    }

    func focusCover(_ t: TaskItem) -> some View {
        NavigationStack {
            FocusView(store: store, taskId: t.id)
                .toolbar { Button("Schließen", systemImage: "xmark") { focusing = nil } }
        }
    }

    /// "2,2h heute   16h / 20h diese Woche" + Balken (wie .daystats). Läuft der Timer, alle 30 s neu.
    var statsCard: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            let t0 = DateText.today(), ws = TaskStore.weekStart(t0)
            let todayMs = store.tracked(from: t0, to: DateText.addDays(t0, 1))
            let weekMs = store.tracked(from: ws, to: DateText.addDays(ws, 7))
            #if os(macOS)
            // Desktop wie .daystats: alles in einer Zeile, Balken füllt den Rest
            HStack(spacing: 22) {
                (Text(Fmt.hours(todayMs)).font(.system(size: 16, weight: .semibold)).monospacedDigit() + Text(" heute").foregroundColor(.secondary))
                (Text(Fmt.hours(weekMs)).font(.system(size: 16, weight: .semibold)).monospacedDigit() + Text(" / \(weeklyGoal)h diese Woche").foregroundColor(.secondary))
                ProgressBar(value: weekMs / 3_600_000 / Double(max(1, weeklyGoal)))
            }
            .font(.body15)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            #else
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 22) {
                    (Text(Fmt.hours(todayMs)).font(.statValue).monospacedDigit() + Text(" heute").foregroundColor(.secondary))
                    (Text(Fmt.hours(weekMs)).font(.statValue).monospacedDigit() + Text(" / \(weeklyGoal)h diese Woche").foregroundColor(.secondary))
                }
                .font(.body15)
                ProgressBar(value: weekMs / 3_600_000 / Double(max(1, weeklyGoal)))
            }
            .card()
            #endif
        }
    }

    var appointments: some View {
        VStack(spacing: 0) {
            ForEach(Array(store.appointmentsToday.enumerated()), id: \.element.id) { i, t in
                if i > 0 { Divider() }
                HStack(spacing: 10) {
                    Text(t.time ?? "").font(.small.monospacedDigit()).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
                    Text(t.title).font(.body15).strikethrough(t.isDone).foregroundStyle(t.isDone ? .secondary : .primary)
                    Spacer()
                    if !t.isDone { PlayButton(store: store, task: t) }
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
                .onTapGesture { editing = t }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 4)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    var doneList: some View {
        VStack(spacing: 0) {
            ForEach(Array(store.doneToday.enumerated()), id: \.element.id) { i, t in
                if i > 0 { Divider() }
                HStack(spacing: 10) {
                    CheckButton(done: true) { store.toggleDone(t) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t.title).font(.body15).strikethrough().foregroundStyle(.secondary)
                        if let p = store.project(t.projectId) { ProjectChip(project: p) }
                    }
                    Spacer()
                    Text(doneInfo(t)).font(.meta.monospacedDigit()).foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
                .onTapGesture { editing = t }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 4)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    /// "45m · 14:20" – erfasste Zeit + wann erledigt
    func doneInfo(_ t: TaskItem) -> String {
        let ms = store.tracked(task: t.id)
        var parts: [String] = []
        if ms > 0 { parts.append(Fmt.dur(ms)) }
        if let d = t.doneAt { parts.append(DateText.timeString(from: Date(timeIntervalSince1970: d / 1000))) }
        return parts.joined(separator: " · ")
    }

    /// "Ohne Datum": aufklappbar, mit "+ Heute" (wie details.pull)
    func pullSection(_ items: [TaskItem]) -> some View {
        VStack(alignment: .leading, spacing: Gap.head) {
            Button { withAnimation { showPull.toggle() } } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                        .rotationEffect(.degrees(showPull ? 90 : 0)).foregroundStyle(.secondary)
                    Text("Ohne Datum").font(.sectionTitle)
                    CountBadge(count: items.count)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showPull {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, t in
                        if i > 0 { Divider() }
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(t.title).font(.body15)
                                TaskChips(store: store, task: t, showWhen: false)
                            }
                            Spacer()
                            Button { store.pullToday(t) } label: {
                                Label("Heute", systemImage: "plus").font(.small)
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Theme.field, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                        .onTapGesture { editing = t }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 4)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            }
        }
    }

    func eye(_ hidden: Binding<Bool>) -> some View {
        Button { hidden.wrappedValue.toggle() } label: {
            Image(systemName: hidden.wrappedValue ? "eye.slash" : "eye").font(.system(size: 15))
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(.secondary)
        .padding(.vertical, -6)          // größere Tippfläche, ohne die Zeile höher zu machen
    }

    /// Abschnitt: Überschrift + Inhalt, mit festen Abständen (siehe Gap)
    func section<Extra: View, Content: View>(_ title: String, count: Int,
                                             @ViewBuilder extra: () -> Extra = { EmptyView() },
                                             @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Gap.head) {
            sectionHead(title, count: count, extra: extra)
            VStack(alignment: .leading, spacing: Gap.item) { content() }
        }
    }

    func sectionHead<Extra: View>(_ title: String, count: Int, @ViewBuilder extra: () -> Extra) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.sectionTitle)
            CountBadge(count: count)
            Spacer()
            extra()
        }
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

    static let longDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.setLocalizedDateFormatFromTemplate("EEEE d MMMM")
        return f
    }()
    var longDate: String { Self.longDateFormatter.string(from: Date()) }
}

// MARK: - Kleine Bausteine (auch in anderen Ansichten nutzbar)

/// Grauer Zähler neben Überschriften
struct CountBadge: View {
    let count: Int
    var body: some View {
        Text("\(count)").font(.meta.monospacedDigit()).foregroundStyle(.secondary)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Theme.field, in: Capsule())
    }
}

/// Runder Haken zum Abhaken
struct CheckButton: View {
    let done: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(done ? Theme.accent : .secondary)
        }
        .buttonStyle(.plain)
    }
}

/// ▶ / ■ für den Timer
struct PlayButton: View {
    let store: TaskStore
    let task: TaskItem
    var body: some View {
        let isLive = store.running?.taskId == task.id
        Button { isLive ? store.stopTimer() : store.startTimer(task) } label: {
            Image(systemName: isLive ? "stop.fill" : "play")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isLive ? .white : .secondary)
                .frame(width: 30, height: 30)
                .background(isLive ? Theme.accent : .clear, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

/// Priorität als farbiger Chip (wie .chip.p-frog/high/medium/low)
struct PrioChip: View {
    let priority: String
    var body: some View {
        if let s = Self.style[priority] {
            Text(s.0).font(.meta.weight(.medium)).foregroundStyle(s.1)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(s.1.opacity(0.14), in: Capsule())
        }
    }
    static let style: [String: (String, Color)] = [
        "frog": ("🐸 Frosch", Color(light: "#2c7a3f", dark: "#7fd08f")), "high": ("Hoch", Color(light: "#c2362f", dark: "#f08a83")),
        "medium": ("Mittel", Color(light: "#a8650a", dark: "#e6b15c")), "low": ("Niedrig", Color(light: "#2e6cb5", dark: "#8ab8ee")),
    ]
}

/// Projekt · Priorität · (überfällig) · Wiederholung
struct TaskChips: View {
    let store: TaskStore
    let task: TaskItem
    var showWhen = true
    var body: some View {
        HStack(spacing: 5) {
            if let p = store.project(task.projectId) { ProjectChip(project: p) }
            PrioChip(priority: task.priority)
            if let when = task.whenText, showWhen || task.isOverdue {
                Text(when).font(.meta.monospacedDigit()).foregroundStyle(task.isOverdue ? .red : .secondary)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background((task.isOverdue ? Color.red.opacity(0.1) : Theme.field), in: Capsule())
            }
            if !task.repeatRule.isEmpty {
                Image(systemName: "repeat").font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(Theme.field, in: Capsule())
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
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
        #if os(macOS)
        // Desktop wie die PWA (.capture.tcap): eine Zeile, Eingabe links, Dauer + Projekt rechts – beide 32 hoch
        HStack(spacing: 8) {
            TextField(placeholder + " Enter", text: $title)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .onSubmit(add)
            MiniSeg(options: [(30, "30m"), (60, "1h"), (90, "1,5h")], selection: $duration)
                .help("Geschätzte Dauer der neuen Aufgabe")
            if !projects.isEmpty {
                Menu {
                    ForEach(projects) { p in
                        Button { projectId = p.id } label: { Label(p.name, systemImage: p.symbol) }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text(projects.first { $0.id == projectId }?.name ?? "Projekt").lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    .font(.system(size: 13, weight: .medium))
                    .padding(.leading, 14).padding(.trailing, 11)
                    .frame(height: 32)
                    .frame(maxWidth: 190)
                    .background(Theme.field, in: Capsule())
                    .contentShape(Capsule())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
        .padding(.leading, 16).padding(.trailing, 4).padding(.vertical, 4)
        .background(Theme.card, in: Capsule())
        .shadow(color: .black.opacity(0.04), radius: 1, y: 1)
        #else
        VStack(alignment: .leading, spacing: 10) {
            TextField(placeholder, text: $title)
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .onSubmit(add)
            HStack(spacing: 8) {
                Picker("Dauer", selection: $duration) {
                    Text("30m").tag(30)
                    Text("1h").tag(60)
                    Text("1,5h").tag(90)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 150)
                .labelsHidden()
                .controlSize(.small)

                if !projects.isEmpty {
                    Menu {
                        ForEach(projects) { p in
                            Button { projectId = p.id } label: { Label(p.name, systemImage: p.symbol) }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(projects.first { $0.id == projectId }?.name ?? "Projekt").lineLimit(1)
                            Spacer(minLength: 2)
                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                        }
                        .font(.small)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Theme.field, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: 150)
                }
                Spacer(minLength: 0)
                Button(action: add) {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Theme.accent.opacity(isEmpty ? 0.45 : 1), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(isEmpty)
            }
        }
        .card()
        #endif
    }

    var isEmpty: Bool { title.trimmingCharacters(in: .whitespaces).isEmpty }

    func add() {
        guard !isEmpty else { return }
        onAdd()
    }
}

// MARK: - Aufgaben-Karte: Farbbalken · Kreis · Titel + Chips · Zeit · ▶/■ · Griff

struct TaskCard: View {
    let store: TaskStore
    let task: TaskItem
    let onOpen: () -> Void
    var onFocus: (() -> Void)? = nil

    var body: some View {
        let p = store.project(task.projectId)
        let isLive = store.running?.taskId == task.id
        HStack(alignment: .center, spacing: 10) {
            RoundedRectangle(cornerRadius: 1.5).fill(p?.color ?? Color.secondary.opacity(0.35)).frame(width: 3)
            CheckButton(done: task.isDone) { store.toggleDone(task) }

            VStack(alignment: .leading, spacing: 4) {
                Text(task.title).font(.taskTitle).lineLimit(3)
                HStack(spacing: 5) {
                    TaskChips(store: store, task: task, showWhen: false)
                    if isLive, let onFocus {
                        Button("Fokus", action: onFocus).font(.meta.weight(.medium)).foregroundStyle(Theme.accent)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .overlay(Capsule().stroke(Theme.accent, lineWidth: 1))
                            .buttonStyle(.plain)
                    }
                }
            }
            Spacer(minLength: 4)

            // Erfasste Zeit: nur bei laufendem Timer jede Sekunde neu, sonst einfacher Text
            if isLive {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(Fmt.clock(store.tracked(task: task.id)))
                        .font(.small.monospacedDigit().weight(.semibold))
                }
            } else {
                let ms = store.tracked(task: task.id)
                Text(Fmt.dur(ms))
                    .font(.small.monospacedDigit())
                    .foregroundStyle(ms > 0 ? Color.secondary : Color.secondary.opacity(0.5))
            }
            PlayButton(store: store, task: task)
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.tertiary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 12).padding(.leading, 12).padding(.trailing, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 6, y: 1)
        .overlay {
            if isLive {
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).stroke(p?.color ?? Theme.accent, lineWidth: 1.5)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .contextMenu {
            Button { store.toggleDone(task) } label: { Label("Erledigt", systemImage: "checkmark") }
            if let onFocus { Button(action: onFocus) { Label("Fokus", systemImage: "scope") } }
            Button(role: .destructive) { store.delete(task) } label: { Label("Löschen", systemImage: "trash") }
        }
    }
}
