// CalendarView.swift – "Kalender" = Logbuch: was du getrackt hast + feste Termine + Sperrzeiten
// (wie viewCalendar() und dayColumn() in views.js)
//
// iPhone: ein Tag (mit ‹ › blättern). Mac: ganze Woche nebeneinander.
// Auf eine freie Stelle tippen → neuer Termin genau zu dieser Uhrzeit.

import SwiftUI

struct CalendarView: View {
    let store: TaskStore
    @AppStorage("weeklyGoal") private var weeklyGoal = 20
    @State private var anchor = DateText.today()
    @State private var editing: TaskItem?
    @State private var creating: TaskItem?

    static let hourHeight: CGFloat = 56
    #if os(iOS)
    let dayCount = 1
    #else
    let dayCount = 7
    #endif

    /// iPhone: der gewählte Tag. Mac: die Woche (ab Montag) dieses Tages.
    var days: [String] {
        dayCount == 1 ? [anchor] : (0..<dayCount).map { DateText.addDays(TaskStore.weekStart(anchor), $0) }
    }

    var body: some View {
        MaybeStack {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: "Kalender", subtitle: subtitle) { nav }
                goalBar
                if dayCount > 1 { dayHeaders }
                CalendarGrid(store: store, days: days, onOpen: { editing = $0 }, onCreate: { creating = $0 })
            }
            .page(maxWidth: dayCount == 1 ? 760 : .infinity)
            #if os(macOS)
            .padding(.bottom, 16)
            #endif
            .background(Theme.background)
            .hideBarUnlessPushed()
            .sheet(item: $editing) { t in
                TaskEditor(store: store, task: t, projects: store.activeProjects,
                           onSave: { store.update($0) }, onDelete: { store.delete(t) })
            }
            .sheet(item: $creating) { t in
                TaskEditor(store: store, task: t, projects: store.activeProjects) { new in
                    store.add(new)
                }
            }
        }
    }

    // MARK: Teile

    var nav: some View {
        HStack(spacing: 8) {
            navButton("chevron.left") { anchor = DateText.addDays(anchor, -dayCount) }
            Button("Heute") { anchor = DateText.today() }
                .buttonStyle(.plain)
                .font(.small).padding(.horizontal, 12).padding(.vertical, 7)
                .background(Theme.card, in: Capsule())
            navButton("chevron.right") { anchor = DateText.addDays(anchor, dayCount) }
        }
    }

    func navButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32).background(Theme.card, in: Circle())
        }
        .buttonStyle(.plain)
    }

    /// Wochenstunden gegen das Wochenziel (wie weekGoalBar())
    var goalBar: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            let ws = TaskStore.weekStart(anchor)
            let ms = store.tracked(from: ws, to: DateText.addDays(ws, 7))
            VStack(alignment: .leading, spacing: 8) {
                (Text(Fmt.hours(ms)).bold().monospacedDigit()
                 + Text(" / \(weeklyGoal)h \(ws == TaskStore.weekStart(DateText.today()) ? "diese Woche" : "in dieser Woche")").foregroundColor(.secondary))
                ProgressBar(value: ms / 3_600_000 / Double(max(1, weeklyGoal)))
            }
        }
    }

    /// Mac: Kopfzeile pro Tag mit gearbeiteten Stunden
    var dayHeaders: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: 48, height: 1)   // ohne Höhe würde Color.clear die ganze Seite füllen
            ForEach(days, id: \.self) { d in
                let worked = store.tracked(from: d, to: DateText.addDays(d, 1))
                HStack(spacing: 4) {
                    Text(weekdayShort(d)).bold()
                    Text(String(Int(d.suffix(2)) ?? 0))
                    Spacer()
                    Text(worked >= 60_000 ? Fmt.hours(worked) : "–").font(.caption).foregroundStyle(.secondary)
                }
                .foregroundStyle(d == DateText.today() ? Theme.accent : .primary)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity)
            }
        }
    }

    var subtitle: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        if dayCount == 1, let d = DateText.date(from: anchor) {
            f.setLocalizedDateFormatFromTemplate("EEEE d MMMM")
            return f.string(from: d)
        }
        guard let a = DateText.date(from: days[0]), let b = DateText.date(from: days[days.count - 1]) else { return "" }
        f.setLocalizedDateFormatFromTemplate("d MMM")
        return "\(f.string(from: a)) – \(f.string(from: b))"
    }

    func weekdayShort(_ d: String) -> String { ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"][DateText.weekday(d)] }
}

// MARK: - Zeitachse + Tages-Spalten (Kalender-Seite und „Kalender heute“ auf dem Mac)

