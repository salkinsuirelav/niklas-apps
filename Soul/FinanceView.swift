// FinanceView.swift – Finanzen: Abos · Portfolio · Kredite (wie #finance in der PWA)

import SwiftUI

struct FinanceView: View {
    var store: TaskStore? = nil
    @State private var fin = FinanceStore()
    @State private var tab = "subs"
    #if os(macOS)
    @AppStorage("finView") private var finView = "calendar"
    @State private var newSub = false
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                #if os(macOS)
                // Wie viewFinance(): Titel + Bereich (Abos | Kredite | Portfolio), rechts Ansicht + „Abo“
                PageHeader(title: "Finanzen", subtitle: "") {
                    PillSegment(options: [("subs", "Abos"), ("loans", "Kredite"), ("portfolio", "Portfolio")], selection: $tab)
                    if tab == "subs" {
                        PillSegment(options: [("calendar", "Kalender"), ("list", "Liste"), ("spending", "Ausgaben")], selection: $finView)
                        HeadButton(title: "Abo", symbol: "plus", primary: true) { newSub = true }
                    }
                }
                #else
                Picker("", selection: $tab) {
                    Text("Abos").tag("subs")
                    Text("Portfolio").tag("portfolio")
                    Text("Kredite").tag("loans")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                #endif

                switch tab {
                case "portfolio": PortfolioSection(fin: fin)
                case "loans": LoansSection(fin: fin)
                default:
                    #if os(macOS)
                    SubsDesk(fin: fin, store: store, view: finView)
                    #else
                    SubsSection(fin: fin)
                    #endif
                }
            }
            #if os(macOS)
            .padding(.bottom, 40)
            #else
            .padding(.vertical, 16)
            #endif
            .page(mac: tab == "subs" ? .infinity : 1000)
        }
        .background(Theme.background)
        .navigationTitle("Finanzen")
        .onAppear { fin.start() }
        .refreshable { await fin.refreshRates() }
        #if os(macOS)
        .sheet(isPresented: $newSub) { SubEditor(fin: fin, sub: nil) }
        #endif
    }
}

// MARK: - Abos

struct SubsSection: View {
    let fin: FinanceStore
    @State private var editing: Sub?
    @State private var creating = false

    var body: some View {
        let t0 = DateText.today()
        let active = fin.subs.filter { !$0.isEnded }
        let monthly = active.compactMap { fin.toBase($0.perMonth, $0.currency) }.reduce(0, +)
        let missing = Set(active.filter { fin.toBase(1, $0.currency) == nil }.map(\.currency))
        let soon = fin.charges(from: t0, to: DateText.addDays(t0, 31))

        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                finStat("Pro Monat", Money.format(monthly, fin.base))
                finStat("Pro Jahr", Money.format(monthly * 12, fin.base))
            }
            if !missing.isEmpty {
                Text("\(missing.sorted().joined(separator: ", "))-Beträge fehlen, weil gerade kein Wechselkurs geladen werden konnte.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Nächste 30 Tage").font(.cardHeading)
                if soon.isEmpty { Text("Keine Abbuchungen.").foregroundStyle(.secondary) }
                ForEach(soon) { c in
                    HStack {
                        Text(DateText.label(c.date)).foregroundStyle(.secondary).frame(width: 110, alignment: .leading)
                        Text(c.name).lineLimit(1)
                        if c.isLoan { Image(systemName: "building.columns").font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Text(Money.format(c.amount, c.currency)).monospacedDigit()
                    }
                }
            }
            .card()

            HStack {
                Text("Abos").font(.cardHeading)
                Text("\(fin.subs.count)").foregroundStyle(.secondary)
                Spacer()
                Button { creating = true } label: { Label("Neu", systemImage: "plus") }
            }
            VStack(spacing: 0) {
                ForEach(fin.subs.sorted { ($0.isEnded ? 1 : 0, $0.name) < ($1.isEnded ? 1 : 0, $1.name) }) { s in
                    HStack(spacing: 12) {
                        Text(String(s.name.prefix(1)).uppercased())
                            .font(.cardHeading).foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(Color(hex: Project.colors[s.name.unicodeScalars.reduce(0) { $0 + Int($1.value) } % Project.colors.count]), in: RoundedRectangle(cornerRadius: 9))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.name).lineLimit(1)
                            Text([s.category.isEmpty ? "Ohne Kategorie" : s.category, s.status()].joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Money.format(s.amount(at: t0), s.currency)).monospacedDigit()
                            Text("pro \(Cycle.of(s.cycle).per)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 8)
                    .opacity(s.isEnded ? 0.5 : 1)
                    .contentShape(Rectangle())
                    .onTapGesture { editing = s }
                }
            }
            .card()
        }
        .sheet(item: $editing) { s in SubEditor(fin: fin, sub: s) }
        .sheet(isPresented: $creating) { SubEditor(fin: fin, sub: nil) }
    }
}

