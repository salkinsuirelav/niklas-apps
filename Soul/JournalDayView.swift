// JournalDayView.swift – ein Tag im Journal: Morgen / Abend / Notizen
//
// Morgen  – Wie startest du? · Rückblick gestern · Dankbar · Heute (eine Sache, 3 Wins, Aufgaben) · Frage des Tages
// Abend   – Wie war der Tag? · Eine Sache geschafft? · Wins abhaken · Highlight · Energie gekostet · Morgen wichtig
// Notizen – freier Text, Schnellnotizen mit Uhrzeit
// Bausteine lassen sich ausblenden (⋯ → Bausteine, @AppStorage "journalHidden").
// ⋯ → Als Markdown exportieren / Eintrag löschen.
// „Check-In abschließen“ hakt wie bisher die Morning-Check-In-Aufgabe und -Routine ab.
// Alles speichert automatisch (kurz nach dem Tippen).

import SwiftUI

struct JournalDayView: View {
    let store: TaskStore
    let journal: JournalStore
    @Binding var day: String
    @Binding var tab: String
    let onClose: () -> Void

    @State private var draft = JournalEntry(date: DateText.today())
    @State private var dirty = false
    @State private var saveTask: Task<Void, Never>?
    @State private var newTask = ""
    @State private var quickNote = ""
    @State private var confirmDelete = false
    @State private var exportFile: JournalExportFile?
    @State private var exporting = false
    @AppStorage("journalHidden") private var hiddenRaw = ""

    static let tabs: [(String, String)] = [("morning", "☀︎ Morgen"), ("evening", "☾ Abend"), ("notes", "Notizen")]

    /// Hideable Bausteine: (Schlüssel, Name)
    static let blocks: [(String, String)] = [
        ("yesterday", "Rückblick gestern"), ("gratitude", "Dankbar für"), ("wins", "3 Wins"),
        ("tasks", "Aufgaben von heute"), ("prompt", "Frage des Tages"), ("drained", "Energie gekostet"),
    ]
    var hidden: Set<String> { Set(hiddenRaw.split(separator: ",").map(String.init)) }
    func shows(_ key: String) -> Bool { !hidden.contains(key) }
    func toggleBlock(_ key: String) {
        var h = hidden
        if h.contains(key) { h.remove(key) } else { h.insert(key) }
        hiddenRaw = h.sorted().joined(separator: ",")
    }

    static func defaultTab(for day: String, entry: JournalEntry) -> String {
        guard day == DateText.today() else { return entry.hasMorning || !entry.hasEvening ? "morning" : "evening" }
        return Calendar.current.component(.hour, from: Date()) >= 16 || entry.done ? "evening" : "morning"
    }

    var isToday: Bool { day == DateText.today() }

