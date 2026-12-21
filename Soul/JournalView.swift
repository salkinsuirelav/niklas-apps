// JournalView.swift – „Journal“: Startseite mit Kalender-Übersicht
//
// Aufbau:
//   Heute-Karte  – Morgen-Check-In und Abend-Reflexion als zwei Knöpfe (der passende zur Tageszeit ist hervorgehoben),
//                  die eine Sache von heute zum Abhaken und Schnellnotizen „über den Tag“.
//   Kalender     – Monat, jeder Tag mit Stimmungsfarbe und zwei Punkten (☀︎ Morgen, ☾ Abend). Tippen öffnet den Tag.
//   Seite        – Serie, Monatszahlen, Stimmung 14 Tage, letzte Einträge.
//   Export       – Zeitraum als Markdown (JournalExport.swift).
// Ein geöffneter Tag ist JournalDayView (JournalDayView.swift) mit Morgen / Abend / Notizen.
//
// iPhone: eine Spalte. Mac: links Heute + Kalender, rechts 300 pt Seitenleiste.

import SwiftUI

struct JournalView: View {
    let store: TaskStore
    @State private var journal = JournalStore()
    @State private var openDay: String?
    @State private var openTab = "morning"
    @State private var month = String(DateText.today().prefix(8)) + "01"
    @State private var exportOpen = false

    var body: some View {
        Group {
            if let d = openDay {
                JournalDayView(store: store, journal: journal,
                               day: Binding(get: { d }, set: { openDay = $0 }),
                               tab: $openTab,
                               onClose: { withAnimation(.snappy(duration: 0.25)) { openDay = nil } })
                    .transition(.opacity)
            } else {
                home.transition(.opacity)
            }
        }
        .onAppear { journal.start() }
        .sheet(isPresented: $exportOpen) { JournalExportSheet(journal: journal) }
    }

    func open(_ day: String, tab: String? = nil) {
        openTab = tab ?? JournalDayView.defaultTab(for: day, entry: journal.entry(day))
        withAnimation(.snappy(duration: 0.25)) { openDay = day }
    }

    // MARK: Startseite

    @ViewBuilder var home: some View {
        #if os(macOS)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                HStack(alignment: .top, spacing: 20) {
                    VStack(spacing: 14) {
                        JournalTodayCard(journal: journal, open: open)
                        JournalCalendar(journal: journal, month: $month, open: { open($0) })
                    }
                    .frame(maxWidth: 680)
                    JournalSide(journal: journal, open: { open($0) })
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
                    JournalTodayCard(journal: journal, open: open)
                    JournalCalendar(journal: journal, month: $month, open: { open($0) })
                    JournalSide(journal: journal, open: { open($0) })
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
        PageHeader(title: "Journal", subtitle: JournalDayView.longDate(DateText.today())) {
            HeadButton(title: "Export", symbol: "square.and.arrow.up") { exportOpen = true }
        }
    }
}

// MARK: - Heute

struct JournalTodayCard: View {
    let journal: JournalStore
    let open: (String, String?) -> Void
    @State private var note = ""

