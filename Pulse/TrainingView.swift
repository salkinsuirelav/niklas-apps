// TrainingView.swift – Tab „Training“: Tag wählen, Plan, Übungskarten mit Sätzen, Trainings-Timer
// (trainView, exCard, workoutBar aus gym/app.js)

import SwiftUI

struct TrainingTab: View {
    @Environment(UIState.self) private var ui

    var body: some View {
        @Bindable var ui = ui
        NavigationStack(path: $ui.plansPath) {
            Group {
                if ui.trainSeg == "plans" { PlansView() } else { TrainingView() }
            }
            .navigationDestination(for: String.self) { id in PlanEditView(planId: id) }
        }
    }
}

/// Training | Pläne
struct TrainSeg: View {
    @Environment(UIState.self) private var ui
    var body: some View {
        @Bindable var ui = ui
        Seg(options: [("train", "Training"), ("plans", "Pläne")], selection: $ui.trainSeg)
            .padding(.top, 6)
    }
}

struct TrainingView: View {
    @Environment(PulseStore.self) private var store
    @Environment(UIState.self) private var ui
    @State private var showPicker = false
    @State private var showPlans = false
    @State private var showReorder = false
    @State private var forward = true

    var body: some View {
        let d = ui.date
        let ids = store.exIdsOfDay(d)
        let plan = store.planOfDate(d)
        Page {
            TrainSeg()
            TopHeader(title: Day.label(d), sub: subtitle(d)) {
                IconButton(symbol: "chevron.left") { go(-1) }
            } trailing: {
                IconButton(symbol: "chevron.right") { go(1) }
            }
            if d != Day.today() {
                Button("Zurück zu heute") { forward = d < Day.today(); withAnimation(.snappy) { ui.date = Day.today() } }
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity)
            }
            Group {
                WorkoutBar(date: d)
                Button { showPlans = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "list.bullet").foregroundStyle(Theme.accent)
                        if let plan { Text("Plan: ") + Text(plan.name).bold() } else { Text("Kein Plan") }
                        Spacer()
                        Text("ändern").font(.system(size: 14)).foregroundStyle(Theme.muted)
                    }
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.text)
                    .card(radius: 18, padding: 12, tint: Theme.accent.opacity(0.10))
                }
                .buttonStyle(PressScale(scale: 0.97))

                // Oben, damit neue Übungen (stehen ganz oben) ohne Scrollen erreichbar sind
                HStack(spacing: 10) {
                    Button { showPicker = true } label: { Label("Übung hinzufügen", systemImage: "plus") }
                        .buttonStyle(.pill(primary: true, wide: true))
                    if ids.count > 1 {
                        Button { showReorder = true } label: { Label("Sortieren", systemImage: "arrow.up.arrow.down") }
                            .buttonStyle(.pill())
                    }
                }
                if ids.isEmpty {
                    EmptyHint(symbol: "dumbbell", text: store.plans.isEmpty
                              ? "Füge Übungen hinzu – oder leg oben unter „Pläne“ eine Vorlage pro Wochentag an."
                              : "Wähle oben einen Plan oder füge einzelne Übungen hinzu.")
                }
                let order = doneOrder(d)
                ForEach(ids, id: \.self) { id in
                    ExerciseCard(exId: id, date: d, number: order[id], onReorder: { showReorder = true }).id(d + id)
                }
            }
            .id(d)
            .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity), removal: .opacity))
        }
        .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { v in
            guard abs(v.translation.width) > abs(v.translation.height) * 1.5, abs(v.translation.width) > 80 else { return }
            go(v.translation.width < 0 ? 1 : -1)
        })
        .sheet(isPresented: $showPicker) {
            ExercisePicker(title: "Übung hinzufügen", exclude: ids) { exId in
                store.addToDay(d, exId)
                showPicker = false
            }
        }
        .safeAreaInset(edge: .bottom) { RestBar().animation(.snappy, value: store.rest) }
        .sheet(isPresented: $showPlans) { PlanChooser(date: d) }
        .sheet(isPresented: $showReorder) {
            ReorderSheet(title: "Reihenfolge", rows: ids.enumerated().map { i, id in
                let n = store.setsOf(id, date: d).count
                return ReorderRow(id: i, title: store.exName(id), sub: n > 0 ? "\(n) \(n == 1 ? "Satz" : "Sätze")" : "")
            }) { order in
                store.saveDay(d, exIds: order.map { ids[$0] })
            }
        }
    }

    /// Reihenfolge, in der die Übungen gemacht wurden (nach dem ersten Satz): exId → 1, 2, 3 …
    private func doneOrder(_ d: String) -> [String: Int] {
        var out: [String: Int] = [:]
        for s in store.setsOfDay(d).sorted(by: { $0.t < $1.t }) where out[s.exId] == nil { out[s.exId] = out.count + 1 }
        return out
    }

    private func go(_ n: Int) {
        forward = n > 0
        withAnimation(.snappy(duration: 0.3)) { ui.date = Day.add(ui.date, n) }
    }

    private func subtitle(_ d: String) -> String {
        let total = store.setsOfDay(d)
        if total.isEmpty { return d > Day.today() ? "Geplant" : "Noch nichts geloggt" }
        let ws = total.filter { !$0.isCardio }
        let vol = store.weightSets(total).reduce(0) { $0 + ($1.w ?? 0) * ($1.r ?? 0) }
        let cmin = store.cardioMin(total)
        var parts: [String] = []
        if !ws.isEmpty { parts.append("\(ws.count) \(ws.count == 1 ? "Satz" : "Sätze")" + (vol > 0 ? " · \(Num.kg(vol)) kg Volumen" : "")) }
        if cmin > 0 { parts.append("\(Num.kg(cmin)) min Cardio") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Trainings-Timer

struct WorkoutBar: View {
    @Environment(PulseStore.self) private var store
    let date: String
    @State private var confirmStop = false

    var body: some View {
        let ens = store.gymEntries(date)
        if date == Day.today() || !ens.isEmpty {
            let run = store.runningEntry, task = store.gymTaskOf(date)
            if let run, let task, run.taskId == task.id {
                HStack(spacing: 10) {
                    Circle().fill(Theme.accent).frame(width: 9, height: 9)
                        .phaseAnimator([0.35, 1]) { c, o in c.opacity(o) } animation: { _ in .easeInOut(duration: 0.8) }
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        Text(Num.clock(Clock.now() - run.start)).font(.system(size: 20, weight: .bold).monospacedDigit())
                    }
                    Text("seit \(Num.hm(run.start))").font(.system(size: 14)).foregroundStyle(Theme.muted)
                    Spacer()
                    Button("Training beenden") { confirmStop = true }.buttonStyle(.pill(primary: true))
                }
                .card(radius: 20, padding: 12, tint: Theme.accent.opacity(0.10))
                .confirmationDialog("Training beenden und in den Kalender eintragen?", isPresented: $confirmStop, titleVisibility: .visible) {
                    Button("Beenden") { store.stopWorkout() }
                }
            } else if !ens.isEmpty {
                let ms = ens.reduce(0.0) { $0 + $1.ms() }
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                    (Text(Num.dur(ms)).bold() + Text(" · \(Num.hm(ens[0].start))–\(Num.hm(ens[ens.count - 1].end ?? Clock.now())) · im Kalender").foregroundColor(Theme.muted))
                        .font(.system(size: 14))
                    Spacer()
                    if date == Day.today() {
                        Button("Fortsetzen") { store.startWorkout() }.font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.accent)
                    }
                }
                .card(radius: 20, padding: 12)
            } else {
                let other = store.runningEntry.flatMap { e in e.taskId.flatMap { store.tasks[$0] } }
                Button { store.startWorkout() } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "play.fill")
                        Text("Training starten").font(.system(size: 16, weight: .bold))
                        Spacer()
                        Text(other.map { "stoppt „\($0.title)“" } ?? "→ Kalender").font(.system(size: 13)).opacity(0.8).lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: Theme.accent.opacity(0.35), radius: 12, y: 8)
                }
                .buttonStyle(PressScale(scale: 0.96))
            }
        }
    }
}

