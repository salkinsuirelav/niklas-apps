// FoodView.swift – Tab „Ernährung“: kcal übrig, Makros, Mahlzeiten, Claude-Aufträge
// (foodView aus gym/nutrition.js). Die Blätter (Suchen, Menge, Scannen …) stehen in FoodSheets.swift.

import SwiftUI

/// Welches Blatt gerade offen ist. Ein Blatt kann zum nächsten wechseln (Suche → Menge), wie in der PWA.
enum FoodRoute: Equatable {
    case add(meal: String)
    case amount(food: Food, meal: String, entry: LogEntry?)
    case own(meal: String, name: String, code: String)
    case scan(meal: String)
    case ai(meal: String, text: String)
    case weight
    case review(jobId: String)
}

struct FoodView: View {
    @Environment(PulseStore.self) private var store
    @Environment(UIState.self) private var ui
    @State private var route: FoodRoute? = nil
    @State private var forward = true

    var body: some View {
        let d = ui.date
        let g = store.goals, list = store.logOf(d), s = store.sum(list)
        let left = g.kcal - s.kcal
        Page {
            TopHeader(title: Day.label(d), sub: "\(Num.r0(s.kcal)) / \(Num.r0(g.kcal)) kcal") {
                IconButton(symbol: "chevron.left") { go(-1) }
            } trailing: {
                IconButton(symbol: "chevron.right") { go(1) }
            }
            if d != Day.today() {
                Button("Zurück zu heute") { forward = d < Day.today(); withAnimation(.snappy) { ui.date = Day.today() } }
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.accent).frame(maxWidth: .infinity)
            }
            Group {
                // Zusammenfassung
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(Num.r0(abs(left)))
                            .font(.system(size: 34, weight: .bold).monospacedDigit())
                            .foregroundStyle(left < 0 ? Theme.danger : Theme.text)
                            .contentTransition(.numericText(value: abs(left)))
                            .animation(.snappy(duration: 0.55), value: left)
                        Text(left < 0 ? "kcal drüber" : "kcal übrig").font(.system(size: 15)).foregroundStyle(Theme.muted)
                        Spacer()
                        Text("\(Num.r0(s.kcal)) gegessen").font(.system(size: 14)).foregroundStyle(Theme.muted)
                    }
                    Bar(value: s.kcal, goal: g.kcal)
                    HStack(spacing: 12) {
                        macro("Protein", s.p, g.p)
                        macro("Kohlenhydrate", s.c, g.c)
                        macro("Fett", s.f, g.f)
                    }
                }
                .card()

                ForEach(store.jobsFor(d)) { j in JobCard(job: j) { route = .review(jobId: j.id) } }

                HStack(spacing: 8) {
                    Button { route = .scan(meal: defaultMeal()) } label: { Label("Scannen", systemImage: "barcode.viewfinder") }
                    Button { route = .ai(meal: defaultMeal(), text: "") } label: { Text("✨ Claude") }
                    Button { route = .weight } label: { Text("⚖️ " + (store.latestWeight(onOrBefore: d).map { "\(Num.r1($0.kg)) kg" } ?? "Gewicht")) }
                }
                .buttonStyle(.pill)
                .lineLimit(1)
                .frame(maxWidth: .infinity)

