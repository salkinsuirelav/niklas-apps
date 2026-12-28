// CalendarView.swift – "Kalender" = Logbuch: was du getrackt hast + feste Termine + Sperrzeiten
// (wie viewCalendar() und dayColumn() in views.js)
//
// iPhone: ein Tag (mit ‹ › blättern). Mac: ganze Woche nebeneinander.
// Auf eine freie Stelle tippen → neuer Termin genau zu dieser Uhrzeit.

import SwiftUI
import FirebaseFirestore
import FirebaseAuth
#if os(macOS)
import AppKit
#endif

struct CalendarView: View {
    let store: TaskStore
    @AppStorage("weeklyGoal") private var weeklyGoal = 20
    @State private var anchor = DateText.today()
    @State private var editing: TaskItem?
    @State private var creating: TaskItem?
    @State private var blockEdit: BlockDraft?
    @AppStorage("calWeekdays") private var weekdaysOnly = false

    static let hourHeight: CGFloat = 56
    #if os(iOS)
    var dayCount: Int { 1 }
    var step: Int { 1 }
    #else
    var dayCount: Int { weekdaysOnly ? 5 : 7 }     // Mac: Mo–Fr oder 7 Tage (wie settings.calWeekdays)
    var step: Int { 7 }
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
                #if os(macOS)
                CalendarGrid(store: store, days: days, header: true, onOpen: { editing = $0 }, onCreate: { creating = $0 },
                             onBlock: { blockEdit = BlockDraft($0) })
                #else
                CalendarGrid(store: store, days: days, onOpen: { editing = $0 }, onCreate: { creating = $0 },
                             onBlock: { blockEdit = BlockDraft($0) })
                #endif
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
            .sheet(item: $blockEdit) { b in BlockEditor(store: store, draft: b) }
        }
    }

    // MARK: Teile

    var nav: some View {
        #if os(macOS)
        // Wie in der PWA: [Mo–Fr | 7 Tage]  ‹ Heute ›  🔒 Zeit sperren
        HStack(spacing: 8) {
            PillSegment(options: [("1", "Mo–Fr"), ("0", "7 Tage")],
                        selection: Binding(get: { weekdaysOnly ? "1" : "0" }, set: { weekdaysOnly = $0 == "1" }))
                .help("Wochenende ein-/ausblenden")
            navButton("chevron.left") { anchor = DateText.addDays(anchor, -step) }
            HeadButton(title: "Heute") { anchor = DateText.today() }
            navButton("chevron.right") { anchor = DateText.addDays(anchor, step) }
            HeadButton(title: "Zeit sperren", symbol: "lock") { blockEdit = BlockDraft(date: days.contains(DateText.today()) ? DateText.today() : days[0]) }
                .help("Zeit sperren: wird beim Planen freigehalten (z. B. Gym, Essen)")
        }
        #else
        HStack(spacing: 8) {
            navButton("chevron.left") { anchor = DateText.addDays(anchor, -step) }
            Button("Heute") { anchor = DateText.today() }
                .buttonStyle(.plain)
                .font(.small.weight(.medium)).lineLimit(1).fixedSize()
                .padding(.horizontal, 14).frame(height: 32)
                .background(Theme.card, in: Capsule())
                .hoverTint(Capsule())
            navButton("chevron.right") { anchor = DateText.addDays(anchor, step) }
            Button { blockEdit = BlockDraft(date: anchor) } label: {
                Image(systemName: "lock").font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32).background(Theme.card, in: Circle())
                    .hoverTint(Circle())
            }
            .buttonStyle(.plain)
        }
        #endif
    }

    func navButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32).background(navFill, in: Circle())
                .hoverTint(Circle())
        }
        .buttonStyle(.plain)
    }

    #if os(macOS)
    var navFill: Color { Theme.field }
    #else
    var navFill: Color { Theme.card }
    #endif

    /// Wochenstunden gegen das Wochenziel (wie weekGoalBar())
    var goalBar: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            let ws = TaskStore.weekStart(anchor)
            let ms = store.tracked(from: ws, to: DateText.addDays(ws, 7))
            let label = (Text(Fmt.hours(ms)).bold().monospacedDigit()
                 + Text(" / \(weeklyGoal)h \(ws == TaskStore.weekStart(DateText.today()) ? "diese Woche" : "in dieser Woche")").foregroundColor(.secondary))
            #if os(macOS)
            // .goalbar: Text und Balken in einer Zeile, Balken höchstens 420 breit
            HStack(spacing: 14) {
                label.font(.system(size: 14))
                ProgressBar(value: ms / 3_600_000 / Double(max(1, weeklyGoal))).frame(maxWidth: 420)
                Spacer(minLength: 0)
            }
            #else
            VStack(alignment: .leading, spacing: 8) {
                label
                ProgressBar(value: ms / 3_600_000 / Double(max(1, weeklyGoal)))
            }
            #endif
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
    var header = false                    // Tageskopf oben in der Karte (Kalender-Seite am Mac)
    let onOpen: (TaskItem) -> Void
    let onCreate: (TaskItem) -> Void      // neuer Termin (Datum + Uhrzeit schon gesetzt)
    var onBlock: (TimeBlock) -> Void = { _ in }
    @AppStorage("dayStart") private var dayStart = 7
    @AppStorage("dayEnd") private var dayEnd = 23

    var body: some View {
        VStack(spacing: 0) {
            if header {
                dayHeaders
                Divider()
            }
            grid
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    /// Kopf pro Tag wie .cal-header .dh: „Mo 7“ mittig, darunter gearbeitete Stunden klein
    var dayHeaders: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: 48, height: 1)
            ForEach(days, id: \.self) { d in
                let isToday = d == DateText.today()
                let worked = store.tracked(from: d, to: DateText.addDays(d, 1))
                VStack(spacing: 2) {
                    HStack(spacing: 4) {
                        Text(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"][DateText.weekday(d)])
                            .fontWeight(.semibold)
                            .foregroundStyle(isToday ? Color.red : Color.primary)
                        Text(String(Int(d.suffix(2)) ?? 0))
                            .foregroundStyle(isToday ? Color.red : Color.secondary)
                    }
                    .font(.system(size: 13))
                    Text(worked >= 60_000 ? Fmt.hours(worked) : "–")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .help("Gearbeitet")
                }
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
            }
        }
    }

    var grid: some View {
        ScrollViewReader { proxy in
            ScrollView {
                ZStack(alignment: .topLeading) {
                    HStack(alignment: .top, spacing: 0) {
                        timeAxis
                        ForEach(days, id: \.self) { d in
                            CalendarDayColumn(store: store, day: d, startMin: dayStart * 60, endMin: dayEnd * 60,
                                              onOpen: onOpen, onBlock: onBlock,
                                              onCreate: {
                                                  // Im Kalender angelegt = Termin (kein Haken), im Blatt auf „Aufgabe“ umstellbar
                                                  var t = TaskItem(id: "", title: "", date: d, time: $0)
                                                  t.kind = "event"
                                                  onCreate(t)
                                              })
                                .overlay(alignment: .leading) { Divider() }
                        }
                    }
                    .padding(.top, Self.edge)
                    // Sprungmarken fürs Scrollen: je 12 pt ÜBER der Stundenlinie, damit die Uhrzeit
                    // oben nicht abgeschnitten wird
                    VStack(spacing: 0) {
                        ForEach(dayStart..<max(dayStart + 1, dayEnd), id: \.self) { h in
                            Color.clear.frame(width: 1, height: CalendarView.hourHeight).id("h\(h)")
                        }
                    }
                    .padding(.top, Self.edge - 12)
                    .allowsHitTesting(false)
                }
                .padding(.bottom, 16)
            }
            .onAppear { scrollToNow(proxy) }
            .onChange(of: days) { scrollToNow(proxy) }
        }
    }

    var timeAxis: some View {
        VStack(alignment: .trailing, spacing: 0) {
            ForEach(dayStart..<max(dayStart + 1, dayEnd), id: \.self) { h in
                Text(String(format: "%02d:00", h % 24))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(height: CalendarView.hourHeight, alignment: .top)
                    .offset(y: -6)
            }
        }
        .frame(width: 48)
        .padding(.top, 6)
    }

    /// Luft oben, damit die erste Uhrzeit (z. B. 09:00) ganz zu sehen ist
    static let edge: CGFloat = 12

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
    var onBlock: (TimeBlock) -> Void = { _ in }
    let onCreate: (String) -> Void    // "HH:MM"

    @State private var editingEntry: TimeEntry? = nil  // Eintrag antippen → Zeiten ändern / löschen
    @State private var resizing: String? = nil   // Kästchen, dessen Ende gerade gezogen wird
    @State private var delta: Double = 0          // so viele Minuten länger/kürzer (während des Ziehens)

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
                        let shown = resizing == it.id ? it.withEnd(max(it.s + 15, it.e + delta)) : it
                        let h = max(Self.minHeight, y(shown.e) - y(shown.s) - 2)
                        CalEventView(store: store, item: shown, short: h < 36)
                            .frame(width: max(10, laneW - 4), height: h, alignment: .topLeading)
                            .overlay(alignment: .bottom) {
                                if let t = resizableTask(it) { resizeHandle(it, t) }
                            }
                            .offset(x: CGFloat(it.lane) * laneW + 2, y: y(it.s))
                            .onTapGesture {
                                switch it.kind {
                                case .task(let t, _): onOpen(t.at(day))
                                case .entry(let e, _): editingEntry = e
                                case .block(let b): onBlock(b)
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
        .sheet(item: $editingEntry) { e in EntryEditor(store: store, entry: e) }
    }
}

