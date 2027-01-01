// OverviewView.swift – Tab „Übersicht“ (Stil: Whoop-/Fitness-Startseite aus Niklas' Vorlagen)
//
//   Kopf: Datum + Whoop-Akku + Einstellungen, Begrüßung
//   Drei Ringe wie bei Whoop: Schlaf, Erholung (beide leer, bis das Band Daten liefert), Belastung 0–21 (Strain.swift)
//   Coach-Karte: letzte Antwort des Coachs oder „Tipp für heute holen“
//   Health Monitor: Puls (Whoop live), Gewicht Ø 7 Tage, Schritte (Apple Health, Steps.swift), HRV (kommt mit dem Whoop-Verlauf)
//   Training Load: Wochenleiste Mo–So, Tacho „Sporttage“ und „Gym-Woche“ (Ziel = Tage mit Plan)
//   Ernährung: Makro-Balken
// Alles kommt aus den Caches im Store (nur 7–14 Tage, keine teuren Schleifen).

import SwiftUI

struct OverviewView: View {
    @Environment(PulseStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(\.scenePhase) private var phase
    @State private var band = WhoopBand.shared

    var body: some View {
        let today = Day.today()
        let eaten = store.sum(store.logOf(today))
        let g = store.goals
        NavigationStack {
            Page {
                header(today)

                DayRings(today: today)

                coachCard

                SectionTitle("Health Monitor")
                Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                    GridRow {
                        metric("waveform.path.ecg", "Puls", band.bpm.map { "\($0)" } ?? "–", "bpm",
                               band.bpm == nil ? bandStatus : "live", Theme.ringRed)
                        weightMetric(today)
                    }
                    GridRow {
                        StepsTile(today: today)
                        metric("heart.text.square", "HRV", "–", "ms", "kommt mit Whoop", Theme.ringGreen)
                    }
                }

                SectionTitle("Training Load")
                weekStrip(today)
                gauges(today)
                Button { ui.openDay(today) } label: { Label(store.setsOfDay(today).isEmpty ? "Training starten" : "Zum Training", systemImage: "play.fill") }
                    .buttonStyle(WhitePill())

                SectionTitle("Ernährung")
                macroCard(eaten, g)
            }
            .navigationDestination(for: String.self) { _ in WhoopView() }
        }
        // Gekoppeltes Band beim Öffnen verbinden → Akku + Puls sind aktuell
        .onAppear { if band.hasSavedBand && band.state == .idle { band.connect() } }
        .task(id: phase) { if phase == .active { await StepCounter.shared.refresh() } }
    }

    // MARK: Kopf

