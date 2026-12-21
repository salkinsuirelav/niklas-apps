// HistoryView.swift – Mehr → Verlauf: Kalender (alle Sportarten), Übungen mit Fortschritt, Trainingstage
// (historyView, calendarView, sportDaySheet, exDetailView aus gym/app.js)

import SwiftUI
import Charts

/// Tab „Mehr“: oben Verlauf | Einstellungen, ein gemeinsamer NavigationStack (Übungs-Detail, Whoop …)
struct MoreTab: View {
    @Environment(UIState.self) private var ui

    var body: some View {
        @Bindable var ui = ui
        NavigationStack(path: $ui.historyPath) {
            Group {
                if ui.moreSeg == "settings" { MoreView() } else { HistoryView() }
            }
            .navigationDestination(for: String.self) { id in ExerciseDetail(exId: id) }
        }
    }
}

/// Verlauf | Einstellungen
struct MoreSeg: View {
    @Environment(UIState.self) private var ui
    var body: some View {
        @Bindable var ui = ui
        Seg(options: [("history", "Verlauf"), ("settings", "Einstellungen")], selection: $ui.moreSeg)
            .padding(.top, 6)
    }
}

struct HistoryView: View {
    @Environment(UIState.self) private var ui

    var body: some View {
        @Bindable var ui = ui
        Page {
            MoreSeg()
            TopHeader(title: "Verlauf")
            Seg(options: [("cal", "Kalender"), ("ex", "Übungen"), ("days", "Tage"), ("weight", "Gewicht")], selection: $ui.histMode)
            Group {
                switch ui.histMode {
                case "cal": SportCalendar()
                case "days": TrainingDays()
                case "weight": WeightHistory()
                default: ExerciseList()
                }
            }
            .padding(.top, 4)
        }
    }
}

// MARK: - Kalender

struct SportCalendar: View {
    @Environment(PulseStore.self) private var store
    @Environment(UIState.self) private var ui
    @State private var sheetDate: String? = nil

    var body: some View {
        let ym = ui.calMonth, first = ym + "-01", t = Day.today()
        let start = Day.monday(first)
        let dim = Day.daysInMonth(ym)
        let end = Day.add(first, dim)
        let cells: [String] = {
            var out: [String] = [], d = start
            while d < end || Day.weekday(d) != 0 { out.append(d); d = Day.add(d, 1) }
            return out
        }()
        let monthDays = cells.filter { $0.hasPrefix(ym) }
        var count: [String: Int] = [:]
        var active = 0
        for d in monthDays {
            let sp = store.sportsOf(d)
            if !sp.isEmpty { active += 1 }
            for x in sp { count[x, default: 0] += 1 }
        }
        let streak = store.weekStreak()

        return VStack(spacing: 12) {
            HStack(spacing: 10) {
                stat("Diesen Monat", "\(active) \(active == 1 ? "Tag" : "Tage")")
                stat("Serie", "\(streak) \(streak == 1 ? "Woche" : "Wochen") 🔥")
            }
            VStack(spacing: 10) {
                HStack {
                    IconButton(symbol: "chevron.left", size: 32) { withAnimation(.snappy) { ui.calMonth = Day.addMonth(ym, -1) } }
                    Spacer()
                    Text(Day.monthLabel(ym)).bold()
                    Spacer()
                    IconButton(symbol: "chevron.right", size: 32) { withAnimation(.snappy) { ui.calMonth = Day.addMonth(ym, 1) } }
                        .disabled(ym >= String(t.prefix(7))).opacity(ym >= String(t.prefix(7)) ? 0.25 : 1)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 7), spacing: 5) {
                    ForEach(Day.wd, id: \.self) { w in Text(w).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.muted) }
                    ForEach(cells, id: \.self) { d in dayCell(d, ym: ym, today: t) }
                }
                if count.isEmpty {
                    Text("Tippe auf einen Tag, um Sport einzutragen. Gym-Tage erscheinen automatisch.")
                        .font(.system(size: 13)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                } else {
                    FlowRow(items: count.sorted { $0.value > $1.value }.map { "\(sport($0.key).icon) \(sport($0.key).name) \($0.value)×" })
                }
            }
            .card()
            Button { sheetDate = t } label: { Label("Sport eintragen", systemImage: "plus") }
                .buttonStyle(.pill(primary: true, wide: true))
        }
        .sheet(item: Binding(get: { sheetDate.map(DateBox.init) }, set: { sheetDate = $0?.id })) { b in SportDaySheet(date: b.id) }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.muted)
            Text(value).font(.system(size: 18, weight: .bold))
        }
        .card(radius: 18, padding: 12)
    }

    private func dayCell(_ d: String, ym: String, today t: String) -> some View {
        let sp = store.sportsOf(d)
        var seen: [String] = []
        for x in sp where !seen.contains(x) { seen.append(x) }
        let icons = seen.map { sport($0).icon }
        let out = !d.hasPrefix(ym), future = d > t
        return Button { sheetDate = d } label: {
            VStack(spacing: 1) {
                Text("\(Day.dayNum(d))").font(.system(size: 13, weight: d == t ? .bold : .medium))
                    .foregroundStyle(d == t ? Theme.accent : Theme.text)
                Text(icons.prefix(3).joined() + (icons.count > 3 ? "+" : "")).font(.system(size: 11)).frame(height: 14)
            }
            .frame(maxWidth: .infinity).frame(height: 44)
            .background(!sp.isEmpty ? Theme.accent.opacity(0.14) : Theme.glassCard.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(d == t ? Theme.accent : .clear, lineWidth: 1.5))
            .opacity(out ? 0.35 : future ? 0.5 : 1)
        }
        .buttonStyle(PressScale())
        .disabled(future)
    }
}