extension CalendarDayColumn {
    /// Nur echte, offene Termine (keine Vorschau einer Wiederholung, kein Eintrag, keine Sperrzeit)
    func resizableTask(_ it: CalItem) -> TaskItem? {
        guard case .task(let t, let rep) = it.kind, !rep, !t.isDone, !it.cont else { return nil }
        return t
    }

    /// Griff am unteren Rand: nach unten/oben ziehen = länger/kürzer (in 15-Minuten-Schritten), wie in der PWA
    func resizeHandle(_ it: CalItem, _ t: TaskItem) -> some View {
        ResizeGrip()
            .highPriorityGesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { v in
                        resizing = it.id
                        delta = Double(v.translation.height / hourH * 60)
                    }
                    .onEnded { _ in
                        let base = Double(t.duration > 0 ? t.duration : 30)
                        let mins = max(15, Int(((base + delta) / 15).rounded()) * 15)
                        if mins != t.duration { store.setDuration(t.id, mins) }
                        resizing = nil; delta = 0
                    }
            )
    }
}

/// Unterer Rand eines Termins: Strich zum Anfassen, am Mac Größen-Cursor
struct ResizeGrip: View {
    @State private var hover = false
    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear.frame(height: 12).contentShape(Rectangle())
            Capsule().fill(Color.secondary.opacity(hover ? 0.7 : 0.35)).frame(width: 22, height: 3).padding(.bottom, 3)
        }
        #if os(macOS)
        .onHover { h in
            hover = h
            if h { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
        }
        #endif
    }
}