    private func header(_ today: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Heute").font(.system(size: 14)).foregroundStyle(Theme.muted)
                    Text(dateLine(today)).font(.system(size: 22, weight: .bold))
                }
                Spacer()
                NavigationLink(value: "whoop") {
                    HStack(spacing: 6) {
                        Image(systemName: batterySymbol)
                            .foregroundStyle((band.battery ?? 100) <= 20 ? Theme.ringRed : Theme.text)
                        Text(band.battery.map { "\($0) %" } ?? "Whoop").monospacedDigit()
                        if band.state == .connected { Circle().fill(Theme.ringGreen).frame(width: 6, height: 6) }
                    }
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                    .opacity(band.state == .connected ? 1 : 0.7)
                    .padding(.horizontal, 14).frame(height: 40)
                    .background(Theme.glassFill, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.glassLine))
                }
                IconButton(symbol: "gearshape") { ui.moreSeg = "settings"; ui.historyPath = []; ui.tab = .more }
            }
            Text(greeting).font(.system(size: 28, weight: .bold))
        }
        .padding(.top, 8)
    }

    private func dateLine(_ d: String) -> String {
        let p = d.split(separator: "-").compactMap { Int($0) }
        let m = ["Jan", "Feb", "März", "Apr", "Mai", "Juni", "Juli", "Aug", "Sept", "Okt", "Nov", "Dez"]
        return p.count == 3 ? "\(p[2]). \(m[p[1] - 1])" : d
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        let s = h < 5 ? "Gute Nacht" : h < 11 ? "Guten Morgen" : h < 17 ? "Guten Tag" : "Guten Abend"
        return "\(s), Niklas!"
    }

    private var batterySymbol: String {
        guard let b = band.battery else { return "applewatch" }
        return b > 87 ? "battery.100percent" : b > 62 ? "battery.75percent" : b > 37 ? "battery.50percent" : b > 12 ? "battery.25percent" : "battery.0percent"
    }

    private var bandStatus: String {
        switch band.state {
        case .connected: return "verbunden"
        case .scanning, .connecting: return "verbindet …"
        case .off: return "Bluetooth aus"
        case .failed: return "Fehler"
        case .idle: return band.hasSavedBand ? "getrennt" : "nicht gekoppelt"
        }
    }

    // MARK: Coach

    private var coachCard: some View {
        let last = store.coachJobs.last
        let busy = last.map { $0.status == "queued" || $0.status == "running" } ?? false
        let answer = store.coachJobs.last { $0.status == "done" }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Coach", systemImage: "sparkles").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.coach)
                Spacer()
                if let answer { Text(answer.date.map { $0 == Day.today() ? "Heute" : Day.label($0) } ?? "").font(.system(size: 13)).foregroundStyle(Theme.muted) }
            }
            if busy {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Coach denkt nach …").foregroundStyle(Theme.muted) }
                    .font(.system(size: 15))
            } else if let answer {
                Text(answer.text).font(.system(size: 17, weight: .bold)).lineLimit(2)
                Text(CoachView.md(answer.result ?? "")).font(.system(size: 15)).foregroundStyle(Theme.text.opacity(0.85)).lineLimit(4)
            } else {
                Text("Dein Tipp für heute").font(.system(size: 17, weight: .bold))
                Text("Der Coach schaut auf Training, Essen und Gewicht und sagt dir, worauf es heute ankommt.")
                    .font(.system(size: 15)).foregroundStyle(Theme.text.opacity(0.85))
            }
            HStack {
                if !busy {
                    Button("Tipp für heute") {
                        store.sendCoach("Gib mir meinen Tipp für heute: 1 Satz Fazit als Überschrift, dann 2–3 Bullets, was ich heute konkret tun soll (Training, Essen, Erholung).")
                    }
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.coach)
                }
                Spacer()
                Button { ui.tab = .coach } label: {
                    Image(systemName: "arrow.right").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                        .frame(width: 44, height: 44).background(Theme.hair, in: Circle())
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
            shape.fill(Theme.glassFill)
            shape.fill(LinearGradient(colors: [Theme.coach.opacity(0.16), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
            shape.strokeBorder(Theme.coach.opacity(0.35), lineWidth: 1)
        }
    }

    // MARK: Health Monitor

    private func metric(_ symbol: String, _ label: String, _ value: String, _ unit: String, _ note: String, _ color: Color) -> some View {
        MetricTile(symbol: symbol, label: label, value: value, unit: unit, note: note, color: color)
    }

    private func weightMetric(_ today: String) -> some View {
        let now = avg(store.weights.filter { $0.id > Day.add(today, -7) })
        let before = avg(store.weights.filter { $0.id > Day.add(today, -14) && $0.id <= Day.add(today, -7) })
        let d = now.flatMap { n in before.map { n - $0 } }
        let note = d.map { ($0 > 0 ? "↑ +" : "↓ ") + Num.r1($0) + " zur Vorwoche" } ?? "Ø 7 Tage"
        return Button { ui.histMode = "weight"; ui.moreSeg = "history"; ui.historyPath = []; ui.tab = .more } label: {
            metric("scalemass", "Gewicht", now.map { Num.r1($0) } ?? "–", "kg", note, (d ?? 0) <= 0 ? Theme.ringGreen : Theme.ringRed)
                .foregroundStyle(Theme.text)
        }
        .buttonStyle(PressScale(scale: 0.97))
    }

    private func avg(_ w: [Weight]) -> Double? { w.isEmpty ? nil : w.reduce(0) { $0 + $1.kg } / Double(w.count) }

    // MARK: Training Load

    private func weekStrip(_ today: String) -> some View {
        let mon = Day.monday(today)
        return HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { i in
                let d = Day.add(mon, i)
                let future = d > today
                let gym = !future && store.isGymDay(d)
                let sport = !future && !gym && PulseWidgetSync.level(store, d) > 0
                Button { if !future { ui.openDay(d) } } label: {
                    VStack(spacing: 6) {
                        Text(Day.wd[i]).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
                        Text("\(Day.dayNum(d))").font(.system(size: 20, weight: .bold))
                            .foregroundStyle(d == today ? Theme.ringBlue : future ? Theme.faint : Theme.text)
                        Image(systemName: gym ? "dumbbell.fill" : sport ? "figure.run" : "zzz")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(gym || sport ? Theme.ringOrange : Theme.faint)
                            .frame(width: 26, height: 26)
                            .background((gym || sport ? Theme.ringOrange.opacity(0.22) : Theme.hair), in: Circle())
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(Theme.glassFill.opacity(d == today ? 1 : 0.6), in: Capsule())
                    .overlay(Capsule().strokeBorder(d == today ? Theme.text.opacity(0.35) : Theme.glassLine, lineWidth: d == today ? 1.5 : 1))
                }
                .buttonStyle(PressScale(scale: 0.94))
            }
        }
    }

    private func gauges(_ today: String) -> some View {
        let mon = Day.monday(today)
        let days = (0...Day.weekday(today)).map { Day.add(mon, $0) }
        let sportDays = days.filter { PulseWidgetSync.level(store, $0) > 0 }.count
        let gymDays = days.filter { store.isGymDay($0) }.count
        let planned = Set(store.plans.flatMap(\.days)).count
        let goal = planned > 0 ? planned : 4
        return HStack(spacing: 10) {
            gaugeCard("Sporttage", sportDays >= 5 ? "Stark" : sportDays >= 3 ? "Gut dabei" : "Ausbaufähig",
                      Double(sportDays) / 7, "\(sportDays)/7", Theme.ringGreen, Theme.ringOrange)
            gaugeCard("Gym-Woche", gymDays >= goal ? "Ziel erreicht" : "noch \(goal - gymDays)",
                      Double(gymDays) / Double(goal), "\(gymDays)/\(goal)", Theme.ringBlue, Theme.ringBlue)
        }
    }

    private func gaugeCard(_ title: String, _ sub: String, _ value: Double, _ center: String, _ from: Color, _ to: Color) -> some View {
        Button { ui.histMode = "cal"; ui.moreSeg = "history"; ui.historyPath = []; ui.tab = .more } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title).font(.system(size: 17, weight: .bold))
                    Spacer()
                    Image(systemName: "arrow.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.muted)
                }
                Text(sub).font(.system(size: 14)).foregroundStyle(Theme.muted)
                TickGauge(value: value, from: from, to: to, center: center)
                    .frame(height: 130).frame(maxWidth: .infinity).padding(.top, 8)
            }
            .foregroundStyle(Theme.text)
            .card(radius: 26, padding: 16)
        }
        .buttonStyle(PressScale(scale: 0.97))
    }

    // MARK: Ernährung

    private func macroCard(_ m: Macros, _ g: Macros) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            bar("Kalorien", m.kcal, g.kcal, "kcal", Theme.ringGreen)
            bar("Protein", m.p, g.p, "g", Theme.ringBlue)
            bar("Kohlenhydrate", m.c, g.c, "g", Theme.ringOrange)
            bar("Fett", m.f, g.f, "g", Theme.muted)
            Button("Essen eintragen") { ui.date = Day.today(); ui.tab = .food }
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent).padding(.top, 2)
        }
        .card(radius: 22)
    }

    private func bar(_ label: String, _ v: Double, _ goal: Double, _ unit: String, _ color: Color) -> some View {
        let k = goal > 0 ? min(1, v / goal) : 0
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.system(size: 14))
                Spacer()
                Text("\(Num.r0(v)) / \(Num.r0(goal)) \(unit)").font(.system(size: 13)).foregroundStyle(Theme.muted).monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.hair)
                    Capsule().fill(v > goal * 1.05 ? Theme.ringRed : color).frame(width: max(6, geo.size.width * k))
                }
            }
            .frame(height: 6)
        }
    }
}

