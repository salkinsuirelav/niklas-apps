// ReviewView.swift – "Rückblick": wohin ist deine Zeit diese Woche geflossen? (wie viewReview() in views.js)

import SwiftUI

struct ReviewView: View {
    let store: TaskStore
    @AppStorage("weeklyGoal") private var weeklyGoal = 20
    @State private var weekStart = TaskStore.weekStart(DateText.today())

    var body: some View {
        NavigationStack {
            ScrollView {
                let days = (0..<7).map { DateText.addDays(weekStart, $0) }
                let perDay = days.map { store.tracked(from: $0, to: DateText.addDays($0, 1)) }
                let total = perDay.reduce(0, +)
                let t0 = DateText.today()
                let daysPassed = max(1, days.filter { $0 <= t0 }.count)

                VStack(alignment: .leading, spacing: 12) {
                    PageHeader(title: "Rückblick", subtitle: "Woche \(rangeLabel)") { weekNav }

                    VStack(alignment: .leading, spacing: 8) {
                        CardLabel("Fokus-Stunden")
                        (Text(Fmt.hours(total)).font(.bigNumber).foregroundColor(Theme.accent)
                         + Text("  / \(weeklyGoal)h Ziel").font(.body15).foregroundColor(.secondary))
                        ProgressBar(value: total / 3_600_000 / Double(max(1, weeklyGoal)))
                    }
                    .card()

                    HStack(spacing: 10) {
                        stat("Tagesdurchschnitt", Fmt.hours(total / Double(daysPassed)))
                        stat("Erledigte Aufgaben", "\(doneCount)")
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        CardLabel("Stunden pro Tag")
                        Bars(values: perDay, labels: days.map(weekdayShort), highlight: days.firstIndex(of: t0))
                            .frame(height: 170)
                    }
                    .card()

                    VStack(alignment: .leading, spacing: 10) {
                        CardLabel("Stunden nach Projekt")
                        let rows = byProject
                        if rows.isEmpty {
                            Text("Noch keine Zeit erfasst. Starte den Timer (▶) an einer Aufgabe.").font(.small).foregroundStyle(.secondary)
                        }
                        let maxMs = rows.map(\.ms).max() ?? 1
                        ForEach(rows, id: \.key) { row in
                            let p = store.project(row.key)
                            HStack(spacing: 10) {
                                Label(p?.name ?? "Ohne Projekt", systemImage: p?.symbol ?? "circle.fill")
                                    .labelStyle(ChipLabelStyle(color: p?.color ?? .secondary))
                                    .font(.small)
                                    .lineLimit(1)
                                    .frame(width: 120, alignment: .leading)
                                ProgressBar(value: row.ms / maxMs, color: p?.color ?? .secondary)
                                Text(Fmt.hours(row.ms)).font(.meta.monospacedDigit()).foregroundStyle(.secondary)
                                    .frame(width: 44, alignment: .trailing)
                            }
                        }
                    }
                    .card()

                    VStack(alignment: .leading, spacing: 12) {
                        CardLabel("Letzte 8 Wochen")
                        let weeks = (0..<8).map { DateText.addDays(TaskStore.weekStart(t0), -7 * (7 - $0)) }
                        Bars(values: weeks.map { store.tracked(from: $0, to: DateText.addDays($0, 7)) },
                             labels: weeks.map { "\(Int($0.suffix(2)) ?? 0)." }, highlight: weeks.firstIndex(of: weekStart))
                            .frame(height: 120)
                    }
                    .card()

                    let list = weekEntries
                    if !list.isEmpty {
                        Text("Einträge dieser Woche").font(.sectionTitle).padding(.top, 10)
                        VStack(spacing: 0) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { i, e in
                                if i > 0 { Divider() }
                                entryRow(e)
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 4)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
        }
    }

    // MARK: Teile

    var weekNav: some View {
        HStack(spacing: 6) {
            navButton("chevron.left") { weekStart = DateText.addDays(weekStart, -7) }
            Button("Diese Woche") { weekStart = TaskStore.weekStart(DateText.today()) }
                .buttonStyle(.plain)
                .font(.small).padding(.horizontal, 12).padding(.vertical, 7)
                .background(Theme.card, in: Capsule())
            navButton("chevron.right") { weekStart = DateText.addDays(weekStart, 7) }
        }
    }

    var weekEntries: [TimeEntry] {
        let a = Clock.ms(of: weekStart), b = Clock.ms(of: DateText.addDays(weekStart, 7))
        return store.entries.filter { e in e.ms(from: a, to: b) > 0 }.sorted { $0.start > $1.start }
    }

    /// "Titel · Projekt · Mo., 1. Dez. · 09:00–10:15   1h 15m  ×"
    func entryRow(_ e: TimeEntry) -> some View {
        let t = store.task(e.taskId)
        let st = Date(timeIntervalSince1970: e.start / 1000)
        let span = DateText.label(DateText.string(from: st)) + " · " + DateText.timeString(from: st) + "–"
            + (e.end.map { DateText.timeString(from: Date(timeIntervalSince1970: $0 / 1000)) } ?? "läuft")
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(t?.title ?? "Gelöschte Aufgabe").font(.body15).lineLimit(1)
                HStack(spacing: 5) {
                    if let p = store.project(store.entryProject(e)) { ProjectChip(project: p) }
                    Text(span).font(.meta.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(Fmt.dur(e.ms(from: 0, to: .infinity))).font(.small.monospacedDigit())
            Button { store.deleteEntry(e) } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 8)
    }

    func navButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32).background(Theme.card, in: Circle())
        }
        .buttonStyle(.plain)
    }

    func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            CardLabel(label).minimumScaleFactor(0.8)
            Text(value).font(.bigNumber)
        }
        .card()
    }

    var doneCount: Int {
        let a = Clock.ms(of: weekStart), b = Clock.ms(of: DateText.addDays(weekStart, 7))
        return store.tasks.filter { ($0.doneAt ?? 0) >= a && ($0.doneAt ?? 0) < b }.count
    }

    struct ProjectRow { let key: String?; let ms: Double }
    var byProject: [ProjectRow] {
        let a = Clock.ms(of: weekStart), b = Clock.ms(of: DateText.addDays(weekStart, 7))
        var sums: [String: Double] = [:]
        for e in store.entries {
            let ms = e.ms(from: a, to: b)
            if ms > 0 { sums[store.entryProject(e) ?? "", default: 0] += ms }
        }
        return sums.map { ProjectRow(key: $0.key.isEmpty ? nil : $0.key, ms: $0.value) }.sorted { $0.ms > $1.ms }
    }

    var rangeLabel: String {
        guard let a = DateText.date(from: weekStart), let b = DateText.date(from: DateText.addDays(weekStart, 6)) else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.setLocalizedDateFormatFromTemplate("d MMM")
        return "\(f.string(from: a)) – \(f.string(from: b))"
    }

    func weekdayShort(_ day: String) -> String {
        ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"][DateText.weekday(day)]
    }
}

/// Einfaches Säulendiagramm mit Wert oben und Beschriftung unten
struct Bars: View {
    let values: [Double]
    let labels: [String]
    var highlight: Int? = nil

    var body: some View {
        let maxV = max(values.max() ?? 0, 3_600_000)
        GeometryReader { g in
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(values.indices, id: \.self) { i in
                    VStack(spacing: 6) {
                        Spacer(minLength: 0)
                        Text(values[i] > 0 ? Fmt.hours(values[i]) : "")
                            .font(.caption).foregroundStyle(.secondary)
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Theme.accent.opacity(highlight == nil || highlight == i ? 1 : 0.85))
                            .frame(height: max(4, (g.size.height - 44) * values[i] / maxV))
                        Text(labels[i]).font(.small).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}
