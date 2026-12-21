// ProjectPath.swift – Projektseite: „Wie erreiche ich das Ziel?“
//
// Drei Bausteine (Mac + iPhone):
//   • GoalHero       – Bereich → Ziel, dazu zwei Ringe: Gewohnheiten (Quote 4 Wochen) und Aufgaben (erledigt/gesamt)
//   • HabitsCard     – Routinen des Projekts mit 4-Wochen-Raster (wie GitHub-Kästchen), Streak und Quote
//   • WeeklyHoursCard – erfasste Stunden der letzten 8 Wochen als Balken
//
// Quote einer Routine: erledigte / fällige Zeiträume der letzten 28 Tage (ab Anlage-Tag, heute offen zählt nicht).

import SwiftUI
import Charts

extension Routine {
    /// Tag, an dem die Routine angelegt wurde
    var createdDay: String {
        createdAt > 0 ? DateText.string(from: Date(timeIntervalSince1970: createdAt / 1000)) : "0000-00-00"
    }

    /// Quote der letzten `days` Tage (0…1) oder nil, wenn noch nichts fällig war
    func adherence(days: Int = 28, today: String = DateText.today()) -> Double? {
        let start = max(DateText.addDays(today, -(days - 1)), createdDay)
        if rhythm == "weekly" {
            // Wochen zählen, deren Stichtag (gewählter Wochentag) im Zeitraum liegt
            var due = 0, hit = 0
            var w = TaskStore.weekStart(today)
            for _ in 0..<(days / 7) {
                let dueDay = DateText.addDays(w, weekday)
                if dueDay >= start && (dueDay < today || doneInWeek(of: w)) {
                    due += 1
                    if doneInWeek(of: w) { hit += 1 }
                }
                w = DateText.addDays(w, -7)
            }
            return due == 0 ? nil : Double(hit) / Double(due)
        }
        var due = 0, hit = 0
        var d = start
        while d <= today {
            if naturallyOn(d) && (d < today || isDone(on: d)) {
                due += 1
                if isDone(on: d) { hit += 1 }
            }
            d = DateText.addDays(d, 1)
        }
        return due == 0 ? nil : Double(hit) / Double(due)
    }
}

// MARK: - Ziel + Ringe

struct GoalHero: View {
    let store: TaskStore
    let project: Project
    let open: Int
    let done: Int

