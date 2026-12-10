import SwiftUI
import Charts
#if os(macOS)
import AppKit
#endif

/// Trades als Tabelle (wie die Journal-PWA). Klick öffnet die Detailansicht zum Journalen.
struct TradesTable: View {
    @Environment(JournalStore.self) private var journal
    var trades: [JournalStore.Trade]
    @State private var sort = "date"
    @State private var asc = false
    @State private var confirmAll = false
    @State private var confirmOne: JournalStore.Trade?
    /// Auswahlmodus: Häkchen je Zeile, Klick wählt statt zu öffnen (Mac: ⇧-Klick wählt einen Bereich).
    @State private var selecting = false
    @State private var picked = Set<String>()
    @State private var anchor: String?
    @State private var confirmPicked = false

    struct Col: Identifiable {
        var id: String
        var title: String
        var width: CGFloat?        // nil = flexibel
        var trailing = false
    }

    static let cols: [Col] = [
        Col(id: "date", title: "Datum", width: 116), Col(id: "time", title: "Zeit", width: 52),
        Col(id: "symbol", title: "Symbol", width: 58), Col(id: "side", title: "Seite", width: 56),
        Col(id: "qty", title: "Kontr.", width: 50, trailing: true), Col(id: "entry", title: "Einstieg", width: 92, trailing: true),
        Col(id: "exit", title: "Ausstieg", width: 92, trailing: true), Col(id: "points", title: "Pkt", width: 70, trailing: true),
        Col(id: "net", title: "Netto", width: 92, trailing: true), Col(id: "r", title: "R", width: 54, trailing: true),
        Col(id: "dur", title: "Dauer", width: 60, trailing: true), Col(id: "setup", title: "Setup", width: nil),
        Col(id: "grade", title: "Note", width: 54), Col(id: "rule", title: "Regel", width: 60),
    ]

    private var sorted: [JournalStore.Trade] {
        let n = journal.notes
        func key(_ t: JournalStore.Trade) -> String {
            switch sort {
            case "symbol": return t.instrument
            case "side": return t.side
            case "setup": return n[t.id]?.str("setup") ?? ""
            case "grade": return n[t.id]?.str("grade") ?? ""
            case "rule": return n[t.id]?.str("rule") ?? ""
            case "time": return t.timeNy
            default: return t.dateNy + t.timeNy
            }
        }
        func val(_ t: JournalStore.Trade) -> Double? {
            switch sort {
            case "qty": return t.qty
            case "entry": return t.entry
            case "exit": return t.exit
            case "points": return t.points
            case "net": return t.netUsd
            case "r": return t.r ?? -999
            case "dur": return t.minutes ?? 0
            default: return nil
            }
        }
        let s = trades.sorted { a, b in
            if let x = val(a), let y = val(b) { return x < y }
            return key(a) < key(b)
        }
        return asc ? s : s.reversed()
    }

