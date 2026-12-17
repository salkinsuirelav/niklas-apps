// PulseWidget.swift – Widget „Pulse – Aktivität“: Sport-Tage als Kästchen wie bei GitHub
//
//   Spalten = Wochen (rechts die aktuelle), Zeilen = Mo bis So.
//   Je mehr Sport an einem Tag, desto kräftiger das Grün. Heute hat einen feinen Rahmen.
//   Wie viele Wochen passen, rechnet das Widget aus seiner Größe (klein ~7, mittel ~16).
//
// Die Daten legt die App in die App Group (PulseWidgetSync.swift in der App). Das Widget liest nur.

import WidgetKit
import SwiftUI

// MARK: - Daten aus dem Briefkasten (Kopie des Structs aus PulseWidgetSync.swift)

nonisolated struct ActivitySnapshot: Codable, Sendable {
    let levels: [String: Int]
}

nonisolated enum Mailbox {
    static let group = "group.com.niklasvalerius.pulse"

    static func levels() -> [String: Int] {
        guard let data = UserDefaults(suiteName: group)?.data(forKey: "activitySnapshot"),
              let snap = try? JSONDecoder().decode(ActivitySnapshot.self, from: data) else { return [:] }
        return snap.levels
    }

    static func key(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }
}

// MARK: - Zeitleiste: jetzt + ab Mitternacht (dann rückt die Woche weiter)

nonisolated struct ActivityEntry: TimelineEntry {
    let date: Date
    let levels: [String: Int]
}

nonisolated struct Provider: TimelineProvider {
    /// Zufälliges, aber festes Muster für die Widget-Galerie
    static func sample() -> [String: Int] {
        var out: [String: Int] = [:], seed: UInt64 = 7
        for i in 0..<220 {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let r = Int((seed >> 33) % 10)
            if r > 4, let d = Calendar.current.date(byAdding: .day, value: -i, to: .now) { out[Mailbox.key(d)] = min(4, r - 4) }
        }
        return out
    }

    func placeholder(in context: Context) -> ActivityEntry { ActivityEntry(date: .now, levels: Self.sample()) }

    func getSnapshot(in context: Context, completion: @escaping (ActivityEntry) -> Void) {
        let real = Mailbox.levels()
        completion(ActivityEntry(date: .now, levels: context.isPreview && real.isEmpty ? Self.sample() : real))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ActivityEntry>) -> Void) {
        let now = Date.now, cal = Calendar.current, levels = Mailbox.levels()
        let midnight = cal.startOfDay(for: cal.date(byAdding: .day, value: 1, to: now) ?? now)
        completion(Timeline(entries: [
            ActivityEntry(date: now, levels: levels),
            ActivityEntry(date: midnight, levels: levels),
        ], policy: .after(cal.date(byAdding: .day, value: 1, to: midnight) ?? midnight)))
    }
}

// MARK: - Aussehen (Farben wie die GitHub-Ansicht)

private enum Look {
    static func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
        func ui(_ h: UInt32) -> UIColor {
            UIColor(red: CGFloat((h >> 16) & 0xff) / 255, green: CGFloat((h >> 8) & 0xff) / 255, blue: CGFloat(h & 0xff) / 255, alpha: 1)
        }
        let l = ui(light), d = ui(dark)
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? d : l })
    }
    static let background = dyn(0xffffff, 0x0d1117)
    /// Stufe 0 (kein Sport) bis 4 (viel)
    static let levels: [Color] = [
        dyn(0xebedf0, 0x161b22),
        dyn(0x9be9a8, 0x0e4429),
        dyn(0x40c463, 0x006d32),
        dyn(0x30a14e, 0x26a641),
        dyn(0x216e39, 0x39d353),
    ]
    static let todayRing = dyn(0x1f2328, 0xe6edf3)
}

struct ActivityGrid: View {
    let entry: ActivityEntry

    var body: some View {
        GeometryReader { geo in
            // 7 Zeilen + 6 Lücken (Lücke = 22 % eines Kästchens) füllen die Höhe
            let cell = geo.size.height / (7 + 6 * 0.22)
            let gap = cell * 0.22
            let weeks = max(1, Int((geo.size.width + gap) / (cell + gap)))
            let width = CGFloat(weeks) * cell + CGFloat(weeks - 1) * gap
            let cal = Calendar.current
            let today = cal.startOfDay(for: entry.date)
            let todayIdx = (cal.component(.weekday, from: today) + 5) % 7   // Mo = 0 … So = 6
            let thisMonday = cal.date(byAdding: .day, value: -todayIdx, to: today) ?? today

            HStack(spacing: gap) {
                ForEach(0..<weeks, id: \.self) { w in
                    VStack(spacing: gap) {
                        ForEach(0..<7, id: \.self) { d in
                            let date = cal.date(byAdding: .day, value: (w - weeks + 1) * 7 + d, to: thisMonday) ?? today
                            let future = date > today
                            let level = entry.levels[Mailbox.key(date)] ?? 0
                            RoundedRectangle(cornerRadius: cell * 0.24, style: .continuous)
                                .fill(Look.levels[min(4, max(0, level))])
                                .opacity(future ? 0 : 1)
                                .overlay {
                                    if date == today {
                                        RoundedRectangle(cornerRadius: cell * 0.24, style: .continuous)
                                            .strokeBorder(Look.todayRing.opacity(0.55), lineWidth: max(1, cell * 0.08))
                                    }
                                }
                                .frame(width: cell, height: cell)
                                .widgetAccentable(level > 0)
                        }
                    }
                }
            }
            .frame(width: width, height: geo.size.height)
            .frame(maxWidth: .infinity)   // Rest-Breite links und rechts gleich verteilen
        }
    }
}

struct PulseWidgetView: View {
    let entry: ActivityEntry
    var body: some View {
        ActivityGrid(entry: entry)
            .containerBackground(for: .widget) { Look.background }
    }
}

struct PulseActivityWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PulseActivity", provider: Provider()) { entry in
            PulseWidgetView(entry: entry)
        }
        .configurationDisplayName("Pulse – Aktivität")
        .description("Deine Sport-Tage als Kästchen, wie bei GitHub.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

#Preview(as: .systemSmall) { PulseActivityWidget() } timeline: { ActivityEntry(date: .now, levels: Provider.sample()) }
#Preview(as: .systemMedium) { PulseActivityWidget() } timeline: { ActivityEntry(date: .now, levels: Provider.sample()) }
