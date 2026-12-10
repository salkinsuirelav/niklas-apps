// PlansView.swift – „Pläne“: deine Woche (ein Plan pro Wochentag) + Plan bearbeiten
// (plansView, planEditView aus gym/app.js)

import SwiftUI

struct PlansView: View {
    @Environment(PulseStore.self) private var store
    @Environment(UIState.self) private var ui

    var body: some View {
        let todayWd = Day.weekday(Day.today())
        Page {
            TrainSeg()
            TopHeader(title: "Pläne", sub: "Deine Woche")
            VStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    let p = store.planOfWeekday(i)
                    Button {
                        ui.plansPath = [p?.id ?? store.newPlan(weekday: i)]
                    } label: {
                        HStack(spacing: 12) {
                            Text(Day.wd[i]).font(.system(size: 14, weight: .bold))
                                .foregroundStyle(i == todayWd ? Theme.accent : Theme.muted).frame(width: 28, alignment: .leading)
                            if let p {
                                (Text(p.name).bold() + Text(" · \(p.items.count) Übungen").foregroundColor(Theme.muted))
                            } else {
                                Text("Ruhetag").foregroundStyle(Theme.muted)
                            }
                            Spacer()
                        }
                        .font(.system(size: 15))
                        .padding(.vertical, 12).padding(.horizontal, 14)
                        .background(i == todayWd ? Theme.accent.opacity(0.08) : .clear)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .bottom) { if i < 6 { Rectangle().fill(Theme.hair).frame(height: 1) } }
                }
            }
            .card(padding: 0)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

            if !store.plans.isEmpty {
                SectionLabel("Alle Pläne")
                ForEach(store.plans) { p in
                    Button { ui.plansPath = [p.id] } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).bold()
                                Text("\(p.days.isEmpty ? "Kein fester Tag" : p.days.sorted().map { Day.wd[$0] }.joined(separator: ", ")) · \(p.items.isEmpty ? "noch leer" : p.items.map { store.exName($0.exId) }.joined(separator: ", "))")
                                    .font(.system(size: 14)).foregroundStyle(Theme.muted).lineLimit(2).multilineTextAlignment(.leading)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Theme.faint)
                        }
                        .foregroundStyle(Theme.text)
                        .card(radius: 20, padding: 14)
                    }
                    .buttonStyle(PressScale(scale: 0.97))
                }
            }
            Button { ui.plansPath = [store.newPlan(weekday: nil)] } label: { Label("Neuer Plan", systemImage: "plus") }
                .buttonStyle(.pill(primary: true, wide: true))
        }
    }
}