func finStat(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 10) {
        Text(label).foregroundStyle(.secondary).lineLimit(1)
        Text(value).font(.system(size: 20, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
    }
    .card()
}

struct SubEditor: View {
    let fin: FinanceStore
    let sub: Sub?
    var presetDate: String? = nil      // neues Abo aus dem Abo-Kalender: Tag schon gesetzt
    @State private var name = ""
    @State private var domain = ""
    @State private var account = ""
    @State private var hasSince = false
    @State private var since = Date()
    @State private var amount = ""
    @State private var currency = "EUR"
    @State private var cycle = "month"
    @State private var anchor = Date()
    @State private var category = ""
    @State private var trial = false
    @State private var ended = false
    @State private var end = Date()
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name (z. B. Netflix)", text: $name)
                    HStack {
                        TextField("Betrag", text: $amount)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                        Picker("", selection: $currency) { ForEach(Money.currencies, id: \.self) { Text($0) } }
                            .labelsHidden().fixedSize()
                    }
                    Picker("Rhythmus", selection: $cycle) { ForEach(Cycle.all, id: \.id) { Text($0.label).tag($0.id) } }
                    DatePicker("Eine Abbuchung am", selection: $anchor, displayedComponents: .date)
                    Toggle("Läuft schon länger", isOn: $hasSince)
                    if hasSince { DatePicker("Läuft seit", selection: $since, displayedComponents: .date) }
                    Toggle("Testphase (erste Abbuchung am Datum oben)", isOn: $trial)
                }
                Section {
                    TextField("Kategorie (z. B. KI, Trading)", text: $category)
                    TextField("Konto / Karte (z. B. C24)", text: $account)
                    TextField("Website fürs Logo (z. B. claude.ai)", text: $domain)
                        .autocorrectionDisabled()
                }
                if sub != nil {
                    Section {
                        Toggle("Gekündigt", isOn: $ended)
                        if ended { DatePicker("Läuft bis", selection: $end, displayedComponents: .date) }
                        Button("Löschen", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(sub == nil ? "Neues Abo" : "Abo bearbeiten")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Sichern") { save() }.disabled(name.isEmpty || value == nil) }
            }
            .confirmationDialog("Abo löschen?", isPresented: $confirmDelete) {
                Button("Löschen", role: .destructive) { if let sub { fin.delete("subs", id: sub.id) }; dismiss() }
            }
            .onAppear(perform: load)
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 460)
        #endif
    }

    var value: Double? { Double(amount.replacingOccurrences(of: ",", with: ".")).map { ($0 * 100).rounded() / 100 } }

    func load() {
        if sub == nil, let p = presetDate, let d = DateText.date(from: p) { anchor = d }
        guard let s = sub, name.isEmpty else { return }
        domain = s.domain; account = s.account
        hasSince = s.since != nil; since = s.since.flatMap(DateText.date(from:)) ?? Date()
        name = s.name; amount = String(s.amount).replacingOccurrences(of: ".", with: ","); currency = s.currency
        cycle = s.cycle; anchor = DateText.date(from: s.anchor) ?? Date(); category = s.category; trial = s.trial
        ended = s.end != nil; end = s.end.flatMap(DateText.date(from:)) ?? Date()
    }

    func save() {
        guard let v = value else { return }
        var f: [String: Any] = ["name": name.trimmingCharacters(in: .whitespaces), "amount": v, "currency": currency, "cycle": cycle,
                                "anchor": DateText.string(from: anchor), "category": category.trimmingCharacters(in: .whitespaces),
                                "trial": trial, "end": ended ? DateText.string(from: end) : NSNull(),
                                "account": account.trimmingCharacters(in: .whitespaces),
                                "since": hasSince ? DateText.string(from: since) : NSNull(),
                                "domain": Self.cleanDomain(domain).isEmpty ? NSNull() : Self.cleanDomain(domain)]
        // Preisänderung merken (wie in der PWA), damit alte Abbuchungen ihren alten Betrag behalten
        if let s = sub, s.amount != v, !s.trial {
            let old = s.prices.map { ["from": $0.from, "amount": $0.amount, "prev": $0.prev ?? NSNull()] as [String: Any] }
            f["prices"] = old + [["from": DateText.today(), "amount": v, "prev": s.amount]]
        }
        fin.save("subs", id: sub?.id, f)
        dismiss()
    }

    /// "https://www.claude.ai/x" → "claude.ai" (wie cleanDomain() in finance.js)
    static func cleanDomain(_ d: String) -> String {
        var x = d.trimmingCharacters(in: .whitespaces).lowercased()
        for p in ["https://", "http://", "www."] where x.hasPrefix(p) { x.removeFirst(p.count) }
        x = String(x.split(whereSeparator: { "/?#".contains($0) }).first ?? "")
        return x.filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }
    }
}

