// FinanceDesk.swift – Mac: Abos genau wie die PWA am Desktop (viewFinance() in js/finance.js)
//
//   ┌───────────────────────────────────────┬──────────────────┐
//   │ Abo-Kalender (Monat) | Liste | Ausgaben│ Übersicht / Kat. │
//   └───────────────────────────────────────┴──────────────────┘
//
// Kalender: Kacheln mit Betrag und Logos, Klick öffnet das Abo, den Tag oder legt ein Abo an.
// Rechts: bezahlt/offen als Ring, „Einen Blick wert“ (Testphase endet, Verlängerung, teurer) und Demnächst.

#if os(macOS)
import SwiftUI

extension Color {
    /// Grün der Finanzen (--fin in der PWA)
    static let fin = Color(hex: "#17c964")
}

struct SubsDesk: View {
    let fin: FinanceStore
    var store: TaskStore?
    let view: String                         // calendar | list | spending
    @State private var month: String = SubsDesk.monthStart(DateText.today())
    @State private var listTab = "active"
    @State private var range = 12
    @State private var category: String?
    @State private var editing: Sub?
    @State private var creatingOn: String?   // Datum für neues Abo
    @State private var day: String?          // mehrere Abbuchungen an einem Tag

    var body: some View {
        Group {
            if fin.subs.isEmpty && fin.loans.isEmpty {
                empty
            } else {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 14) {
                        switch view {
                        case "list": listView
                        case "spending": spendingView
                        default: calendarView
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    VStack(alignment: .leading, spacing: 0) {
                        if view == "spending" { byCategory } else { overview(month: view == "list" ? Self.monthStart(DateText.today()) : month) }
                    }
                    .padding(18)
                    .frame(width: 340, alignment: .topLeading)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                }
            }
        }
        .sheet(item: $editing) { s in SubEditor(fin: fin, sub: s) }
        .sheet(item: Binding(get: { creatingOn.map { IDString(id: $0) } }, set: { creatingOn = $0?.id })) { d in
            SubEditor(fin: fin, sub: nil, presetDate: d.id.isEmpty ? nil : d.id)
        }
        .sheet(item: Binding(get: { day.map { IDString(id: $0) } }, set: { day = $0?.id })) { d in dayDetail(d.id) }
    }

    struct IDString: Identifiable { let id: String }

    // MARK: Leer

