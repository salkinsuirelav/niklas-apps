// SoulWidget.swift – Widget „Soul – Heute“ für den Home-Bildschirm
//
//   Links:  Datum im Stil des Kalender-Widgets (Wochentag rot, darunter groß der Tag)
//   Rechts: offene Aufgaben von heute in Plan-Reihenfolge, Tippen öffnet die Aufgabe in Soul
//   Unten rechts: + springt direkt in „Neue Aufgabe“
//
// Die Daten legt die App in die App Group (WidgetSync.swift in der App). Das Widget liest nur.

import WidgetKit
import SwiftUI

// MARK: - Daten aus dem Briefkasten (Kopie der Structs aus WidgetSync.swift)

nonisolated struct WidgetTask: Codable, Hashable, Sendable {
    let id: String
    let title: String
    let time: String?
    let overdue: Bool
    let repeating: Bool
    var event: Bool? = nil      // Termin: ohne Kreis (optional, damit alte Daten im Briefkasten lesbar bleiben)
}

nonisolated struct WidgetSnapshot: Codable, Sendable {
    let days: [String: [WidgetTask]]
}

nonisolated enum Mailbox {
    static let group = "group.com.niklasvalerius.soul"

    static func dayKey(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    /// Offene Aufgaben für diesen Tag. nil = keine Daten (Soul noch nie geöffnet oder Tag nicht gespeichert)
    static func tasks(for date: Date) -> [WidgetTask]? {
        guard let defaults = UserDefaults(suiteName: group),
              let data = defaults.data(forKey: "widgetSnapshot"),
              let snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data),
              let list = snap.days[dayKey(date)] else { return nil }
        return defaults.bool(forKey: "widgetHideRepeat") ? list.filter { !$0.repeating } : list
    }
}

// MARK: - Zeitleiste: jetzt + ab Mitternacht (dann steht dort schon „morgen“)

nonisolated struct DayEntry: TimelineEntry {
    let date: Date
    let tasks: [WidgetTask]?
}

nonisolated struct Provider: TimelineProvider {
    static let sample = [
        WidgetTask(id: "1", title: "Morgenroutine", time: nil, overdue: false, repeating: true),
        WidgetTask(id: "2", title: "Trading Journal", time: nil, overdue: false, repeating: false),
        WidgetTask(id: "3", title: "Gym", time: "18:00", overdue: false, repeating: false),
    ]

    func placeholder(in context: Context) -> DayEntry { DayEntry(date: .now, tasks: Self.sample) }

    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) {
        let real = Mailbox.tasks(for: .now)
        // In der Widget-Galerie Beispiel-Aufgaben zeigen, falls noch nichts da ist
        completion(DayEntry(date: .now, tasks: context.isPreview && (real?.isEmpty ?? true) ? Self.sample : real))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        let now = Date.now, cal = Calendar.current
        let midnight = cal.startOfDay(for: cal.date(byAdding: .day, value: 1, to: now) ?? now)
        let after = cal.date(byAdding: .day, value: 1, to: midnight) ?? midnight
        completion(Timeline(entries: [
            DayEntry(date: now, tasks: Mailbox.tasks(for: now)),
            DayEntry(date: midnight, tasks: Mailbox.tasks(for: midnight)),
        ], policy: .after(after)))
    }
}

// MARK: - Aussehen

private enum Look {
    static let red = Color(red: 1, green: 0.27, blue: 0.23)          // Wochentag wie im Kalender-Widget
    static let accent = Color(red: 0, green: 0.565, blue: 1)          // Soul-Blau (#0090ff)
    static let background = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.17, green: 0.17, blue: 0.18, alpha: 1) : .white })

    static let de = Locale(identifier: "de_DE")
    static func weekday(_ d: Date) -> String {
        d.formatted(.dateTime.weekday(.abbreviated).locale(de)).replacingOccurrences(of: ".", with: "")
    }
    static func month(_ d: Date) -> String {
        d.formatted(.dateTime.month(.abbreviated).locale(de)).replacingOccurrences(of: ".", with: "")
    }
}

struct SoulWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DayEntry

    /// Wie viele Zeilen passen? Mittel: 4, Groß: 12
    private var maxRows: Int { family == .systemLarge ? 12 : 4 }

    var body: some View {
        // Oben das Datum als Kopfzeile, darunter die Aufgaben über die volle Breite
        VStack(alignment: .leading, spacing: 8) {
            dateLine
            taskList
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .overlay(alignment: .bottomTrailing) { plusButton }
        .containerBackground(for: .widget) { Look.background }
    }

    // Kopfzeile: „So 6. Dez“ – Wochentag rot wie im Kalender-Widget
    private var dateLine: some View {
        HStack(spacing: 5) {
            Text(Look.weekday(entry.date)).foregroundStyle(Look.red).widgetAccentable()
            Text("\(entry.date.formatted(.dateTime.day())). \(Look.month(entry.date))").foregroundStyle(.primary)
            Spacer(minLength: 0)
            if let n = entry.tasks?.filter({ $0.event != true }).count, n > 0 {
                Text("\(n)").font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 18, weight: .bold))
    }

    @ViewBuilder private var taskList: some View {
        if let tasks = entry.tasks {
            if tasks.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Image(systemName: "checkmark.circle").font(.system(size: 20)).foregroundStyle(Look.accent)
                    Text("Alles erledigt").font(.system(size: 14, weight: .semibold))
                    Text("Keine offenen Aufgaben für heute.").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .padding(.top, 4)
            } else {
                // Passt nicht alles: eine Zeile weniger, dafür „+N weitere“
                let shown = tasks.count > maxRows ? maxRows - 1 : maxRows
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(tasks.prefix(shown).enumerated()), id: \.element.id) { i, t in
                        row(t)
                            // die unterste Zeile macht Platz für den +-Knopf
                            .padding(.trailing, i == shown - 1 ? 40 : 0)
                    }
                    if tasks.count > shown {
                        Text("+\(tasks.count - shown) weitere")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 24)
                    }
                }
            }
        } else {
            Text("Öffne Soul einmal, dann erscheinen hier deine Aufgaben.")
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .padding(.top, 4)
        }
    }

    private func row(_ t: WidgetTask) -> some View {
        Link(destination: URL(string: "soul://task/\(t.id)")!) {
            HStack(spacing: 8) {
                if t.event == true {
                    Image(systemName: "calendar").font(.system(size: 13)).foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                } else {
                    Circle()
                        .strokeBorder(t.overdue ? Look.red : Color.secondary.opacity(0.7), lineWidth: 1.5)
                        .frame(width: 16, height: 16)
                }
                Text(t.title)
                    .font(.system(size: 14, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let time = t.time {
                    Text(time)
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(t.overdue ? Look.red : .secondary)
                }
            }
        }
    }

    private var plusButton: some View {
        Link(destination: URL(string: "soul://new")!) {
            Image(systemName: "plus")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Look.accent))
                .widgetAccentable()
        }
    }
}

// MARK: - Das Widget selbst

struct SoulTodayWidget: Widget {
    let kind = "SoulToday"   // gleich wie WidgetSync.kind in der App

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            SoulWidgetView(entry: entry)
        }
        .configurationDisplayName("Soul – Heute")
        .description("Datum und deine offenen Aufgaben von heute.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

#Preview(as: .systemMedium) {
    SoulTodayWidget()
} timeline: {
    DayEntry(date: .now, tasks: Provider.sample)
    DayEntry(date: .now, tasks: [])
}