    var body: some View {
        let list = sorted
        let net = list.map(\.netUsd).reduce(0, +)
        VStack(alignment: .leading, spacing: 0) {
            #if os(macOS)
            HStack(alignment: .firstTextBaseline) {
                Text("Alle Trades").font(.system(size: 17, weight: .semibold))
                Spacer()
                summary(list, net)
                actions(list)
            }
            .padding(.bottom, 14)
            #else
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Alle Trades").font(.system(size: 17, weight: .semibold))
                    Spacer()
                    summary(list, net)
                }
                ScrollView(.horizontal) { HStack(spacing: 0) { actions(list) }.padding(.leading, -8) }
                    .scrollIndicators(.never)
            }
            .padding(.bottom, 14)
            #endif
            #if os(macOS)
            header
            Divider()
            LazyVStack(spacing: 0) {
                ForEach(list) { t in
                    row(t, list)
                    Divider().opacity(0.5)
                }
            }
            #else
            LazyVStack(spacing: 0) {
                ForEach(list) { t in
                    phoneRow(t, list)
                    Divider().opacity(0.5)
                }
            }
            #endif
            if list.isEmpty {
                Text("Keine Trades im Zeitraum. Der ATAS-Indikator legt sie automatisch an.")
                    .font(.system(size: 13)).foregroundStyle(MT.muted).padding(.vertical, 20)
            }
        }
        .card()
        .confirmationDialog("\(list.count) Trades löschen?", isPresented: $confirmAll, titleVisibility: .visible) {
            Button("\(list.count) Trades in den Papierkorb", role: .destructive) { journal.trash(list.map(\.id)) }
        } message: {
            Text("Gilt für alle Trades im aktuellen Filter. Trade, Review und Screenshots landen im Ordner „Papierkorb“ des Journals und lassen sich von dort zurückholen.")
        }
        .confirmationDialog("\(picked.count) Trades löschen?", isPresented: $confirmPicked, titleVisibility: .visible) {
            Button("\(picked.count) Trades in den Papierkorb", role: .destructive) {
                let ids = list.map(\.id).filter(picked.contains)
                journal.trash(ids)
                withAnimation(.snappy(duration: 0.2)) { picked = []; selecting = false }
            }
        } message: {
            Text("Nur die ausgewählten Trades. Trade, Review und Screenshots landen im Ordner „Papierkorb“ des Journals und lassen sich von dort zurückholen.")
        }
        .onChange(of: trades.map(\.id)) { _, ids in picked.formIntersection(ids) }
        .confirmationDialog("Trade löschen?", isPresented: Binding(get: { confirmOne != nil }, set: { if !$0 { confirmOne = nil } }), titleVisibility: .visible) {
            Button("In den Papierkorb", role: .destructive) { if let t = confirmOne { journal.trash([t.id]) }; confirmOne = nil }
        } message: {
            Text(confirmOne.map { "\($0.side) \($0.instrument) vom \(Self.dayText($0.dateNy).0) \(String($0.timeNy.prefix(5)))" } ?? "")
        }
    }

    private func summary(_ list: [JournalStore.Trade], _ net: Double) -> some View {
        Text(selecting ? "\(picked.count) von \(list.count) gewählt · " : "\(list.count) Trades · ").font(.system(size: 12.5)).foregroundStyle(MT.muted)
            + Text("\(Money.usd(net, 2)) netto").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Money.color(net))
    }

    @ViewBuilder private func actions(_ list: [JournalStore.Trade]) -> some View {
        if !list.isEmpty {
            if selecting {
                selectionBar(list)
            } else {
                pill("Auswählen", icon: "checkmark.circle", tint: MT.ink) {
                    withAnimation(.snappy(duration: 0.2)) { selecting = true; picked = [] }
                }
                .help("Trades einzeln auswählen und löschen")
                pill(list.count == journal.trades.count ? "Alle löschen" : "Alle \(list.count) löschen", icon: "trash", tint: MT.neg) {
                    confirmAll = true
                }
                .help("Alle Trades im aktuellen Filter in den Papierkorb verschieben")
            }
        }
    }

    private func pill(_ title: String, icon: String, tint: Color, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 11.5, weight: .medium)).foregroundStyle(tint)
                .padding(.horizontal, 10).frame(height: 26)
                .background(Capsule().fill(tint.opacity(0.08)))
        }
        .buttonStyle(.soft)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
        .padding(.leading, 8)
    }

    @ViewBuilder private func selectionBar(_ list: [JournalStore.Trade]) -> some View {
        let all = !list.isEmpty && list.allSatisfy { picked.contains($0.id) }
        pill(all ? "Keine" : "Alle", icon: all ? "circle" : "checkmark.circle.fill", tint: MT.ink) {
            picked = all ? [] : Set(list.map(\.id))
        }
        pill("Umkehren", icon: "arrow.left.arrow.right", tint: MT.ink) {
            picked = Set(list.map(\.id)).subtracting(picked)
        }
        .help("Ausgewählte abwählen und alle anderen auswählen")
        pill("\(picked.count) löschen", icon: "trash", tint: MT.neg, disabled: picked.isEmpty) { confirmPicked = true }
        pill("Fertig", icon: "xmark", tint: MT.muted) {
            withAnimation(.snappy(duration: 0.2)) { selecting = false; picked = [] }
        }
    }

    private func checkbox(_ on: Bool) -> some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 15)).foregroundStyle(on ? MT.ink : MT.muted.opacity(0.6))
            .frame(width: 22)
    }

    /// Klick im Auswahlmodus: einzeln umschalten, am Mac mit ⇧ den Bereich seit dem letzten Klick setzen.
    private func tap(_ t: JournalStore.Trade, _ list: [JournalStore.Trade]) {
        guard selecting else { journal.openTrade = t.id; return }
        #if os(macOS)
        if NSEvent.modifierFlags.contains(.shift), let a = anchor,
           let i = list.firstIndex(where: { $0.id == a }), let j = list.firstIndex(where: { $0.id == t.id }) {
            let on = picked.contains(a)
            for k in min(i, j)...max(i, j) { if on { picked.insert(list[k].id) } else { picked.remove(list[k].id) } }
            anchor = t.id
            return
        }
        #endif
        if picked.contains(t.id) { picked.remove(t.id) } else { picked.insert(t.id) }
        anchor = t.id
    }

    private func deleteMenu(_ t: JournalStore.Trade) -> some View {
        Button(role: .destructive) { confirmOne = t } label: { Label("In den Papierkorb", systemImage: "trash") }
    }

    private var header: some View {
        HStack(spacing: 8) {
            if selecting { Color.clear.frame(width: 22, height: 1) }
            ForEach(Self.cols) { c in
                Button {
                    if sort == c.id { asc.toggle() } else { sort = c.id; asc = false }
                } label: {
                    HStack(spacing: 3) {
                        if c.trailing { Spacer(minLength: 0) }
                        Text(c.title).lineLimit(1).fixedSize()
                        Image(systemName: sort == c.id ? (asc ? "chevron.up" : "chevron.down") : "chevron.up.chevron.down")
                            .font(.system(size: 8, weight: .semibold)).opacity(sort == c.id ? 1 : 0.4)
                        if !c.trailing { Spacer(minLength: 0) }
                    }
                    .font(.system(size: 11.5, weight: .medium)).foregroundStyle(MT.muted)
                    .frame(width: c.width).frame(maxWidth: c.width == nil ? .infinity : nil)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 8).padding(.horizontal, 8)
    }

    private func cell<V: View>(_ id: String, @ViewBuilder _ v: () -> V) -> some View {
        let c = Self.cols.first { $0.id == id }!
        return v().lineLimit(1)
            .frame(width: c.width, alignment: c.trailing ? .trailing : .leading)
            .frame(maxWidth: c.width == nil ? .infinity : nil, alignment: .leading)
    }

    private static let wd: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "EE"; f.timeZone = TimeZone(identifier: "UTC"); return f
    }()
    static func dayText(_ s: String) -> (String, String) {
        let p = s.split(separator: "-")
        let d = p.count == 3 ? "\(p[2]).\(p[1]).\(p[0])" : s
        let w = JournalStats.day(s).map { wd.string(from: $0).replacingOccurrences(of: ".", with: "") } ?? ""
        return (d, w)
    }

    private func row(_ t: JournalStore.Trade, _ list: [JournalStore.Trade]) -> some View {
        let n = journal.notes[t.id] ?? [:]
        let (d, w) = Self.dayText(t.dateNy)
        return Button { tap(t, list) } label: {
            HStack(spacing: 8) {
                if selecting { checkbox(picked.contains(t.id)) }
                cell("date") { Text(d) + Text(" \(w)").foregroundStyle(MT.muted) }
                cell("time") { Text(String(t.timeNy.prefix(5))) }
                cell("symbol") { Text(t.instrument) }
                cell("side") { Text(t.long ? "Long" : "Short").foregroundStyle(t.long ? MT.pos : MT.amber) }
                cell("qty") { Text(Fmt.num(t.qty)) }
                cell("entry") { Text(Fmt.num(t.entry, 2)) }
                cell("exit") { Text(Fmt.num(t.exit, 2)) }
                cell("points") { Text(Fmt.signed(t.points, 2)).foregroundStyle(Money.color(t.points)) }
                cell("net") { Text(Money.usd(t.netUsd, 2)).foregroundStyle(Money.color(t.netUsd)) }
                cell("r") { Text(t.r.map { Fmt.signed($0, 2) } ?? "–").foregroundStyle(t.r.map(Money.color) ?? MT.muted) }
                cell("dur") { Text(t.minutes.map { "\(Int($0.rounded())) Min" } ?? "–") }
                cell("setup") {
                    if n.str("setup").isEmpty {
                        Circle().stroke(MT.amber, lineWidth: 1.5).frame(width: 9, height: 9).help("Review offen")
                    } else {
                        Text(n.str("setup")).font(.system(size: 11.5, weight: .medium))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 6).fill(MT.lime.opacity(0.3)))
                    }
                }
                cell("grade") { Text(n.str("grade")) }
                cell("rule") {
                    switch n.str("rule") {
                    case "ja": Image(systemName: "checkmark").foregroundStyle(MT.pos)
                    case "nein": Image(systemName: "xmark").foregroundStyle(MT.neg)
                    default: Text("")
                    }
                }
            }
            .font(.system(size: 13)).monospacedDigit()
            .padding(.vertical, 9).padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverRow()
        .contextMenu { deleteMenu(t) }
    }

    private func phoneRow(_ t: JournalStore.Trade, _ list: [JournalStore.Trade]) -> some View {
        let n = journal.notes[t.id] ?? [:]
        let (d, w) = Self.dayText(t.dateNy)
        return Button { tap(t, list) } label: {
            HStack(spacing: 10) {
                if selecting { checkbox(picked.contains(t.id)) }
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(w) \(d)").font(.system(size: 12.5, weight: .medium))
                    Text("\(String(t.timeNy.prefix(5))) · \(t.instrument) · \(Fmt.num(t.qty))×").font(.system(size: 11.5)).foregroundStyle(MT.muted)
                }
                Text(t.long ? "Long" : "Short").font(.system(size: 12, weight: .semibold)).foregroundStyle(t.long ? MT.pos : MT.amber)
                Spacer()
                if n.str("setup").isEmpty {
                    Circle().stroke(MT.amber, lineWidth: 1.5).frame(width: 9, height: 9)
                } else {
                    Text(n.str("setup")).font(.system(size: 11, weight: .medium)).lineLimit(1)
                }
                Text(Money.usd(t.netUsd, 0)).font(.system(size: 13.5, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(Money.color(t.netUsd)).frame(width: 70, alignment: .trailing)
            }
            .padding(.vertical, 10).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { deleteMenu(t) }
    }
}

/// Einzelner Trade: Chart, Screenshots, Kennzahlen und Review.
struct TradeDetail: View {
    @Environment(JournalStore.self) private var journal
    var trade: JournalStore.Trade
    @State private var doc: JournalStore.Doc = [:]
    @State private var rev = 0
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            HStack(spacing: 10) {
                Button { journal.openTrade = nil } label: {
                    Label("Alle Trades", systemImage: "chevron.left").font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(MT.surface(0.7)))
                }
                .buttonStyle(.soft)
                Spacer()
                Button { confirmDelete = true } label: {
                    Image(systemName: "trash").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(MT.neg)
                        .frame(width: 30, height: 30).background(Circle().fill(MT.surface(0.7)))
                }
                .buttonStyle(.soft).help("Trade in den Papierkorb")
                navButton(-1, "chevron.up", "Neuerer Trade")
                navButton(1, "chevron.down", "Älterer Trade")
            }
            header
            #if os(macOS)
            HStack(alignment: .top, spacing: MT.gap) {
                VStack(spacing: MT.gap) { chartCard; shotsCard }.frame(maxWidth: .infinity).fixedSize(horizontal: false, vertical: true)
                reviewCard.frame(width: 440).fixedSize(horizontal: false, vertical: true)
            }
            #else
            chartCard; reviewCard; shotsCard
            #endif
        }
        .onAppear { doc = journal.notes[trade.id] ?? [:] }
        .confirmationDialog("Trade löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("In den Papierkorb", role: .destructive) {
                rev = 0
                let ids = journal.trades.map(\.id)
                let next = ids.firstIndex(of: trade.id).flatMap { i in ids.indices.contains(i + 1) ? ids[i + 1] : (i > 0 ? ids[i - 1] : nil) }
                journal.trash([trade.id])
                journal.openTrade = next
            }
        } message: {
            Text("Trade, Review und Screenshots landen im Ordner „Papierkorb“ des Journals und lassen sich von dort zurückholen.")
        }
        .task(id: rev) {
            guard rev > 0 else { return }
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            journal.saveNote(trade.id, doc)
        }
    }

    private func navButton(_ dir: Int, _ icon: String, _ help: String) -> some View {
        Button {
            guard let i = journal.trades.firstIndex(where: { $0.id == trade.id }) else { return }
            let j = i + dir
            if journal.trades.indices.contains(j) {
                if rev > 0 { journal.saveNote(trade.id, doc) }
                journal.openTrade = journal.trades[j].id
            }
        } label: {
            Image(systemName: icon).font(.system(size: 11.5, weight: .semibold))
                .frame(width: 30, height: 30).background(Circle().fill(MT.surface(0.7)))
        }
        .buttonStyle(.soft).help(help)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(trade.long ? "Long" : "Short").font(.system(size: 26, weight: .semibold)).tracking(-0.6)
                    .foregroundStyle(trade.long ? MT.pos : MT.amber)
                Text(trade.instrument).font(.system(size: 26, weight: .semibold)).tracking(-0.6)
                Text("\(Fmt.num(trade.qty))×").font(.system(size: 15, weight: .medium)).foregroundStyle(MT.muted)
                Spacer()
                let dw = TradesTable.dayText(trade.dateNy)
                Text("\(dw.1) \(dw.0) · \(String(trade.timeNy.prefix(5))) NY").font(.system(size: 13, weight: .medium)).foregroundStyle(MT.muted)
            }
            Rectangle().fill(MT.line).frame(height: 1)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 12, alignment: .topLeading)], alignment: .leading, spacing: 14) {
                fact("Netto", Money.usd(trade.netUsd, 2), Money.color(trade.netUsd), big: true)
                fact("Punkte", Fmt.signed(trade.points, 2), Money.color(trade.points), big: true)
                fact("R", trade.r.map { Fmt.signed($0, 2) } ?? "–", trade.r.map(Money.color) ?? MT.muted, big: true)
                fact("Dauer", trade.minutes.map { "\(Fmt.num($0, 1)) Min" } ?? "–", MT.ink, big: true)
                fact("Gebühren", "\(Fmt.num(abs(trade.fees), 2)) $", MT.ink, big: true)
                fact("Konto", trade.account.isEmpty ? "–" : trade.account, MT.ink, big: false)
            }
        }
        .card()
    }

    private func fact(_ t: String, _ v: String, _ c: Color, big: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t).font(.system(size: 11.5, weight: .medium)).foregroundStyle(MT.muted)
            Text(v).font(.system(size: big ? 20 : 13, weight: .semibold)).tracking(big ? -0.4 : 0).foregroundStyle(c)
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Trade-Chart")
            TradeChartView(trade: trade)
            Rectangle().fill(MT.line).frame(height: 1)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10, alignment: .topLeading)], alignment: .leading, spacing: 10) {
                metric("Einstieg", Fmt.num(trade.entry, 2))
                metric("Ausstieg", Fmt.num(trade.exit, 2))
                if let v = trade.stop { metric("Stop", Fmt.num(v, 2)) }
                if let v = trade.riskPoints { metric("Risiko", "\(Fmt.num(v, 2)) Pkt") }
                if let v = trade.mae { metric("MAE", "\(Fmt.num(v, 2)) Pkt") }
                if let v = trade.mfe { metric("MFE", "\(Fmt.num(v, 2)) Pkt") }
                if let v = trade.minSinceOpen { metric("Nach Open", "\(Fmt.num(v)) Min") }
                if !trade.session.isEmpty { metric("Session", trade.session) }
                if let v = trade.orPosition { metric("Opening Range", v) }
                if let v = trade.vwapSide { metric("VWAP", v) }
                if let v = trade.deltaAlign { metric("Delta", "\(v) Richtung") }
                if let v = trade.rangePos { metric("Tagesrange", "\(Fmt.num(v)) %") }
                if let v = trade.relVol { metric("Rel. Volumen", "\(Fmt.num(v, 2))×") }
            }
        }
        .card()
    }

    private var shotsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "Screenshots")
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Einstieg").font(.system(size: 11)).foregroundStyle(MT.muted)
                    JournalImage(url: trade.shotEntry.flatMap(journal.imageURL), height: 300)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ausstieg").font(.system(size: 11)).foregroundStyle(MT.muted)
                    JournalImage(url: trade.shotExit.flatMap(journal.imageURL), height: 300)
                }
            }
        }
        .card()
    }

    private var reviewCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                CardHeader(title: "Review")
                Text(rev > 0 ? "speichert …" : "automatisch gespeichert")
                    .font(.system(size: 11)).foregroundStyle(MT.muted)
            }
            .padding(.bottom, 6)
            section("Setup", divider: false) {
                OptionChips(options: journal.setups, selected: [doc.str("setup")], style: .setup) { o in set("setup", doc.str("setup") == o ? "" : o) }
                if !checklist.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(checklist, id: \.self) { c in
                            let on = doc.strs("checks").contains(c)
                            Button { toggleList("checks", c) } label: {
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: on ? "checkmark.square.fill" : "square")
                                        .font(.system(size: 13)).foregroundStyle(on ? MT.pos : MT.muted)
                                    Text(c).font(.system(size: 12.5)).foregroundStyle(MT.ink).multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(MT.shade(0.03)))
                    .padding(.top, 4)
                }
            }
            section("Bewertung") {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                    GridRow {
                        rowLabel("Nach Regeln")
                        Segments(options: [("ja", "Ja"), ("nein", "Nein")], selection: binding("rule"))
                    }
                    GridRow {
                        rowLabel("Note")
                        Segments(options: ["A", "B", "C", "D"].map { ($0, $0) }, selection: binding("grade"))
                    }
                }
            }
            section("Emotion") {
                OptionChips(options: journal.emotions, selected: [doc.str("emotion")], style: .emotion) { o in set("emotion", doc.str("emotion") == o ? "" : o) }
            }
            section("Fehler") {
                OptionChips(options: journal.mistakes, selected: Set(doc.strs("mistakes")), style: .mistake) { o in toggleList("mistakes", o) }
            }
            section("Notizen", divider: true) {
                JField(title: "These: Warum bin ich rein?", text: binding("thesis"), minHeight: 64)
                JField(title: "Lektion", text: binding("lesson"), minHeight: 64)
            }
        }
        .card()
    }

    private func section<C: View>(_ title: String, divider: Bool = true, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if divider { Rectangle().fill(MT.line).frame(height: 1).padding(.bottom, 4) }
            Text(title.uppercased()).font(.system(size: 10.5, weight: .semibold)).tracking(0.6).foregroundStyle(MT.muted)
            content()
        }
        .padding(.vertical, 8)
    }

    private func rowLabel(_ t: String) -> some View {
        Text(t).font(.system(size: 12.5)).foregroundStyle(MT.ink).frame(width: 90, alignment: .leading)
    }

    private var checklist: [String] { journal.checklist(for: doc.str("setup")) }
    private func set(_ k: String, _ v: Any) { doc[k] = v; rev += 1 }
    private func binding(_ k: String) -> Binding<String> { Binding(get: { doc.str(k) }, set: { set(k, $0) }) }
    private func toggleList(_ k: String, _ v: String) {
        var l = doc.strs(k)
        if let i = l.firstIndex(of: v) { l.remove(at: i) } else { l.append(v) }
        set(k, l)
    }
    private func label(_ t: String) -> some View { Text(t).font(.system(size: 11.5, weight: .medium)).foregroundStyle(MT.muted) }
    private func metric(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(t).font(.system(size: 11)).foregroundStyle(MT.muted)
            Text(v).font(.system(size: 13.5, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(MT.shade(0.03)))
    }
}