// MARK: - Übungskarte

struct ExerciseCard: View {
    @Environment(PulseStore.self) private var store
    @Environment(UIState.self) private var ui
    let exId: String
    let date: String
    var number: Int? = nil              // als wievielte Übung gemacht (nil = noch kein Satz)
    var onReorder: () -> Void = {}
    @State private var values: [String: String] = [:]
    @State private var confirmRemove = false
    @State private var renaming = false
    @State private var showAlternatives = false
    @State private var newName = ""
    @FocusState private var focus: String?

    var body: some View {
        let sets = store.setsOf(exId, date: date)
        let last = store.lastSession(exId, before: date)
        let tgt = store.targetOf(date, exId)
        let kind = store.kindOf(exId)
        let cardio = kind == .cardio
        let done: Bool = cardio
            ? (tgt != nil && !sets.isEmpty && store.cardioMin(sets) >= Double(tgt?.repsInt ?? 1))
            : (tgt?.sets.map { sets.count >= $0 } ?? false)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if let number {
                    Text("\(number)").font(.system(size: 13, weight: .heavy).monospacedDigit()).foregroundStyle(.white)
                        .frame(width: 24, height: 24).background(Theme.accent, in: Circle())
                }
                Button { ui.openDetail(exId) } label: {
                    Text(store.exName(exId)).font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.text).multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 4)
                if let tgt {
                    let progress = cardio ? "\(Num.kg(store.cardioMin(sets))) min" : tgt.sets != nil ? "\(sets.count)/\(tgt.sets ?? 0)" : ""
                    Text("\(done ? "✓ " : "")\(progress) · Ziel \(store.targetLine(tgt, exId))")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(done ? Theme.accent : Theme.muted)
                        .lineLimit(1)
                }
                menu
            }
            (Text(last.map { "Letztes Mal (\(Day.label($0.date))): \(store.setsLine($0.sets))" } ?? "Erstes Mal – viel Erfolg!")
             + Text(store.restOf(exId).map { " · Pause \(Num.clock(Double($0) * 1000))" } ?? ""))
                .font(.system(size: 13)).foregroundStyle(Theme.muted)
                .padding(.top, 2).padding(.bottom, 8)

            if !sets.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(sets.enumerated()), id: \.element.id) { i, s in
                        setRow(i, s)
                    }
                }
                .padding(.bottom, 10)
            }

            HStack(spacing: 8) {
                ForEach(SetForm.fields(kind), id: \.self) { f in
                    UnitField(placeholder: placeholder(f, kind: kind, tgt: tgt), text: binding(f.key),
                              unit: f.key == "lvl" ? store.lvlLabel(exId) : f.unit, decimal: f.decimal)
                        .focused($focus, equals: f.key)
                }
                Button { add() } label: { Label(cardio ? "Eintrag" : "Satz", systemImage: "plus").lineLimit(1) }
                    .buttonStyle(.pill(primary: true))
                    .fixedSize()   // nie abschneiden, die Felder geben Platz ab
            }
        }
        .card(tint: done ? Theme.accent.opacity(0.08) : nil)
        .onAppear { prefill() }
        .sensoryFeedback(.impact(weight: .light), trigger: sets.count)
        .confirmationDialog("\(sets.count) Sätze dieser Übung werden gelöscht. Sicher?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) { store.removeEx(date, exId) }
        }
        .sheet(isPresented: $showAlternatives) { AlternativesSheet(exId: exId, date: date) }
        .alert("Übung umbenennen", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Speichern") { let n = newName.trimmingCharacters(in: .whitespaces); if !n.isEmpty { store.renameExercise(exId, n) } }
            Button("Abbrechen", role: .cancel) {}
        }
    }

    private var menu: some View {
        let ids = store.exIdsOfDay(date)
        let i = ids.firstIndex(of: exId) ?? 0
        return Menu {
            if ids.count > 1 {
                Button { onReorder() } label: { Label("Reihenfolge ändern", systemImage: "arrow.up.arrow.down") }
                if i > 0 { Button { store.moveEx(date, exId, -i) } label: { Label("Ganz nach oben", systemImage: "arrow.up.to.line") } }
            }
            Button { showAlternatives = true } label: { Label("Alternativen anzeigen", systemImage: "arrow.triangle.swap") }
            Button { ui.openDetail(exId) } label: { Label("Verlauf ansehen", systemImage: "chart.xyaxis.line") }
            Button { newName = store.exName(exId); renaming = true } label: { Label("Umbenennen", systemImage: "pencil") }
            if store.kindOf(exId) != .cardio { restMenu }
            Section("Erfassen als") {
                ForEach(Kind.allCases, id: \.self) { k in
                    Button { store.setKind(exId, k); values = [:] } label: {
                        if store.kindOf(exId) == k { Label(k.label, systemImage: "checkmark") } else { Text(k.label) }
                    }
                }
            }
            Button(role: .destructive) {
                if store.setsOf(exId, date: date).isEmpty { store.removeEx(date, exId) } else { confirmRemove = true }
            } label: { Label("Aus diesem Training entfernen", systemImage: "trash") }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                .frame(width: 32, height: 32).contentShape(Rectangle())
        }
    }

    /// Pause zwischen den Sätzen: Empfehlung oder eigene Zeit
    private var restMenu: some View {
        let own = store.exercisesById[exId]?.rest
        let rec = store.recommendedRestOf(exId)
        func t(_ s: Int) -> String { Num.clock(Double(s) * 1000) }
        return Menu {
            Button { store.setRest(exId, nil) } label: {
                let l = "Empfohlen" + (rec.map { " (\(t($0)))" } ?? "")
                if own == nil { Label(l, systemImage: "checkmark") } else { Text(l) }
            }
            ForEach(restChoices, id: \.self) { s in
                Button { store.setRest(exId, s) } label: {
                    if own == s { Label(t(s), systemImage: "checkmark") } else { Text(t(s)) }
                }
            }
            Button { store.setRest(exId, 0) } label: {
                if own == 0 { Label("Keine Pause", systemImage: "checkmark") } else { Text("Keine Pause") }
            }
        } label: {
            Label("Pause: " + (store.restOf(exId).map(t) ?? "keine"), systemImage: "timer")
        }
    }

    private func setRow(_ i: Int, _ s: GymSet) -> some View {
        HStack(spacing: 10) {
            Text("\(i + 1)").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.accent)
                .frame(width: 22, height: 22).background(Theme.accentSoft, in: Circle())
            valueText(s).font(.system(size: 16).monospacedDigit()).frame(maxWidth: .infinity, alignment: .leading)
            if store.isPR(s) {
                Text("PR").font(.system(size: 11, weight: .heavy)).foregroundStyle(Theme.accent)
                    .padding(.horizontal, 5).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.accent, lineWidth: 1.5))
            }
            IconButton(symbol: "xmark", size: 32, faint: true) { store.deleteSet(s) }
        }
        .padding(.vertical, 2)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hair).frame(height: 1) }
        .scaleEffect(store.flashId == s.id ? 1.03 : 1)
        .animation(.spring(duration: 0.4, bounce: 0.5), value: store.flashId)
        .transition(.asymmetric(insertion: .scale(scale: 0.9).combined(with: .opacity), removal: .opacity))
    }

    /// Satz mit fetten Zahlen (setHtml)
    private func valueText(_ s: GymSet) -> Text {
        func b(_ t: String) -> Text { Text(t).bold() }
        if s.isCardio {
            var t = b(Num.kg(s.min ?? 0)) + Text(" min")
            if let l = s.lvl { t = t + (store.lvlLabel(exId) == "km/h" ? Text(" · ") + b(Num.kg(l)) + Text(" km/h") : Text(" · Stufe ") + b(Num.kg(l))) }
            return t
        }
        if s.isTime { return b(Num.sec(s.sec ?? 0)) + Text((s.w ?? 0) > 0 ? " · +\(Num.kg(s.w ?? 0)) kg" : "") }
        let r = Int(s.r ?? 0)
        if store.kindOf(exId) == .reps || (s.w ?? 0) == 0 {
            return b("\(r)") + Text(" Wdh") + Text((s.w ?? 0) > 0 ? " · +\(Num.kg(s.w ?? 0)) kg" : "")
        }
        return b(Num.kg(s.w ?? 0)) + Text(" kg × ") + b("\(r)")
    }

    private func binding(_ key: String) -> Binding<String> {
        Binding(get: { values[key] ?? "" }, set: { values[key] = $0 })
    }

    private func placeholder(_ f: FormField, kind: Kind, tgt: PlanItem?) -> String {
        if ["r", "sec", "min"].contains(f.key), let n = tgt?.repsInt, n > 0 { return "\(n)" }
        if f.key == "w" && kind != .weight { return "0" }
        return "–"
    }

    /// Felder mit dem letzten Satz vorbelegen (heute, sonst letztes Mal)
    private func prefill() {
        let kind = store.kindOf(exId), same = store.sameType(kind)
        let ref = store.setsOf(exId, date: date).filter(same).last ?? store.lastSession(exId, before: date)?.sets.filter(same).first
        guard let ref else { return }
        var v: [String: String] = [:]
        for f in SetForm.fields(kind) {
            let x: Double? = ["w": ref.w, "r": ref.r, "sec": ref.sec, "min": ref.min, "lvl": ref.lvl][f.key] ?? nil
            if let x, !(f.key == "w" && kind != .weight && x == 0) { v[f.key] = Num.kg(x) }
        }
        values = v
    }

    private func add() {
        if let err = store.addSet(exId: exId, date: date, values: values) {
            store.showToast(err)
            return
        }
        focus = nil
        if date == Day.today() { store.startRest(exId) }
    }
}