struct CalendarGrid: View {
    let store: TaskStore
    let days: [String]
    let onOpen: (TaskItem) -> Void
    let onCreate: (TaskItem) -> Void      // neuer Termin (Datum + Uhrzeit schon gesetzt)
    @AppStorage("dayStart") private var dayStart = 7
    @AppStorage("dayEnd") private var dayEnd = 23

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                HStack(alignment: .top, spacing: 0) {
                    timeAxis
                    ForEach(days, id: \.self) { d in
                        CalendarDayColumn(store: store, day: d, startMin: dayStart * 60, endMin: dayEnd * 60,
                                          onOpen: onOpen,
                                          onCreate: { onCreate(TaskItem(id: "", title: "", date: d, time: $0)) })
                            .overlay(alignment: .leading) { Divider() }
                    }
                }
                .padding(.bottom, 30)
            }
            .onAppear { scrollToNow(proxy) }
            .onChange(of: days) { scrollToNow(proxy) }
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    var timeAxis: some View {
        VStack(alignment: .trailing, spacing: 0) {
            ForEach(dayStart..<max(dayStart + 1, dayEnd), id: \.self) { h in
                Text(String(format: "%02d:00", h % 24))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(height: CalendarView.hourHeight, alignment: .top)
                    .offset(y: -6)
                    .id("h\(h)")
            }
        }
        .frame(width: 48)
        .padding(.top, 6)
    }

    func scrollToNow(_ proxy: ScrollViewProxy) {
        let hour = Calendar.current.component(.hour, from: Date())
        let target = min(max(dayStart, hour - 1), dayEnd - 1)
        DispatchQueue.main.async { proxy.scrollTo("h\(target)", anchor: .top) }
    }
}

// MARK: - Was in einer Tages-Spalte liegt

struct CalItem: Identifiable {
    enum Kind {
        case task(TaskItem, repeatPreview: Bool)
        case block(TimeBlock)
        case entry(TimeEntry, TaskItem?)
    }
    let id: String
    let kind: Kind
    var s: Double            // Minuten ab 00:00 dieses Tages
    var e: Double
    var cont = false         // läuft vom Vortag weiter
    var lane = 0
    var lanes = 1
}

extension TaskStore {
    /// Alles, was an einem Tag Zeit belegt (wie segmentsOn() in model.js), zugeschnitten auf [a, b]
    /// `minSpan`: so viele Minuten ist ein Kästchen mindestens hoch (kurze Einträge) – zählt für die Spalten mit
    func calendarItems(on day: String, from a: Double, to b: Double, now: Double = Clock.nowMs(), minSpan: Double = 0) -> [CalItem] {
        var out: [CalItem] = []
        func push(_ id: String, _ kind: CalItem.Kind, _ s: Double, _ e: Double) {
            guard e > a, s < b else { return }
            out.append(CalItem(id: id, kind: kind, s: max(s, a), e: min(e, b), cont: s < a))
        }
        let t0 = Clock.ms(of: day), t1 = Clock.ms(of: DateText.addDays(day, 1))
        // Termine, an denen heute schon gearbeitet wurde, zeigt der Kalender nur als echte Einträge
        let worked = Set(entries.filter { $0.ms(from: t0, to: t1, now: now) > 0 }.compactMap(\.taskId))
        let candidates = (tasksByDate[day] ?? []) + repeating.filter { $0.date != day }
        for t in candidates where t.time != nil && !worked.contains(t.id) {
            let rep = t.date != day
            if rep && !repeatsOn(t, day) { continue }
            guard let m = Self.minutes(t.time) else { continue }
            push("t\(t.id)", .task(t, repeatPreview: rep), Double(m), Double(m + (t.duration > 0 ? t.duration : 30)))
        }
        // Sperrzeiten von heute und vom Vortag (falls über Mitternacht)
        for (d, off) in [(DateText.addDays(day, -1), -1440.0), (day, 0.0)] {
            for bl in blocks where bl.applies(on: d) {
                guard let s0 = Self.minutes(bl.start), var e0 = Self.minutes(bl.end) else { continue }
                if e0 <= s0 { e0 += 1440 }
                push("b\(bl.id)\(d)", .block(bl), Double(s0) + off, Double(e0) + off)
            }
        }
        // Logbuch: erfasste Zeiten
        for en in entries {
            let s = (en.start - t0) / 60_000, e = ((en.end ?? now) - t0) / 60_000
            if e - s < 1 && en.end != nil { continue }
            push("e\(en.id)", .entry(en, task(en.taskId)), s, e)
        }
        return Self.layoutLanes(out, minSpan: minSpan)
    }

    /// Überlappende Einträge nebeneinander statt übereinander (wie layoutLanes())
    static func layoutLanes(_ input: [CalItem], minSpan: Double = 0) -> [CalItem] {
        var items = input.sorted { $0.s != $1.s ? $0.s < $1.s : $0.e > $1.e }
        func end(_ it: CalItem) -> Double { max(it.e, it.s + minSpan) }   // sichtbares Ende
        var cluster: [Int] = [], clusterEnd = -Double.infinity
        func finish() {
            var lanes: [Double] = []
            for i in cluster {
                var l = lanes.firstIndex { $0 <= items[i].s } ?? -1
                if l == -1 { l = lanes.count; lanes.append(0) }
                lanes[l] = end(items[i])
                items[i].lane = l
            }
            for i in cluster { items[i].lanes = lanes.count }
        }
        for i in items.indices {
            if items[i].s >= clusterEnd && !cluster.isEmpty { finish(); cluster = [] }
            cluster.append(i)
            clusterEnd = max(clusterEnd, end(items[i]))
        }
        if !cluster.isEmpty { finish() }
        return items
    }
}