extension CalItem {
    func withEnd(_ e: Double) -> CalItem { var c = self; c.e = e; return c }
}

extension TaskStore {
    /// Dauer eines Termins setzen (Kalender: Ende ziehen)
    func setDuration(_ id: String, _ minutes: Int) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        Self.tasksRef(uid).document(id).updateData(["duration": minutes, "updatedAt": Self.nowMs()])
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
            return ((rep ? "↻ " : "") + t.title, arrow + range, p?.color ?? Theme.accent, rep && !t.isEvent ? .preview : (t.isDone ? .done : .appt))
        case .block(let b):
            return ("🔒 " + (b.label.isEmpty ? "Gesperrt" : b.label), arrow + "\(b.start)–\(b.end)", .secondary, .block)
        case .entry(let en, let t):
            let p = store.project(store.entryProject(en))
            let end = en.isRunning ? "jetzt" : Self.hhmm(item.e)
            return (t?.title ?? store.entryTitle(en) ?? "Gelöschte Aufgabe", arrow + "\(Self.hhmm(item.s))–\(end)", p?.color ?? Theme.accent, en.isRunning ? .live : .entry)
        }
    }

    static func hhmm(_ min: Double) -> String {
        let m = ((Int(min.rounded()) % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }
}

// MARK: - Zeit sperren (wie das Fenster „Zeit sperren“ in der PWA, Sammlung "blocks")

struct BlockDraft: Identifiable {
    var id: String = UUID().uuidString
    var existing = false
    var label = ""
    var date: String
    var start = "12:00"
    var end = "13:00"
    var repeatRule = ""

    init(date: String) { self.date = date }
    init(_ b: TimeBlock) {
        id = b.id; existing = true; label = b.label; date = b.date
        start = b.start; end = b.end; repeatRule = b.repeatRule
    }
}

extension TaskStore {
    func saveBlock(_ b: BlockDraft) {
        guard let uid = currentUID else { return }
        let now = Clock.nowMs()
        var data: [String: Any] = ["label": b.label.trimmingCharacters(in: .whitespaces), "date": b.date,
                                   "start": b.start, "end": b.end, "repeat": b.repeatRule, "updatedAt": now]
        if !b.existing { data["createdAt"] = now }
        Firestore.firestore().collection("users").document(uid).collection("blocks").document(b.id).setData(data, merge: true)
    }
    func deleteBlock(_ id: String) {
        guard let uid = currentUID else { return }
        Firestore.firestore().collection("users").document(uid).collection("blocks").document(id).delete()
    }
}

struct BlockEditor: View {
    let store: TaskStore
    @State var draft: BlockDraft
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Bezeichnung", text: $draft.label, prompt: Text("z. B. Gym"))
                    DatePicker("Datum", selection: dateBinding, displayedComponents: .date)
                    DatePicker("Von", selection: timeBinding(\.start), displayedComponents: .hourAndMinute)
                    DatePicker("Bis", selection: timeBinding(\.end), displayedComponents: .hourAndMinute)
                    Picker("Wiederholen", selection: $draft.repeatRule) {
                        Text("Nur einmal").tag("")
                        Text("Täglich").tag("daily")
                        Text("Werktags (Mo–Fr)").tag("weekdays")
                        Text("Jede Woche an diesem Wochentag").tag("weekly")
                        if RepeatRule.days(draft.repeatRule) != nil { Text("Bestimmte Tage").tag(draft.repeatRule) }
                    }
                } footer: {
                    Text("Gesperrte Zeiten werden beim Planen freigehalten (z. B. Gym, Essen, Schlafen). Liegt „Bis“ vor „Von“, geht die Sperrzeit über Mitternacht.")
                }
                if draft.existing {
                    Section {
                        Button("Löschen", role: .destructive) { store.deleteBlock(draft.id); dismiss() }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Zeit sperren")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Speichern") { store.saveBlock(draft); dismiss() } }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 360)
        #endif
    }

    var dateBinding: Binding<Date> {
        Binding(get: { DateText.date(from: draft.date) ?? Date() },
                set: { draft.date = Self.dayFormatter.string(from: $0) })
    }
    func timeBinding(_ kp: WritableKeyPath<BlockDraft, String>) -> Binding<Date> {
        Binding(get: {
            let m = TaskStore.minutes(draft[keyPath: kp]) ?? 0
            return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
        }, set: {
            let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
            draft[keyPath: kp] = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        })
    }
    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}