// MARK: - Plan für den Tag wählen

struct PlanChooser: View {
    @Environment(PulseStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(\.dismiss) private var dismiss
    let date: String

    var body: some View {
        let cur = store.planOfDate(date)?.id
        SheetBody {
            SheetHead(title: "Plan für \(Day.label(date))")
            VStack(spacing: 0) {
                ForEach(store.plans) { p in
                    RowButton(action: { store.setPlan(date, p.id); dismiss() }) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name + (cur == p.id ? " ✓" : "")).bold()
                            Text(p.items.isEmpty ? "noch leer" : p.items.map { store.exName($0.exId) }.joined(separator: ", "))
                                .font(.system(size: 14)).foregroundStyle(Theme.muted).lineLimit(2)
                        }
                    }
                }
                RowButton(action: { store.setPlan(date, nil); dismiss() }) { Text("Ohne Plan" + (cur == nil ? " ✓" : "")) }
            }
            if store.plans.isEmpty { Text("Noch keine Pläne. Leg unter „Pläne“ deinen ersten an.").foregroundStyle(Theme.muted) }
            Button {
                let id = store.newPlan(weekday: nil)
                dismiss()
                ui.trainSeg = "plans"
                ui.plansPath = [id]
            } label: { Label("Neuen Plan anlegen", systemImage: "plus") }
                .buttonStyle(.pill(wide: true))
        }
        .presentationDetents([.medium, .large])
    }
}