    var body: some View {
        let area = store.area(project.areaId)
        let habits = store.routines(inProject: project.id).compactMap { $0.adherence() }
        let habitRate = habits.isEmpty ? nil : habits.reduce(0, +) / Double(habits.count)
        let taskRate = open + done == 0 ? nil : Double(done) / Double(open + done)

        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                if let area {
                    HStack(spacing: 6) {
                        Circle().fill(area.color).frame(width: 8, height: 8)
                        Text(area.name).font(.meta.weight(.semibold))
                        if !area.goal.isEmpty { Text("· " + area.goal).font(.meta).lineLimit(1) }
                    }
                    .foregroundStyle(.secondary)
                }
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "target").foregroundStyle(project.color)
                    Text(project.goal.isEmpty ? "Noch kein Ziel. Woran merkst du, dass du angekommen bist?" : project.goal)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(project.goal.isEmpty ? .secondary : .primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Weg dorthin: \(store.routines(inProject: project.id).count) Gewohnheiten · \(open) offene Schritte")
                    .font(.small).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ProgressRing(value: habitRate, label: "Gewohnheiten", color: project.color)
            ProgressRing(value: taskRate, label: "Aufgaben", color: project.color.opacity(0.6))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Karte wie alle anderen (Theme.card), darüber ein leichter Verlauf in Projektfarbe
        .background {
            ZStack {
                Theme.card
                LinearGradient(colors: [project.color.opacity(0.14), project.color.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
    }
}

struct ProgressRing: View {
    let value: Double?
    let label: String
    let color: Color

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(color.opacity(0.15), lineWidth: 6)
                Circle().trim(from: 0, to: value ?? 0)
                    .stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(value.map { "\(Int(($0 * 100).rounded())) %" } ?? "–")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
            }
            .frame(width: 56, height: 56)
            Text(label).font(.meta).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Gewohnheiten mit 4-Wochen-Raster

struct HabitsCard: View {
    let store: TaskStore
    let project: Project
    @State private var editing: Routine?
    @State private var creating = false

    var body: some View {
        let list = store.routines(inProject: project.id)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Gewohnheiten").font(.cardHeading)
                Text("letzte 4 Wochen").font(.meta).foregroundStyle(.secondary)
                Spacer()
                Button { creating = true } label: {
                    Label("Gewohnheit", systemImage: "plus").font(.small.weight(.medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(project.color)
            }
            if list.isEmpty {
                Text("Welche Routine bringt dich diesem Ziel jeden Tag näher? Leg sie hier an, dann siehst du, wie konstant du bist.")
                    .font(.small).foregroundStyle(.secondary)
            }
            if !list.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, r in
                        if i > 0 { Divider().padding(.leading, 30) }
                        HabitRow(store: store, routine: r, color: project.color)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                            .onTapGesture { editing = r }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .sheet(item: $editing) { r in RoutineEditor(store: store, routine: r) }
        .sheet(isPresented: $creating) {
            RoutineEditor(store: store, presetArea: project.areaId, presetProject: project.id)
        }
    }
}

struct HabitRow: View {
    let store: TaskStore
    let routine: Routine
    let color: Color

    var body: some View {
        let today = DateText.today()
        let doneToday = routine.isDoneNow(today)
        HStack(alignment: .center, spacing: 12) {
            Button { store.toggleRoutine(routine) } label: {
                Image(systemName: doneToday ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(doneToday ? color : .secondary)
            }
            .buttonStyle(.plain)
            .help(doneToday ? "Heute erledigt" : "Für heute abhaken")
            VStack(alignment: .leading, spacing: 2) {
                Text(routine.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                HStack(spacing: 6) {
                    Text(routine.rhythmLabel)
                    let st = routine.streak(today)
                    if st > 0 { Text("🔥 \(st) \(routine.unit)") }
                    if let a = routine.adherence() { Text("\(Int((a * 100).rounded())) %") }
                }
                .font(.meta).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HabitGrid(routine: routine, color: color)
        }
    }
}

/// Letzte Tage als Kästchen in EINER Reihe (links alt, rechts heute). Voll = erledigt, hell = fällig, aber offen.
/// Mac 28 Tage, iPhone 14 Tage (Platz).
struct HabitGrid: View {
    let routine: Routine
    let color: Color
    #if os(macOS)
    static let days = 28
    #else
    static let days = 14
    #endif

    var body: some View {
        let today = DateText.today()
        HStack(spacing: 3) {
            ForEach(0..<Self.days, id: \.self) { i in
                let d = DateText.addDays(today, -(Self.days - 1 - i))
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(fill(d, today: today))
                    .frame(width: 12, height: 12)
                    .overlay {
                        if d == today { RoundedRectangle(cornerRadius: 3).strokeBorder(Color.primary.opacity(0.45), lineWidth: 1) }
                    }
                    // Wochenanfang (Montag) etwas absetzen, damit man die Wochen erkennt
                    .padding(.leading, DateText.weekday(d) == 0 && i > 0 ? 4 : 0)
            }
        }
        .help("Letzte \(Self.days) Tage, rechts = heute")
    }

    func fill(_ d: String, today: String) -> Color {
        if d > today || d < routine.createdDay { return Color.primary.opacity(0.05) }
        if routine.isDone(on: d) { return color }
        let due = routine.rhythm == "weekly" ? DateText.weekday(d) == routine.weekday && !routine.doneInWeek(of: d) : routine.naturallyOn(d)
        return due ? color.opacity(0.2) : Color.primary.opacity(0.07)
    }
}

// MARK: - Stunden pro Woche

struct WeeklyHoursCard: View {
    let store: TaskStore
    let project: Project

    struct Week: Identifiable { let id: String; let label: String; let hours: Double; let current: Bool }

    var body: some View {
        let ws = TaskStore.weekStart(DateText.today())
        let weeks: [Week] = (0..<8).reversed().map { i in
            let w = DateText.addDays(ws, -7 * i)
            let ms = store.projectMs(project.id, from: w, to: DateText.addDays(w, 7))
            let label = String(Int(w.suffix(2)) ?? 0) + "." + String(Int(w.dropFirst(5).prefix(2)) ?? 0) + "."
            return Week(id: w, label: label, hours: ms / 3_600_000, current: i == 0)
        }
        let avg = weeks.dropLast().map(\.hours).reduce(0, +) / 7
        let empty = weeks.allSatisfy { $0.hours == 0 }
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Zeit pro Woche").font(.cardHeading)
                Spacer()
                Text("Ø " + Fmt.hours(avg * 3_600_000)).font(.meta.monospacedDigit()).foregroundStyle(.secondary)
            }
            if empty {
                Text("Noch keine Zeit erfasst. Starte den Timer bei einer Aufgabe oder Gewohnheit dieses Projekts.")
                    .font(.small).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
            } else {
            Chart(weeks) { w in
                BarMark(x: .value("Woche", w.label), y: .value("Stunden", w.hours))
                    .foregroundStyle(w.current ? project.color : project.color.opacity(0.45))
                    .cornerRadius(4)
                if avg > 0 {
                    RuleMark(y: .value("Ø", avg))
                        .foregroundStyle(Color.secondary.opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
            }
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in AxisGridLine(); AxisValueLabel() } }
            .chartXAxis { AxisMarks { _ in AxisValueLabel().font(.system(size: 10)) } }
            .frame(height: 120)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}
