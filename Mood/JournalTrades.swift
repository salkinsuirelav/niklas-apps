import SwiftUI
import Charts

/// Trades als Tabelle (wie die Journal-PWA). Klick öffnet die Detailansicht zum Journalen.
struct TradesTable: View {
    @Environment(JournalStore.self) private var journal
    var trades: [JournalStore.Trade]
    @State private var sort = "date"
    @State private var asc = false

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
        Col(id: "grade", title: "Note", width: 44), Col(id: "rule", title: "Regel", width: 44),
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
            HStack(alignment: .firstTextBaseline) {
                Text("Alle Trades").font(.system(size: 17, weight: .semibold))
                Spacer()
                Text("\(list.count) Trades · ").font(.system(size: 12.5)).foregroundStyle(MT.muted)
                    + Text("\(Money.usd(net, 2)) netto").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Money.color(net))
            }
            .padding(.bottom, 14)
            #if os(macOS)
            header
            Divider()
            LazyVStack(spacing: 0) {
                ForEach(list) { t in
                    row(t)
                    Divider().opacity(0.5)
                }
            }
            #else
            LazyVStack(spacing: 0) {
                ForEach(list) { t in
                    phoneRow(t)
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
    }

    private var header: some View {
        HStack(spacing: 8) {
            ForEach(Self.cols) { c in
                Button {
                    if sort == c.id { asc.toggle() } else { sort = c.id; asc = false }
                } label: {
                    HStack(spacing: 3) {
                        if c.trailing { Spacer(minLength: 0) }
                        Text(c.title)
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

    private func row(_ t: JournalStore.Trade) -> some View {
        let n = journal.notes[t.id] ?? [:]
        let (d, w) = Self.dayText(t.dateNy)
        return Button { journal.openTrade = t.id } label: {
            HStack(spacing: 8) {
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
    }

    private func phoneRow(_ t: JournalStore.Trade) -> some View {
        let n = journal.notes[t.id] ?? [:]
        let (d, w) = Self.dayText(t.dateNy)
        return Button { journal.openTrade = t.id } label: {
            HStack(spacing: 10) {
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
    }
}

/// Einzelner Trade: Chart, Screenshots, Kennzahlen und Review.
struct TradeDetail: View {
    @Environment(JournalStore.self) private var journal
    var trade: JournalStore.Trade
    @State private var doc: JournalStore.Doc = [:]
    @State private var rev = 0

    var body: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            HStack(spacing: 10) {
                Button { journal.openTrade = nil } label: {
                    Label("Alle Trades", systemImage: "chevron.left").font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(Color.white.opacity(0.7)))
                }
                .buttonStyle(.soft)
                Spacer()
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
                .frame(width: 30, height: 30).background(Circle().fill(Color.white.opacity(0.7)))
        }
        .buttonStyle(.soft).help(help)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 22) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(trade.long ? "Long" : "Short") \(trade.instrument)").font(.system(size: 24, weight: .semibold)).tracking(-0.5)
                    .foregroundStyle(trade.long ? MT.pos : MT.amber)
                let dw = TradesTable.dayText(trade.dateNy)
                Text("\(dw.1) \(dw.0) · \(trade.timeNy) NY · Konto \(trade.account)").font(.system(size: 12)).foregroundStyle(MT.muted)
            }
            Spacer()
            Kpi(title: "Netto", value: Money.usd(trade.netUsd, 2), color: Money.color(trade.netUsd), sub: "Gebühren \(Fmt.num(abs(trade.fees), 2)) $").fixedSize()
            Kpi(title: "Punkte", value: Fmt.signed(trade.points, 2), color: Money.color(trade.points)).fixedSize()
            Kpi(title: "R", value: trade.r.map { Fmt.signed($0, 2) } ?? "–").fixedSize()
            Kpi(title: "Dauer", value: trade.minutes.map { "\(Fmt.num($0, 1)) Min" } ?? "–").fixedSize()
        }
        .card()
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                CardHeader(title: "Trade-Chart")
            }
            if trade.bars.isEmpty {
                Text("Keine Kerzen im Trade gespeichert.").font(.system(size: 12.5)).foregroundStyle(MT.muted)
            } else {
                TradeChart(trade: trade).frame(height: 300)
            }
            FlowLayout(spacing: 18) {
                metric("Einstieg", Fmt.num(trade.entry, 2))
                metric("Ausstieg", Fmt.num(trade.exit, 2))
                metric("Kontrakte", Fmt.num(trade.qty))
                if let v = trade.stop { metric("Stop", Fmt.num(v, 2)) }
                if let v = trade.riskPoints { metric("Risiko", "\(Fmt.num(v, 2)) P") }
                if let v = trade.mae { metric("MAE", Fmt.num(v, 2)) }
                if let v = trade.mfe { metric("MFE", Fmt.num(v, 2)) }
                if let v = trade.minSinceOpen { metric("Min. nach Open", Fmt.num(v)) }
                if let v = trade.vwapSide { metric("VWAP", v) }
                if let v = trade.rangePos { metric("Tagesrange", "\(Fmt.num(v)) %") }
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
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Review")
            label("Setup")
            Chips(options: journal.setups, selected: [doc.str("setup")]) { o in set("setup", doc.str("setup") == o ? "" : o) }
            if !checklist.isEmpty {
                label("Checkliste \(doc.str("setup"))")
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(checklist, id: \.self) { c in
                        let on = doc.strs("checks").contains(c)
                        Button { toggleList("checks", c) } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? MT.pos : MT.muted)
                                Text(c).font(.system(size: 13)).foregroundStyle(MT.ink).multilineTextAlignment(.leading)
                            }
                        }
                        .buttonStyle(.soft)
                    }
                }
            }
            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    label("Nach Regeln?")
                    PillMenu(options: [("ja", "Ja"), ("nein", "Nein")], selection: binding("rule")).fixedSize()
                }
                VStack(alignment: .leading, spacing: 6) {
                    label("Note")
                    PillMenu(options: ["A", "B", "C", "D"].map { ($0, $0) }, selection: binding("grade")).fixedSize()
                }
            }
            label("Emotion")
            Chips(options: journal.emotions, selected: [doc.str("emotion")], tint: MT.amber) { o in set("emotion", doc.str("emotion") == o ? "" : o) }
            label("Fehler")
            Chips(options: journal.mistakes, selected: Set(doc.strs("mistakes")), tint: MT.neg) { o in toggleList("mistakes", o) }
            JField(title: "These: Warum bin ich rein?", text: binding("thesis"), minHeight: 70)
            JField(title: "Lektion", text: binding("lesson"), minHeight: 70)
            Text(rev > 0 ? "wird gespeichert …" : "Änderungen werden automatisch gespeichert")
                .font(.system(size: 11)).foregroundStyle(MT.muted)
        }
        .card()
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
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.system(size: 11)).foregroundStyle(MT.muted)
            Text(v).font(.system(size: 13.5, weight: .medium)).monospacedDigit()
        }
    }
}