/// Große Abschnitts-Überschrift („Health Monitor“, „Training Load“)
struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 24, weight: .bold)).padding(.top, 14)
    }
}

/// Kachel im Health Monitor: Name, großer Wert, Hinweis
struct MetricTile: View {
    let symbol: String
    let label: String
    let value: String
    let unit: String
    let note: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(label, systemImage: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.muted)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(size: 30, weight: .bold)).monospacedDigit()
                Text(unit).font(.system(size: 15)).foregroundStyle(Theme.muted)
            }
            Text(note).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(color.opacity(0.15), in: Capsule())
        }
        .card(radius: 22)
    }
}

/// Schritte heute. Tippen öffnet Apple Health (dort lässt sich auch der Zugriff ändern).
struct StepsTile: View {
    let today: String
    @Environment(\.openURL) private var openURL
    @State private var steps = StepCounter.shared

    var body: some View {
        let n = steps.byDay[today]
        let note = n.map { $0 >= StepCounter.goal ? "Ziel erreicht" : "\($0 * 100 / StepCounter.goal) % vom Ziel" }
            ?? (steps.loaded ? "keine Daten" : "lädt …")
        Button { if let u = URL(string: "x-apple-health://") { openURL(u) } } label: {
            MetricTile(symbol: "figure.walk", label: "Schritte", value: n.map { Num.r0(Double($0)) } ?? "–", unit: "",
                       note: note, color: Theme.ringOrange)
                .foregroundStyle(Theme.text)
        }
        .buttonStyle(PressScale(scale: 0.97))
    }
}