// MARK: - Portfolio

struct PortfolioSection: View {
    let fin: FinanceStore
    @State private var editing: Holding?
    @State private var creating = false

    var body: some View {
        let values = fin.holdings.map { fin.value($0) }
        let total = values.compactMap { $0 }.reduce(0, +)
        let cost = fin.holdings.compactMap { h in h.buy.flatMap { fin.toBase($0 * h.qty, h.currency) } }.reduce(0, +)
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                finStat("Gesamtwert", Money.format(total, fin.base))
                if cost > 0 {
                    finStat("Gewinn/Verlust", (total - cost >= 0 ? "+" : "") + Money.format(total - cost, fin.base))
                }
            }
            HStack {
                Text("Positionen").font(.cardHeading)
                Spacer()
                Button { creating = true } label: { Label("Neu", systemImage: "plus") }
            }
            VStack(spacing: 0) {
                if fin.holdings.isEmpty { Text("Noch keine Positionen.").foregroundStyle(.secondary) }
                ForEach(fin.holdings) { h in
                    HStack {
                        Image(systemName: h.kind == "crypto" ? "bitcoinsign.circle" : h.kind == "cash" ? "banknote" : "chart.line.uptrend.xyaxis")
                            .foregroundStyle(Theme.accent).frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(h.name.isEmpty ? h.symbol.uppercased() : h.name).lineLimit(1)
                            Text("\(h.qty.formatted()) \(h.symbol.uppercased())").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(fin.value(h).map { Money.format($0, fin.base) } ?? "–").monospacedDigit()
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                    .onTapGesture { editing = h }
                }
            }
            .card()
            Text("Krypto-Kurse live von CoinGecko, Aktienkurse trägst du von Hand ein.").font(.caption).foregroundStyle(.secondary)
        }
        .sheet(item: $editing) { h in HoldingEditor(fin: fin, holding: h) }
        .sheet(isPresented: $creating) { HoldingEditor(fin: fin, holding: nil) }
    }
}

struct HoldingEditor: View {
    let fin: FinanceStore
    let holding: Holding?
    @State private var kind = "crypto"
    @State private var name = ""
    @State private var symbol = ""
    @State private var cgId = ""
    @State private var qty = ""
    @State private var buy = ""
    @State private var price = ""
    @State private var currency = "EUR"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Picker("Art", selection: $kind) {
                    Text("Krypto").tag("crypto"); Text("Aktie/ETF").tag("stock"); Text("Bargeld").tag("cash")
                }
                .pickerStyle(.segmented)
                Section {
                    TextField("Name", text: $name)
                    TextField("Kürzel (z. B. BTC)", text: $symbol)
                    if kind == "crypto" { TextField("CoinGecko-ID (z. B. bitcoin)", text: $cgId) }
                    TextField("Menge", text: $qty)
                    TextField("Kaufkurs pro Stück (optional)", text: $buy)
                    if kind == "stock" { TextField("Aktueller Kurs", text: $price) }
                    Picker("Währung", selection: $currency) { ForEach(Money.currencies, id: \.self) { Text($0) } }
                }
                if let h = holding {
                    Button("Löschen", role: .destructive) { fin.delete("holdings", id: h.id); dismiss() }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(holding == nil ? "Neue Position" : "Position")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Sichern") { save() }.disabled(d(qty) == nil) }
            }
            .onAppear {
                guard let h = holding, name.isEmpty, symbol.isEmpty else { return }
                kind = h.kind; name = h.name; symbol = h.symbol; cgId = h.cgId ?? ""; currency = h.currency
                qty = h.qty.formatted(); buy = h.buy.map { $0.formatted() } ?? ""; price = h.price.map { $0.formatted() } ?? ""
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }

