// PlanView.swift – "Woche planen": eine Spalte pro Tag (wie viewPlan() in views.js)
//
// Bedienung:
//   • Jeder Tag hat drei Abschnitte: Termine (kompakt, nach Uhrzeit), Routinen (kompakt, einklappbar), Aufgaben (Karten)
//   • Karte gedrückt halten und auf einen anderen Tag ziehen → verschiebt die Aufgabe
//   • Bei "Eigene" auf eine Karte ziehen → landet genau davor (eigene Reihenfolge)
//   • "+ Aufgabe" unter jedem Tag → neue Aufgabe für diesen Tag
//   • Langes Drücken (Kontextmenü) → Morgen, Nächste Woche, In Eingang, Löschen

import SwiftUI

struct PlanView: View {
    let store: TaskStore
    @AppStorage("sortMode") private var sortRaw = PlanSort.time.rawValue
    @AppStorage("planHideRepeat") private var hideRepeat = false
    @AppStorage("workStart") private var workStart = 9
    @AppStorage("workEnd") private var workEnd = 17
    @State private var start = DateText.today()
    @State private var editing: TaskItem?

    var sort: PlanSort { PlanSort.from(sortRaw) }

    var body: some View {
        MaybeStack {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 12) {
                    #if os(macOS)
                    // Desktop wie die PWA: Sortierung + Blättern rechts im Kopf
                    PageHeader(title: "Woche planen", subtitle: rangeLabel) { controls }
                        .padding(.horizontal, Gap.page)
                    #else
                    PageHeader(title: "Woche planen", subtitle: rangeLabel)
                        .padding(.horizontal, Gap.page)
                    controls.padding(.horizontal, Gap.page)
                    #endif

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            // Inbox: immer ganz links – alles ohne Tag, zum Verplanen auf einen Tag ziehen
                            InboxColumn(store: store, onOpen: { editing = $0 })
                            if start <= DateText.today(), !overdue.isEmpty { overdueColumn }
                            ForEach(days, id: \.self) { d in
                                DayColumn(store: store, day: d, sort: sort, hideRepeat: hideRepeat, workStart: workStart, workEnd: workEnd,
                                          onOpen: { editing = $0 },
                                          onManual: { if sort != .manual { sortRaw = PlanSort.manual.rawValue } })
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.horizontal, Gap.page)
                    }
                    .scrollTargetBehavior(.viewAligned)
                }
                .padding(.bottom, 40)
            }
            .background(Theme.background)
            .hideBarUnlessPushed()
            .sheet(item: $editing) { t in
                TaskEditor(store: store, task: t, projects: store.activeProjects,
                           onSave: { store.update($0) }, onDelete: { store.delete(t) })
            }
        }
    }

    var days: [String] { (0..<7).map { DateText.addDays(start, $0) } }
    var overdue: [TaskItem] { hideRepeat ? store.overdue.filter { $0.repeatRule.isEmpty } : store.overdue }

    /// Sortierung + Wochen blättern
    var controls: some View {
        HStack(spacing: 10) {
            #if os(macOS)
            PillSegment(options: PlanSort.allCases.map { ($0.rawValue, $0.label) },
                        selection: Binding(get: { sort.rawValue }, set: { sortRaw = $0 }))
            #else
            Picker("Sortierung", selection: Binding(get: { sort.rawValue }, set: { sortRaw = $0 })) {
                ForEach(PlanSort.allCases) { Text($0.label).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 140)
            #endif
            // Wiederkehrende Aufgaben ein-/ausblenden
            Button { withAnimation(.snappy(duration: 0.2)) { hideRepeat.toggle() } } label: {
                Image(systemName: "repeat")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(hideRepeat ? Color.secondary : Theme.accent)
                    .frame(width: 32, height: 32)
                    .background(hideRepeat ? Theme.card : Theme.accent.opacity(0.14), in: Circle())
                    .overlay {
                        if hideRepeat {
                            Rectangle().fill(Color.secondary).frame(width: 1.5, height: 20).rotationEffect(.degrees(-45))
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(hideRepeat ? "Wiederkehrende einblenden" : "Wiederkehrende ausblenden")
            .help(hideRepeat ? "Wiederkehrende einblenden" : "Wiederkehrende ausblenden")
            #if os(iOS)
            Spacer(minLength: 0)
            #endif
            circleButton("chevron.left") { start = DateText.addDays(start, -7) }
            Button("Heute") { start = DateText.today() }
                .buttonStyle(.plain)
                .font(.small).padding(.horizontal, 12).padding(.vertical, 7)
                .background(Theme.card, in: Capsule())
                .hoverTint(Capsule())
            circleButton("chevron.right") { start = DateText.addDays(start, 7) }
        }
    }

    func circleButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32).background(Theme.card, in: Circle())
                .hoverTint(Circle())
        }
        .buttonStyle(.plain)
    }

    var overdueColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Überfällig").font(.cardHeading).foregroundStyle(.red)
                Spacer()
                Text("\(overdue.count)").foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6).padding(.top, 4)
            ForEach(overdue) { t in
                PlanCard(store: store, task: t, showDate: true) { editing = t }
            }
        }
        .padding(10)
        .frame(width: PlanView.columnWidth)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    static var columnWidth: CGFloat {
        #if os(iOS)
        250
        #else
        230      // .board { grid-auto-columns: minmax(230px, 1fr) }
        #endif
    }

    var rangeLabel: String {
        guard let a = DateText.date(from: start), let b = DateText.date(from: DateText.addDays(start, 6)) else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.setLocalizedDateFormatFromTemplate("d MMM")
        return "\(f.string(from: a)) – \(f.string(from: b))"
    }
}