    var body: some View {
        content
            .onAppear { load() }
            .onChange(of: day) { flush(); load() }
            .onChange(of: journal.entries[day]) { if !dirty { load() } }
            .onChange(of: draft) {
                guard draft != journal.entry(day) else { return }
                dirty = true
                scheduleSave()
            }
            .onDisappear { flush() }
            .confirmationDialog("Eintrag vom \(Self.longDate(day)) löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Löschen", role: .destructive) {
                    saveTask?.cancel()
                    journal.delete(day)
                    draft = JournalEntry(date: day)
                    dirty = false
                }
            } message: { Text("Morgen, Abend und Notizen dieses Tages werden gelöscht.") }
            .fileExporter(isPresented: $exporting, document: exportFile, contentType: JournalExportFile.markdown,
                          defaultFilename: "\(day).md") { _ in }
    }

    // MARK: Aufbau

    @ViewBuilder var content: some View {
        #if os(macOS)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                tabBar
                page.frame(maxWidth: 720)
            }
            .page()
            .padding(.bottom, 40)
        }
        .scrollIndicators(.automatic)
        #else
        MaybeStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    tabBar
                    page
                }
                .page()
                .padding(.bottom, 30)
            }
            .background(Theme.background)
            .scrollDismissesKeyboard(.interactively)
            .hideBarUnlessPushed()
        }
        #endif
    }

    @ViewBuilder var page: some View {
        switch tab {
        case "evening": eveningPage
        case "notes": notesPage
        default: morningPage
        }
    }

    var header: some View {
        HStack(spacing: 8) {
            Button(action: { flush(); onClose() }) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold))
                    Text("Übersicht").font(.system(size: 14, weight: .medium))
                }
                .padding(.horizontal, 10).frame(height: 32)
                .background(Theme.field, in: Capsule())
                .hoverTint(Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 1) {
                Text(isToday ? "Heute" : DateText.label(day)).font(.system(size: 17, weight: .semibold))
                Text(Self.longDate(day)).font(.meta).foregroundStyle(.secondary)
            }
            .padding(.leading, 4)
            Spacer(minLength: 8)
            navButton("chevron.left") { day = DateText.addDays(day, -1) }
            navButton("chevron.right") { day = DateText.addDays(day, 1) }
                .disabled(day >= DateText.today())
                .opacity(day >= DateText.today() ? 0.35 : 1)
            moreMenu
        }
        .padding(.top, 12)
    }

    var moreMenu: some View {
        Menu {
            Button {
                flush()
                exportFile = JournalExportFile(text: JournalMarkdown.day(draft))
                exporting = true
            } label: { Label("Als Markdown exportieren", systemImage: "square.and.arrow.up") }
            Menu {
                ForEach(Self.blocks, id: \.0) { b in
                    Toggle(b.1, isOn: Binding(get: { shows(b.0) }, set: { _ in toggleBlock(b.0) }))
                }
            } label: { Label("Bausteine", systemImage: "slider.horizontal.3") }
            if draft.done {
                Button { draft.done = false; draft.doneAt = nil } label: { Label("Morgen wieder öffnen", systemImage: "arrow.uturn.backward") }
            }
            if draft.eveningDone {
                Button { draft.eveningDone = false; draft.eveningDoneAt = nil } label: { Label("Abend wieder öffnen", systemImage: "arrow.uturn.backward") }
            }
            Divider()
            Button(role: .destructive) { confirmDelete = true } label: { Label("Eintrag löschen", systemImage: "trash") }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold))
                .frame(width: 32, height: 32)
                .background(Theme.field, in: Circle())
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    func navButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                .frame(width: 32, height: 32)
                .background(Theme.field, in: Circle())
                .hoverTint(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    var tabBar: some View {
        HStack(spacing: 12) {
            PillSegment(options: Self.tabs, selection: $tab)
            Spacer(minLength: 0)
            let (n, total, done): (Int, Int, Bool) = {
                switch tab {
                case "morning": return (draft.steps.filter { $0 }.count, 5, draft.done)
                case "evening": return (draft.eveningSteps.filter { $0 }.count, 4, draft.eveningDone)
                default: return (0, 0, false)
                }
            }()
            if total > 0 {
                if done {
                    Label("Erledigt", systemImage: "checkmark.circle.fill").font(.meta).foregroundStyle(Color(hex: "#30a46c"))
                } else {
                    HStack(spacing: 6) {
                        ProgressBar(value: Double(n) / Double(total), color: tab == "evening" ? JournalCalendar.eveningColor : JournalCalendar.morningColor)
                            .frame(width: 60)
                        Text("\(n)/\(total)").font(.meta).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }
        }
    }

    // MARK: - Morgen

    var morningPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            startSection
            if shows("yesterday") { yesterdaySection }
            if shows("gratitude") { gratitudeSection }
            todaySection
            if shows("prompt") { promptSection }
            finishButton(evening: false)
        }
    }

    var startSection: some View {
        JournalSection(title: "Wie startest du?") {
            VStack(alignment: .leading, spacing: 14) {
                moodRow($draft.mood)
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        CardLabel("Energie")
                        HStack(spacing: 4) {
                            ForEach(1...5, id: \.self) { v in
                                Button { draft.energy = draft.energy == v ? 0 : v } label: {
                                    Image(systemName: v <= draft.energy ? "bolt.fill" : "bolt")
                                        .font(.system(size: 16))
                                        .foregroundStyle(v <= draft.energy ? Color(hex: "#e2a336") : Color.secondary.opacity(0.45))
                                        .frame(width: 28, height: 28)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        CardLabel("Schlaf")
                        HStack(spacing: 6) {
                            stepButton("minus") { draft.sleep = max(0, draft.sleep - 0.5) }
                            Text(draft.sleep == 0 ? "–" : JournalMarkdown.sleepText(draft.sleep))
                                .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                                .frame(minWidth: 52)
                            stepButton("plus") { draft.sleep = min(14, draft.sleep == 0 ? 7 : draft.sleep + 0.5) }
                        }
                    }
                }
            }
        }
    }

    func moodRow(_ value: Binding<Int>) -> some View {
        HStack(spacing: 6) {
            ForEach(1...5, id: \.self) { v in
                MoodButton(value: v, selected: value.wrappedValue == v) {
                    value.wrappedValue = value.wrappedValue == v ? 0 : v
                }
            }
        }
    }

    func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                .frame(width: 28, height: 28)
                .background(Theme.field, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    var yesterdaySection: some View {
        let y = DateText.addDays(day, -1)
        let doneCount = store.tasks.filter { t in
            guard t.isDone, let at = t.doneAt else { return false }
            return at >= Clock.ms(of: y) && at < Clock.ms(of: day)
        }.count
        let focusMs = store.tracked(from: y, to: day)
        let prev = journal.entry(y)
        return JournalSection(title: "Rückblick gestern") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    StatChip(symbol: "checkmark.circle", value: "\(doneCount)", label: "erledigt")
                    StatChip(symbol: "timer", value: focusMs > 0 ? Fmt.hours(focusMs) : "0h", label: "Fokus")
                    if prev.anyMood > 0 {
                        StatChip(symbol: nil, value: Mood.faces[prev.anyMood - 1], label: "Stimmung")
                    }
                }
                if !prev.focus.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        (Text("Deine eine Sache: ").foregroundColor(.secondary) + Text(prev.focus).fontWeight(.medium))
                            .font(.small)
                        HStack(spacing: 6) {
                            choice("Geschafft", "checkmark", on: prev.focusDone == true, color: "#30a46c") { setFocusDone(y, true) }
                            choice("Nicht ganz", "arrow.turn.down.right", on: prev.focusDone == false, color: "#e2a336") { setFocusDone(y, false) }
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                if !prev.highlight.isEmpty {
                    (Text("Highlight gestern Abend: ").foregroundColor(.secondary) + Text(prev.highlight))
                        .font(.small)
                }
                JournalField(label: "Was lief gut?", placeholder: "Kleine Erfolge zählen auch…", text: $draft.good)
                JournalField(label: "Was nehme ich mit?", placeholder: "Was mache ich heute anders?", text: $draft.lesson)
            }
        }
    }

    func choice(_ title: String, _ symbol: String, on: Bool, color: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .padding(.horizontal, 10).frame(height: 28)
                .foregroundStyle(on ? Color.white : Color.primary)
                .background(on ? Color(hex: color) : Theme.field, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    /// focusDone eines anderen Tages (gestern) direkt speichern
    func setFocusDone(_ y: String, _ v: Bool) {
        var e = journal.entry(y)
        e.focusDone = e.focusDone == v ? nil : v
        journal.save(e)
    }

    var gratitudeSection: some View {
        JournalSection(title: "Dankbar für") {
            VStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { i in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(i + 1)").font(.system(size: 12, weight: .semibold)).foregroundStyle(.tertiary)
                            .frame(width: 14)
                        TextField(["Ein Mensch…", "Ein Moment…", "Etwas Kleines…"][i], text: $draft.gratitude[i], axis: .vertical)
                            .textFieldStyle(.plain)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
    }

    static let winInfo: [(String, String, String, String)] = [
        ("Körper", "figure.run", "#30a46c", "Sport, Bewegung…"),
        ("Geist", "brain.head.profile", "#0090ff", "Etwas, das Spaß macht…"),
        ("Seele", "leaf", "#8e4ec6", "Meditation, Ruhe…"),
    ]

    var todaySection: some View {
        let prevTomorrow = journal.entry(DateText.addDays(day, -1)).tomorrow
        return JournalSection(title: isToday ? "Heute" : "Plan für den Tag") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    CardLabel("Die eine Sache")
                    TextField("Wenn ich heute nur eins schaffe, dann…", text: $draft.focus, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 16, weight: .semibold))
                        .padding(12)
                        .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    if draft.focus.isEmpty && !prevTomorrow.isEmpty {
                        Button { draft.focus = prevTomorrow } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "moon.stars").font(.system(size: 11))
                                Text("Von gestern Abend: ").foregroundColor(.secondary) + Text(prevTomorrow).fontWeight(.medium)
                                Spacer(minLength: 4)
                                Text("Übernehmen").foregroundStyle(Theme.accent)
                            }
                            .font(.meta).lineLimit(1)
                            .padding(.horizontal, 10).frame(height: 30)
                            .background(JournalCalendar.eveningColor.opacity(0.08), in: Capsule())
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                if shows("wins") {
                    VStack(alignment: .leading, spacing: 6) {
                        CardLabel("3 Wins")
                        ForEach(0..<3, id: \.self) { i in
                            let w = Self.winInfo[i]
                            HStack(spacing: 10) {
                                Image(systemName: w.1).font(.system(size: 13)).foregroundStyle(Color(hex: w.2))
                                    .frame(width: 22)
                                Text(w.0).font(.meta).foregroundStyle(.secondary).frame(width: 46, alignment: .leading)
                                TextField(w.3, text: $draft.wins[i]).textFieldStyle(.plain)
                            }
                            .padding(.horizontal, 10).frame(minHeight: 38)
                            .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
                if isToday && shows("tasks") { todayTasks }
            }
        }
    }

    var todayTasks: some View {
        let appts = store.appointmentsToday.filter { !$0.isDone }
        let list = Array(store.todayList.filter { !Self.isCheckInTask($0) }.prefix(6))
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                CardLabel("Auf dem Plan")
                Spacer()
                Text("\(appts.filter { !$0.isEvent }.count + store.todayList.count) offen").font(.meta).foregroundStyle(.secondary)
            }
            ForEach(appts + list) { t in
                // Termine stehen nur da, Aufgaben lassen sich durch Antippen abhaken
                Button { if !t.isEvent { store.toggleDone(t) } } label: {
                    HStack(spacing: 10) {
                        Image(systemName: t.isEvent ? "calendar" : "circle").font(.system(size: 15)).foregroundStyle(.secondary)
                        Text(t.title).font(.small).lineLimit(1).foregroundStyle(Color.primary)
                        Spacer(minLength: 4)
                        if let time = t.time { Text(time).font(.meta).foregroundStyle(.secondary).monospacedDigit() }
                    }
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 10) {
                Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent).frame(width: 15)
                TextField("Aufgabe für heute…", text: $newTask)
                    .textFieldStyle(.plain).font(.small)
                    .onSubmit {
                        store.addToday(title: newTask, projectId: nil, duration: 60)
                        newTask = ""
                    }
            }
            .padding(.vertical, 5)
        }
    }

    var promptSection: some View {
        JournalSection(title: "Frage des Tages") {
            VStack(alignment: .leading, spacing: 10) {
                Text(DailyPrompt.of(day))
                    .font(.system(size: 16, weight: .medium, design: .serif))
                    .italic()
                    .fixedSize(horizontal: false, vertical: true)
                JournalField(label: nil, placeholder: "Einfach drauflos schreiben…", text: $draft.answer, minLines: 3)
            }
        }
    }

    // MARK: - Abend

    var eveningPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            JournalSection(title: "Wie war der Tag?") {
                moodRow($draft.eveningMood)
            }

            if !draft.focus.isEmpty || draft.wins.contains(where: { !$0.isEmpty }) {
                JournalSection(title: "Geschafft?") {
                    VStack(alignment: .leading, spacing: 10) {
                        if !draft.focus.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(draft.focus).font(.system(size: 15, weight: .semibold))
                                HStack(spacing: 6) {
                                    choice("Geschafft", "checkmark", on: draft.focusDone == true, color: "#30a46c") {
                                        draft.focusDone = draft.focusDone == true ? nil : true
                                    }
                                    choice("Nicht ganz", "arrow.turn.down.right", on: draft.focusDone == false, color: "#e2a336") {
                                        draft.focusDone = draft.focusDone == false ? nil : false
                                    }
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        ForEach(0..<3, id: \.self) { i in
                            if !draft.wins[i].isEmpty {
                                let w = Self.winInfo[i]
                                Button { draft.winsDone[i].toggle() } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: draft.winsDone[i] ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 17))
                                            .foregroundStyle(draft.winsDone[i] ? Color(hex: w.2) : Color.secondary)
                                        Text(w.0).font(.meta).foregroundStyle(.secondary).frame(width: 46, alignment: .leading)
                                        Text(draft.wins[i]).font(.small).foregroundStyle(Color.primary)
                                            .strikethrough(draft.winsDone[i], color: .secondary)
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.vertical, 4)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            JournalSection(title: "Rückblick") {
                VStack(alignment: .leading, spacing: 12) {
                    JournalField(label: "Highlight des Tages", placeholder: "Was war heute richtig gut?", text: $draft.highlight, minLines: 2)
                    if shows("drained") {
                        JournalField(label: "Was hat Energie gekostet?", placeholder: "Und was davon kann ich ändern?", text: $draft.drained)
                    }
                    JournalField(label: "Morgen wichtig", placeholder: "Die eine Sache für morgen…", text: $draft.tomorrow)
                }
            }
            finishButton(evening: true)
        }
    }

    // MARK: - Notizen

    var notesPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            JournalSection(title: "Notizen") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "clock").font(.system(size: 12)).foregroundStyle(.secondary)
                        TextField("Schnellnotiz mit Uhrzeit…", text: $quickNote)
                            .textFieldStyle(.plain).font(.small)
                            .onSubmit(addQuickNote)
                    }
                    .padding(.horizontal, 12).frame(minHeight: 38)
                    .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    TextField("Alles, was dir heute durch den Kopf geht. Markdown geht auch.", text: $draft.notes, axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit(14...)
                        .padding(12)
                        .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
    }

    func addQuickNote() {
        let t = quickNote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let line = "- \(DateText.timeString(from: Date())) \(t)"
        let base = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.notes = base.isEmpty ? line : base + "\n" + line
        quickNote = ""
    }

    // MARK: - Abschließen

    func finishButton(evening: Bool) -> some View {
        let done = evening ? draft.eveningDone : draft.done
        let at = evening ? draft.eveningDoneAt : draft.doneAt
        let color = evening ? JournalCalendar.eveningColor : Theme.accent
        return Group {
            if done {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 20)).foregroundStyle(Color(hex: "#30a46c"))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(evening ? "Abend abgeschlossen" : "Check-In erledigt").font(.cardHeading)
                        if let t = JournalMarkdown.time(at) {
                            Text("um \(t) Uhr · Du kannst trotzdem weiter schreiben.").font(.meta).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if !evening && isToday {
                        Button("Zum Abend") { withAnimation(.snappy(duration: 0.2)) { tab = "evening" } }
                            .buttonStyle(.plain).font(.small).foregroundStyle(Theme.accent)
                    }
                }
                .card()
            } else {
                Button { evening ? finishEvening() : finishMorning() } label: {
                    Label(evening ? "Abend abschließen" : "Check-In abschließen", systemImage: "checkmark")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity).frame(height: 46)
                        .foregroundStyle(.white)
                        .background(color, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .hoverTint(RoundedRectangle(cornerRadius: 14, style: .continuous), color: .white, 0.12)
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 4)
    }

    func finishMorning() {
        withAnimation(.snappy) {
            draft.done = true
            draft.doneAt = TaskStore.nowMs()
        }
        flush()
        // Die wiederkehrende Aufgabe „Morning Check-In“ gleich mit abhaken
        if isToday, let t = store.today.first(where: Self.isCheckInTask) { store.toggleDone(t) }
        if isToday { store.markCheckInRoutineDone() }   // Routine „Morning Check-In“ zählt mit
    }

    func finishEvening() {
        withAnimation(.snappy) {
            draft.eveningDone = true
            draft.eveningDoneAt = TaskStore.nowMs()
        }
        flush()
    }

    static func isCheckInTask(_ t: TaskItem) -> Bool {
        let s = t.title.lowercased()
        return s.contains("check-in") || s.contains("check in") || s.contains("checkin") || s.contains("morning check")
    }

    // MARK: Laden + Speichern

    func load() {
        draft = journal.entry(day)
        dirty = false
    }

    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { flush() }
        }
    }

    func flush() {
        saveTask?.cancel()
        guard dirty || draft != journal.entry(draft.date) else { return }
        guard !draft.isEmpty || journal.entries[draft.date] != nil else { dirty = false; return }
        journal.save(draft)
        dirty = false
    }

    // MARK: Text

    static let longFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.setLocalizedDateFormatFromTemplate("EEEE d MMMM")
        return f
    }()
    static func longDate(_ day: String) -> String {
        guard let d = DateText.date(from: day) else { return day }
        return longFormatter.string(from: d)
    }
}

