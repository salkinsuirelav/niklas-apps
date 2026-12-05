// TaskEditor.swift – Fenster zum Anlegen und Bearbeiten (wie das Sheet in der PWA)
//
// Wir arbeiten auf einer KOPIE des Tasks (draft). Erst bei "Sichern" geht sie an den TaskStore.
// Felder wie in sheetHTML() (views.js): Titel · Status · Priorität · Projekt · Datum/Uhrzeit ·
// Dauer · Wiederholen (inkl. eigene Wochentage) · Erinnerung · Notizen · Zeiterfassung.

import SwiftUI

enum TaskOptions {
    struct Opt: Hashable { let id: String; let label: String }
    struct Lead: Hashable { let min: Int; let label: String }
    static let statuses = [Opt(id: "todo", label: "Offen"), Opt(id: "doing", label: "In Arbeit"),
                           Opt(id: "waiting", label: "Wartet"), Opt(id: "done", label: "Erledigt")]
    static let prios = [Opt(id: "frog", label: "🐸 Frosch"), Opt(id: "high", label: "Hoch"), Opt(id: "medium", label: "Mittel"),
                        Opt(id: "low", label: "Niedrig"), Opt(id: "", label: "–")]
    static let durations = [15, 30, 45, 60, 90, 120, 180, 240]
    static let leads = [Lead(min: 0, label: "Zur Startzeit"), Lead(min: 5, label: "5 Min vorher"), Lead(min: 10, label: "10 Min vorher"),
                        Lead(min: 15, label: "15 Min vorher"), Lead(min: 30, label: "30 Min vorher"), Lead(min: 60, label: "1 Std vorher")]
    static let weekdays = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
}