    func d(_ s: String) -> Double? {
        Double(s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
            ?? Double(s.trimmingCharacters(in: .whitespaces))
    }

    func save() {
        fin.save("holdings", id: holding?.id, [
            "kind": kind, "name": name, "symbol": symbol, "cgId": cgId.isEmpty ? NSNull() : cgId.lowercased(),
            "qty": d(qty) ?? 0, "buy": d(buy) ?? NSNull(), "price": d(price) ?? NSNull(), "currency": currency,
        ])
        Task { await fin.refreshRates() }
        dismiss()
    }
}

// MARK: - Kredite

struct LoansSection: View {
    let fin: FinanceStore
    @State private var editing: Loan?
    @State private var creating = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Kredite").font(.cardHeading)
                Text("\(fin.loans.count)").foregroundStyle(.secondary)
                Spacer()
                #if os(macOS)
                HeadButton(title: "Kredit", symbol: "plus", primary: true) { creating = true }
                #else
                Button { creating = true } label: { Label("Neu", systemImage: "plus") }
                #endif
            }
            if fin.loans.isEmpty {
                Text("Noch keine Kredite. Trag einen ein, dann siehst du Restschuld, Raten und das Enddatum.").foregroundStyle(.secondary).card()
            }
            ForEach(fin.loans) { l in
                Button { editing = l } label: { loanCard(l) }.buttonStyle(.plain)
            }
        }
        .sheet(item: $editing) { l in LoanEditor(fin: fin, loan: l) }
        .sheet(isPresented: $creating) { LoanEditor(fin: fin, loan: nil) }
    }

    func loanCard(_ l: Loan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(l.name).font(.cardHeading)
                if !l.lender.isEmpty { Text(l.lender).foregroundStyle(.secondary) }
                Spacer()
                Text("\(l.interest.formatted()) %").foregroundStyle(.secondary)
            }
            if let s = l.stats() {
                HStack(alignment: .firstTextBaseline) {
                    Text(Money.format(s.balance, l.currency)).font(.system(size: 20, weight: .semibold))
                    Text("Restschuld von \(Money.format(l.principal, l.currency))").foregroundStyle(.secondary)
                }
                ProgressBar(value: s.pct, color: .green)
                HStack {
                    if let n = s.next {
                        Label("\(DateText.label(n.date)): \(Money.format(n.amount, l.currency))", systemImage: "calendar")
                    }
                    Spacer()
                    Text("\(s.done) / \(s.count) Raten").foregroundStyle(.secondary)
                }
                .font(.small)
                if let end = s.end {
                    Text("Fertig am \(Money.short(end)) \(end.prefix(4)) · noch \(Money.format(s.leftInterest, l.currency)) Zinsen")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("Die Rate deckt die Zinsen nicht oder Angaben fehlen.").foregroundStyle(.red)
            }
        }
        .card()
        .contentShape(Rectangle())
    }
}