// MARK: - Eine Tages-Spalte

struct DayColumn: View {
    let store: TaskStore
    let day: String
    let sort: PlanSort
    var hideRepeat = false
    let workStart: Int
    let workEnd: Int
    let onOpen: (TaskItem) -> Void
    let onManual: () -> Void
    @State private var newTitle = ""
    @State private var targeted = false
    @State private var dropBefore: String?     // über welcher Karte gerade der Einfüge-Balken steht
    @State private var editingRoutine: Routine?
    /// Gilt für alle Tage gemeinsam, damit die Spalten gleich aufgebaut bleiben
    @AppStorage("planRoutinesCollapsed") private var routinesCollapsed = false

    var body: some View {
        let isToday = day == DateText.today()
        let s = PlanSections(store.planItems(day, sort, hideRepeat: hideRepeat))
        VStack(alignment: .leading, spacing: 8) {
            // Kopf: "Heute 5" (geschätzte Dauer / Tagesauslastung gibt es nicht mehr)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(isToday ? "Heute" : weekdayShort).font(.cardHeading)
                Text(dayNumber).font(.cardHeading.monospacedDigit()).foregroundStyle(isToday ? Theme.accent : .secondary)
                Spacer()
            }
            .padding(.bottom, 2)

            if !s.events.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    PlanSectionLabel("Termine").padding(.bottom, 2)
                    // Immer nach Uhrzeit, deshalb kein Einsortieren per Ziehen
                    ForEach(s.events) { e in
                        PlanEventRow(store: store, task: e.task, day: day, occ: e.occ) { onOpen(e.task.at(e.occ)) }
                    }
                }
                .padding(.bottom, 6)
            }

            if !s.routines.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    routineHeader(s.routines).padding(.bottom, 2)
                    if !routinesCollapsed {
                        ForEach(s.routines) { x in
                            PlanRoutineRow(store: store, routine: x.routine, day: day, origin: x.origin) { editingRoutine = x.routine }
                                .modifier(DropBefore(id: x.id, current: $dropBefore, lineOffset: -4, onDrop: { drop($0, before: x.id) }))
                        }
                    }
                }
                .padding(.bottom, 6)
            }

            // Ohne Termine und Routinen ist die Spalte eindeutig, dann braucht es keine Überschrift
            if !s.events.isEmpty || !s.routines.isEmpty { PlanSectionLabel("Aufgaben") }
            TextField("+ Aufgabe", text: $newTitle)
                .textFieldStyle(.plain)
                .font(.small)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .submitLabel(.done)
                .onSubmit {
                    store.addOn(day: day, title: newTitle)
                    newTitle = ""
                }
            ForEach(s.tasks) { e in
                PlanCard(store: store, task: e.task, preview: e.preview, occ: e.occ) { onOpen(e.task.at(e.occ)) }
                    .modifier(DropBefore(id: e.id, current: $dropBefore, lineOffset: -6, onDrop: { drop($0, before: e.id) }))
            }
            // Über der freien Fläche: Balken am Ende der offenen Aufgaben
            if targeted && dropBefore == nil { DropLine() }
            ForEach(visible(store.planDone(day))) { t in
                PlanCard(store: store, task: t) { onOpen(t) }
            }
            // Freie Fläche unten, damit man auch in leere Tage gut fallen lassen kann
            Color.clear.frame(height: 60)
        }
        .padding(10)
        .frame(width: PlanView.columnWidth, alignment: .top)
        // Spalte = Karte (hero.css .col: Fläche, Ecken 16, ohne Rahmen)
        .background(
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .fill(targeted ? Theme.accent.opacity(0.10) : Theme.card)
        )
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    .stroke(Theme.accent.opacity(0.8), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            }
        }
        // Auf die Spalte fallen lassen = auf diesen Tag legen
        .dropDestination(for: String.self) { ids, _ in
            dropBefore = nil
            guard let raw = ids.first else { return false }
            return drop(raw, before: nil)
        } isTargeted: { targeted = $0 }
        .sheet(item: $editingRoutine) { r in
            RoutineEditor(store: store, routine: r)
        }
    }

    /// "Routinen 1/4" – antippen klappt den Abschnitt an allen Tagen ein oder aus
    func routineHeader(_ list: [PlanSections.RoutineEntry]) -> some View {
        Button { withAnimation(.snappy(duration: 0.2)) { routinesCollapsed.toggle() } } label: {
            HStack(spacing: 5) {
                PlanSectionLabel("Routinen")
                Text("\(list.filter { $0.routine.isOccurrenceDone($0.origin) }.count)/\(list.count)")
                    .font(.meta.monospacedDigit()).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(routinesCollapsed ? -90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(routinesCollapsed ? "Routinen ausklappen" : "Routinen einklappen")
        .help(routinesCollapsed ? "Routinen ausklappen" : "Routinen einklappen")
    }

    /// Karte (Aufgabe "id" oder Termin "occ|id|tag") in diese Spalte fallen lassen, vor `before` (nil = ans Ende)
    func drop(_ raw: String, before target: String?) -> Bool {
        var moving = raw
        let parts = raw.split(separator: "|").map(String.init)
        let isRoutine = parts.count == 3 && parts[0] == "rt"
        let isEvent = !isRoutine && store.task(parts.count == 3 ? parts[1] : raw)?.isEvent == true
        // Einsortieren nur innerhalb desselben Abschnitts. Sonst (z. B. Termin auf eine Aufgabe) nur den Tag wechseln.
        let before = target.flatMap { !isEvent && $0.hasPrefix("rt|") == isRoutine ? $0 : nil }
        if parts.count == 3, parts[0] == "rt" {
            // Routine-Termin: auf diesen Tag legen (Haken/Streak bleiben am ursprünglichen Tag)
            guard let r = store.routine(parts[1]) else { return false }
            if r.moves[parts[2]] ?? parts[2] != day { store.moveRoutine(r, origin: parts[2], to: day) }
        } else if parts.count == 3, parts[0] == "occ" {
            // Termin einer Serie an einen anderen Tag → nur diesen Termin verschieben (wird eine eigene Aufgabe)
            if parts[2] != day {
                guard let nid = store.moveOccurrence(parts[1], occ: parts[2], to: day) else { return false }
                moving = nid
            }
        } else if store.task(raw)?.date != day {
            store.move(raw, to: day, manual: false)
        }
        if isEvent { return true }     // Termine stehen immer nach Uhrzeit
        // Vor eine Karte gelegt → eigene Reihenfolge; ans Ende nur, wenn schon "Eigene" aktiv ist
        if before != nil || sort == .manual {
            store.reorderPlan(day, moving: moving, before: before, mode: sort)
        }
        if before != nil { onManual() }
        return true
    }

    func visible(_ list: [TaskItem]) -> [TaskItem] { hideRepeat ? list.filter { $0.repeatRule.isEmpty } : list }

    var weekdayShort: String { ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"][DateText.weekday(day)] }
    var dayNumber: String { String(Int(day.suffix(2)) ?? 0) }

    /// Grün = viel Luft, Blau = gut gefüllt, Orange = fast voll, Rot = zu viel
    func loadColor(_ pct: Double) -> Color {
        if pct > 1 { return .red }
        if pct >= 0.8 { return .orange }
        if pct >= 0.4 { return Theme.accent }
        return .green
    }
}

// MARK: - Inbox-Spalte (Aufgaben ohne Tag)

struct InboxColumn: View {
    let store: TaskStore
    let onOpen: (TaskItem) -> Void
    @State private var newTitle = ""
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Inbox").font(.cardHeading)
                Text("\(store.inbox.count)").font(.cardHeading.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.bottom, 2)

            TextField("+ Aufgabe", text: $newTitle)
                .textFieldStyle(.plain)
                .font(.small)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .submitLabel(.done)
                .onSubmit {
                    store.add(title: newTitle, date: nil, time: nil)
                    newTitle = ""
                }

            ForEach(store.inbox) { t in
                PlanCard(store: store, task: t) { onOpen(t) }
            }
            if targeted { DropLine() }
            Color.clear.frame(height: 60)
        }
        .padding(10)
        .frame(width: PlanView.columnWidth, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .fill(targeted ? Theme.accent.opacity(0.10) : Theme.card)
        )
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    .stroke(Theme.accent.opacity(0.8), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            }
        }
        // Zurück in die Inbox ziehen = Tag (und Uhrzeit) entfernen. Termine einer Serie gehen nicht.
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first, !id.hasPrefix("occ|"), let t = store.task(id), t.date != nil else { return false }
            store.moveToInbox(t)
            return true
        } isTargeted: { targeted = $0 }
    }
}

