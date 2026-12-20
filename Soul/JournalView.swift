// JournalView.swift – „Journal“: das tägliche Morning Check-In als eigene Seite
//
// Ablauf (5 Bausteine, oben als Ring):
//   1. Wie startest du?  – Stimmung, Energie, Schlaf
//   2. Rückblick gestern – Zahlen aus Soul (erledigt, Fokuszeit), „Eine Sache“ von gestern geschafft?, was lief gut / was nehme ich mit
//   3. Dankbar für       – 3 Zeilen
//   4. Heute             – die eine Sache, 3 Wins (Körper, Geist, Seele), heutige Aufgaben + schnell anlegen
//   5. Frage des Tages   – wechselt täglich
// „Check-In abschließen“ markiert den Tag als erledigt und hakt die wiederkehrende Morning-Check-In-Aufgabe ab.
// Alles speichert automatisch (kurz nach dem Tippen).
//
// iPhone: eine Spalte. Mac: Formular links, rechts Serie, Stimmungsverlauf und frühere Einträge.

import SwiftUI

struct JournalView: View {
    let store: TaskStore
    @State private var journal = JournalStore()
    @State private var day = DateText.today()
    @State private var draft = JournalEntry(date: DateText.today())
    @State private var dirty = false            // lokal geändert, noch nicht gespeichert
    @State private var saveTask: Task<Void, Never>?
    @State private var newTask = ""

    var body: some View {
        content
            .onAppear { journal.start(); load() }
            .onChange(of: day) { flush(); load() }
            .onChange(of: journal.entries[day]) { if !dirty { load() } }
            .onChange(of: draft) {
                guard draft != journal.entry(day) else { return }
                dirty = true
                scheduleSave()
            }
            .onDisappear { flush() }
    }

    // MARK: Aufbau

