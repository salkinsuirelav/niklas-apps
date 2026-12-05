// TaskEditor.swift – das Aufgaben-Blatt (wie sheetHTML() in views.js, Look „Modern“)
//
// Aufbau wie in der PWA:
//   Kopf: ◯ Haken · "Aufgabe" · ✕
//   Titel groß · Status (Pillen) · Projekt
//   Datum | Uhrzeit · Dauer | Wiederholen · (Wochentage) · (Erinnerung) · Datum entfernen
//   Notizen · Zeiterfassung · Erstellt … / Löschen
//
// Speichern: wie in der PWA automatisch – beim Schließen (✕ oder nach unten wischen).
// Neue Aufgaben haben stattdessen oben einen Knopf „Anlegen“.

import SwiftUI
#if os(macOS)
import AppKit
#endif

enum TaskOptions {
    struct Opt: Hashable { let id: String; let label: String }
    struct Lead: Hashable { let min: Int; let label: String }
    // „Wartet“ und Prioritäten gibt es nicht mehr (Niklas, 06.12.). Alte „waiting“-Aufgaben zählen als offen.
    static let statuses = [Opt(id: "todo", label: "Offen"), Opt(id: "doing", label: "In Arbeit"), Opt(id: "done", label: "Erledigt")]
    static let durations = [15, 30, 45, 60, 90, 120, 180, 240]
    static let leads = [Lead(min: 0, label: "Zur Startzeit"), Lead(min: 5, label: "5 Min vorher"), Lead(min: 10, label: "10 Min vorher"),
                        Lead(min: 15, label: "15 Min vorher"), Lead(min: 30, label: "30 Min vorher"), Lead(min: 60, label: "1 Std vorher")]
    static let repeats = [Opt(id: "", label: "Nie"), Opt(id: "daily", label: "Täglich"), Opt(id: "weekdays", label: "Werktags (Mo–Fr)"),
                          Opt(id: "weekly", label: "Wöchentlich"), Opt(id: "monthly", label: "Monatlich"), Opt(id: "days", label: "Bestimmte Tage…")]
    static let weekdays = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
}

struct TaskEditor: View {
    var store: TaskStore? = nil
    @State private var lastSaved: TaskItem
    @State private var draft: TaskItem
    @State private var hasDate: Bool
    @State private var hasTime: Bool
    @State private var day: Date
    @State private var clock: Date
    @State private var repeatKind: String      // "", daily, weekdays, weekly, monthly, days
    @State private var repeatDays: [Int]
    @State private var finished = false        // schon gespeichert/gelöscht → beim Schließen nichts mehr tun
    @State private var focusing = false
    @State private var openPicker: OpenPicker? = nil   // ob der Kalender gerade aufgeklappt ist
    @State private var focusTime = false               // Uhrzeit gerade hinzugefügt → Feld gleich zum Tippen fokussieren
    enum OpenPicker { case date }
    var projects: [Project] = []
    let onSave: (TaskItem) -> Void
    var onDelete: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    init(store: TaskStore? = nil, task: TaskItem, projects: [Project] = [], onSave: @escaping (TaskItem) -> Void, onDelete: (() -> Void)? = nil) {
        self.store = store
        var task = task
        if task.status == "waiting" { task.status = "todo" }
        _lastSaved = State(initialValue: task)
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
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TextField("Titel", text: $draft.title, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 19, weight: .semibold))
                        .lineLimit(1...4)
                        .submitLabel(.done)

                    field("Status") { pills(TaskOptions.statuses, selection: $draft.status) }
                    if !projects.isEmpty {
                        field("Projekt") {
                            SelectField(title: projectName) {
                                Picker("Projekt", selection: $draft.projectId) {
                                    Text("Kein Projekt").tag(String?.none)
                                    ForEach(projects) { p in Label(p.name, systemImage: p.symbol).tag(String?.some(p.id)) }
                                }
                            }
                        }
                    }