// MARK: - Kompakte Karte im Plan

struct PlanCard: View {
    let store: TaskStore
    let task: TaskItem
    var showDate = false
    var preview = false          // Vorschau einer Wiederholung (noch keine echte Aufgabe)
    var occ: String? = nil       // Tag dieses Termins (nur bei Vorschau) – zum einzeln Verschieben
    let onOpen: () -> Void

    var body: some View {
        let p = store.project(task.projectId)
        // Wie taskCard() in der PWA: Titel (+ ▶) oben, darunter Haken + Infos in einer Zeile
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 6) {
                Text(task.title)
                    .font(.system(size: 14.5, weight: .medium))
                    .strikethrough(task.isDone)
                    .foregroundStyle(task.isDone ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                // Künftige Termine einer Serie teilen sich die ID mit der echten Aufgabe → kein ▶/■,
                // sonst zeigt jeder Termin der Serie den laufenden Timer an
                if !task.isDone && !preview { PlayButton(store: store, task: task).padding(.top, -6).padding(.trailing, -6) }
            }
            HStack(spacing: 6) {
                // Jede Aufgabe hat den Haken (auch künftige einer Serie), Termine nur ein Kalender-Symbol
                if task.isEvent {
                    EventMark(size: 18)
                } else {
                    CheckButton(done: task.isDone, size: 18) {
                        if preview, let occ { store.completeOccurrence(task.id, occ: occ) } else { store.toggleDone(task) }
                    }
                }
                if let p {
                    HStack(spacing: 3) {
                        Image(systemName: p.symbol).foregroundStyle(p.color)
                        Text(p.name).lineLimit(1)
                    }
                }
                if let time = task.time { Text(time).monospacedDigit() }
                if showDate, let when = task.whenText { Text(when).foregroundStyle(.red) }
                Spacer(minLength: 0)
                if !task.attachments.isEmpty { Image(systemName: "paperclip") }
                if !task.repeatRule.isEmpty { Image(systemName: "repeat") }
            }
            .font(.meta)
            .foregroundStyle(.secondary)
        }
        .overlay(alignment: .leading) {
            if let p { RoundedRectangle(cornerRadius: 1.5).fill(p.color).frame(width: 3).padding(.leading, -8) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Wiederholungen sehen aus wie normale Aufgaben (nicht mehr ausgegraut) – antippen öffnet die Serie
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.fieldBox))
        .hoverTint(RoundedRectangle(cornerRadius: 12, style: .continuous), 0.04)
        .runningBorder(!preview && (store.isLive(task.id) || store.aiBusy.contains(task.id)),
                       color: store.aiBusy.contains(task.id) ? Theme.claude : (p?.color ?? Theme.accent), radius: 12)
        .opacity(task.isDone ? 0.6 : 1)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        // Ziehen geht an jedem Tag. Ein Termin einer Serie wird dabei einzeln verschoben ("occ|id|tag").
        .modifier(DraggableIf(enabled: !task.isDone, id: preview ? "occ|\(task.id)|\(occ ?? "")" : task.id))
        .contextMenu {
            PlanTaskMenu(store: store, task: task, occ: preview ? occ ?? "" : nil, onOpen: onOpen)
        }
    }
}

