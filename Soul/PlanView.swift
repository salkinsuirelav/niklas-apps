// PlanView.swift – "Woche planen": eine Spalte pro Tag (wie viewPlan() in views.js)
//
// Bedienung:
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

    var body: some View {
        let isToday = day == DateText.today()
        VStack(alignment: .leading, spacing: 8) {
            // Kopf: "Heute 5" (geschätzte Dauer / Tagesauslastung gibt es nicht mehr)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(isToday ? "Heute" : weekdayShort).font(.cardHeading)
                Text(dayNumber).font(.cardHeading.monospacedDigit()).foregroundStyle(isToday ? Theme.accent : .secondary)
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
                    store.addOn(day: day, title: newTitle)
                    newTitle = ""
                }

            // Eine gemeinsame Liste: Aufgaben, künftige Termine von Wiederholungen und Routinen, frei sortierbar
            ForEach(items) { e in
                Group {
                    switch e {
                    case .task(let e):
                        PlanCard(store: store, task: e.task, preview: e.preview, occ: e.occ) { onOpen(e.task.at(e.occ)) }
                    case .routine(let r, let origin):
                        PlanRoutineCard(store: store, routine: r, day: day, origin: origin) { editingRoutine = r }
                    }
                }
                    // Einfüge-Balken wie .drop-line in der PWA: zeigt, wo die Aufgabe landet
                    .overlay(alignment: .top) {
                        if dropBefore == e.id { DropLine().offset(y: -6) }
                    }
                    // Auf eine Karte fallen lassen = davor einsortieren (schaltet auf "Eigene")
                    .dropDestination(for: String.self) { ids, _ in
                        dropBefore = nil
                        guard let raw = ids.first, raw != e.id else { return false }
                        return drop(raw, before: e.id)
                    } isTargeted: { on in
                        if on { dropBefore = e.id } else if dropBefore == e.id { dropBefore = nil }
                    }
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

    /// Aufgaben + Routinen (täglich jeden Tag, werktags Mo–Fr, wöchentlich am Wochentag, plus hierher verschobene)
    var items: [PlanItem] { store.planItems(day, sort, hideRepeat: hideRepeat) }

    /// Karte (Aufgabe "id" oder Termin "occ|id|tag") in diese Spalte fallen lassen, vor `before` (nil = ans Ende)
    func drop(_ raw: String, before: String?) -> Bool {
        var moving = raw
        let parts = raw.split(separator: "|").map(String.init)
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
            if preview {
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