                    HStack(alignment: .top, spacing: 12) {
                        field("Datum") { dateField }
                        field("Uhrzeit") { timeField }
                    }
                    if openPicker == .date {
                        DatePicker("Datum", selection: dateBinding, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .labelsHidden()
                            .padding(8)
                            .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .transition(.opacity)
                    }
                    HStack(alignment: .top, spacing: 12) {
                        field("Geschätzte Dauer") {
                            SelectField(title: Fmt.minutes(draft.duration)) {
                                Picker("Dauer", selection: $draft.duration) {
                                    ForEach(durationOptions, id: \.self) { Text(Fmt.minutes($0)).tag($0) }
                                }
                            }
                        }
                        field("Wiederholen") {
                            SelectField(title: TaskOptions.repeats.first { $0.id == repeatKind }?.label ?? "Nie") {
                                Picker("Wiederholen", selection: $repeatKind) {
                                    ForEach(TaskOptions.repeats, id: \.self) { Text($0.label).tag($0.id) }
                                }
                            }
                        }
                    }
                    if repeatKind == "days" { field("An diesen Tagen") { weekdayPicker } }
                    if hasTime {
                        field("Erinnerung") {
                            SelectField(title: remindLabel) {
                                Picker("Erinnerung", selection: $draft.remind) {
                                    Text("Standard").tag(Int?.none)
                                    Text("Keine").tag(Int?.some(-1))
                                    ForEach(TaskOptions.leads, id: \.self) { Text($0.label).tag(Int?.some($0.min)) }
                                }
                            }
                        }
                    }
                    if hasDate || hasTime {
                        Button("Datum entfernen") { withAnimation(.snappy(duration: 0.2)) { hasDate = false; hasTime = false; openPicker = nil } }
                            .font(.small).foregroundStyle(.secondary).buttonStyle(.plain)
                            .padding(.top, -6)
                    }

                    field("Notizen") {
                        TextField("Details, Links, Gedanken…", text: $draft.notes, axis: .vertical)
                            .textFieldStyle(.plain)
                            .lineLimit(5...20)
                            .modifier(FieldBox())
                    }

                    if let store, !isNew { field("Zeiterfassung") { tracking(store) } }

                    if !isNew { footer }
                }
                .font(.body15)
                .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Theme.card)
        .onDisappear(perform: autosave)
        #if os(iOS)
        .presentationDragIndicator(.visible)
        #endif
        #if os(iOS)
        .fullScreenCover(isPresented: $focusing) { focusCover }
        #else
        .sheet(isPresented: $focusing) { focusCover.frame(minWidth: 480, minHeight: 420) }
        .frame(minWidth: 460, minHeight: 620)
        #endif
    }

    // MARK: Kopf

    var header: some View {
        HStack(spacing: 10) {
            if isNew {
                Button("Abbrechen") { finished = true; dismiss() }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                Spacer()
                Text("Neue Aufgabe").font(.cardHeading)
                Spacer()
                Button { save() } label: {
                    Text("Anlegen").font(.small.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Theme.accent.opacity(titleEmpty ? 0.4 : 1), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(titleEmpty)
            } else {
                CheckButton(done: draft.isDone) { withAnimation { draft.status = draft.isDone ? "todo" : "done" } }
                Text(draft.isDone ? "Erledigt" : "Aufgabe").font(.small).foregroundStyle(.secondary)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary)
                        .frame(width: 32, height: 32).background(Theme.field, in: Circle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
        }
        .font(.body15)
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    var footer: some View {
        HStack {
            if draft.createdAt > 0 {
                Text("Erstellt \(Date(timeIntervalSince1970: draft.createdAt / 1000).formatted(date: .numeric, time: .omitted))")
                    .font(.small).foregroundStyle(.secondary)
            }
            Spacer()
            if let onDelete {
                Button { finished = true; onDelete(); dismiss() } label: {
                    Label("Löschen", systemImage: "trash").font(.small.weight(.medium)).foregroundStyle(.red)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Color.red.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 8)
    }

    // MARK: Bausteine

    /// Feld mit kleinem Label darüber (wie .field label)
    func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 13, weight: .medium))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Runde Pillen-Knöpfe (wie .seg button in „Modern“)
    func pills(_ options: [TaskOptions.Opt], selection: Binding<String>) -> some View {
        FlowRow(spacing: 6) {
            ForEach(options, id: \.self) { o in
                let on = selection.wrappedValue == o.id
                Button { withAnimation(.snappy(duration: 0.2)) { selection.wrappedValue = o.id } } label: {
                    Text(o.label).font(.small.weight(.medium))
                        .foregroundStyle(on ? Color.white : Color.primary)
                        .padding(.horizontal, 12).frame(height: 32)
                        .background(on ? Theme.accent : Theme.field, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Tag wählen: im Kalender auf einen Tag tippen → übernehmen und zuklappen (wie <input type="date">)
    var dateBinding: Binding<Date> {
        Binding(get: { day }, set: { day = $0; hasDate = true; withAnimation(.snappy(duration: 0.2)) { openPicker = nil } })
    }
    var timeBinding: Binding<Date> {
        Binding(get: { clock }, set: { clock = $0; hasTime = true; hasDate = true })
    }

    var dateField: some View {
        PickerField(text: hasDate ? DateText.label(DateText.string(from: day)) : "Kein Datum",
                    empty: !hasDate, active: openPicker == .date, onTap: { toggle(.date) })
    }
    /// Uhrzeit direkt im Feld eintippen (Mac) bzw. antippen (iPhone) – kein Wähler darunter.
    /// Ohne Uhrzeit: Feld antippen → nächste volle Stunde wird eingetragen und das Feld ist bereit zum Tippen.
    @ViewBuilder var timeField: some View {
        if hasTime {
            HStack(spacing: 6) {
                #if os(macOS)
                ClockField(date: timeBinding, autoFocus: focusTime)
                    .frame(maxWidth: .infinity, alignment: .leading)
                #else
                DatePicker("Uhrzeit", selection: timeBinding, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                Spacer(minLength: 0)
                #endif
                Button { withAnimation(.snappy(duration: 0.2)) { hasTime = false; focusTime = false } } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            #if os(macOS)
            .modifier(FieldBox())
            #else
            .padding(.leading, 4).padding(.trailing, 12).padding(.vertical, 3)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            #endif
        } else {
            PickerField(text: "Keine Uhrzeit", empty: true, onTap: {
                withAnimation(.snappy(duration: 0.2)) { hasTime = true; hasDate = true; focusTime = true; openPicker = nil }
            })
        }
    }

    /// Feld antippen: Wähler auf-/zuklappen. Beim Öffnen wird der vorgeschlagene Wert gleich übernommen
    /// (Tag = heute bzw. bisheriger Tag, Uhrzeit = nächste volle Stunde).
    func toggle(_ p: OpenPicker) {
        withAnimation(.snappy(duration: 0.2)) {
            if openPicker == p { openPicker = nil; return }
            openPicker = p
            hasDate = true
        }
    }

    var projectName: String { projects.first { $0.id == draft.projectId }?.name ?? "Kein Projekt" }
    var remindLabel: String {
        switch draft.remind {
        case nil: return "Standard"
        case -1: return "Keine"
        case let m?: return TaskOptions.leads.first { $0.min == m }?.label ?? "\(m) Min vorher"
        }
    }
    var titleEmpty: Bool { draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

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
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .foregroundStyle(on ? Color.white : Color.secondary)
                        .background(on ? Theme.accent : Theme.field, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// "1h 20m erfasst   [▶ Start] [Fokus]" in grauer Box (wie .box in der PWA)
    func tracking(_ store: TaskStore) -> some View {
        let isLive = store.running?.taskId == draft.id
        return HStack(spacing: 8) {
            TimelineView(.periodic(from: .now, by: isLive ? 1 : 60)) { _ in
                let ms = store.tracked(task: draft.id)
                (Text(isLive ? Fmt.clock(ms) : Fmt.dur(ms)).monospacedDigit().fontWeight(.medium)
                 + Text(" erfasst").foregroundColor(.secondary))
            }
            Spacer()
            Button {
                if isLive { store.stopTimer() } else if let t = store.task(draft.id) { store.startTimer(t) }
            } label: {
                Label(isLive ? "Stopp" : "Start", systemImage: isLive ? "stop.fill" : "play.fill")
                    .font(.small.weight(.semibold))
                    .foregroundStyle(isLive ? Color.primary : Color.white)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(isLive ? Theme.field : Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            Button { focusing = true } label: {
                Text("Fokus").font(.small.weight(.medium))
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Theme.field, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    var focusCover: some View {
        NavigationStack {
            if let store {
                FocusView(store: store, taskId: draft.id)
                    .toolbar { Button("Schließen", systemImage: "xmark") { focusing = false } }
            }
        }
    }

    // MARK: Speichern

    func build() -> TaskItem {
        var t = draft
        t.title = t.title.trimmingCharacters(in: .whitespacesAndNewlines)
        t.date = hasDate ? DateText.string(from: day) : nil
        t.time = hasDate && hasTime ? DateText.timeString(from: clock) : nil
        if repeatKind == "days" {
            t.repeatRule = repeatDays.isEmpty ? "" : "days:" + repeatDays.map(String.init).joined(separator: ",")
        } else {
            t.repeatRule = repeatKind
        }
        if t.date == nil { t.repeatRule = "" }   // Wiederholung braucht ein Datum
        if t.time == nil { t.remind = nil }
        return t
    }

    /// Neue Aufgabe: „Anlegen“
    func save() {
        guard !titleEmpty else { return }
        finished = true
        onSave(build())
        dismiss()
    }

    /// Bestehende Aufgabe: beim Schließen speichern, aber nur wenn sich etwas geändert hat.
    /// Darf mehrfach laufen (z. B. wenn der Fokus-Modus das Blatt kurz verdeckt).
    func autosave() {
        guard !finished, !isNew, !titleEmpty else { return }
        let t = build()
        if t != lastSaved { onSave(t); lastSaved = t }
    }
}

// MARK: - Eingabefelder im Look der PWA

#if os(macOS)
/// Uhrzeit-Feld zum direkten Eintippen (Stunden/Minuten wie im Systemfeld, aber randlos im PWA-Look)
struct ClockField: NSViewRepresentable {
    @Binding var date: Date
    var autoFocus = false

    func makeNSView(context: Context) -> NSDatePicker {
        let p = NSDatePicker()
        p.datePickerStyle = .textField
        p.datePickerElements = .hourMinute
        p.isBezeled = false
        p.isBordered = false
        p.drawsBackground = false
        p.font = .systemFont(ofSize: 14)
        p.locale = Locale(identifier: "de_DE")
        p.dateValue = date
        p.target = context.coordinator
        p.action = #selector(Coordinator.changed(_:))
        p.setContentHuggingPriority(.defaultLow, for: .horizontal)
        if autoFocus { DispatchQueue.main.async { p.window?.makeFirstResponder(p) } }
        return p
    }
    func updateNSView(_ p: NSDatePicker, context: Context) {
        context.coordinator.parent = self
        if p.dateValue != date { p.dateValue = date }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject {
        var parent: ClockField
        init(_ parent: ClockField) { self.parent = parent }
        @objc func changed(_ sender: NSDatePicker) { parent.date = sender.dateValue }
    }
}
#endif

/// Hintergrund eines Eingabefelds (randlos, leicht grau, abgerundet)
struct FieldBox: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12).padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Auswahlfeld: zeigt den Wert + ⌄, tippen öffnet ein Menü (wie <select>)
struct SelectField<P: View>: View {
    let title: String
    @ViewBuilder var picker: P
    var body: some View {
        Menu {
            picker.pickerStyle(.inline)
        } label: {
            HStack {
                Text(title).lineLimit(1).foregroundStyle(Color.primary)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            }
            .modifier(FieldBox())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        #if os(macOS)
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        #endif
    }
}

/// Datum/Uhrzeit-Feld: zeigt den Wert, antippen klappt darunter den Wähler auf
struct PickerField: View {
    let text: String
    var empty = false
    var active = false
    let onTap: () -> Void
    var onClear: (() -> Void)? = nil
    var body: some View {
        HStack(spacing: 6) {
            Text(text).foregroundStyle(empty ? Color.secondary : Color.primary).lineLimit(1)
            Spacer(minLength: 0)
            if let onClear {
                Button(action: onClear) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .modifier(FieldBox())
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(active ? Theme.accent : .clear, lineWidth: 1.5))
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

/// Zeile, die bei Platzmangel umbricht (für die Pillen)
struct FlowRow: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW { y += rowH + spacing; x = 0; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { y += rowH + spacing; x = bounds.minX; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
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