/// Kontextmenü für Aufgaben und Termine im Plan. occ = Tag eines künftigen Serientermins (Vorschau)
struct PlanTaskMenu: View {
    let store: TaskStore
    let task: TaskItem
    let occ: String?
    let onOpen: () -> Void

    var body: some View {
        if occ != nil {
            Button(action: onOpen) { Label("Bearbeiten", systemImage: "pencil") }
            Button(role: .destructive) { store.requestDelete(task.at(occ)) } label: { Label("Löschen", systemImage: "trash") }
        } else {
            Button { store.move(task.id, to: DateText.today(), manual: false) } label: { Label("Heute", systemImage: "sun.max") }
            if !task.isDone && !store.aiBusy.contains(task.id) {
                Button { store.sendToClaude(task) } label: { Label("An Claude geben", systemImage: "sparkles") }
            }
            Button { store.move(task.id, to: DateText.addDays(DateText.today(), 1), manual: false) } label: { Label("Morgen", systemImage: "arrow.right") }
            Button { store.move(task.id, to: DateText.addDays(task.date ?? DateText.today(), 7), manual: false) } label: { Label("Eine Woche später", systemImage: "calendar.badge.plus") }
            Button { store.move(task.id, to: nil, manual: false) } label: { Label("In Eingang", systemImage: "tray") }
            Button(role: .destructive) { store.requestDelete(task) } label: { Label("Löschen", systemImage: "trash") }
        }
    }
}