// MARK: - Bausteine

/// Schlichte Karte mit Titel
struct JournalSection<C: View>: View {
    let title: String
    @ViewBuilder var content: C

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.cardHeading)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

struct MoodButton: View {
    let value: Int
    let selected: Bool
    let action: () -> Void

    var body: some View {
        let c = Color(hex: Mood.colors[value - 1])
        Button(action: action) {
            VStack(spacing: 3) {
                Text(Mood.faces[value - 1]).font(.system(size: 24))
                    .grayscale(selected ? 0 : 0.6).opacity(selected ? 1 : 0.7)
                Text(Mood.labels[value - 1]).font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(selected ? c : Color.secondary)
            }
            .frame(maxWidth: .infinity).frame(height: 58)
            .background(selected ? c.opacity(0.14) : Theme.fieldBox, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(selected ? c.opacity(0.6) : .clear, lineWidth: 1.5))
            .scaleEffect(selected ? 1.04 : 1)
            .animation(.snappy(duration: 0.2), value: selected)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct StatChip: View {
    let symbol: String?
    let value: String
    let label: String
    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(.secondary) }
            Text(value).font(.system(size: 13, weight: .semibold))
            Text(label).font(.meta).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10).frame(height: 30)
        .background(Theme.field, in: Capsule())
    }
}

/// Mehrzeiliges Textfeld mit kleinem Label
struct JournalField: View {
    let label: String?
    let placeholder: String
    @Binding var text: String
    var minLines = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let label { CardLabel(label) }
            TextField(placeholder, text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(minLines...12)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }
}