    @ViewBuilder var content: some View {
        #if os(macOS)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                HStack(alignment: .top, spacing: 20) {
                    form.frame(maxWidth: 680)
                    JournalSide(journal: journal, day: $day)
                        .frame(width: 300)
                }
            }
            .page()
            .padding(.bottom, 40)
        }
        .scrollIndicators(.automatic)
        #else
        MaybeStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Gap.section) {
                    header
                    form
                    JournalSide(journal: journal, day: $day)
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

    var header: some View {
        PageHeader(title: "Journal", subtitle: Self.longDate(day)) {
            HStack(spacing: 6) {
                navButton("chevron.left") { day = DateText.addDays(day, -1) }
                if day != DateText.today() {
                    HeadButton(title: "Heute") { day = DateText.today() }
                }
                navButton("chevron.right") { day = DateText.addDays(day, 1) }
                    .disabled(day >= DateText.today())
                    .opacity(day >= DateText.today() ? 0.35 : 1)
            }
        }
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

    var form: some View {
        VStack(alignment: .leading, spacing: 14) {
            JournalHero(entry: draft, streak: journal.streak(), isToday: day == DateText.today())
            startCard
            yesterdayCard
            gratitudeCard
            todayCard
            promptCard
            finishButton
        }
    }

    // MARK: 1. Wie startest du?

    var startCard: some View {
        JournalCard(number: 1, title: "Wie startest du?", symbol: "sunrise") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    CardLabel("Stimmung")
                    HStack(spacing: 8) {
                        ForEach(1...5, id: \.self) { v in
                            MoodButton(value: v, selected: draft.mood == v) {
                                draft.mood = draft.mood == v ? 0 : v
                            }
                        }
                    }
                }
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        CardLabel("Energie")
                        HStack(spacing: 4) {
                            ForEach(1...5, id: \.self) { v in
                                Button { draft.energy = draft.energy == v ? 0 : v } label: {
                                    Image(systemName: v <= draft.energy ? "bolt.fill" : "bolt")
                                        .font(.system(size: 17))
                                        .foregroundStyle(v <= draft.energy ? Color(hex: "#e2a336") : Color.secondary.opacity(0.5))
                                        .frame(width: 30, height: 30)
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
                            Text(draft.sleep == 0 ? "–" : Self.hours(draft.sleep))
                                .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                                .frame(minWidth: 52)
                            stepButton("plus") { draft.sleep = min(14, draft.sleep == 0 ? 7 : draft.sleep + 0.5) }
                        }
                    }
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

    // MARK: 2. Rückblick gestern

    var yesterdayCard: some View {
        let y = DateText.addDays(day, -1)
        let doneCount = store.tasks.filter { t in
            guard t.isDone, let at = t.doneAt else { return false }
            return at >= Clock.ms(of: y) && at < Clock.ms(of: day)
        }.count
        let focusMs = store.tracked(from: y, to: day)
        let prev = journal.entry(y)
        return JournalCard(number: 2, title: "Rückblick gestern", symbol: "arrow.uturn.backward") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    StatChip(symbol: "checkmark.circle", value: "\(doneCount)", label: "erledigt")
                    StatChip(symbol: "timer", value: focusMs > 0 ? Fmt.hours(focusMs) : "0h", label: "Fokus")
                    if prev.mood > 0 {
                        StatChip(symbol: nil, value: Mood.faces[prev.mood - 1], label: "Stimmung")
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

    func setFocusDone(_ y: String, _ v: Bool) {
        var e = journal.entry(y)
        e.focusDone = e.focusDone == v ? nil : v
        journal.save(e)
    }

    // MARK: 3. Dankbar

    var gratitudeCard: some View {
        JournalCard(number: 3, title: "Dankbar für", symbol: "heart") {
            VStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { i in
                    HStack(spacing: 10) {
                        Text("\(i + 1)").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                            .frame(width: 22, height: 22).background(Theme.field, in: Circle())
                        TextField(["Ein Mensch…", "Ein Moment…", "Etwas Kleines…"][i], text: $draft.gratitude[i], axis: .vertical)
                            .textFieldStyle(.plain)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 9)
                    .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
    }

    // MARK: 4. Heute

    static let winInfo: [(String, String, String, String)] = [
        ("Körper", "figure.run", "#30a46c", "Sport, Bewegung…"),
        ("Geist", "brain.head.profile", "#0090ff", "Etwas, das Spaß macht…"),
        ("Seele", "leaf", "#8e4ec6", "Meditation, Ruhe…"),
    ]

    var todayCard: some View {
        JournalCard(number: 4, title: day == DateText.today() ? "Heute" : "Plan für den Tag", symbol: "target") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    CardLabel("Die eine Sache")
                    TextField("Wenn ich heute nur eins schaffe, dann…", text: $draft.focus, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 17, weight: .semibold))
                        .padding(12)
                        .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.accent.opacity(0.25)))
                }
                VStack(alignment: .leading, spacing: 6) {
                    CardLabel("3 Wins")
                    ForEach(0..<3, id: \.self) { i in
                        let w = Self.winInfo[i]
                        HStack(spacing: 10) {
                            Image(systemName: w.1).font(.system(size: 14)).foregroundStyle(Color(hex: w.2))
                                .frame(width: 28, height: 28)
                                .background(Color(hex: w.2).opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(w.0).font(.meta).foregroundStyle(.secondary)
                                TextField(w.3, text: $draft.wins[i]).textFieldStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                if day == DateText.today() { todayTasks }
            }
        }
    }

    /// Termine + Heute-Liste aus Soul, abhaken und schnell neue anlegen
    var todayTasks: some View {
        let appts = store.appointmentsToday.filter { !$0.isDone }
        let list = Array(store.todayList.filter { !isCheckInTask($0) }.prefix(6))
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                CardLabel("Auf dem Plan")
                Spacer()
                Text("\(appts.count + store.todayList.count) offen").font(.meta).foregroundStyle(.secondary)
            }
            ForEach(appts + list) { t in
                Button { store.toggleDone(t) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "circle").font(.system(size: 15)).foregroundStyle(.secondary)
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

    // MARK: 5. Frage des Tages

    var promptCard: some View {
        JournalCard(number: 5, title: "Frage des Tages", symbol: "sparkles") {
            VStack(alignment: .leading, spacing: 10) {
                Text(DailyPrompt.of(day))
                    .font(.system(size: 16, weight: .medium, design: .serif))
                    .italic()
                    .fixedSize(horizontal: false, vertical: true)
                JournalField(label: nil, placeholder: "Einfach drauflos schreiben…", text: $draft.answer, minLines: 3)
            }
        }
    }

    // MARK: Abschließen

    var finishButton: some View {
        Group {
            if draft.done {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 20)).foregroundStyle(Color(hex: "#30a46c"))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Check-In erledigt").font(.cardHeading)
                        if let at = draft.doneAt {
                            Text("um \(DateText.timeString(from: Date(timeIntervalSince1970: at / 1000))) Uhr · Du kannst trotzdem weiter schreiben.").font(.meta).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("Wieder öffnen") { draft.done = false; draft.doneAt = nil }
                        .buttonStyle(.plain).font(.small).foregroundStyle(.secondary)
                }
                .card()
            } else {
                Button(action: finish) {
                    Label("Check-In abschließen", systemImage: "checkmark")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity).frame(height: 46)
                        .foregroundStyle(.white)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .hoverTint(RoundedRectangle(cornerRadius: 14, style: .continuous), color: .white, 0.12)
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 4)
    }

    func finish() {
        withAnimation(.snappy) {
            draft.done = true
            draft.doneAt = TaskStore.nowMs()
        }
        flush()
        // Die wiederkehrende Aufgabe „Morning Check-In“ gleich mit abhaken
        if day == DateText.today(), let t = store.today.first(where: isCheckInTask) { store.toggleDone(t) }
        if day == DateText.today() { store.markCheckInRoutineDone() }   // Routine „Morning Check-In“ zählt mit
    }

    func isCheckInTask(_ t: TaskItem) -> Bool {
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
        guard dirty || draft.done != journal.entry(draft.date).done else { return }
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
    static func hours(_ h: Double) -> String {
        h.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(h)) h" : String(format: "%.1f h", h).replacingOccurrences(of: ".", with: ",")
    }
}

// MARK: - Bausteine

/// Oben: Begrüßung, Serie, Fortschrittsring
struct JournalHero: View {
    let entry: JournalEntry
    let streak: Int
    let isToday: Bool

    var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return h < 11 ? "Guten Morgen" : h < 17 ? "Hallo" : "Guten Abend"
    }

    var body: some View {
        let steps = entry.steps
        let done = steps.filter { $0 }.count
        HStack(spacing: 16) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.25), lineWidth: 6)
                Circle().trim(from: 0, to: CGFloat(done) / CGFloat(steps.count))
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(entry.done ? "✓" : "\(done)/\(steps.count)")
                    .font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
            }
            .frame(width: 58, height: 58)
            .animation(.snappy, value: done)

            VStack(alignment: .leading, spacing: 4) {
                Text(isToday ? greeting : "Check-In vom \(JournalView.longDate(entry.date))")
                    .font(.system(size: 19, weight: .bold)).foregroundStyle(.white)
                Text(entry.done ? "Erledigt. Stark." : isToday ? "5 Minuten für einen klaren Tag." : "Nachträglich ansehen oder ergänzen.")
                    .font(.small).foregroundStyle(.white.opacity(0.85))
            }
            Spacer(minLength: 8)
            if streak > 0 {
                VStack(spacing: 0) {
                    Text("🔥").font(.system(size: 22))
                    Text("\(streak)").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                    Text(streak == 1 ? "Tag" : "Tage").font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.8))
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            LinearGradient(colors: [Color(hex: "#f9b98a"), Color(hex: "#f7a1c4"), Color(hex: "#8fb8f4")],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius + 2, style: .continuous))
        .shadow(color: Color(hex: "#f7a1c4").opacity(0.35), radius: 12, y: 6)
    }
}