struct DateBox: Identifiable { let id: String }

/// Einfache Zeile mit Umbruch für die Legende
struct FlowRow: View {
    let items: [String]
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { ForEach(items, id: \.self) { Text($0) } }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(stride(from: 0, to: items.count, by: 3)), id: \.self) { i in
                    HStack(spacing: 12) { ForEach(items[i..<min(i + 3, items.count)], id: \.self) { Text($0) } }
                }
            }
        }
        .font(.system(size: 13)).foregroundStyle(Theme.muted)
        .frame(maxWidth: .infinity)
    }
}

struct SportDaySheet: View {
    @Environment(PulseStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(\.dismiss) private var dismiss
    let date: String
    @AppStorage("pulse-sport-type") private var type = "fussball"
    @State private var min = ""
    @State private var note = ""

    var body: some View {
        let gym = store.isGymDay(date), acts = store.activitiesOf(date)
        let sets = store.setsOfDay(date).count
        let ms = store.gymEntries(date).reduce(0.0) { $0 + $1.ms() }
        SheetBody {
            SheetHead(title: Day.label(date))
            VStack(spacing: 0) {
                if gym {
                    RowButton(action: { dismiss(); ui.openDay(date) }) {
                        Text("🏋️").font(.system(size: 22))
                        VStack(alignment: .leading) {
                            Text("Gym").bold()
                            Text([sets > 0 ? "\(sets) Sätze" : "", ms > 0 ? Num.dur(ms) : ""].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.system(size: 14)).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Theme.faint)
                    }
                }
                ForEach(acts) { a in
                    HStack(spacing: 10) {
                        Text(sport(a.type).icon).font(.system(size: 22))
                        VStack(alignment: .leading) {
                            Text(sport(a.type).name).bold()
                            let info = [a.min.map { "\(Int($0)) min" } ?? "", a.note].filter { !$0.isEmpty }.joined(separator: " · ")
                            if !info.isEmpty { Text(info).font(.system(size: 14)).foregroundStyle(Theme.muted) }
                        }
                        Spacer()
                        IconButton(symbol: "xmark", size: 32, faint: true) { store.remove("gym_activities", a.id) }
                    }
                    .padding(.vertical, 8)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.hair).frame(height: 1) }
                }
                if !gym && acts.isEmpty { Text("Noch kein Sport an diesem Tag.").foregroundStyle(Theme.muted).frame(maxWidth: .infinity, alignment: .leading) }
            }
            SectionLabel("Sport hinzufügen")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(sports.filter { $0.id != "gym" }) { s in
                    let on = type == s.id
                    Button { type = s.id } label: {
                        VStack(spacing: 2) {
                            Text(s.icon).font(.system(size: 22))
                            Text(s.name).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(on ? Theme.accent.opacity(0.16) : Theme.glassCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(on ? Theme.accent.opacity(0.6) : Theme.glassLine))
                    }
                    .buttonStyle(PressScale())
                }
            }
            HStack(spacing: 8) {
                UnitField(placeholder: "60", text: $min, unit: "min", decimal: false).frame(width: 110)
                GlassField(placeholder: "Notiz (optional)", text: $note)
            }
            Button {
                store.addActivity(date: date, type: type, min: Num.parse(min).map { $0.rounded() }, note: note.trimmingCharacters(in: .whitespaces))
                min = ""; note = ""
            } label: { Label("Eintragen", systemImage: "plus") }
                .buttonStyle(.pill(primary: true, wide: true))
            if !gym && date == Day.today() {
                Button("Gym-Training loggen →") { dismiss(); ui.openDay(date) }
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.accent).frame(maxWidth: .infinity)
            }
        }
        .presentationDetents([.large])
    }
}