// MARK: - Eine Tages-Spalte

struct CalendarDayColumn: View {
    let store: TaskStore
    let day: String
    let startMin: Int
    let endMin: Int
    let onOpen: (TaskItem) -> Void
    let onCreate: (String) -> Void    // "HH:MM"

    var hourH: CGFloat { CalendarView.hourHeight }
    static let minHeight: CGFloat = 22   // kürzeste Kästchen-Höhe (damit Titel lesbar bleibt)
    func y(_ min: Double) -> CGFloat { CGFloat(min - Double(startMin)) * hourH / 60 }

    var body: some View {
        let hours = max(1, (endMin - startMin) / 60)
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .topLeading) {
                    // Stundenlinien + freie Fläche zum Antippen
                    VStack(spacing: 0) {
                        ForEach(0..<hours, id: \.self) { _ in
                            Rectangle().fill(Color.secondary.opacity(0.15)).frame(height: 1)
                            Spacer(minLength: 0).frame(height: hourH - 1)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(coordinateSpace: .local) { pt in
                        let m = Double(startMin) + Double(pt.y / hourH * 60)
                        let q = Int((m / 15).rounded(.down)) * 15
                        onCreate(String(format: "%02d:%02d", (q / 60) % 24, q % 60))
                    }

                    ForEach(store.calendarItems(on: day, from: Double(startMin), to: Double(endMin),
                                                now: ctx.date.timeIntervalSince1970 * 1000,
                                                minSpan: Double(Self.minHeight / hourH * 60))) { it in
                        let laneW = w / CGFloat(it.lanes)
                        let h = max(Self.minHeight, y(it.e) - y(it.s) - 2)
                        CalEventView(store: store, item: it, short: h < 36)
                            .frame(width: max(10, laneW - 4), height: h, alignment: .topLeading)
                            .offset(x: CGFloat(it.lane) * laneW + 2, y: y(it.s))
                            .onTapGesture {
                                switch it.kind {
                                case .task(let t, _): onOpen(t)
                                case .entry(_, let t): if let t { onOpen(t) }
                                case .block: break
                                }
                            }
                    }

                    // Rote Jetzt-Linie
                    if day == DateText.today() {
                        let now = Calendar.current.dateComponents([.hour, .minute], from: ctx.date)
                        let m = Double((now.hour ?? 0) * 60 + (now.minute ?? 0))
                        if m >= Double(startMin) && m <= Double(endMin) {
                            HStack(spacing: 0) {
                                Circle().fill(.red).frame(width: 8, height: 8)
                                Rectangle().fill(.red).frame(height: 2)
                            }
                            .offset(x: -4, y: y(m) - 4)
                            .allowsHitTesting(false)
                        }
                    }
                }
            }
            .frame(height: CGFloat(hours) * hourH)
        }
        .padding(.top, 6)
        .frame(maxWidth: .infinity)
    }
}

/// Ein Kästchen im Kalender
struct CalEventView: View {
    let store: TaskStore
    let item: CalItem
    let short: Bool

    var body: some View {
        let i = info
        let title = i.0, time = i.1, color = i.2, style = i.3
        Group {
            if short {
                HStack(spacing: 4) {
                    Text(title).bold().lineLimit(1)
                    Text(time).foregroundStyle(.secondary).lineLimit(1)
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(time).foregroundStyle(.secondary).lineLimit(1)
                    Text(title).bold().lineLimit(3)
                }
            }
        }
        .font(.caption)
        .padding(.horizontal, 6).padding(.vertical, short ? 2 : 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(color.opacity(style == .block ? 0.10 : 0.18), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(alignment: .leading) {
            if style != .block { RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 3).padding(.vertical, 3) }
        }
        .overlay {
            if style == .live {
                RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(color, lineWidth: 1.5)
            }
        }
        .opacity(style == .preview || style == .done ? 0.55 : 1)
        .clipped()
    }

    enum Style { case appt, preview, done, block, entry, live }

    var info: (String, String, Color, Style) {
        let range = "\(Self.hhmm(item.s))–\(Self.hhmm(item.e))"
        let arrow = item.cont ? "↳ " : ""
        switch item.kind {
        case .task(let t, let rep):
            let p = store.project(t.projectId)
            return ((rep ? "↻ " : "") + t.title, arrow + range, p?.color ?? Theme.accent, rep ? .preview : (t.isDone ? .done : .appt))
        case .block(let b):
            return ("🔒 " + (b.label.isEmpty ? "Gesperrt" : b.label), arrow + "\(b.start)–\(b.end)", .secondary, .block)
        case .entry(let en, let t):
            let p = store.project(store.entryProject(en))
            let end = en.isRunning ? "jetzt" : Self.hhmm(item.e)
            return (t?.title ?? "Gelöschte Aufgabe", arrow + "\(Self.hhmm(item.s))–\(end)", p?.color ?? Theme.accent, en.isRunning ? .live : .entry)
        }
    }

    static func hhmm(_ min: Double) -> String {
        let m = ((Int(min.rounded()) % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }
}
