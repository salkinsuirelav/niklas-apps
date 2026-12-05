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

                VStack(alignment: .leading, spacing: 16) {
                    PageHeader(title: "Rückblick", subtitle: "Woche \(rangeLabel)")
                    weekNav

                    VStack(alignment: .leading, spacing: 14) {
                        Text("Fokus-Stunden").foregroundStyle(.secondary)
                        (Text(Fmt.hours(total)).font(.system(size: 44, weight: .semibold)).foregroundColor(Theme.accent)
                         + Text("  / \(weeklyGoal)h Ziel").font(.title3).foregroundColor(.secondary))
                        ProgressBar(value: total / 3_600_000 / Double(max(1, weeklyGoal)))
                    }
                    .card()

                    HStack(spacing: 14) {
                        stat("Tagesdurchschnitt", Fmt.hours(total / Double(daysPassed)))
                        stat("Erledigte Aufgaben", "\(doneCount)")
                    }

                    VStack(alignment: .leading, spacing: 16) {
                        Text("Stunden pro Tag").font(.title3.weight(.semibold))
                        Bars(values: perDay, labels: days.map(weekdayShort), highlight: days.firstIndex(of: t0))
                            .frame(height: 220)
                    }
                    .card()

                    VStack(alignment: .leading, spacing: 14) {
                        Text("Stunden nach Projekt").font(.title3.weight(.semibold))
                        let rows = byProject
                        if rows.isEmpty {
                            Text("Noch keine Zeit erfasst. Starte den Timer (▶) an einer Aufgabe.").foregroundStyle(.secondary)
                        }
                        let maxMs = rows.map(\.ms).max() ?? 1
                        ForEach(rows, id: \.key) { row in
                            let p = store.project(row.key)
                            HStack(spacing: 12) {
                                Label(p?.name ?? "Ohne Projekt", systemImage: p?.symbol ?? "circle.fill")
                                    .labelStyle(ChipLabelStyle(color: p?.color ?? .secondary))
                                    .lineLimit(1)
                                    .frame(width: 130, alignment: .leading)
                                ProgressBar(value: row.ms / maxMs, color: p?.color ?? .secondary)
                                Text(Fmt.hours(row.ms)).monospacedDigit().foregroundStyle(.secondary)
                                    .frame(width: 44, alignment: .trailing)
                            }
                        }
                    }
                    .card()
                }
                .padding(.horizontal, 20)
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
        HStack(spacing: 10) {
            navButton("chevron.left") { weekStart = DateText.addDays(weekStart, -7) }
            Button("Diese Woche") { weekStart = TaskStore.weekStart(DateText.today()) }
                .buttonStyle(.plain)
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(Theme.field, in: Capsule())
            navButton("chevron.right") { weekStart = DateText.addDays(weekStart, 7) }
        }
    }

    func navButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 40, height: 40).background(Theme.card, in: Circle())
        }
        .buttonStyle(.plain)
    }

    func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(label).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            Text(value).font(.system(size: 36, weight: .semibold))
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
                        Text(labels[i]).font(.callout).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}