// MARK: - Gewicht

/// Körpergewicht: Wochenschnitt, Trend, Kurve, alle Einträge (gleiche Daten wie ⚖️ in der Ernährung: nut_weight)
struct WeightHistory: View {
    @Environment(PulseStore.self) private var store
    @State private var sheetDate: String? = nil

    var body: some View {
        let ws = store.weights
        let t = Day.today()
        let avg = { (from: Int, to: Int) -> Double? in
            let xs = ws.filter { $0.id > Day.add(t, from) && $0.id <= Day.add(t, to) }
            return xs.isEmpty ? nil : xs.reduce(0) { $0 + $1.kg } / Double(xs.count)
        }
        let a7 = avg(-7, 0), aPrev = avg(-14, -7)
        VStack(spacing: 12) {
            Button { sheetDate = t } label: {
                Label(ws.contains { $0.id == t } ? "Heutiges Gewicht ändern" : "Gewicht eintragen", systemImage: "scalemass")
            }
            .buttonStyle(.pill(primary: true, wide: true))
            if ws.isEmpty {
                EmptyHint(symbol: "scalemass", text: "Noch kein Gewicht eingetragen. Am besten morgens nach dem Aufstehen wiegen, aussagekräftig ist der Wochenschnitt.")
            } else {
                HStack(spacing: 10) {
                    stat("Aktuell", "\(Num.r1(ws[ws.count - 1].kg)) kg")
                    stat("Ø 7 Tage", a7.map { "\(Num.r1($0)) kg" } ?? "–")
                    stat("Trend", (a7 != nil && aPrev != nil) ? ((a7! - aPrev! > 0 ? "+" : "") + Num.r1(a7! - aPrev!) + " kg") : "–")
                }
                WeightChart(weights: ws)
                VStack(spacing: 0) {
                    ForEach(ws.reversed()) { w in
                        HStack {
                            Button { sheetDate = w.id } label: {
                                HStack {
                                    Text(Day.label(w.id))
                                    Spacer()
                                    Text("\(Num.r1(w.kg)) kg").bold().monospacedDigit()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            IconButton(symbol: "xmark", size: 32, faint: true) { store.remove("nut_weight", w.id) }
                        }
                        .padding(.vertical, 6)
                        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hair).frame(height: 1) }
                    }
                }
                .card()
            }
        }
        .sheet(item: Binding(get: { sheetDate.map(DateBox.init) }, set: { sheetDate = $0?.id })) { b in WeightSheet(date: b.id) }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
            Text(value).font(.system(size: 17, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .card(radius: 18, padding: 12)
    }
}

/// Gewichtskurve über die Zeit: Zeitraum wählbar, Datumsachse, gestrichelt der Ø der letzten 7 Tage
struct WeightChart: View {
    let weights: [Weight]
    @AppStorage("pulse-weight-range") private var range = "3m"

    private struct Pt: Identifiable { let id: String; let date: Date; let kg: Double; let avg: Double }

    var body: some View {
        let days = ["1m": 30, "3m": 91, "1y": 365][range]
        let from = days.map { Day.add(Day.today(), -$0) } ?? ""
        // Ø 7 Tage je Eintrag (gleitend, über alle Einträge gerechnet)
        let pts: [Pt] = weights.filter { $0.id > from }.map { w in
            let win = weights.filter { $0.id > Day.add(w.id, -7) && $0.id <= w.id }
            return Pt(id: w.id, date: Day.date(w.id), kg: w.kg, avg: win.reduce(0) { $0 + $1.kg } / Double(max(1, win.count)))
        }
        let lo = (pts.map(\.kg).min() ?? 0), hi = (pts.map(\.kg).max() ?? 0)
        let pad = max(0.5, (hi - lo) * 0.15)
        VStack(alignment: .leading, spacing: 10) {
            Seg(options: [("1m", "1 Monat"), ("3m", "3 Monate"), ("1y", "1 Jahr"), ("all", "Alle")], selection: $range)
            if pts.count < 2 {
                Text(weights.count < 2 ? "Ab dem 2. Eintrag siehst du hier deine Kurve." : "In diesem Zeitraum gibt es weniger als 2 Einträge.")
                    .font(.system(size: 14)).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity).frame(height: 120)
            } else {
                Chart {
                    ForEach(pts) { p in
                        AreaMark(x: .value("Datum", p.date, unit: .day), yStart: .value("kg", lo - pad), yEnd: .value("kg", p.kg))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(LinearGradient(colors: [Theme.accent.opacity(0.22), Theme.accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Datum", p.date, unit: .day), y: .value("kg", p.kg), series: .value("Linie", "Gewicht"))
                            .interpolationMethod(.monotone)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .foregroundStyle(Theme.accent)
                        if pts.count <= 40 {
                            PointMark(x: .value("Datum", p.date, unit: .day), y: .value("kg", p.kg)).symbolSize(28).foregroundStyle(Theme.accent)
                        }
                        LineMark(x: .value("Datum", p.date, unit: .day), y: .value("kg", p.avg), series: .value("Linie", "Ø 7 Tage"))
                            .interpolationMethod(.monotone)
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                            .foregroundStyle(Theme.muted)
                    }
                }
                .chartYScale(domain: (lo - pad)...(hi + pad))
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine().foregroundStyle(Theme.hair)
                        AxisValueLabel(format: range == "1m" ? Date.FormatStyle.dateTime.day().month(.abbreviated) : Date.FormatStyle.dateTime.month(.abbreviated).year(.twoDigits))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine().foregroundStyle(Theme.hair)
                        AxisValueLabel()
                    }
                }
                .environment(\.locale, Locale(identifier: "de_DE"))
                .frame(height: 220)
                .animation(.snappy, value: range)
                HStack(spacing: 14) {
                    Label("Gewicht", systemImage: "circle.fill").foregroundStyle(Theme.accent)
                    Label("Ø 7 Tage", systemImage: "line.diagonal").foregroundStyle(Theme.muted)
                    Spacer()
                    if let f = pts.first, let l = pts.last {
                        let d = l.kg - f.kg
                        Text("\(d > 0 ? "+" : "")\(Num.r1(d)) kg im Zeitraum").foregroundStyle(Theme.muted)
                    }
                }
                .font(.system(size: 12))
                .labelStyle(.titleAndIcon)
            }
        }
        .card()
    }
}

// MARK: - Trainingstage

struct TrainingDays: View {
    @Environment(PulseStore.self) private var store
    @Environment(UIState.self) private var ui
    var body: some View {
        if store.trainingDates.isEmpty {
            EmptyHint(text: "Noch keine Trainingstage.")
        } else {
            LazyVStack(spacing: 10) {
                ForEach(store.trainingDates, id: \.self) { d in
                    let ids = store.exIdsOfDay(d).filter { !store.setsOf($0, date: d).isEmpty }
                    let plan = store.plan(store.days[d]?.planId)
                    Button { ui.openDay(d) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                (Text(Day.label(d)).bold() + Text(plan.map { " · \($0.name)" } ?? "").foregroundColor(Theme.muted))
                                Text(ids.map { store.exName($0) }.joined(separator: ", ")).font(.system(size: 14)).foregroundStyle(Theme.muted)
                                    .lineLimit(2).multilineTextAlignment(.leading)
                            }
                            Spacer()
                            Text("\(store.setsOfDay(d).count) Sätze").font(.system(size: 14)).foregroundStyle(Theme.muted)
                        }
                        .foregroundStyle(Theme.text)
                        .card(radius: 20, padding: 14)
                    }
                    .buttonStyle(PressScale(scale: 0.97))
                }
            }
        }
    }
}