                ForEach(meals) { m in
                    let items = list.filter { $0.meal == m.id || (m.id == "snack" && !meals.map(\.id).contains($0.meal)) }
                    let ms = store.sum(items)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text("\(m.icon) \(m.name)").bold()
                            Spacer()
                            if !items.isEmpty { Text("\(Num.r0(ms.kcal)) kcal · \(Num.r0(ms.p)) g P").font(.system(size: 14)).foregroundStyle(Theme.muted) }
                            IconButton(symbol: "plus", size: 32) { route = .add(meal: m.id) }
                        }
                        ForEach(items) { x in
                            Button {
                                route = .amount(food: Food(id: x.foodId, name: x.name, brand: x.brand, kcal: x.per.kcal, p: x.per.p, c: x.per.c, f: x.per.f,
                                                           serving: store.foods[x.foodId]?.serving, unit: x.unit), meal: x.meal, entry: x)
                            } label: {
                                HStack {
                                    Text(x.name).foregroundStyle(Theme.text) + Text(" · \(Num.r0(x.g)) \(x.unit)").font(.system(size: 13)).foregroundColor(Theme.muted)
                                    Spacer()
                                    Text(Num.r0(x.total.kcal)).foregroundStyle(Theme.muted)
                                }
                                .font(.system(size: 15))
                                .padding(.vertical, 9)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .overlay(alignment: .top) { Rectangle().fill(Theme.hair).frame(height: 1) }
                            .scaleEffect(store.flashId == x.id ? 1.03 : 1)
                            .animation(.spring(duration: 0.4, bounce: 0.5), value: store.flashId)
                        }
                    }
                    .card()
                }
            }
            .id(d)
            .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity), removal: .opacity))
        }
        .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { v in
            guard abs(v.translation.width) > abs(v.translation.height) * 1.5, abs(v.translation.width) > 80 else { return }
            go(v.translation.width < 0 ? 1 : -1)
        })
        .sheet(isPresented: Binding(get: { route != nil }, set: { if !$0 { route = nil } })) {
            FoodSheetHost(route: $route, date: d)
        }
    }

    private func go(_ n: Int) {
        forward = n > 0
        withAnimation(.snappy(duration: 0.3)) { ui.date = Day.add(ui.date, n) }
    }

    private func macro(_ label: String, _ v: Double, _ goal: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
            (Text(Num.r0(v)).font(.system(size: 16, weight: .bold)) + Text(" / \(Num.r0(goal)) g").font(.system(size: 12)).foregroundColor(Theme.muted))
                .lineLimit(1).minimumScaleFactor(0.8)
            Bar(value: v, goal: goal, height: 5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Fortschrittsbalken (.n-bar), rot ab 5 % über dem Ziel
struct Bar: View {
    let value: Double
    let goal: Double
    var height: CGFloat = 8
    @State private var shown = false
    var body: some View {
        GeometryReader { geo in
            let k = goal > 0 ? min(1, value / goal) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.hair)
                Capsule().fill(value > goal * 1.05 ? Theme.danger : Theme.accent)
                    .frame(width: geo.size.width * (shown ? k : 0))
            }
        }
        .frame(height: height)
        .onAppear { withAnimation(.easeOut(duration: 0.8).delay(0.15)) { shown = true } }
        .animation(.snappy, value: value)
    }
}

/// Claude-Auftrag (.n-job): wartet / läuft / fertig / Fehler
struct JobCard: View {
    @Environment(PulseStore.self) private var store
    let job: Job
    let review: () -> Void
    var body: some View {
        let what = job.text.isEmpty ? "Foto" : (job.text.count > 40 ? String(job.text.prefix(39)) + "…" : job.text)
        HStack(spacing: 10) {
            Text(job.status == "error" ? "⚠️" : "✨")
            Group {
                switch job.status {
                case "done": Text("Ergebnis da").bold() + Text(" · \(what)")
                case "error": Text("Claude-Fehler").bold() + Text(" · \(job.error ?? "")")
                default:
                    Text(job.status == "running" ? "Claude analysiert …" : (store.helper?.online ?? false) ? "Wartet auf Claude …" : "Wartet auf deinen Mac …").bold()
                        + Text(" · \(what)")
                }
            }
            .font(.system(size: 14)).lineLimit(2)
            Spacer()
            if job.status == "done" {
                Text("Prüfen").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent)
            } else {
                IconButton(symbol: "xmark", size: 32) { store.deleteJob(job.id) }
            }
        }
        .card(radius: 20, padding: 12, tint: job.status == "done" ? Theme.accent.opacity(0.14) : nil)
        .contentShape(Rectangle())
        .onTapGesture { if job.status == "done" { review() } }
    }
}