    var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: "creditcard").font(.system(size: 28)).foregroundStyle(.secondary)
            Text("Noch keine Abos").font(.system(size: 17, weight: .semibold))
            Text("Trag deine Abos ein, zum Beispiel Claude, Spotify oder das Gym. Dann siehst du im Abo-Kalender, wann was abgebucht wird und was dich alles zusammen pro Monat kostet.")
                .font(.system(size: 14)).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 460)
            HeadButton(title: "Erstes Abo anlegen", symbol: "plus", primary: true) { creatingOn = "" }
        }
        .padding(40)
        .frame(maxWidth: .infinity)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    // MARK: Abo-Kalender

    var calendarView: some View {
        let t = DateText.today(), m0 = month, m1 = DateText.addMonths(m0, 1)
        let inMonth = fin.charges(from: m0, to: m1)
        let sum = fin.sum(inMonth)
        let gStart = TaskStore.weekStart(m0), gEnd = DateText.addDays(TaskStore.weekStart(DateText.addDays(m1, -1)), 7)
        let shown = fin.charges(from: gStart, to: gEnd)
        let byDay = Dictionary(grouping: shown, by: \.date)
        let cells = Self.days(from: gStart, to: gEnd)
        let isCur = m0 == Self.monthStart(t)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Money.format(sum.total, fin.base)).font(.system(size: 26, weight: .semibold)).monospacedDigit()
                    Text("in \(plural(inMonth.count, "Abbuchung", "Abbuchungen"))").foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 4) {
                    roundButton("chevron.left") { month = DateText.addMonths(m0, -1) }
                    Button { month = Self.monthStart(t) } label: {
                        Text(Self.monthTitle(m0)).font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(isCur ? Color.primary : Theme.accent)
                            .frame(minWidth: 130)
                    }
                    .buttonStyle(.plain)
                    .help(isCur ? "" : "Zurück zum aktuellen Monat")
                    roundButton("chevron.right") { month = DateText.addMonths(m0, 1) }
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], id: \.self) { w in
                    Text(w).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
                ForEach(cells, id: \.self) { d in
                    cell(d, byDay[d] ?? [], out: d < m0 || d >= m1, today: d == t, past: d < t)
                }
            }
            notes(sum.missing)
        }
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    func cell(_ d: String, _ cs: [Charge], out: Bool, today: Bool, past: Bool) -> some View {
        let amt = fin.sum(cs).total
        let tag = cs.contains { $0.isLastRate } ? "Letzte Rate" : cs.contains { $0.trialEnd } ? "Testende"
            : cs.contains { !$0.isLoan && $0.cycleMonths >= 12 } ? "Jährlich" : ""
        return Button {
            if cs.count == 1, !cs[0].isLoan, let s = fin.sub(cs[0].source) { editing = s }
            else if !cs.isEmpty { day = d }
            else { creatingOn = d }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(String(Int(d.suffix(2)) ?? 0))
                        .font(.system(size: 12, weight: today ? .bold : .medium))
                        .foregroundStyle(today ? Color.white : (out ? Color.secondary.opacity(0.6) : Color.secondary))
                        .frame(minWidth: 20, minHeight: 20)
                        .background(today ? Theme.accent : Color.clear, in: Circle())
                    Spacer(minLength: 0)
                    if !cs.isEmpty {
                        Text(Money.format(amt, fin.base)).font(.system(size: 11.5, weight: .semibold)).monospacedDigit().lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                Spacer(minLength: 0)
                if !cs.isEmpty {
                    HStack(spacing: 3) {
                        HStack(spacing: -5) {
                            ForEach(Array(cs.prefix(3).enumerated()), id: \.offset) { _, c in logo(c, 20) }
                        }
                        if cs.count > 3 { Text("+\(cs.count - 3)").font(.system(size: 10)).foregroundStyle(.secondary) }
                        Spacer(minLength: 0)
                        if !tag.isEmpty {
                            Text(tag).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Color.fin).lineLimit(1)
                        }
                    }
                }
            }
            .padding(7)
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
            .background(cs.isEmpty ? Theme.fieldBox.opacity(out ? 0.4 : 1) : Color.fin.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .opacity(past && !today ? 0.7 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(Self.longDate(d))
    }

    // MARK: Rechte Spalte: Übersicht

    func overview(month m: String) -> some View {
        let t = DateText.today(), cur = Self.monthStart(t)
        let charges = fin.charges(from: m, to: DateText.addMonths(m, 1))
        let paid = charges.filter { m < cur || (m == cur && $0.date <= t) }
        let open = charges.filter { c in !(m < cur || (m == cur && c.date <= t)) }
        let P = fin.sum(paid).total, O = fin.sum(open).total, T = P + O
        let pct = T > 0 ? Int((P / T * 100).rounded()) : 0
        let up = fin.charges(from: t, to: DateText.addDays(t, 31))
        let look = lookItems
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Übersicht").font(.system(size: 15, weight: .semibold))
                Text(Self.monthTitle(m)).foregroundStyle(.secondary)
            }
            HStack(spacing: 18) {
                ZStack {
                    Donut(parts: [(T > 0 ? P / T : 0, Color.fin)], size: 112, stroke: 11)
                    VStack(spacing: 0) {
                        Text("\(pct)%").font(.system(size: 20, weight: .semibold))
                        Text("bezahlt").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    ovNum("Bezahlt", Money.format(P, fin.base), plural(paid.count, "Abbuchung", "Abbuchungen"), filled: true)
                    ovNum("Offen", Money.format(O, fin.base), open.isEmpty ? "nichts mehr offen" : "\(open.count) offen", filled: false)
                }
            }
            .padding(.vertical, 18)

            if !look.isEmpty {
                sectionHead("Einen Blick wert", count: look.count)
                ForEach(look) { l in
                    row(l.sub, note: l.text, right: "") {
                        if let store {
                            if store.tasks.contains(where: { $0.title == l.taskTitle && !$0.isDone }) {
                                Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.fin)
                                    .help("Aufgabe ist angelegt")
                            } else {
                                Button { store.add(title: l.taskTitle, date: max(l.taskDate, t), time: nil) } label: {
                                    Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
                                        .frame(width: 26, height: 26).background(Theme.field, in: Circle())
                                }
                                .buttonStyle(.plain)
                                .help("Als Aufgabe anlegen")
                            }
                        }
                    }
                }
                .padding(.bottom, 10)
            }

            sectionHead("Demnächst", count: up.count, sum: Money.format(fin.sum(up).total, fin.base))
            if up.isEmpty {
                Text("In den nächsten 30 Tagen wird nichts abgebucht.").font(.system(size: 13)).foregroundStyle(.secondary).padding(.vertical, 6)
            }
            ForEach(up.prefix(8)) { c in
                chargeRow(c, note: Self.when(c.date) + chargeNote(c), warn: c.date == t)
            }
            if up.count > 8 {
                Text("und \(up.count - 8) weitere").font(.system(size: 13)).foregroundStyle(.secondary).padding(.top, 4)
            }
        }
    }

    func ovNum(_ label: String, _ value: String, _ small: String, filled: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Circle().fill(filled ? Color.fin : Color.clear).overlay(Circle().stroke(filled ? Color.clear : Color.secondary.opacity(0.5), lineWidth: 1.5))
                    .frame(width: 8, height: 8)
                Text(label).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Text(value).font(.system(size: 16, weight: .semibold)).monospacedDigit()
            Text(small).font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
    }

    func sectionHead(_ title: String, count: Int, sum: String? = nil) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 13, weight: .semibold))
            Text("\(count)").font(.system(size: 11, weight: .semibold)).padding(.horizontal, 6).padding(.vertical, 1)
                .background(Theme.field, in: Capsule())
            Spacer()
            if let sum { Text(sum).font(.system(size: 13)).foregroundStyle(.secondary).monospacedDigit() }
        }
        .padding(.top, 8).padding(.bottom, 6)
        .overlay(alignment: .top) { Divider() }
    }

    func chargeRow(_ c: Charge, note: String, warn: Bool = false) -> some View {
        let s = c.isLoan ? nil : fin.sub(c.source)
        return Button { if let s { editing = s } } label: {
            HStack(spacing: 10) {
                logo(c, 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(c.name).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                    Text(note).font(.system(size: 12)).foregroundStyle(warn ? Color.orange : Color.secondary).lineLimit(1)
                }
                Spacer(minLength: 6)
                Text(Money.format(c.amount, c.currency)).font(.system(size: 13.5, weight: .medium)).monospacedDigit()
            }
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    func row<R: View>(_ s: Sub, note: String, right: String, @ViewBuilder extra: () -> R) -> some View {
        HStack(spacing: 10) {
            SubLogo(name: s.name, domain: s.domain, color: s.color, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(s.name).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                Text(note).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 6)
            if !right.isEmpty { Text(right).font(.system(size: 13.5, weight: .medium)).monospacedDigit() }
            extra()
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .onTapGesture { editing = s }
    }

    struct Look: Identifiable { let id: String; let sub: Sub; let text: String; let taskTitle: String; let taskDate: String }

    /// Hinweise, bei denen sich eine Entscheidung lohnt (wie lookItems())
    var lookItems: [Look] {
        let t = DateText.today()
        var out: [Look] = []
        for s in fin.subs where s.statusID(t) != "ended" {
            let c = Cycle.of(s.cycle)
            if s.trial && s.anchor >= t && s.anchor <= DateText.addDays(t, 14) {
                out.append(Look(id: "\(s.id)t", sub: s, text: "Testphase endet \(Self.when(s.anchor, lower: true)) · danach \(Money.format(s.amount, s.currency)) pro \(c.per)",
                                taskTitle: "\(s.name): Testphase endet – behalten oder kündigen?", taskDate: DateText.addDays(s.anchor, -1)))
                continue
            }
            if let n = s.nextCharge(from: t), c.months >= 6, n <= DateText.addDays(t, 30) {
                out.append(Look(id: "\(s.id)r", sub: s, text: "Verlängert sich \(Self.when(n, lower: true)) für \(Money.format(s.amount(at: n), s.currency))",
                                taskTitle: "\(s.name): verlängert sich bald – noch nötig?", taskDate: DateText.addDays(n, -3)))
            }
            if let ch = s.prices.filter({ $0.from <= t && $0.from >= DateText.addDays(t, -120) && $0.amount > ($0.prev ?? 0) }).last {
                out.append(Look(id: "\(s.id)p", sub: s, text: "Teurer seit \(Money.short(ch.from)): \(Money.format(ch.prev ?? 0, s.currency)) → \(Money.format(ch.amount, s.currency))",
                                taskTitle: "\(s.name): Preis gestiegen – lohnt es sich noch?", taskDate: t))
            }
        }
        return out
    }

    func chargeNote(_ c: Charge) -> String {
        if c.isLoan { return " · " + c.loanNote }
        if c.trialEnd { return " · Testphase endet" }
        return c.cycleMonths >= 12 ? " · Jährlich" : ""
    }

    // MARK: Liste

    var listView: some View {
        let t = DateText.today()
        let active = fin.subs.filter { $0.statusID(t) != "ended" }, ended = fin.subs.filter { $0.statusID(t) == "ended" }
        let list = listTab == "ended" ? ended : active
        let running = active.filter { $0.statusID(t) != "trial" }
        let pm = running.compactMap { fin.toBase($0.perMonth(at: t), $0.currency) }.reduce(0, +)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                PillSegment(options: [("active", "Aktiv  \(active.count)"), ("ended", "Gekündigt  \(ended.count)")], selection: $listTab)
                Spacer()
                Text("\(Money.format(pm, fin.base)) pro Monat").foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text("Abo").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Rhythmus").frame(width: 110, alignment: .leading)
                    Text("Nächste Abbuchung").frame(width: 140, alignment: .leading)
                    Text("Status").frame(width: 100, alignment: .leading)
                    Text("Betrag").frame(width: 120, alignment: .trailing)
                }
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                .padding(.horizontal, 16).padding(.vertical, 10)
                Divider()
                if list.isEmpty {
                    Text(listTab == "ended" ? "Noch nichts gekündigt." : "Keine aktiven Abos.").foregroundStyle(.secondary).padding(24)
                }
                ForEach(Array(list.enumerated()), id: \.element.id) { i, s in
                    if i > 0 { Divider().padding(.leading, 16) }
                    listRow(s, t)
                }
            }
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
    }

    func listRow(_ s: Sub, _ t: String) -> some View {
        let nc = s.nextCharge(from: t), st = s.statusID(t)
        let pmB = fin.toBase(s.perMonth(at: t), s.currency)
        let showPm = (s.cycle != "month" || s.currency != fin.base) && pmB != nil
        return Button { editing = s } label: {
            HStack(spacing: 12) {
                HStack(spacing: 10) {
                    SubLogo(name: s.name, domain: s.domain, color: s.color, size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        Text((s.category.isEmpty ? "Ohne Kategorie" : s.category) + (s.account.isEmpty ? "" : " · \(s.account)"))
                            .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(Cycle.of(s.cycle).label).frame(width: 110, alignment: .leading)
                VStack(alignment: .leading, spacing: 1) {
                    Text(nc.map { Self.when($0) } ?? "–")
                    if let nc, s.trial && nc == s.anchor { Text("erste Abbuchung").font(.system(size: 11)).foregroundStyle(.secondary) }
                }
                .frame(width: 140, alignment: .leading)
                Text(s.status(t))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(st == "active" ? Color.fin : st == "trial" ? Theme.accent : st == "ending" ? Color.orange : Color.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background((st == "active" ? Color.fin : st == "trial" ? Theme.accent : st == "ending" ? Color.orange : Color.secondary).opacity(0.12), in: Capsule())
                    .frame(width: 100, alignment: .leading)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(Money.format(s.amount(at: t), s.currency)).fontWeight(.semibold).monospacedDigit()
                    if showPm, let pmB { Text("≈ \(Money.format(pmB, fin.base)) / Monat").font(.system(size: 11)).foregroundStyle(.secondary) }
                }
                .frame(width: 120, alignment: .trailing)
            }
            .font(.system(size: 13.5))
            .padding(.horizontal, 16).padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Ausgaben

    var spendingView: some View {
        let t = DateText.today(), m0 = Self.monthStart(t)
        let months = (0..<range).map { DateText.addMonths(m0, $0) }
        let sums = months.map { fin.sum(fin.charges(from: $0, to: DateText.addMonths($0, 1)).filter { !$0.isLoan }) }
        let totals = sums.map(\.total)
        let next = totals.reduce(0, +)
        let last = fin.sum(fin.charges(from: DateText.addMonths(m0, -range), to: m0).filter { !$0.isLoan }).total
        let running = fin.subs.filter { !["ended", "trial"].contains($0.statusID(t)) }
        let pm = running.compactMap { fin.toBase($0.perMonth(at: t), $0.currency) }.reduce(0, +)
        let maxV = max(totals.max() ?? 0, 0.01)
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 28) {
                    kpi(Money.format(next, fin.base), "Nächste \(range) Monate")
                    kpi(Money.format(pm, fin.base), "pro Monat")
                    kpi(Money.format(last, fin.base), "Letzte \(range) Monate")
                    Spacer()
                    MiniSeg(options: [(6, "6 Monate"), (12, "12 Monate")], selection: $range)
                }
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(months.indices, id: \.self) { i in
                        VStack(spacing: 6) {
                            GeometryReader { g in
                                VStack(spacing: 0) {
                                    Spacer(minLength: 0)
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(i == 0 ? Color.fin : Color.fin.opacity(0.45))
                                        .frame(height: totals[i] > 0 ? max(3, g.size.height * totals[i] / maxV) : 0)
                                }
                                .frame(maxWidth: .infinity)
                                .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            Text(Self.monLabel(months[i])).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        .help("\(Self.monthTitle(months[i])): \(Money.format(totals[i], fin.base))")
                    }
                }
                .frame(height: 190)
                HStack {
                    Text("\(plural(running.count, "laufendes Abo", "laufende Abos")) · \(Money.format(pm, fin.base)) pro Monat")
                    Spacer()
                    Text("\(Self.monYear(months[0])) bis \(Self.monYear(months[range - 1]))")
                }
                .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .padding(18)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                PanelLabel("Was sich geändert hat")
                Text("Neue Abos, Preisänderungen und Kündigungen der letzten 12 Monate.")
                    .font(.system(size: 13)).foregroundStyle(.secondary).padding(.bottom, 8)
                let ch = changes
                if ch.isEmpty { Text("Noch keine Änderungen.").font(.system(size: 13)).foregroundStyle(.secondary) }
                ForEach(ch) { c in
                    row(c.sub, note: c.text, right: "") {
                        Text((c.delta > 0 ? "+" : "−") + Money.format(abs(c.delta), c.cur))
                            .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(c.delta > 0 ? Color.red : Color.fin)
                            .help("pro Monat")
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
    }

    func kpi(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.system(size: 22, weight: .semibold)).monospacedDigit()
            Text(l).font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    struct Change: Identifiable { let id: String; let d: String; let sub: Sub; let text: String; let delta: Double; let cur: String }

    var changes: [Change] {
        let t = DateText.today(), from = DateText.addDays(t, -365)
        var out: [Change] = []
        func base(_ v: Double, _ cur: String) -> (Double, String) { fin.toBase(v, cur).map { ($0, fin.base) } ?? (v, cur) }
        for s in fin.subs {
            let c = Cycle.of(s.cycle)
            let start = s.trial ? s.anchor : (s.since.map { $0 < s.anchor ? $0 : s.anchor } ?? s.anchor)
            if !start.isEmpty && start >= from && start <= t {
                let (v, cur) = base(s.perMonth(at: t), s.currency)
                out.append(Change(id: "\(s.id)n", d: start, sub: s, text: "Neu seit \(Money.short(start))\(s.trial ? " (nach der Testphase)" : "")", delta: v, cur: cur))
            }
            for p in s.prices where p.from >= from && p.from <= t {
                let (v, cur) = base((p.amount - (p.prev ?? 0)) * c.perMonth, s.currency)
                out.append(Change(id: "\(s.id)p\(p.from)", d: p.from, sub: s,
                                  text: "\(Money.format(p.prev ?? 0, s.currency)) → \(Money.format(p.amount, s.currency)) seit \(Money.short(p.from))", delta: v, cur: cur))
            }
            if let e = s.end, e >= from, e <= DateText.addDays(t, 60) {
                let (v, cur) = base(-s.perMonth(at: DateText.addDays(e, -1)), s.currency)
                out.append(Change(id: "\(s.id)e", d: e, sub: s, text: "Gekündigt zum \(Money.short(e))", delta: v, cur: cur))
            }
        }
        return Array(out.sorted { $0.d > $1.d }.prefix(12))
    }

    // MARK: Rechte Spalte bei Ausgaben: nach Kategorie

    struct Cat: Identifiable { var id: String { name }; let name: String; var v: Double; var subs: [String] }

    var byCategory: some View {
        let t = DateText.today()
        var cats: [String: Cat] = [:]
        for s in fin.subs where !["ended", "trial"].contains(s.statusID(t)) {
            guard let v = fin.toBase(s.perMonth(at: t), s.currency) else { continue }
            let k = s.category.trimmingCharacters(in: .whitespaces).isEmpty ? "Ohne Kategorie" : s.category
            cats[k, default: Cat(name: k, v: 0, subs: [])].v += v
            cats[k]?.subs.append(s.name)
        }
        let list = cats.values.sorted { $0.v > $1.v }
        let total = list.reduce(0) { $0 + $1.v }
        let sel = list.first { $0.name == category } ?? list.first
        let before = list.prefix(while: { $0.name != sel?.name }).reduce(0) { $0 + $1.v }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Nach Kategorie").font(.system(size: 15, weight: .semibold))
            if let sel, total > 0 {
                ZStack {
                    Donut(parts: [(before / total, Color.clear), (sel.v / total, Color.fin)], size: 168, stroke: 14)
                    VStack(spacing: 2) {
                        Text(sel.name).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        Text(Money.format(sel.v, fin.base)).font(.system(size: 18, weight: .semibold))
                        Text("\(Int((sel.v / total * 100).rounded())) % von \(Money.format(total, fin.base))").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .frame(width: 130)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                ForEach(list) { c in
                    Button { category = c.name } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(c.name).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                                Text(c.subs.count > 2 ? "\(c.subs.prefix(2).joined(separator: ", ")) und \(c.subs.count - 2) weitere" : c.subs.joined(separator: ", "))
                                    .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Text("\(Int((c.v / total * 100).rounded())) %").font(.system(size: 12)).foregroundStyle(.secondary)
                            Text(Money.format(c.v, fin.base)).font(.system(size: 13.5, weight: .semibold)).monospacedDigit()
                        }
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(c.name == sel.name ? Theme.fieldBox : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text("Noch keine laufenden Abos.").font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Tag mit mehreren Abbuchungen

    func dayDetail(_ d: String) -> some View {
        let cs = fin.charges(from: d, to: DateText.addDays(d, 1))
        return NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(plural(cs.count, "Abbuchung", "Abbuchungen")) · \(Money.format(fin.sum(cs).total, fin.base))").foregroundStyle(.secondary)
                ForEach(cs) { c in
                    chargeRow(c, note: c.isLoan ? c.loanNote : Cycle.of(fin.sub(c.source)?.cycle ?? "month").label + (c.trialEnd ? " · Testphase endet" : ""))
                }
                Spacer()
            }
            .padding(20)
            .navigationTitle(Self.longDate(d))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abo an diesem Tag") { day = nil; DispatchQueue.main.async { creatingOn = d } }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { day = nil } }
            }
        }
        .frame(minWidth: 420, minHeight: 320)
    }

    // MARK: Kleinteile

    func logo(_ c: Charge, _ size: CGFloat) -> some View {
        let s = c.isLoan ? nil : fin.sub(c.source)
        return SubLogo(name: c.name, domain: s?.domain ?? "", color: s?.color ?? (c.isLoan ? "#71717a" : nil), size: size)
    }

    func roundButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).frame(width: 30, height: 30)
                .background(Theme.field, in: Circle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder func notes(_ missing: Set<String>) -> some View {
        if !missing.isEmpty {
            Text("\(missing.sorted().joined(separator: ", "))-Beträge sind nicht mitgerechnet, weil gerade kein Wechselkurs geladen werden konnte.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        if let d = fin.ratesDate, !d.isEmpty, fin.subs.contains(where: { $0.currency != fin.base }) {
            Text("Fremdwährungen umgerechnet mit EZB-Kursen vom \(Money.short(d))").font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    func plural(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    static func monthStart(_ d: String) -> String { String(d.prefix(8)) + "01" }
    static func days(from a: String, to b: String) -> [String] {
        var out: [String] = [], d = a
        while d < b && out.count < 50 { out.append(d); d = DateText.addDays(d, 1) }
        return out
    }
    static func fmt(_ d: String, _ template: String) -> String {
        guard let date = DateText.date(from: d) else { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.setLocalizedDateFormatFromTemplate(template)
        return f.string(from: date)
    }
    static func monthTitle(_ d: String) -> String { fmt(d, "MMMM yyyy") }
    static func monLabel(_ d: String) -> String { fmt(d, "MMM").replacingOccurrences(of: ".", with: "") }
    static func monYear(_ d: String) -> String { fmt(d, "MMM yyyy") }
    static func longDate(_ d: String) -> String { fmt(d, "EEEE d MMMM yyyy") }
    /// "Heute", "Morgen" oder "Mi., 10. Dez."
    static func when(_ d: String, lower: Bool = false) -> String {
        let t = DateText.today()
        if d == t { return lower ? "heute" : "Heute" }
        if d == DateText.addDays(t, 1) { return lower ? "morgen" : "Morgen" }
        return fmt(d, "EEE d MMM")
    }
}

/// Logo eines Abos: Anfangsbuchstabe auf Farbe, darüber das Website-Symbol (DuckDuckGo), wie logo() in finance.js
struct SubLogo: View {
    let name: String
    let domain: String
    var color: String?
    let size: CGFloat

    var body: some View {
        let c = Color(hex: color ?? Project.colors[name.unicodeScalars.reduce(0) { $0 + Int($1.value) } % Project.colors.count])
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(c)
            Text(String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
                .font(.system(size: size * 0.45, weight: .bold)).foregroundStyle(.white)
            if !domain.isEmpty, let url = URL(string: "https://icons.duckduckgo.com/ip3/\(domain).ico") {
                AsyncImage(url: url) { img in
                    img.resizable().interpolation(.high).scaledToFit()
                        .padding(size * 0.14)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
                } placeholder: { EmptyView() }
            }
        }
        .frame(width: size, height: size)
        .overlay(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).stroke(Theme.card, lineWidth: 1.5))
    }
}

/// Ring aus Anteilen (0…1), im Uhrzeigersinn ab 12 Uhr (donut() in finance.js)
struct Donut: View {
    let parts: [(Double, Color)]
    let size: CGFloat
    let stroke: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.15), lineWidth: stroke)
            ForEach(parts.indices, id: \.self) { i in
                let start = parts[..<i].reduce(0) { $0 + $1.0 }
                let v = max(0, min(1, parts[i].0))
                if v > 0 {
                    Circle()
                        .trim(from: start, to: min(1, start + v))
                        .stroke(parts[i].1, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
        }
        .frame(width: size - stroke, height: size - stroke)
        .frame(width: size, height: size)
    }
}
#endif