// MARK: - Abschnitte einer Tages-Spalte

/// Teilt die gemeinsame Liste eines Tages in Termine, Routinen und Aufgaben auf (Reihenfolge bleibt erhalten)
struct PlanSections {
    struct RoutineEntry: Identifiable {
        let routine: Routine
        let origin: String
        var id: String { PlanItem.routine(routine, origin: origin).id }
    }
    var events: [PlanEntry] = []
    var routines: [RoutineEntry] = []
    var tasks: [PlanEntry] = []

    init(_ items: [PlanItem]) {
        for item in items {
            switch item {
            case .routine(let r, let origin): routines.append(RoutineEntry(routine: r, origin: origin))
            case .task(let e): if e.task.isEvent { events.append(e) } else { tasks.append(e) }
            }
        }
        events.sort { Prio.byTime($0.task, $1.task) }
    }
}

/// Kleine graue Überschrift eines Abschnitts
struct PlanSectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.meta.weight(.medium)).foregroundStyle(.secondary)
    }
}

/// Zeilenhöhe von Terminen und Routinen: am Mac dicht, am iPhone gut zu treffen
enum PlanRow {
    #if os(macOS)
    static let height: CGFloat = 26
    #else
    static let height: CGFloat = 34
    #endif
}

/// Termin als eine Zeile: Uhrzeit, Projektfarbe, Titel. Kein Haken.
struct PlanEventRow: View {
    let store: TaskStore
    let task: TaskItem
    let day: String
    let occ: String?             // Tag eines Serientermins (Vorschau), sonst nil
    let onOpen: () -> Void