    var body: some View {
        let t0 = DateText.today()
        let e = journal.entry(t0)
        let evening = Calendar.current.component(.hour, from: Date()) >= 16
        let noteLines = e.notes.split(separator: "\n").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Heute").font(.sectionTitle)
                Spacer()
                let s = journal.streak()
                if s > 0 {
                    Text("🔥 \(s) \(s == 1 ? "Tag" : "Tage")").font(.meta).foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 10) {
                SessionTile(symbol: "sun.max.fill", title: "Morgen-Check-In", color: Color(hex: "#f5a623"),
                            status: morningStatus(e), done: e.done, highlighted: !evening && !e.done) { open(t0, "morning") }
                SessionTile(symbol: "moon.stars.fill", title: "Abend-Reflexion", color: Color(hex: "#6e56cf"),
                            status: eveningStatus(e, evening: evening), done: e.eveningDone, highlighted: evening && !e.eveningDone) { open(t0, "evening") }
            }

            if !e.focus.isEmpty {
                Button {
                    var x = journal.entry(t0)
                    x.focusDone = x.focusDone == true ? nil : true
                    journal.save(x)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: e.focusDone == true ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 18))
                            .foregroundStyle(e.focusDone == true ? Color(hex: "#30a46c") : Color.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Die eine Sache").font(.meta).foregroundStyle(.secondary)
                            Text(e.focus).font(.system(size: 14, weight: .medium))
                                .strikethrough(e.focusDone == true, color: .secondary)
                                .foregroundStyle(Color.primary)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            // Schnellnotizen über den Tag
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    CardLabel("Notizen über den Tag")
                    Spacer()
                    if !noteLines.isEmpty {
                        Button("Alle") { open(t0, "notes") }.buttonStyle(.plain).font(.meta).foregroundStyle(Theme.accent)
                    }
                }
                ForEach(Array(noteLines.suffix(4).enumerated()), id: \.offset) { _, line in
                    Text(line.hasPrefix("- ") ? String(line.dropFirst(2)) : line)
                        .font(.small).foregroundStyle(.secondary).lineLimit(2)
                }
                HStack(spacing: 8) {
                    Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
                    TextField("Gedanke festhalten…", text: $note)
                        .textFieldStyle(.plain).font(.small)
                        .onSubmit(addNote)
                    if !note.isEmpty {
                        Button(action: addNote) {
                            Image(systemName: "arrow.up.circle.fill").font(.system(size: 20)).foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12).frame(minHeight: 38)
                .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    func addNote() {
        journal.addNote(note)
        note = ""
    }

    func morningStatus(_ e: JournalEntry) -> String {
        if e.done { return "Erledigt" + (JournalMarkdown.time(e.doneAt).map { " · \($0)" } ?? "") }
        let n = e.steps.filter { $0 }.count
        return n == 0 ? "5 Minuten für einen klaren Tag" : "\(n) von 5 ausgefüllt"
    }

    func eveningStatus(_ e: JournalEntry, evening: Bool) -> String {
        if e.eveningDone { return "Erledigt" + (JournalMarkdown.time(e.eveningDoneAt).map { " · \($0)" } ?? "") }
        let n = e.eveningSteps.filter { $0 }.count
        if n > 0 { return "\(n) von 4 ausgefüllt" }
        return evening ? "Wie war dein Tag?" : "Heute Abend"
    }
}

/// Großer Knopf für Morgen bzw. Abend
struct SessionTile: View {
    let symbol: String
    let title: String
    let color: Color
    let status: String
    let done: Bool
    let highlighted: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: symbol).font(.system(size: 18))
                        .foregroundStyle(highlighted ? Color.white : color)
                    Spacer()
                    Image(systemName: done ? "checkmark.circle.fill" : "chevron.right")
                        .font(.system(size: done ? 16 : 12, weight: .semibold))
                        .foregroundStyle(highlighted ? Color.white.opacity(0.85) : done ? Color(hex: "#30a46c") : Color.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(highlighted ? Color.white : Color.primary)
                    Text(status).font(.meta)
                        .foregroundStyle(highlighted ? Color.white.opacity(0.85) : Color.secondary)
                        .lineLimit(1).minimumScaleFactor(0.85)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(highlighted ? color : color.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .hoverTint(RoundedRectangle(cornerRadius: 14, style: .continuous), color: highlighted ? .white : .primary, 0.08)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Kalender

struct JournalCalendar: View {
    let journal: JournalStore
    @Binding var month: String          // "YYYY-MM-01"
    let open: (String) -> Void

    static let morningColor = Color(hex: "#f5a623")
    static let eveningColor = Color(hex: "#6e56cf")

    nonisolated(unsafe) static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.setLocalizedDateFormatFromTemplate("LLLL yyyy")
        return f
    }()

    #if os(macOS)
    let cellHeight: CGFloat = 54
    #else
    let cellHeight: CGFloat = 46
    #endif

    var body: some View {
        let t0 = DateText.today()
        let lead = DateText.weekday(month)
        let next = DateText.addMonths(month, 1)
        let count = DateText.parts(DateText.addDays(next, -1))?.d ?? 30
        let days = (0..<count).map { DateText.addDays(month, $0) }
        let cells: [String?] = Array(repeating: nil, count: lead) + days.map { Optional($0) }
        let inMonth = days.compactMap { journal.entries[$0] }.filter { !$0.isEmpty }
        let moods = inMonth.map(\.anyMood).filter { $0 > 0 }

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Text(DateText.date(from: month).map { Self.monthFormatter.string(from: $0) } ?? month)
                    .font(.sectionTitle)
                Spacer()
                if month != String(t0.prefix(8)) + "01" {
                    Button("Heute") { withAnimation(.snappy) { month = String(t0.prefix(8)) + "01" } }
                        .buttonStyle(.plain).font(.small).foregroundStyle(Theme.accent)
                        .padding(.trailing, 4)
                }
                arrow("chevron.left") { month = DateText.addMonths(month, -1) }
                arrow("chevron.right") { month = DateText.addMonths(month, 1) }
                    .disabled(next > t0).opacity(next > t0 ? 0.35 : 1)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], id: \.self) {
                    Text($0).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                ForEach(cells.indices, id: \.self) { i in
                    if let d = cells[i] {
                        cell(d, today: t0)
                    } else {
                        Color.clear.frame(height: cellHeight)
                    }
                }
            }

            HStack(spacing: 14) {
                legend(Self.morningColor, "\(inMonth.filter(\.done).count) Morgen")
                legend(Self.eveningColor, "\(inMonth.filter(\.eveningDone).count) Abend")
                if !moods.isEmpty {
                    let avg = Int((Double(moods.reduce(0, +)) / Double(moods.count)).rounded())
                    Text("Ø \(Mood.faces[max(1, min(5, avg)) - 1])").font(.meta).foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .animation(.snappy(duration: 0.2), value: month)
    }

    func cell(_ d: String, today t0: String) -> some View {
        let e = journal.entries[d]
        let m = e?.anyMood ?? 0
        let future = d > t0
        let isToday = d == t0
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button { open(d) } label: {
            VStack(spacing: 5) {
                Text("\(DateText.parts(d)?.d ?? 0)")
                    .font(.system(size: 13, weight: isToday ? .bold : .medium)).monospacedDigit()
                    .foregroundStyle(isToday ? Theme.accent : future ? Color.secondary.opacity(0.5) : Color.primary)
                HStack(spacing: 3) {
                    dot(Self.morningColor, done: e?.done == true, started: e?.hasMorning == true)
                    dot(Self.eveningColor, done: e?.eveningDone == true, started: e?.hasEvening == true)
                    if e?.hasNotes == true {
                        Circle().fill(Color.secondary.opacity(0.5)).frame(width: 4, height: 4)
                    }
                }
                .frame(height: 6)
            }
            .frame(maxWidth: .infinity).frame(height: cellHeight)
            .background(m > 0 ? Color(hex: Mood.colors[m - 1]).opacity(0.14) : Theme.fieldBox.opacity(future ? 0.4 : 1), in: shape)
            .overlay(shape.strokeBorder(isToday ? Theme.accent : Color.clear, lineWidth: 1.5))
            .hoverTint(shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(future)
    }

    @ViewBuilder func dot(_ c: Color, done: Bool, started: Bool) -> some View {
        if done {
            Circle().fill(c).frame(width: 6, height: 6)
        } else if started {
            Circle().strokeBorder(c, lineWidth: 1.2).frame(width: 6, height: 6)
        }
    }

    func legend(_ c: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(c).frame(width: 6, height: 6)
            Text(text).font(.meta).foregroundStyle(.secondary)
        }
    }

    func arrow(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                .frame(width: 28, height: 28)
                .background(Theme.field, in: Circle())
                .hoverTint(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Seite rechts (Mac) bzw. unten (iPhone): Zahlen, Stimmung 14 Tage, letzte Einträge

struct JournalSide: View {
    let journal: JournalStore
    let open: (String) -> Void

    var body: some View {
        let t0 = DateText.today()
        let days = (0..<14).map { DateText.addDays(t0, $0 - 13) }
        let monthPrefix = String(t0.prefix(8))
        let thisMonth = journal.entries.values.filter { $0.date.hasPrefix(monthPrefix) && !$0.isEmpty }.count
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                stat("\(journal.streak())", "Serie (Tage)")
                stat("\(thisMonth)", "Einträge im Monat")
            }

            VStack(alignment: .leading, spacing: 12) {
                PanelLabel("Stimmung · 14 Tage")
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(days, id: \.self) { d in
                        let e = journal.entries[d]
                        let m = e?.anyMood ?? 0
                        Button { open(d) } label: {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(m > 0 ? Color(hex: Mood.colors[m - 1]) : Color.secondary.opacity(0.15))
                                .frame(height: m > 0 ? CGFloat(14 + m * 11) : 8)
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(height: 70, alignment: .bottom)
            }
            .padding(16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))

            let past = journal.recent(6)
            if !past.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    PanelLabel("Letzte Einträge")
                    ForEach(past, id: \.date) { e in
                        Button { open(e.date) } label: { row(e) }.buttonStyle(.plain)
                    }
                }
                .padding(16)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            }
        }
    }

    func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.bigNumber).monospacedDigit()
            Text(label).font(.meta).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    func row(_ e: JournalEntry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(e.anyMood > 0 ? Mood.faces[e.anyMood - 1] : "·").font(.system(size: 17)).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(DateText.label(e.date)).font(.system(size: 13, weight: .medium))
                    if e.done { Circle().fill(JournalCalendar.morningColor).frame(width: 5, height: 5) }
                    if e.eveningDone { Circle().fill(JournalCalendar.eveningColor).frame(width: 5, height: 5) }
                }
                if !e.preview.isEmpty {
                    Text(e.preview).font(.meta).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .hoverTint(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
    }
}