/// Kerzen aus dem Trade (vom ATAS-Indikator) mit Einstieg, Ausstieg und Stop.
struct TradeChart: View {
    var trade: JournalStore.Trade
    var body: some View {
        let bars = trade.bars
        let lo = min(bars.map(\.l).min() ?? 0, trade.stop ?? .infinity, trade.entry, trade.exit)
        let hi = max(bars.map(\.h).max() ?? 1, trade.stop ?? -.infinity, trade.entry, trade.exit)
        let pad = max((hi - lo) * 0.05, 1)
        Chart {
            ForEach(bars) { b in
                RuleMark(x: .value("i", b.id), yStart: .value("L", b.l), yEnd: .value("H", b.h))
                    .foregroundStyle(b.c >= b.o ? MT.pos : MT.neg).lineStyle(StrokeStyle(lineWidth: 1))
                RectangleMark(x: .value("i", b.id), yStart: .value("O", min(b.o, b.c)), yEnd: .value("C", max(b.o, b.c) + 0.01), width: .ratio(0.7))
                    .foregroundStyle(b.c >= b.o ? MT.pos : MT.neg)
            }
            RuleMark(y: .value("Einstieg", trade.entry)).foregroundStyle(MT.ink).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .annotation(position: .top, alignment: .leading) { Text("Einstieg \(Fmt.num(trade.entry, 2))").font(.system(size: 10, weight: .medium)) }
            RuleMark(y: .value("Ausstieg", trade.exit)).foregroundStyle(Money.color(trade.netUsd)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .annotation(position: .bottom, alignment: .leading) {
                    Text("Ausstieg \(Fmt.num(trade.exit, 2))").font(.system(size: 10, weight: .medium)).foregroundStyle(Money.color(trade.netUsd))
                }
            if let s = trade.stop {
                RuleMark(y: .value("Stop", s)).foregroundStyle(MT.neg.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    .annotation(position: .top, alignment: .trailing) { Text("Stop \(Fmt.num(s, 2))").font(.system(size: 10)).foregroundStyle(MT.neg) }
            }
        }
        .chartYScale(domain: (lo - pad)...(hi + pad))
        .chartXAxis(.hidden)
        .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine().foregroundStyle(MT.line); AxisValueLabel() } }
    }
}
