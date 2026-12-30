// TaskEditor.swift – das Aufgaben-Blatt (wie sheetHTML() in views.js, Look „Modern“)
//
// Aufbau wie in der PWA:
//   Kopf: ◯ Haken · "Aufgabe" · ✕
//   Titel groß · Status (Pillen) · Projekt
//   Datum | Uhrzeit · Wiederholen · (Wochentage) · (Erinnerung) · Datum entfernen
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
    static let kinds = [Opt(id: "", label: "Aufgabe"), Opt(id: "event", label: "Termin")]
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
    @State private var askSeries: TaskItem? = nil      // Rückfrage beim Löschen einer Wiederholung
    @State private var finished = false        // schon gespeichert/gelöscht → beim Schließen nichts mehr tun
    @State private var openPicker: OpenPicker? = nil   // ob der Kalender gerade aufgeklappt ist
    @State private var focusTime = false               // Uhrzeit gerade hinzugefügt → Feld gleich zum Tippen fokussieren
    enum OpenPicker { case date }
    enum TypingField { case title, notes }
    @FocusState private var typing: TypingField?
    @State private var editingEntry: TimeEntry? = nil      // welches Textfeld gerade die Tastatur hat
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
    var isEvent: Bool { draft.kind == "event" }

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
                        .focused($typing, equals: .title)

                    // Termin = steht nur im Kalender, ohne Haken und ohne Status
                    field("Art") { pills(TaskOptions.kinds, selection: $draft.kind) }
                    if !isEvent { field("Status") { pills(TaskOptions.statuses, selection: $draft.status) } }
                    // Aufgeräumt wie das PWA-Blatt: immer zwei Felder pro Zeile
                    // Mit Uhrzeit:  Datum | Erinnerung,  darunter  Von | Bis
                    // Ohne Uhrzeit: Datum | Uhrzeit
                    HStack(alignment: .top, spacing: 12) {
                        field("Datum") { dateField }
                        if hasTime {
                            field("Erinnerung") {
                                SelectField(title: remindLabel, symbol: draft.remind == -1 ? "bell.slash" : "bell") {
                                    Picker("Erinnerung", selection: $draft.remind) {
                                        Text("Standard").tag(Int?.none)
                                        Text("Keine").tag(Int?.some(-1))
                                        ForEach(TaskOptions.leads, id: \.self) { Text($0.label).tag(Int?.some($0.min)) }
                                    }
                                }
                            }
                        } else {
                            field("Uhrzeit") { timeField }
                        }
                    }
                    if openPicker == .date {
                        DatePicker("Datum", selection: dateBinding, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .labelsHidden()
                            .padding(8)
                            .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .transition(.opacity)
                    }
                    if hasTime {
                        // Zeitrahmen: Ende wählen → Dauer (z. B. 14:00–16:00 = 2 Std im Kalender)
                        HStack(alignment: .top, spacing: 12) {
                            field("Von") { timeField }
                            field("Bis") { endField }
                        }
                    }
                    HStack(alignment: .top, spacing: 12) {
                        if !projects.isEmpty {
                            field("Projekt") {
                                SelectField(title: projectName, symbol: projectSymbol, tint: projectTint) {
                                    Picker("Projekt", selection: $draft.projectId) {
                                        Text("Kein Projekt").tag(String?.none)
                                        ForEach(projects) { p in Label(p.name, systemImage: p.symbol).tag(String?.some(p.id)) }
                                    }
                                }
                            }
                        }
                        field("Wiederholen") {
                            SelectField(title: TaskOptions.repeats.first { $0.id == repeatKind }?.label ?? "Nie",
                                        symbol: repeatKind.isEmpty ? nil : "repeat") {
                                Picker("Wiederholen", selection: $repeatKind) {
                                    ForEach(TaskOptions.repeats, id: \.self) { Text($0.label).tag($0.id) }
                                }
                            }
                        }
                        if projects.isEmpty { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                    }
                    if repeatKind == "days" { field("An diesen Tagen") { weekdayPicker } }
                    if let until = draft.repeatUntil, !repeatKind.isEmpty {
                        HStack(spacing: 6) {
                            Text("Serie endet: \(DateText.label(until))").foregroundStyle(.secondary)
                            Button("Weiterlaufen lassen") { draft.repeatUntil = nil }
                                .buttonStyle(.plain).foregroundStyle(Theme.accent)
                        }
                        .font(.small)
                        .padding(.top, -6)
                    }
                    if hasDate || hasTime {
                        Button("Datum entfernen") { withAnimation(.snappy(duration: 0.2)) { hasDate = false; hasTime = false; openPicker = nil } }
                            .font(.small).foregroundStyle(.secondary).buttonStyle(.plain)
                            .padding(.top, -6)
                    }

                    field("Notizen") {
                        notesField
                            .focused($typing, equals: .notes)
                            .modifier(FieldBox())
                            // "- " → "• ", Enter setzt Aufzählung / Nummerierung fort
                            .onChange(of: draft.notes) { old, new in
                                let f = NotesFormat.apply(old: old, new: new)
                                if f != new { draft.notes = f }
                            }
                    }

                    if let store, !isNew { field("Anhänge") { AttachmentsSection(store: store, taskId: draft.id) } }

                    if let store, !isNew {
                        field("Zeiterfassung") {
                            VStack(alignment: .leading, spacing: 4) {
                                tracking(store)
                                // Einzelne Einträge: antippen = Beginn/Ende ändern oder löschen
                                ForEach(store.taskEntries(draft.id).prefix(12)) { e in
                                    EntryLine(entry: e).onTapGesture { editingEntry = e }
                                }
                                .padding(.horizontal, 4)
                            }
                        }
                    }

                    if !isNew { footer }
                }
                .font(.body15)
                .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 40)
                // Daneben tippen schließt die Tastatur (iPhone)
                .background(Color.clear.contentShape(Rectangle()).onTapGesture { typing = nil })
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Theme.card)
        .focusEffectDisabled()          // Mac: kein blauer Fokus-Rahmen um den ersten Knopf (◯) beim Öffnen
        .onDisappear(perform: autosave)
        .modifier(SeriesDeleteAlert(task: $askSeries, onThis: { _ in
            // Die Serie bleibt → Änderungen daran speichern, aber nicht abhaken (das würde den nächsten Eintrag anlegen)
            var t = build()
            t.status = lastSaved.status
            if titleEmpty { t = lastSaved }
            if t != lastSaved { onSave(t) }
            finished = true
            store?.deleteOccurrence(t)
            dismiss()
        }, onFuture: { _ in
            autosave()                   // der alte Eintrag bleibt → Änderungen daran nicht verlieren
            finished = true
            store?.deleteFuture(lastSaved)
            dismiss()
        }, onAll: { _ in finished = true; onDelete?(); dismiss() }))
        // Neue Regel gewählt → ein altes Serienende gilt nicht mehr
        .onChange(of: repeatKind) { draft.repeatUntil = nil }
        .onChange(of: repeatDays) { draft.repeatUntil = nil }
        // Ein Termin braucht Tag + Uhrzeit. Wird die Uhrzeit entfernt, ist es wieder eine Aufgabe.
        .onChange(of: draft.kind) { _, new in
            guard new == "event" else { return }
            hasDate = true
            hasTime = true
            if draft.isDone { draft.status = "todo" }
        }
        .onChange(of: hasTime) { _, new in if !new { draft.kind = "" } }
        // Claude (oder ein anderes Gerät) hat die Notizen geändert, während das Blatt offen ist:
        // übernehmen, solange hier nichts an den Notizen getippt wurde – sonst würde das Speichern sie überschreiben.
        .onChange(of: store?.task(draft.id)?.notes) { _, new in
            guard let new, !isNew, draft.notes == lastSaved.notes, new != draft.notes else { return }
            draft.notes = new
            lastSaved.notes = new
        }
        .sheet(item: $editingEntry) { e in if let store { EntryEditor(store: store, entry: e) } }
        #if os(iOS)
        .presentationDragIndicator(.visible)
        #endif
        #if os(macOS)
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
                Text(isEvent ? "Neuer Termin" : "Neue Aufgabe").font(.cardHeading)
                Spacer()
                Button { save() } label: {
                    Text("Anlegen").font(.small.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Theme.accent.opacity(titleEmpty ? 0.4 : 1), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(titleEmpty)
            } else {
                if isEvent {
                    EventMark()
                    Text("Termin").font(.small).foregroundStyle(.secondary)
                } else {
                    CheckButton(done: draft.isDone) { withAnimation { draft.status = draft.isDone ? "todo" : "done" } }
                    Text(draft.isDone ? "Erledigt" : "Aufgabe").font(.small).foregroundStyle(.secondary)
                }
                Spacer()
                #if os(iOS)
                if typing != nil {
                    Button("Fertig") { typing = nil }
                        .font(.small.weight(.semibold)).foregroundStyle(Theme.accent)
                        .buttonStyle(.plain)
                }
                #endif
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

    /// Notizen: iPhone = mitwachsendes Textfeld (Enter = neue Zeile).
    /// Mac = TextEditor, weil Enter im Mac-TextField nur „absenden“ würde.
    @ViewBuilder var notesField: some View {
        #if os(macOS)
        TextEditor(text: $draft.notes)
            .font(.body15)
            .scrollContentBackground(.hidden)
            .frame(minHeight: 110)
            .padding(.horizontal, -5)
            .overlay(alignment: .topLeading) {
                if draft.notes.isEmpty {
                    Text("Details, Links, Gedanken…").foregroundStyle(.tertiary).allowsHitTesting(false)
                }
            }
        #else
        TextField("Details, Links, Gedanken…", text: $draft.notes, axis: .vertical)
            .textFieldStyle(.plain)
            .lineLimit(5...20)
        #endif
    }

    var footer: some View {
        HStack {
            if draft.createdAt > 0 {
                Text("Erstellt \(Date(timeIntervalSince1970: draft.createdAt / 1000).formatted(date: .numeric, time: .omitted))")
                    .font(.small).foregroundStyle(.secondary)
            }
            Spacer()
            if let onDelete {
                Button {
                    if store != nil, lastSaved.isOpenSeries { askSeries = lastSaved } else { finished = true; onDelete(); dismiss() }
                } label: {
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

    /// Ende = Start + Dauer. Ein Ende vor dem Start zählt als „über Mitternacht“.
    var endBinding: Binding<Date> {
        Binding(get: { clock.addingTimeInterval(Double(max(draft.duration, 15)) * 60) }, set: { end in
            let cal = DateText.calendar
            let a = cal.component(.hour, from: clock) * 60 + cal.component(.minute, from: clock)
            let b = cal.component(.hour, from: end) * 60 + cal.component(.minute, from: end)
            var d = b - a
            if d <= 0 { d += 1440 }
            draft.duration = max(5, d)
        })
    }

    var durationText: String {
        let d = max(draft.duration, 15), h = d / 60, m = d % 60
        if h == 0 { return "\(m) Min" }
        return m == 0 ? "\(h) Std" : "\(h) Std \(m)"
    }

    @ViewBuilder var endField: some View {
        HStack(spacing: 6) {
            #if os(macOS)
            ClockField(date: endBinding)
                .frame(maxWidth: .infinity, alignment: .leading)
            #else
            DatePicker("Bis", selection: endBinding, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.compact)
            Spacer(minLength: 0)
            #endif
            Text(durationText).font(.meta).foregroundStyle(.secondary).fixedSize()
        }
        #if os(macOS)
        .modifier(FieldBox())
        #else
        .padding(.leading, 4).padding(.trailing, 12).padding(.vertical, 3)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        #endif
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
    var projectSymbol: String? { projects.first { $0.id == draft.projectId }?.symbol }
    var projectTint: Color? { projects.first { $0.id == draft.projectId }?.color }
    var remindLabel: String {
        switch draft.remind {
        case nil: return "Standard"
        case -1: return "Keine"
        case let m?: return TaskOptions.leads.first { $0.min == m }?.label ?? "\(m) Min vorher"
        }
    }
    var titleEmpty: Bool { draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }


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
        let isLive = store.isLive(draft.id)
        return HStack(spacing: 8) {
            TimelineView(.periodic(from: .now, by: isLive ? 1 : 60)) { _ in
                let ms = store.tracked(task: draft.id)
                (Text(isLive ? Fmt.clock(ms) : Fmt.dur(ms)).monospacedDigit().fontWeight(.medium)
                 + Text(" erfasst").foregroundColor(.secondary))
            }
            Spacer()
            Button {
                if isLive { store.stopTimer(draft.id) } else if let t = store.task(draft.id) { store.startTimer(t) }
            } label: {
                Label(isLive ? "Stopp" : "Start", systemImage: isLive ? "stop.fill" : "play.fill")
                    .font(.small.weight(.semibold))
                    .foregroundStyle(isLive ? Color.primary : Color.white)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(isLive ? Theme.field : Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            Button { store.focusTaskId = draft.id; dismiss() } label: {   // Blatt zu, Fokus über die ganze App
                Text("Fokus").font(.small.weight(.medium))
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Theme.field, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
        if t.repeatRule.isEmpty || (t.date ?? "") > (t.repeatUntil ?? "9999") { t.repeatUntil = nil }
        if t.time == nil { t.remind = nil; t.kind = "" }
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
        p.focusRingType = .none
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

/// Auswahlfeld wie <select> in der PWA: graues Feld, (Symbol) Wert links, ⌄ rechts – öffnet ein Menü
struct SelectField<P: View>: View {
    let title: String
    var symbol: String? = nil
    var tint: Color? = nil
    @ViewBuilder var picker: P
    @State private var hover = false
    var body: some View {
        Menu {
            picker.pickerStyle(.inline)
        } label: {
            HStack(spacing: 8) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(tint ?? Color.secondary)
                }
                Text(title).lineLimit(1).foregroundStyle(Color.primary)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            }
            .modifier(FieldBox())
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(hover ? 0.04 : 0)))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        #if os(macOS)
        // .button + .plain: das Menü zeigt unser Feld (mit .borderlessButton blieb nur „⌃⌄ Text“ übrig)
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .focusEffectDisabled()
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        #else
        .buttonStyle(.plain)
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