struct PlanEditView: View {
    @Environment(PulseStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(\.dismiss) private var dismiss
    let planId: String
    @State private var name = ""
    @State private var showPicker = false
    @State private var confirmDelete = false
    @State private var showReorder = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        if let p = store.plan(planId) {
            Page {
                TopHeader(title: p.name, sub: "Plan bearbeiten") {
                    IconButton(symbol: "chevron.left") { dismiss() }
                } trailing: { EmptyView() }

                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Name").padding(.top, -14)
                    GlassField(placeholder: "z. B. Push, Oberkörper, Beine", text: $name)
                        .focused($nameFocused)
                        .onSubmit { saveName(p) }
                        .onChange(of: nameFocused) { _, f in if !f { saveName(p) } }
                    SectionLabel("Wochentage")
                    HStack(spacing: 6) {
                        ForEach(0..<7, id: \.self) { i in
                            let on = p.days.contains(i)
                            Button { store.toggleDay(p, i) } label: {
                                Text(Day.wd[i]).font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(on ? .white : Theme.text)
                                    .frame(maxWidth: .infinity).frame(height: 40)
                                    .background(on ? Theme.accent : Theme.glassCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? Theme.accent : Theme.glassLine))
                            }
                            .buttonStyle(PressScale())
                        }
                    }
                    Text("Ein Wochentag gehört immer nur zu einem Plan.").font(.system(size: 13)).foregroundStyle(Theme.muted)
                }
                .card()

                HStack {
                    SectionLabel("Übungen")
                    Spacer()
                    if p.items.count > 1 {
                        Button { showReorder = true } label: { Label("Sortieren", systemImage: "arrow.up.arrow.down") }
                            .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.accent)
                    }
                }
                if p.items.isEmpty { Text("Noch keine Übungen im Plan.").foregroundStyle(Theme.muted) }
                ForEach(Array(p.items.enumerated()), id: \.offset) { i, it in
                    PlanItemCard(plan: p, index: i)
                        .id("\(it.exId)-\(i)")
                }
                Button { showPicker = true } label: { Label("Übung zum Plan hinzufügen", systemImage: "plus") }
                    .buttonStyle(.pill(wide: true))
                Button("Plan löschen") { confirmDelete = true }
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.danger)
                    .frame(maxWidth: .infinity).padding(.top, 8)
            }
            .onAppear { name = p.name; if p.name.hasPrefix("Neuer Plan") && p.items.isEmpty { nameFocused = true } }
            .sheet(isPresented: $showPicker) {
                ExercisePicker(title: "Übung zum Plan", exclude: p.items.map(\.exId)) { exId in
                    store.addPlanItem(p, exId)
                    showPicker = false
                }
            }
            .sheet(isPresented: $showReorder) {
                ReorderSheet(title: "Reihenfolge", rows: p.items.enumerated().map { i, it in
                    ReorderRow(id: i, title: store.exName(it.exId), sub: [it.sets.map { "\($0) Sätze" }, it.reps].compactMap { $0 }.joined(separator: " × "))
                }) { order in
                    store.setItems(p, order.map { p.items[$0] })
                }
            }
            .confirmationDialog("Plan „\(p.name)“ löschen? Deine geloggten Sätze bleiben erhalten.", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Löschen", role: .destructive) { store.deletePlan(p); dismiss() }
            }
        } else {
            Page { EmptyHint(text: "Plan nicht gefunden.") }
        }
    }

    private func saveName(_ p: GymPlan) {
        let n = name.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty && n != p.name { store.renamePlan(p, n) }
    }
}

/// Eine Übung im Plan: Sätze × Wdh (bzw. Minuten), verschieben, entfernen
struct PlanItemCard: View {
    @Environment(PulseStore.self) private var store
    let plan: GymPlan
    let index: Int
    @State private var sets = ""
    @State private var reps = ""
    @FocusState private var focus: String?

    var body: some View {
        let it = plan.items[index]
        let kind = store.kindOf(it.exId)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 2) {
                Text(store.exName(it.exId)).bold()
                Spacer()
                IconButton(symbol: "xmark", size: 32, faint: true) {
                    var items = plan.items; items.remove(at: index); store.setItems(plan, items)
                }
            }
            if kind == .cardio {
                UnitField(placeholder: "20", text: $reps, unit: "Minuten", decimal: false).focused($focus, equals: "reps")
            } else {
                HStack(spacing: 8) {
                    UnitField(placeholder: "3", text: $sets, unit: "Sätze", decimal: false).focused($focus, equals: "sets")
                    Text("×").foregroundStyle(Theme.muted)
                    UnitField(placeholder: kind == .time ? "30" : "8–10", text: $reps, unit: kind == .time ? "Sek" : "Wdh", decimal: false)
                        .keyboardType(.numbersAndPunctuation)
                        .focused($focus, equals: "reps")
                }
            }
        }
        .card(radius: 20)
        .onAppear { sets = it.sets.map(String.init) ?? ""; reps = it.reps ?? "" }
        .onChange(of: focus) { old, _ in if old != nil { save() } }
    }

    private func save() {
        guard plan.items.indices.contains(index) else { return }
        var items = plan.items
        items[index].sets = Num.parse(sets).map { Int($0.rounded()) }.flatMap { $0 > 0 ? $0 : nil }
        let r = reps.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "-", with: "–")
        items[index].reps = r.isEmpty ? nil : r
        if items != plan.items { store.setItems(plan, items) }
    }
}