/// Die drei Ringe. Eigene View, damit der Live-Puls sie nicht jede Sekunde neu rechnet.
struct DayRings: View {
    let today: String
    @Environment(PulseStore.self) private var store
    @Environment(UIState.self) private var ui
    @State private var hist = WhoopHistory.shared
    @State private var steps = StepCounter.shared

    var body: some View {
        let strain = Strain.of(today, store: store, minutes: hist.minutes, steps: steps.byDay[today] ?? 0)
        HStack(alignment: .top, spacing: 0) {
            // Schlaf + Erholung: nil, bis der Whoop-Verlauf echte Werte liefert
            NavigationLink(value: "whoop") {
                Ring(value: nil, text: "–", color: Theme.ringBlue, label: "Schlaf", note: "folgt mit Whoop")
            }
            NavigationLink(value: "whoop") {
                Ring(value: nil, text: "–", color: Theme.ringGreen, label: "Erholung", note: "folgt mit Whoop")
            }
            Button { ui.openDay(today) } label: {
                Ring(value: strain.value / 21, text: Num.r1(strain.value), color: Theme.ringOrange, label: "Belastung",
                     note: strain.fromPulse ? "aus Puls" : "geschätzt")
            }
        }
        .buttonStyle(PressScale(scale: 0.96))
        .padding(.vertical, 6)
    }
}

/// Ring wie bei Whoop: dicker Bogen 0…1 (nil = noch keine Daten), Wert in der Mitte, Name + Hinweis darunter
struct Ring: View {
    let value: Double?
    let text: String
    let color: Color
    let label: String
    let note: String

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().fill(Theme.hair)
                Circle().stroke(Theme.hair, lineWidth: 12).padding(6)
                if let value, value > 0 {
                    Circle()
                        .trim(from: 0, to: min(1, value))
                        .stroke(color, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(6)
                        .animation(.spring(duration: 0.6), value: value)
                }
                Text(text).font(.system(size: 28, weight: .bold)).monospacedDigit()
                    .foregroundStyle(value == nil ? Theme.faint : Theme.text)
                    .minimumScaleFactor(0.6).lineLimit(1).padding(.horizontal, 16)
            }
            .frame(width: 104, height: 104)
            VStack(spacing: 2) {
                Text(label).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.text)
                Text(note).font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Tacho aus Strichen (270°), gefüllte Striche im Farbverlauf from → to
struct TickGauge: View {
    let value: Double
    let from: Color
    let to: Color
    let center: String
    private let ticks = 36

    var body: some View {
        ZStack {
            Canvas { ctx, size in
                let r = min(size.width, size.height) / 2 - 4
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let filled = Int((min(1, max(0, value)) * Double(ticks)).rounded())
                for i in 0..<ticks {
                    let a = Angle.degrees(135 + 270 * Double(i) / Double(ticks - 1)).radians
                    let p1 = CGPoint(x: c.x + cos(a) * (r - 14), y: c.y + sin(a) * (r - 14))
                    let p2 = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
                    var path = Path(); path.move(to: p1); path.addLine(to: p2)
                    let on = i < filled
                    let k = Double(i) / Double(ticks - 1)
                    ctx.stroke(path, with: .color(on ? (k < 0.5 ? from : to).opacity(0.65 + 0.35 * k) : Theme.faint.opacity(0.4)),
                               style: StrokeStyle(lineWidth: 3, lineCap: .round))
                }
            }
            Text(center).font(.system(size: 30, weight: .bold)).monospacedDigit()
        }
    }
}

/// Weißer großer Knopf („Start workout“)
struct WhitePill: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(Theme.primaryText)
            .frame(maxWidth: .infinity).frame(height: 56)
            .background(Theme.primary, in: Capsule())
            .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

extension Theme {
    /// Whoop-Farben: Orange Belastung, Grün Erholung/Kalorien, Blau Schlaf/Protein, Rot Puls, Lila Coach
    static let ringOrange = Color(light: Color(hex: 0xe8892b), dark: Color(hex: 0xf5a04a))
    static let ringGreen = Color(light: Color(hex: 0x2e9e5b), dark: Color(hex: 0x4cc77d))
    static let ringBlue = Color(light: Color(hex: 0x3b6fd9), dark: Color(hex: 0x7192f0))
    static let ringRed = Color(light: Color(hex: 0xd04a5a), dark: Color(hex: 0xef6b7b))
    static let coach = Color(light: Color(hex: 0x6a5fd0), dark: Color(hex: 0xa59cf5))
}