/// Karte mit Nummer + Titel
struct JournalCard<C: View>: View {
    let number: Int
    let title: String
    let symbol: String
    @ViewBuilder var content: C

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
                    .frame(width: 26, height: 26)
                    .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(title).font(.cardHeading)
                Spacer()
                Text("\(number)/5").font(.meta).foregroundStyle(.tertiary).monospacedDigit()
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 6, y: 1)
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

// MARK: - Seite rechts (Mac) bzw. unten (iPhone): Serie, Stimmung 14 Tage, frühere Einträge

struct JournalSide: View {
    let journal: JournalStore
    @Binding var day: String

    var body: some View {
        let t0 = DateText.today()
        let days = (0..<14).map { DateText.addDays(t0, $0 - 13) }
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    PanelLabel("Stimmung · 14 Tage")
                    Spacer()
                    Text("\(days.filter { journal.entries[$0]?.done == true }.count)/14 ✓").font(.meta).foregroundStyle(.secondary)
                }
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(days, id: \.self) { d in
                        let e = journal.entries[d]
                        let m = e?.mood ?? 0
                        Button { day = d } label: {
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(m > 0 ? Color(hex: Mood.colors[m - 1]) : Color.secondary.opacity(0.15))
                                    .frame(height: m > 0 ? CGFloat(14 + m * 11) : 8)
                                Circle().fill(e?.done == true ? Color(hex: "#30a46c") : Color.clear)
                                    .overlay(Circle().strokeBorder(d == day ? Color.primary.opacity(0.6) : Color.clear, lineWidth: 1.5))
                                    .frame(width: 6, height: 6)
                            }
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(height: 80, alignment: .bottom)
                .animation(.snappy, value: journal.entries.count)
            }
            .padding(16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))

            let past = journal.recent(5, before: day)
            if !past.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    PanelLabel("Frühere Einträge")
                    ForEach(past, id: \.date) { e in
                        Button { day = e.date } label: { pastRow(e) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(16)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            }
        }
    }

    func pastRow(_ e: JournalEntry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(e.mood > 0 ? Mood.faces[e.mood - 1] : "·").font(.system(size: 18)).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(DateText.label(e.date)).font(.system(size: 13, weight: .medium))
                let line = !e.focus.isEmpty ? e.focus : (e.good.isEmpty ? e.answer : e.good)
                if !line.isEmpty {
                    Text(line).font(.meta).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            if e.focusDone == true { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color(hex: "#30a46c")) }
        }
        .padding(8)
        .hoverTint(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
    }
}