/// Auswahl-Chips im Review: einheitliche Größe, Farbe je Art.
struct OptionChips: View {
    enum Style { case setup, emotion, mistake }
    var options: [String]
    var selected: Set<String>
    var style: Style
    var toggle: (String) -> Void

    private var tint: Color {
        switch style { case .setup: MT.lime; case .emotion: MT.amber.opacity(0.28); case .mistake: MT.neg.opacity(0.16) }
    }
    private var ink: Color {
        switch style { case .setup: MT.dark; case .emotion: MT.ink; case .mistake: MT.neg }
    }

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(options, id: \.self) { o in
                let on = selected.contains(o)
                Button { withAnimation(.snappy(duration: 0.15)) { toggle(o) } } label: {
                    HStack(spacing: 5) {
                        if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)) }
                        Text(o)
                    }
                    .font(.system(size: 12, weight: on ? .semibold : .medium))
                    .padding(.horizontal, 11).frame(height: 28)
                    .background(Capsule().fill(on ? tint : MT.shade(0.04)))
                    .overlay(Capsule().stroke(on ? Color.clear : MT.shade(0.07), lineWidth: 1))
                    .foregroundStyle(on ? ink : MT.ink.opacity(0.8))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Gleich breite Segmente (z. B. Ja/Nein, A–D); erneuter Klick hebt die Auswahl auf.
struct Segments: View {
    var options: [(String, String)]
    @Binding var selection: String
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                let on = selection == options[i].0
                Button { withAnimation(.snappy(duration: 0.15)) { selection = on ? "" : options[i].0 } } label: {
                    Text(options[i].1).font(.system(size: 12.5, weight: on ? .semibold : .medium))
                        .frame(width: 42, height: 26)
                        .background(RoundedRectangle(cornerRadius: 8).fill(on ? MT.ink : .clear))
                        .foregroundStyle(on ? MT.onInk : MT.ink.opacity(0.75))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10).fill(MT.shade(0.05)))
    }
}