struct TaskEditor: View {
    var store: TaskStore? = nil
    @State private var draft: TaskItem
    @State private var hasDate: Bool
    @State private var hasTime: Bool
    @State private var day: Date
    @State private var clock: Date
    @State private var repeatKind: String      // "", daily, weekdays, weekly, monthly, days
    @State private var repeatDays: [Int]
    var projects: [Project] = []
    let onSave: (TaskItem) -> Void
    var onDelete: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    init(store: TaskStore? = nil, task: TaskItem, projects: [Project] = [], onSave: @escaping (TaskItem) -> Void, onDelete: (() -> Void)? = nil) {
        self.store = store
        _draft = State(initialValue: task)
        _hasDate = State(initialValue: task.date != nil)
        _hasTime = State(initialValue: task.time != nil)
        _day = State(initialValue: task.date.flatMap(DateText.date(from:)) ?? Date())
        // Ohne Uhrzeit: nächste volle Stunde vorschlagen
        let nextHour = DateText.calendar.nextDate(after: Date(), matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? Date()
        _clock = State(initialValue: task.time.flatMap(DateText.time(from:)) ?? nextHour)
        let days = RepeatRule.days(task.repeatRule)
        _repeatKind = State(initialValue: days != nil ? "days" : task.repeatRule)
        _repeatDays = State(initialValue: days ?? [DateText.weekday(task.date ?? DateText.today())])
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
                        .font(.system(size: 17, weight: .semibold))
                    TextField("Notizen: Details, Links, Gedanken…", text: $draft.notes, axis: .vertical)
                        .lineLimit(2...8)
                }

                Section {
                    Picker("Status", selection: $draft.status) {
                        ForEach(TaskOptions.statuses, id: \.self) { Text($0.label).tag($0.id) }
                    }
                    Picker("Priorität", selection: $draft.priority) {
                        ForEach(TaskOptions.prios, id: \.self) { Text($0.label).tag($0.id) }
                    }
                    if !projects.isEmpty {
                        Picker("Projekt", selection: $draft.projectId) {
                            Text("Kein Projekt").tag(String?.none)
                            ForEach(projects) { p in
                                Label(p.name, systemImage: p.symbol).tag(String?.some(p.id))
                            }
                        }
                    }
                    Picker("Geschätzte Dauer", selection: $draft.duration) {
                        ForEach(durationOptions, id: \.self) { Text(Fmt.minutes($0)).tag($0) }
                    }
                } footer: {
                    if draft.priority == "frog" { Text("Eat the Frog first: Frosch-Aufgaben stehen immer oben.") }
                }

                Section {
                    Toggle("Datum", isOn: $hasDate.animation())
                    if hasDate {
                        DatePicker("Tag", selection: $day, displayedComponents: .date)
                        Toggle("Uhrzeit", isOn: $hasTime.animation())
                        if hasTime {
                            DatePicker("Uhrzeit", selection: $clock, displayedComponents: .hourAndMinute)
                            Picker("Erinnerung", selection: $draft.remind) {
                                Text("Standard").tag(Int?.none)
                                Text("Keine").tag(Int?.some(-1))
                                ForEach(TaskOptions.leads, id: \.self) { Text($0.label).tag(Int?.some($0.min)) }
                            }
                        }
                        Picker("Wiederholen", selection: $repeatKind.animation()) {
                            ForEach(RepeatRule.options) { Text($0.label).tag($0.id) }
                            Text("Bestimmte Tage…").tag("days")
                        }
                        if repeatKind == "days" { weekdayPicker }
                    }
                }

                if let store, !isNew { trackingSection(store) }

                if let onDelete, !isNew {
                    Section {
                        Button("Löschen", role: .destructive) { onDelete(); dismiss() }
                    } footer: {
                        if draft.createdAt > 0 {
                            Text("Erstellt \(Date(timeIntervalSince1970: draft.createdAt / 1000).formatted(date: .numeric, time: .omitted))")
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .font(.body15)
            .navigationTitle(isNew ? "Neue Aufgabe" : "Aufgabe")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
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
        .frame(minWidth: 440, minHeight: 520)
        #endif
    }

    var durationOptions: [Int] {
        TaskOptions.durations.contains(draft.duration) ? TaskOptions.durations : (TaskOptions.durations + [draft.duration]).sorted()
    }

    /// Mo–So als kleine Knöpfe (wie wdPick in der PWA)
    var weekdayPicker: some View {
        HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { i in
                let on = repeatDays.contains(i)
                Button {
                    if on { repeatDays.removeAll { $0 == i } } else { repeatDays.append(i); repeatDays.sort() }
                } label: {
                    Text(TaskOptions.weekdays[i])
                        .font(.small.weight(on ? .semibold : .regular))
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .foregroundStyle(on ? .white : .secondary)
                        .background(on ? Theme.accent : Theme.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Erfasste Zeit + Start/Stopp + Fokus (läuft direkt, ohne Sichern)
    func trackingSection(_ store: TaskStore) -> some View {
        let isLive = store.running?.taskId == draft.id
        return Section("Zeiterfassung") {
            HStack {
                TimelineView(.periodic(from: .now, by: isLive ? 1 : 60)) { _ in
                    let ms = store.tracked(task: draft.id)
                    (Text(isLive ? Fmt.clock(ms) : Fmt.dur(ms)).monospacedDigit() + Text(" erfasst").foregroundColor(.secondary))
                }
                Spacer()
                Button(isLive ? "Stopp" : "Start", systemImage: isLive ? "stop.fill" : "play.fill") {
                    if isLive { store.stopTimer() } else if let t = store.task(draft.id) { store.startTimer(t) }
                }
                .buttonStyle(.borderedProminent)
                .tint(isLive ? .secondary : Theme.accent)
                .controlSize(.small)
            }
            NavigationLink("Fokus-Modus") { FocusView(store: store, taskId: draft.id) }
        }
    }

    func save() {
        var t = draft
        t.date = hasDate ? DateText.string(from: day) : nil
        t.time = hasDate && hasTime ? DateText.timeString(from: clock) : nil
        if repeatKind == "days" {
            t.repeatRule = repeatDays.isEmpty ? "" : "days:" + repeatDays.map(String.init).joined(separator: ",")
        } else {
            t.repeatRule = repeatKind
        }
        if !hasDate { t.repeatRule = "" }   // Wiederholung braucht ein Datum
        if t.time == nil { t.remind = nil }
        onSave(t)
        dismiss()
    }
}

// MARK: - Fokus: große Uhr, eine Aufgabe (wie focusHTML() in der PWA)

struct FocusView: View {
    let store: TaskStore
    let taskId: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let task = store.task(taskId)
        let live = store.running?.taskId == taskId ? store.running : nil
        VStack(spacing: 14) {
            Spacer()
            if let p = store.project(task?.projectId) { ProjectChip(project: p) }
            Text(task?.title ?? "").font(.system(size: 24, weight: .medium)).multilineTextAlignment(.center)
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let now = Clock.nowMs()
                VStack(spacing: 10) {
                    Text(Fmt.clock(live.map { now - $0.start } ?? 0))
                        .font(.system(size: 72, weight: .semibold).monospacedDigit())
                        .minimumScaleFactor(0.5).lineLimit(1)
                    Text("\(live == nil ? "PAUSIERT" : "LÄUFT") · \(Fmt.dur(store.tracked(task: taskId))) gesamt")
                        .font(.meta).kerning(1.2).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 12) {
                Button(live == nil ? "Fortsetzen" : "Pausieren", systemImage: live == nil ? "play.fill" : "pause.fill") {
                    if live != nil { store.stopTimer() } else if let task { store.startTimer(task) }
                }
                .buttonStyle(.borderedProminent).tint(Theme.accent)
                Button("Abschließen", systemImage: "checkmark") {
                    if let task, !task.isDone { store.toggleDone(task) }
                    dismiss()
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            .padding(.top, 10)
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(Theme.background)
    }
}