// MARK: - Übungen + Fortschritt

/// Diagramm-Werte je Erfassungsart: (Schlüssel, Label, Funktion, Einheit)
struct Metric { let key: String; let label: String; let value: (Session) -> Double; let unit: String }

extension PulseStore {
    func metrics(_ exId: String) -> [Metric] {
        let k = kindOf(exId)
        func maxOf(_ sets: [GymSet], _ f: (GymSet) -> Double) -> Double { sets.map(f).max() ?? 0 }
        switch k {
        case .cardio:
            let kmh = lvlLabel(exId) == "km/h"
            return [Metric(key: "w", label: "Dauer", value: { self.cardioMin($0.sets) }, unit: "min"),
                    Metric(key: "e", label: kmh ? "Tempo" : "Stufe", value: { maxOf($0.sets.filter(\.isCardio)) { $0.lvl ?? 0 } }, unit: kmh ? "km/h" : "")]
        case .time:
            return [Metric(key: "w", label: "Längste Zeit", value: { maxOf($0.sets.filter(\.isTime)) { $0.sec ?? 0 } }, unit: "s"),
                    Metric(key: "v", label: "Gesamtzeit", value: { $0.sets.filter(\.isTime).reduce(0) { $0 + ($1.sec ?? 0) } }, unit: "s")]
        case .reps:
            return [Metric(key: "w", label: "Meiste Wdh", value: { maxOf(self.weightSets($0.sets)) { $0.r ?? 0 } }, unit: "Wdh"),
                    Metric(key: "v", label: "Gesamt-Wdh", value: { self.weightSets($0.sets).reduce(0) { $0 + ($1.r ?? 0) } }, unit: "Wdh")]
        case .weight:
            return [Metric(key: "w", label: "Max. Gewicht", value: { maxOf(self.weightSets($0.sets)) { $0.w ?? 0 } }, unit: "kg"),
                    Metric(key: "e", label: "Gesch. 1RM", value: { maxOf(self.weightSets($0.sets)) { e1rm($0.w ?? 0, $0.r ?? 0) } }, unit: "kg"),
                    Metric(key: "v", label: "Volumen", value: { self.weightSets($0.sets).reduce(0) { $0 + ($1.w ?? 0) * ($1.r ?? 0) } }, unit: "kg")]
        }
    }
}
func metricText(_ v: Double, _ unit: String) -> String { unit == "s" ? Num.sec(v) : "\(Num.kg(v)) \(unit)" }

