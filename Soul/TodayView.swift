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
    @AppStorage("todayProj") private var newProjectId = ""
    @AppStorage("hideOther") private var hideOther = false
    @AppStorage("hideApps") private var hideApps = false
    @AppStorage("hideDone") private var hideDone = false
    @State private var projectTitle = ""
    @State private var otherTitle = ""
    @State private var editing: TaskItem?
    @State private var creating: TaskItem?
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
        }
    }

    // Abstände – überall gleich:
    //   Gap.section (20) zwischen Blöcken (Kopf, Stunden-Karte, jeder Abschnitt)
    //   Gap.head    (10) von der Überschrift zum ersten Element
    //   Gap.item     (8) zwischen Karten
    @ViewBuilder var content: some View {
        #if os(macOS)
        // Mac wie die PWA am Desktop (.today-grid): Liste links, Kalender von heute rechts (400 pt, ohne Überschrift).
        // Der Kopf bleibt stehen, beide Spalten scrollen für sich.
        VStack(alignment: .leading, spacing: Gap.section) {
            header.page()
            HStack(alignment: .top, spacing: 24) {
                ScrollView {
                    mainColumn.padding(.leading, Gap.page).padding(.bottom, 40)
                }
                CalendarGrid(store: store, days: [DateText.today()], onOpen: { editing = $0 }, onCreate: { creating = $0 })
                .frame(width: 400)
                .padding(.trailing, Gap.page)
                .padding(.bottom, 16)
            }
        }
        #else
        // iPhone wie Things: keine Eingabefelder, neue Aufgabe über das + unten rechts.
        // Ohne Projekt landet sie automatisch unter „Sonstiges“, mit Projekt unter „Projekt-Aufgaben“.
        // Eine echte List (statt ScrollView): Umsortieren mit dem System-Ziehen (flüssig) und Wischen.
        List {
            row(header, top: 0)
            row(RoutinesBlock(store: store), top: Gap.section)   // fällige Routinen oben, getrennt von den Aufgaben
            row(statsCard, top: Gap.section)
            ForEach(liveOutsideList) { t in row(card(t), top: Gap.item) }

            row(sectionHead("Projekt-Aufgaben", count: store.todayProjectTasks.count) { EmptyView() }, top: Gap.section)
            if store.activeProjects.isEmpty {
                row(Text("Noch kein Projekt. Leg eins unter Mehr → Projekte an, dann landen hier deine Projekt-Aufgaben.")
                    .font(.small).foregroundStyle(.secondary).card(), top: Gap.head)
            }
            ForEach(Array(store.todayProjectTasks.enumerated()), id: \.element.id) { i, t in
                row(card(t), top: i == 0 ? Gap.head : Gap.item)
            }
            .onMove { move($0, to: $1, in: store.todayProjectTasks) }

            row(sectionHead("Sonstiges", count: store.todayOtherTasks.count) { eye($hideOther) }, top: Gap.section)
            if hideOther {
                row(Text(store.todayOtherTasks.isEmpty ? "Ausgeblendet" : "\(store.todayOtherTasks.count) ausgeblendet")
                    .font(.small).foregroundStyle(.secondary), top: Gap.head)
            } else {
                ForEach(Array(store.todayOtherTasks.enumerated()), id: \.element.id) { i, t in
                    row(card(t), top: i == 0 ? Gap.head : Gap.item)
                }
                .onMove { move($0, to: $1, in: store.todayOtherTasks) }
            }

            if !store.appointmentsToday.isEmpty {
                row(sectionHead("Termine heute", count: store.appointmentsToday.count) { eye($hideApps) }, top: Gap.section)
                if !hideApps { row(appointments, top: Gap.head) }
            }
            if !store.doneToday.isEmpty {
                row(sectionHead("Erledigt heute", count: store.doneToday.count) { eye($hideDone) }, top: Gap.section)
                if !hideDone { row(doneList, top: Gap.head) }
            }
            let undated = store.inbox.sorted(by: Prio.byPrio)
            if !undated.isEmpty { row(pullSection(undated), top: Gap.section) }
            Color.clear.frame(height: 100).listRowBackground(Color.clear).listRowSeparator(.hidden)   // Platz für das +
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 0)
        .overlay(alignment: .bottomTrailing) { addButton }
        #endif
    }

    #if os(iOS)
    /// Eine Zeile der Liste: ohne Trennlinie, ohne Hintergrund, Abstand wie vorher in der ScrollView
    func row<V: View>(_ v: V, top: CGFloat) -> some View {
        v.listRowInsets(EdgeInsets(top: top, leading: Gap.page, bottom: 0, trailing: Gap.page))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    /// Systemziehen in einem Abschnitt → in die gemeinsame Heute-Reihenfolge übersetzen
    func move(_ from: IndexSet, to dest: Int, in list: [TaskItem]) {
        guard let i = from.first, list.indices.contains(i) else { return }
        let before = dest < list.count ? list[dest].id : nil
        guard before != list[i].id else { return }
        store.reorderToday(list[i].id, before: before)
    }
    #endif

    #if os(iOS)
    var addButton: some View {
        Button { creating = TaskItem(id: "", title: "", date: DateText.today()) } label: {
            Image(systemName: "plus")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(Theme.accent, in: Circle())
                .shadow(color: Theme.accent.opacity(0.35), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Neue Aufgabe")
        .padding(.trailing, 20)
        // Laufende Timer-Streifen liegen auch unten rechts → + entsprechend höher
        .padding(.bottom, 20 + CGFloat(store.runningAll.count) * 50)
        .animation(.snappy(duration: 0.2), value: store.runningAll.count)
    }
    #endif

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
            RoutinesBlock(store: store)      // fällige Routinen oben, getrennt von den Aufgaben
            statsCard
            ForEach(liveOutsideList) { live in card(live) }

            section("Projekt-Aufgaben", count: store.todayProjectTasks.count) {
                if store.activeProjects.isEmpty {
                    Text("Noch kein Projekt. Leg eins unter Mehr → Projekte an, dann landen hier deine Projekt-Aufgaben.")
                        .font(.small).foregroundStyle(.secondary).card()
                } else {
                    #if os(macOS)
                    CaptureCard(placeholder: "Projekt Aufgabe anlegen…", title: $projectTitle,
                                projects: store.activeProjects,
                                projectId: selectedProjectBinding) { addProjectTask() }
                    #endif
                }
                ForEach(store.todayProjectTasks) { t in card(t) }
            }

            section("Sonstiges", count: store.todayOtherTasks.count, extra: { eye($hideOther) }) {
                if hideOther {
                    Text(store.todayOtherTasks.isEmpty ? "Ausgeblendet" : "\(store.todayOtherTasks.count) ausgeblendet")
                        .font(.small).foregroundStyle(.secondary)
                } else {
                    #if os(macOS)
                    CaptureCard(placeholder: "Sonstige Aufgabe anlegen…", title: $otherTitle,
                                projects: [], projectId: .constant(nil)) {
                        store.addToday(title: otherTitle, projectId: nil, duration: 60)
                        otherTitle = ""
                    }
                    #endif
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
        #if os(macOS)
        TaskCard(store: store, task: t, onOpen: { editing = t }, onFocus: { store.focusTaskId = t.id })
            .draggable(t.id)
            .dropDestination(for: String.self) { ids, _ in
                guard let id = ids.first, id != t.id else { return false }
                store.reorderToday(id, before: t.id)
                return true
            }
        #else
        // Nach links wischen = erledigt, nach rechts wischen = an Claude geben (ganz durchwischen reicht)
        TaskCard(store: store, task: t, onOpen: { editing = t }, onFocus: { store.focusTaskId = t.id })
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                if !t.isEvent {
                    Button { store.toggleDone(t) } label: { Label("Erledigt", systemImage: "checkmark") }
                        .tint(.green)
                }
            }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if !store.aiBusy.contains(t.id) {
                    Button { store.sendToClaude(t) } label: { Label("Claude", systemImage: "sparkles") }
                        .tint(Theme.claude)
                }
            }
        #endif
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
                .onTapGesture { editing = t.at(DateText.today()) }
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
    var liveOutsideList: [TaskItem] {
        store.runningAll.compactMap { store.task($0.taskId) }.filter { t in !store.todayList.contains { $0.id == t.id } }
    }

    var selectedProjectBinding: Binding<String?> {
        Binding(
            get: { store.activeProjects.first { $0.id == newProjectId }?.id ?? store.activeProjects.first?.id },
            set: { newProjectId = $0 ?? "" }
        )
    }

    func addProjectTask() {
        store.addToday(title: projectTitle, projectId: selectedProjectBinding.wrappedValue, duration: 60)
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

/// Steht bei Terminen dort, wo Aufgaben den Haken haben (gleiche Breite, damit die Kanten bündig bleiben)
struct EventMark: View {
    var size: CGFloat = 22
    var body: some View {
        Image(systemName: "calendar")
            .font(.system(size: size * 0.75))
            .foregroundStyle(.secondary)
            .frame(width: size, height: size)
            .accessibilityLabel("Termin")
    }
}

/// Runder Haken zum Abhaken
struct CheckButton: View {
    let done: Bool
    var size: CGFloat = 22
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            // Drüberfahren: Kreis wird blau (wie .check:hover in der PWA)
            Image(systemName: done ? "checkmark.circle.fill" : (hover ? "circle.inset.filled" : "circle"))
                .font(.system(size: size, weight: .light))
                .foregroundStyle(done || hover ? Theme.accent : .secondary)
                .symbolRenderingMode(.hierarchical)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()      // kein blauer Rahmen, wenn das Blatt aufgeht
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .help(done ? "Wieder öffnen" : "Erledigt")
    }
}

/// ▶ / ■ für den Timer
struct PlayButton: View {
    let store: TaskStore
    let task: TaskItem
    @State private var hover = false
    var body: some View {
        let isLive = store.isLive(task.id)
        Button { isLive ? store.stopTimer(task.id) : store.startTimer(task) } label: {
            // Drüberfahren: ▶ wird blau (wie .play:hover in der PWA)
            Image(systemName: isLive ? "stop.fill" : (hover ? "play.fill" : "play"))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isLive ? .white : (hover ? Theme.accent : .secondary))
                .frame(width: 30, height: 30)
                .background(isLive ? Theme.accent : (hover ? Theme.accent.opacity(0.12) : .clear), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .help(isLive ? "Timer stoppen" : "Timer starten")
    }
}

/// Projekt · (überfällig) · Wiederholung
struct TaskChips: View {
    let store: TaskStore
    let task: TaskItem
    var showWhen = true
    var body: some View {
        HStack(spacing: 5) {
            if let p = store.project(task.projectId) { ProjectChip(project: p) }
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

// MARK: - Eingabe-Karte: Textfeld + (Projekt) + blauer Plus-Knopf (geschätzte Dauer gibt es nicht mehr)

struct CaptureCard: View {
    let placeholder: String
    @Binding var title: String
    let projects: [Project]
    @Binding var projectId: String?
    let onAdd: () -> Void

    var body: some View {
        #if os(macOS)
        // Desktop wie die PWA (.capture.tcap): eine Zeile, Eingabe links, Projekt rechts (32 hoch)
        HStack(spacing: 8) {
            TextField(placeholder, text: $title)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .onSubmit(add)
                .frame(minHeight: 32)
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
        let isLive = store.isLive(task.id)
        let aiBusy = store.aiBusy.contains(task.id)
        HStack(alignment: .center, spacing: 10) {
            RoundedRectangle(cornerRadius: 1.5).fill(p?.color ?? Color.secondary.opacity(0.35)).frame(width: 3)
            #if os(macOS)
            if task.isEvent { EventMark() } else { CheckButton(done: task.isDone) { store.toggleDone(task) } }
            #endif
            // iPhone: kein Kreis mehr – nach links wischen = erledigt, nach rechts = an Claude

            VStack(alignment: .leading, spacing: 4) {
                Text(task.title).font(.taskTitle).lineLimit(3)
                HStack(spacing: 5) {
                    TaskChips(store: store, task: task, showWhen: task.isEvent)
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
        .hoverTint(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous), 0.025)
        .shadow(color: .black.opacity(0.04), radius: 6, y: 1)
        // Laufende Linie: Claude arbeitet (orange) oder Timer läuft (Projektfarbe)
        .runningBorder(isLive || aiBusy, color: aiBusy ? Theme.claude : (p?.color ?? Theme.accent))
        .animation(.easeInOut(duration: 0.25), value: isLive || aiBusy)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .contextMenu {
            if !task.isEvent { Button { store.toggleDone(task) } label: { Label("Erledigt", systemImage: "checkmark") } }
            if !aiBusy { Button { store.sendToClaude(task) } label: { Label("An Claude geben", systemImage: "sparkles") } }
            if let onFocus { Button(action: onFocus) { Label("Fokus", systemImage: "scope") } }
            Button(role: .destructive) { store.requestDelete(task) } label: { Label("Löschen", systemImage: "trash") }
        }
    }
}