/// Kredit anlegen/bearbeiten/löschen (wie das Kredit-Fenster in loans.js, Sammlung "loans")
struct LoanEditor: View {
    let fin: FinanceStore
    let loan: Loan?
    @State private var name = ""
    @State private var lender = ""
    @State private var principal = ""
    @State private var currency = "EUR"
    @State private var rate = ""
    @State private var cycle = "month"
    @State private var interest = ""
    @State private var anchor = Date()
    @State private var domain = ""
    @State private var account = ""
    @State private var extras: [(date: String, amount: Double)] = []
    @State private var xDate = Date()
    @State private var xAmount = ""
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name (z. B. Autokredit)", text: $name)
                    TextField("Bank (optional)", text: $lender)
                    HStack {
                        TextField("Kreditbetrag", text: $principal)
                        Picker("", selection: $currency) { ForEach(Money.currencies, id: \.self) { Text($0) } }
                            .labelsHidden().fixedSize()
                    }
                    TextField("Rate", text: $rate)
                    Picker("Rhythmus", selection: $cycle) {
                        Text("Monatlich").tag("month")
                        Text("Vierteljährlich").tag("quarter")
                    }
                    TextField("Sollzins % p. a. (0 = zinsfrei)", text: $interest)
                    DatePicker("Erste Rate am", selection: $anchor, displayedComponents: .date)
                }
                if let preview { Section { Text(preview).font(.small).foregroundStyle(.secondary) } }
                Section("Sondertilgungen") {
                    ForEach(extras.indices, id: \.self) { i in
                        HStack {
                            Text(DateText.label(extras[i].date))
                            Spacer()
                            Text(Money.format(extras[i].amount, currency)).monospacedDigit()
                            Button { extras.remove(at: i) } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                        }
                    }
                    HStack {
                        DatePicker("", selection: $xDate, displayedComponents: .date).labelsHidden()
                        TextField("Betrag", text: $xAmount)
                        Button("Hinzufügen") {
                            guard let a = Self.num(xAmount), a > 0 else { return }
                            extras.append((date: DateText.string(from: xDate), amount: a))
                            extras.sort { $0.date < $1.date }
                            xAmount = ""
                        }
                    }
                }
                Section {
                    TextField("Website fürs Logo (z. B. santander.de)", text: $domain).autocorrectionDisabled()
                    TextField("Konto (optional)", text: $account)
                }
                if loan != nil {
                    Section { Button("Löschen", role: .destructive) { confirmDelete = true } }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(loan == nil ? "Neuer Kredit" : "Kredit bearbeiten")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Sichern") { save() }.disabled(!valid) }
            }
            .confirmationDialog("Kredit löschen?", isPresented: $confirmDelete) {
                Button("Löschen", role: .destructive) { if let loan { fin.delete("loans", id: loan.id) }; dismiss() }
            }
            .onAppear(perform: load)
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 560)
        #endif
    }

    static func num(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".")).map { ($0 * 100).rounded() / 100 } }
    var valid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && (Self.num(principal) ?? 0) > 0 && (Self.num(rate) ?? 0) > 0 }

    /// Vorschau: läuft bis … / Rate zu klein
    var preview: String? {
        guard valid else { return nil }
        let l = Loan(id: "x", data: fields)
        guard let st = l.stats() else { return "Die Rate deckt die Zinsen nicht – bitte Rate oder Zins prüfen." }
        return "\(st.count) Raten, letzte am \(st.end.map { Money.short($0) + " " + String($0.prefix(4)) } ?? "–")"
    }

    var fields: [String: Any] {
        ["name": name.trimmingCharacters(in: .whitespaces), "lender": lender.trimmingCharacters(in: .whitespaces),
         "principal": Self.num(principal) ?? 0, "rate": Self.num(rate) ?? 0, "interest": Self.num(interest) ?? 0,
         "cycle": cycle, "anchor": DateText.string(from: anchor), "currency": currency,
         "extra": extras.map { ["date": $0.date, "amount": $0.amount] as [String: Any] },
         "domain": SubEditor.cleanDomain(domain).isEmpty ? NSNull() : SubEditor.cleanDomain(domain),
         "account": account.trimmingCharacters(in: .whitespaces)]
    }

    func load() {
        guard let l = loan, name.isEmpty else { return }
        name = l.name; lender = l.lender; currency = l.currency; cycle = l.cycle
        principal = String(l.principal).replacingOccurrences(of: ".", with: ",")
        rate = String(l.rate).replacingOccurrences(of: ".", with: ",")
        interest = String(l.interest).replacingOccurrences(of: ".", with: ",")
        anchor = DateText.date(from: l.anchor) ?? Date()
        extras = l.extra; domain = l.domain; account = l.account
    }

    func save() {
        fin.save("loans", id: loan?.id, fields)
        dismiss()
    }
}