struct ExerciseList: View {
    @Environment(PulseStore.self) private var store
    @Environment(UIState.self) private var ui

    var body: some View {
        let list = store.exercises.map { ($0, store.sessions($0.id)) }.filter { !$0.1.isEmpty }.sorted { $0.1[0].date > $1.1[0].date }
        if list.isEmpty {
            EmptyHint(text: "Sobald du Sätze loggst, siehst du hier deinen Fortschritt.")
        } else {
            LazyVStack(spacing: 10) {
                ForEach(list, id: \.0.id) { ex, ses in
                    let m = store.metrics(ex.id)[0]
                    let pts = ses.prefix(12).reversed().map(m.value)
                    let top = ses.map(m.value).max() ?? 0
                    Button { ui.historyPath = [ex.id] } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ex.name).bold()
                                Text("\(ses.count)× · zuletzt \(Day.label(ses[0].date)) · max \(metricText(top, m.unit))")
                                    .font(.system(size: 14)).foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            Sparkline(values: Array(pts))
                        }
                        .foregroundStyle(Theme.text)
                        .card(radius: 20, padding: 14)
                    }
                    .buttonStyle(PressScale(scale: 0.97))
                }
            }
        }
    }
}

struct Sparkline: View {
    let values: [Double]
    var body: some View {
        if values.count >= 2 {
            Chart(Array(values.enumerated()), id: \.offset) { i, v in
                LineMark(x: .value("i", i), y: .value("v", v))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Theme.accent)
            }
            .chartXAxis(.hidden).chartYAxis(.hidden)
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(width: 72, height: 28)
        }
    }
}