    var body: some View {
        let p = store.project(task.projectId)
        let live = occ == nil && store.isLive(task.id)
        HStack(spacing: 8) {
            Text(task.time ?? "")
                .font(.meta.monospacedDigit()).foregroundStyle(.secondary)
                .frame(width: 36, alignment: .leading)
            RoundedRectangle(cornerRadius: 1.5).fill(p?.color ?? Color.secondary.opacity(0.4)).frame(width: 3, height: 14)
            Text(task.title).font(.small).lineLimit(1)
            Spacer(minLength: 0)
            // Timer wie bei Routinen nur heute (oder wenn er läuft), an anderen Tagen übers Kontextmenü
            if live || (occ == nil && day == DateText.today()) {
                PlanTimerButton(live: live, color: p?.color ?? Theme.accent) {
                    if live { store.stopTimer(task.id) } else { store.startTimer(task) }
                }
            }
        }
        .planRow()
        .help([task.title, p?.name].compactMap { $0 }.joined(separator: " · "))
        .onTapGesture(perform: onOpen)
        .draggable(occ.map { "occ|\(task.id)|\($0)" } ?? task.id)
        .contextMenu {
            if occ == nil {
                Button { if live { store.stopTimer(task.id) } else { store.startTimer(task) } } label: {
                    Label(live ? "Timer stoppen" : "Timer starten", systemImage: live ? "stop.fill" : "play")
                }
            }
            PlanTaskMenu(store: store, task: task, occ: occ, onOpen: onOpen)
        }
    }
}

/// Kleiner ▶ / ■ für die kompakten Zeilen
struct PlanTimerButton: View {
    let live: Bool
    let color: Color
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: live ? "stop.fill" : "play")
                .font(.system(size: live ? 9 : 11, weight: .medium))
                .foregroundStyle(live ? .white : .secondary)
                .frame(width: 20, height: 20)
                .background(live ? color : .clear, in: Circle())
                .frame(width: 22, height: PlanRow.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(live ? "Timer stoppen" : "Timer starten")
    }
}

extension View {
    /// Kompakte Zeile: feste Höhe, Inhalt bündig mit den Überschriften, Hover-Fläche ragt links und rechts etwas heraus
    func planRow() -> some View {
        self
            .frame(maxWidth: .infinity, minHeight: PlanRow.height, maxHeight: PlanRow.height, alignment: .leading)
            .padding(.horizontal, 6)
            .hoverTint(RoundedRectangle(cornerRadius: 8, style: .continuous), 0.05)
            .contentShape(Rectangle())
            .padding(.horizontal, -6)
    }
}

/// Auf eine Zeile oder Karte fallen lassen = davor einsortieren. Balken zeigt, wo der Eintrag landet (.drop-line der PWA).
struct DropBefore: ViewModifier {
    let id: String
    @Binding var current: String?
    let lineOffset: CGFloat
    let onDrop: (String) -> Bool

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if current == id { DropLine().offset(y: lineOffset) }
            }
            .dropDestination(for: String.self) { ids, _ in
                current = nil
                guard let raw = ids.first, raw != id else { return false }
                return onDrop(raw)
            } isTargeted: { on in
                if on { current = id } else if current == id { current = nil }
            }
    }
}

/// Nur echte, offene Aufgaben lassen sich ziehen
struct DraggableIf: ViewModifier {
    let enabled: Bool
    let id: String
    func body(content: Content) -> some View {
        if enabled { content.draggable(id) } else { content }
    }
}

/// Blauer Einfüge-Balken mit Punkt links (.drop-line in app.css)
struct DropLine: View {
    var body: some View {
        HStack(spacing: 0) {
            Circle().fill(Theme.accent).frame(width: 9, height: 9)
            Capsule().fill(Theme.accent).frame(height: 3).padding(.leading, -4)
        }
        .padding(.horizontal, 0)
        .shadow(color: Theme.accent.opacity(0.35), radius: 3)
        .frame(height: 9)
        .allowsHitTesting(false)
    }
}
