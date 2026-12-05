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
    @AppStorage("sortMode") private var sortRaw = PlanSort.prio.rawValue
    @AppStorage("workStart") private var workStart = 9
    @AppStorage("workEnd") private var workEnd = 17
    @State private var start = DateText.today()
    @State private var editing: TaskItem?

    var sort: PlanSort { PlanSort(rawValue: sortRaw) ?? .prio }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 16) {
                    PageHeader(title: "Woche planen", subtitle: rangeLabel)
                        .padding(.horizontal, 20)
                    controls.padding(.horizontal, 20)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 14) {
                            if start <= DateText.today(), !store.overdue.isEmpty { overdueColumn }
                            ForEach(days, id: \.self) { d in
                                DayColumn(store: store, day: d, sort: sort, workStart: workStart, workEnd: workEnd,
                                          onOpen: { editing = $0 },
                                          onManual: { if sort != .manual { sortRaw = PlanSort.manual.rawValue } })
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.horizontal, 20)
                    }
                    .scrollTargetBehavior(.viewAligned)
                }
                .padding(.bottom, 40)
            }
            .background(Theme.background)
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .sheet(item: $editing) { t in
                TaskEditor(task: t, projects: store.activeProjects,
                           onSave: { store.update($0) }, onDelete: { store.delete(t) })
            }
        }
    }

    var days: [String] { (0..<7).map { DateText.addDays(start, $0) } }

    /// Sortierung + Wochen blättern
    var controls: some View {
        HStack(spacing: 10) {
            Picker("Sortierung", selection: $sortRaw) {
                ForEach(PlanSort.allCases) { Text($0.label).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 260)
            Spacer(minLength: 0)
            circleButton("chevron.left") { start = DateText.addDays(start, -7) }
            Button("Heute") { start = DateText.today() }
                .buttonStyle(.plain)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(Theme.card, in: Capsule())
            circleButton("chevron.right") { start = DateText.addDays(start, 7) }
        }
    }

    func circleButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 38, height: 38).background(Theme.card, in: Circle())
        }
        .buttonStyle(.plain)
    }

    var overdueColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Überfällig").font(.headline).foregroundStyle(.red)
                Spacer()
                Text("\(store.overdue.count)").foregroundStyle(.secondary)
            }
            ForEach(store.overdue) { t in
                PlanCard(store: store, task: t, showDate: true) { editing = t }
            }
        }
        .frame(width: PlanView.columnWidth)
    }

    static var columnWidth: CGFloat {
        #if os(iOS)
        280
        #else
        250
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
    let workStart: Int
    let workEnd: Int
    let onOpen: (TaskItem) -> Void
    let onManual: () -> Void
    @State private var newTitle = ""
    @State private var targeted = false

    var body: some View {
        let isToday = day == DateText.today()
        let load = store.dayLoad(day, workStart: workStart, workEnd: workEnd)
        VStack(alignment: .leading, spacing: 10) {
            // Kopf: "Heute 5   4h / 8h"
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(isToday ? "Heute" : weekdayShort).font(.headline).foregroundStyle(isToday ? Theme.accent : .primary)
                Text(dayNumber).font(.headline).foregroundStyle(.secondary)
                Spacer()
                Text("\(Fmt.minutes(load.planned)) / \(Fmt.minutes(load.cap))")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            ProgressBar(value: load.pct.isFinite ? load.pct : 1, color: loadColor(load.pct))

            TextField("+ Aufgabe", text: $newTitle)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .submitLabel(.done)
                .onSubmit {
                    store.addOn(day: day, title: newTitle)
                    newTitle = ""
                }

            ForEach(store.planRepeats(day)) { t in
                PlanCard(store: store, task: t, preview: true) { onOpen(t) }
            }
            ForEach(store.planOpen(day, sort)) { t in
                PlanCard(store: store, task: t) { onOpen(t) }
                    // Auf eine Karte fallen lassen = davor einsortieren (schaltet auf "Eigene")
                    .dropDestination(for: String.self) { ids, _ in
                        guard let id = ids.first, id != t.id else { return false }
                        onManual()
                        store.move(id, to: day, before: t.id, manual: true)
                        return true
                    }
            }
            ForEach(store.planDone(day)) { t in
                PlanCard(store: store, task: t) { onOpen(t) }
            }
            // Freie Fläche unten, damit man auch in leere Tage gut fallen lassen kann
            Color.clear.frame(height: 60)
        }
        .padding(12)
        .frame(width: PlanView.columnWidth, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .fill(targeted ? Theme.accent.opacity(0.10) : (isToday ? Theme.accent.opacity(0.05) : Color.clear))
        )
        .overlay {
            if isToday || targeted {
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    .stroke(Theme.accent.opacity(targeted ? 0.8 : 0.3), lineWidth: targeted ? 2 : 1)
            }
        }
        // Auf die Spalte fallen lassen = auf diesen Tag legen
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first else { return false }
            store.move(id, to: day, manual: sort == .manual)
            return true
        } isTargeted: { targeted = $0 }
    }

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

// MARK: - Kompakte Karte im Plan

struct PlanCard: View {
    let store: TaskStore
    let task: TaskItem
    var showDate = false
    var preview = false          // Vorschau einer Wiederholung (noch keine echte Aufgabe)
    let onOpen: () -> Void

    var body: some View {
        let p = store.project(task.projectId)
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(p?.color ?? Color.secondary.opacity(0.4)).frame(width: 3)
            if !preview {
                Button { store.toggleDone(task) } label: {
                    Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                        .font(.title3.weight(.light))
                        .foregroundStyle(task.isDone ? Theme.accent : .secondary)
                }
                .buttonStyle(.plain)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text((task.priority == "frog" ? "🐸 " : "") + task.title)
                    .strikethrough(task.isDone)
                    .foregroundStyle(task.isDone ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    if let time = task.time { Text(time).monospacedDigit() }
                    if task.time == nil { Text(Fmt.minutes(task.duration)) }
                    if showDate, let when = task.whenText { Text(when).foregroundStyle(.red) }
                    if !task.repeatRule.isEmpty { Image(systemName: "repeat") }
                    if let p { Image(systemName: p.symbol).foregroundStyle(p.color) }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 4, y: 1)
        .opacity(preview ? 0.55 : (task.isDone ? 0.6 : 1))
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .modifier(DraggableIf(enabled: !preview && !task.isDone, id: task.id))
        .contextMenu {
            if !preview {
                Button { store.move(task.id, to: DateText.today(), manual: false) } label: { Label("Heute", systemImage: "sun.max") }
                Button { store.move(task.id, to: DateText.addDays(DateText.today(), 1), manual: false) } label: { Label("Morgen", systemImage: "arrow.right") }
                Button { store.move(task.id, to: DateText.addDays(task.date ?? DateText.today(), 7), manual: false) } label: { Label("Eine Woche später", systemImage: "calendar.badge.plus") }
                Button { store.move(task.id, to: nil, manual: false) } label: { Label("In Eingang", systemImage: "tray") }
                Button(role: .destructive) { store.delete(task) } label: { Label("Löschen", systemImage: "trash") }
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