struct ExerciseDetail: View {
    @Environment(PulseStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(\.dismiss) private var dismiss
    let exId: String
    @State private var metric = "w"

    var body: some View {
        let ses = store.sessions(exId)
        let kind = store.kindOf(exId)
        let ms = store.metrics(exId)
        let m = ms.first { $0.key == metric } ?? ms[0]
        let pts = ses.reversed().map { (date: $0.date, v: m.value($0)) }
        let all = store.setsOf(exId)
        Page {
            TopHeader(title: store.exName(exId), sub: "\(ses.count) Einheiten") {
                IconButton(symbol: "chevron.left") { dismiss() }
            } trailing: { EmptyView() }
            if ses.isEmpty {
                EmptyHint(text: "Für diese Übung gibt es noch keine Sätze.")
            } else {
                HStack(spacing: 10) {
                    switch kind {
                    case .cardio:
                        stat("Längste Einheit", "\(Num.kg(ses.map { store.cardioMin($0.sets) }.max() ?? 0)) min")
                        stat("Gesamt", "\(Num.kg(store.cardioMin(all))) min")
                    case .time:
                        stat("Längste Zeit", Num.sec(all.filter(\.isTime).map { $0.sec ?? 0 }.max() ?? 0))
                        stat("Gesamt", Num.sec(all.filter(\.isTime).reduce(0) { $0 + ($1.sec ?? 0) }))
                    case .reps:
                        stat("Meiste Wdh", "\(Int(store.weightSets(all).map { $0.r ?? 0 }.max() ?? 0))")
                        stat("Gesamt-Wdh", "\(Int(store.weightSets(all).reduce(0) { $0 + ($1.r ?? 0) }))")
                    case .weight:
                        if let best = store.weightSets(all).max(by: { e1rm($0.w ?? 0, $0.r ?? 0) < e1rm($1.w ?? 0, $1.r ?? 0) }) {
                            stat("Bester Satz", "\(Num.kg(best.w ?? 0)) × \(Int(best.r ?? 0))")
                            stat("Gesch. 1RM", "\(Num.kg((e1rm(best.w ?? 0, best.r ?? 0) * 2).rounded() / 2)) kg")
                        }
                    }
                    stat("Einheiten", "\(ses.count)")
                }
                Seg(options: ms.map { ($0.key, $0.label) }, selection: $metric)
                Group {
                    if pts.count < 2 {
                        Text("Ab der 2. Einheit siehst du hier eine Kurve.").font(.system(size: 14)).foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity).padding(.vertical, 30)
                    } else {
                        Chart(Array(pts.enumerated()), id: \.offset) { i, p in
                            AreaMark(x: .value("Tag", i), y: .value(m.unit, p.v))
                                .interpolationMethod(.monotone)
                                .foregroundStyle(Theme.accent.opacity(0.1))
                            LineMark(x: .value("Tag", i), y: .value(m.unit, p.v))
                                .interpolationMethod(.monotone)
                                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                                .foregroundStyle(Theme.accent)
                            PointMark(x: .value("Tag", i), y: .value(m.unit, p.v))
                                .symbolSize(40)
                                .foregroundStyle(Theme.accent)
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .chartXAxis {
                            let idx = Array(Set([0, (pts.count - 1) / 2, pts.count - 1])).sorted()
                            AxisMarks(values: idx) { v in
                                AxisValueLabel { if let i = v.as(Int.self), pts.indices.contains(i) { Text(Day.short(pts[i].date)) } }
                            }
                        }
                        .chartYAxisLabel(m.unit)
                        .frame(height: 180)
                        .animation(.snappy, value: metric)
                    }
                }
                .card()
                LazyVStack(spacing: 10) {
                    ForEach(ses, id: \.date) { x in
                        Button { ui.openDay(x.date) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Day.label(x.date)).bold()
                                    Text(store.setsLine(x.sets)).font(.system(size: 14)).foregroundStyle(Theme.muted).multilineTextAlignment(.leading)
                                }
                                Spacer()
                                Text(metricText(m.value(x), m.unit)).font(.system(size: 14)).foregroundStyle(Theme.muted)
                            }
                            .foregroundStyle(Theme.text)
                            .card(radius: 20, padding: 14)
                        }
                        .buttonStyle(PressScale(scale: 0.97))
                    }
                }
            }
        }
        .onAppear { if !ms.contains(where: { $0.key == metric }) { metric = "w" } }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
            Text(value).font(.system(size: 17, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .card(radius: 18, padding: 12)
    }
}
