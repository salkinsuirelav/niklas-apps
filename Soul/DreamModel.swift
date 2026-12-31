// DreamModel.swift – „Horizont“: Vision Board + Bucket List (Daten, Kategorien, Collage-Raster)
//
// Firestore: users/<ID>/dreams/<id>
//   { kind "wish"|"photo"|"quote", title, note, category, emoji, target "2027"|"", size "s"|"w"|"t"|"l", color,
//     onBoard, grid { wide {x,y,w,h}, phone {x,y,w,h} } (eigene Anordnung), photo {id,name,type,size,createdAt}, done, doneAt, order, createdAt, updatedAt }
//   wish  = Eintrag der Bucket List (mit onBoard zusätzlich auf dem Vision Board)
//   photo = Bild auf dem Vision Board, quote = Satz auf dem Vision Board
// Die Bilddatei liegt wie bei den Anhängen in iCloud (Attachments.swift), hier steht nur der Verweis.
// Der Name des Tabs steht nur in AppSection.title (RootView.swift), im Code heißt alles „Dream“.

import SwiftUI

nonisolated struct Dream: Identifiable, Sendable, Equatable {
    var id: String = ""
    var kind: String = "wish"
    var title: String = ""
    var note: String = ""
    var category: String = DreamCategory.travel.rawValue
    var emoji: String = ""
    var target: String = ""
    var size: String = "s"
    var grid: [String: CollageCell] = [:]     // Platz auf dem Board je Raster ("wide" Mac/iPad, "phone" iPhone)
    var colorIndex: Int = 0
    var onBoard: Bool = false
    var photo: Attachment? = nil
    var done: Bool = false
    var doneAt: Double? = nil
    var order: Double = 0
    var createdAt: Double = 0

    init(kind: String) { self.kind = kind }

    init(id: String, data d: [String: Any]) {
        self.id = id
        kind = d["kind"] as? String ?? "wish"
        title = d["title"] as? String ?? ""
        note = d["note"] as? String ?? ""
        category = d["category"] as? String ?? DreamCategory.travel.rawValue
        emoji = d["emoji"] as? String ?? ""
        target = d["target"] as? String ?? ""
        size = d["size"] as? String ?? "s"
        for (key, value) in d["grid"] as? [String: [String: Any]] ?? [:] { grid[key] = CollageCell(value) }
        colorIndex = (d["color"] as? NSNumber)?.intValue ?? 0
        onBoard = d["onBoard"] as? Bool ?? false
        photo = (d["photo"] as? [String: Any]).flatMap { Attachment($0) }
        done = d["done"] as? Bool ?? false
        doneAt = (d["doneAt"] as? NSNumber)?.doubleValue
        order = (d["order"] as? NSNumber)?.doubleValue ?? 0
        createdAt = (d["createdAt"] as? NSNumber)?.doubleValue ?? 0
    }

    var isWish: Bool { kind == "wish" }
    var isQuote: Bool { kind == "quote" }
    var isOnBoard: Bool { !isWish || onBoard }
    var cat: DreamCategory { DreamCategory(rawValue: category) ?? .travel }

    /// Startgröße auf dem Vision Board (bis Niklas selbst anordnet)
    var span: CollageSpan {
        switch size {
        case "w": CollageSpan(w: 2, h: 1)
        case "t": CollageSpan(w: 1, h: 2)
        case "l": CollageSpan(w: 2, h: 2)
        default: CollageSpan(w: 1, h: 1)
        }
    }
    /// Passende Größe zum Seitenverhältnis eines Fotos
    static func size(forAspect a: CGFloat) -> String { a > 1.25 ? "w" : (a < 0.85 ? "t" : "s") }

    /// Jahr, für das gerade geplant wird: im Dezember schon das nächste
    static func planningYear(_ today: String) -> Int {
        guard let p = DateText.parts(today) else { return 2027 }
        return p.m == 12 ? p.y + 1 : p.y
    }

    /// "März 2027" – wann der Wunsch erlebt wurde
    var doneText: String {
        guard let ms = doneAt, let p = DateText.parts(DateText.string(from: Date(timeIntervalSince1970: ms / 1000))) else { return "" }
        let names = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"]
        return "\(names[p.m - 1]) \(p.y)"
    }
}

/// Kategorien der Bucket List: Farbe + Symbol geben jedem Poster sein Gesicht
nonisolated enum DreamCategory: String, CaseIterable, Identifiable, Sendable {
    case travel, adventure, skill, body, people, build
    var id: String { rawValue }

    var label: String {
        switch self {
        case .travel: "Reisen"
        case .adventure: "Abenteuer"
        case .skill: "Können"
        case .body: "Körper"
        case .people: "Menschen"
        case .build: "Aufbauen"
        }
    }
    var symbol: String {
        switch self {
        case .travel: "airplane"
        case .adventure: "mountain.2.fill"
        case .skill: "graduationcap.fill"
        case .body: "figure.run"
        case .people: "heart.fill"
        case .build: "hammer.fill"
        }
    }
    /// Himmel oben, Himmel unten, Hügel (vorne)
    var palette: (String, String, String) {
        switch self {
        case .travel: ("#0090ff", "#8fd3f4", "#0b5fa5")
        case .adventure: ("#f76b15", "#fbd38d", "#a83f0a")
        case .skill: ("#6e56cf", "#c9b8f5", "#43308f")
        case .body: ("#12a594", "#b5e8c4", "#0b665c")
        case .people: ("#d6409f", "#f7c6d9", "#8c2466")
        case .build: ("#e2a336", "#fbe3ae", "#94620f")
        }
    }
    var color: Color { Color(hex: palette.0) }
}

/// Farbverläufe für Sätze auf dem Vision Board (aus dem Glas-Hintergrund der App)
nonisolated enum DreamGradient {
    static let all: [(String, String)] = [
        ("#0090ff", "#6e56cf"), ("#f76b15", "#d6409f"), ("#12a594", "#0090ff"),
        ("#6e56cf", "#d6409f"), ("#e2a336", "#f76b15"), ("#2b2b33", "#4b4b5c"),
    ]
    static func colors(_ i: Int) -> [Color] {
        let g = all[((i % all.count) + all.count) % all.count]
        return [Color(hex: g.0), Color(hex: g.1)]
    }
}

/// Vorschläge für die leere Bucket List
nonisolated enum DreamIdeas {
    static let all: [(String, DreamCategory)] = [
        ("Nordlichter sehen", .travel), ("Sonnenaufgang auf einem Gipfel", .adventure), ("Tauchen lernen", .skill),
        ("Einen Halbmarathon laufen", .body), ("Roadtrip mit Freunden", .people), ("Etwas Eigenes aufbauen", .build),
    ]
    static func dream(_ i: Int) -> Dream {
        var d = Dream(kind: "wish")
        d.title = all[i].0
        d.category = all[i].1.rawValue
        return d
    }
}

// MARK: - Collage-Raster (bündig, ohne Lücken)

nonisolated struct CollageSpan: Equatable, Sendable { var w: Int; var h: Int }
nonisolated struct CollageCell: Equatable, Sendable {
    var x: Int, y: Int, w: Int, h: Int
    var dict: [String: Any] { ["x": x, "y": y, "w": w, "h": h] }

    init(x: Int, y: Int, w: Int, h: Int) { self.x = x; self.y = y; self.w = w; self.h = h }
    init?(_ d: [String: Any]) {
        guard let x = (d["x"] as? NSNumber)?.intValue, let y = (d["y"] as? NSNumber)?.intValue,
              let w = (d["w"] as? NSNumber)?.intValue, let h = (d["h"] as? NSNumber)?.intValue else { return nil }
        self.init(x: x, y: y, w: w, h: h)
    }
}

nonisolated enum Collage {
    /// Kacheln der Reihe nach in den ersten freien Platz setzen, danach Löcher schließen:
    /// zuerst wächst die letzte Kachel (das „+“), dann die Nachbarn. So sind alle Kanten bündig.
    /// Bleibt trotzdem ein Loch (selten), wird eine Kachel daneben etwas kleiner – so geht es immer auf.
    static func pack(_ spans: [CollageSpan], columns n: Int) -> (cells: [CollageCell], rows: Int) {
        let one = CollageSpan(w: 1, h: 1)
        var sp = spans
        while true {
            let first = place(sp, columns: n)
            if first.around.isEmpty { return (first.cells, first.rows) }
            var candidates = first.around.sorted(by: >).filter { sp[$0] != one }
            if candidates.isEmpty { candidates = sp.indices.reversed().filter { sp[$0] != one } }
            guard let next = candidates.first else { return (first.cells, first.rows) }
            for i in candidates {
                for smaller in [CollageSpan(w: sp[i].w, h: 1), CollageSpan(w: 1, h: sp[i].h), one] where smaller != sp[i] {
                    var test = sp
                    test[i] = smaller
                    let result = place(test, columns: n)
                    if result.around.isEmpty { return (result.cells, result.rows) }
                }
            }
            sp[next] = one
        }
    }

    /// Ein Durchgang. `around` = Kacheln neben dem ersten übrigen Loch (leer = alles bündig)
    private static func place(_ spans: [CollageSpan], columns n: Int) -> (cells: [CollageCell], rows: Int, around: [Int]) {
        var grid: [[Int]] = []
        var cells: [CollageCell] = []
        func isFree(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> Bool {
            for yy in y..<(y + h) where yy < grid.count {
                for xx in x..<(x + w) where grid[yy][xx] != -1 { return false }
            }
            return true
        }
        func fill(_ c: CollageCell, _ i: Int) {
            while grid.count < c.y + c.h { grid.append(Array(repeating: -1, count: n)) }
            for yy in c.y..<(c.y + c.h) { for xx in c.x..<(c.x + c.w) { grid[yy][xx] = i } }
        }
        for (i, s) in spans.enumerated() {
            let w = min(max(1, s.w), n), h = max(1, s.h)
            var y = 0
            search: while true {
                for x in 0...(n - w) where isFree(x, y, w, h) {
                    let c = CollageCell(x: x, y: y, w: w, h: h)
                    cells.append(c)
                    fill(c, i)
                    break search
                }
                y += 1
            }
        }
        let rows = grid.count
        var changed = true
        while changed {
            changed = false
            for i in cells.indices.reversed() {
                var c = cells[i]
                while c.x + c.w < n, isFree(c.x + c.w, c.y, 1, c.h) { c.w += 1; fill(c, i); changed = true }
                while c.x > 0, isFree(c.x - 1, c.y, 1, c.h) { c.x -= 1; c.w += 1; fill(c, i); changed = true }
                while c.y + c.h < rows, isFree(c.x, c.y + c.h, c.w, 1) { c.h += 1; fill(c, i); changed = true }
                cells[i] = c
            }
        }
        for y in 0..<rows {
            for x in 0..<n where grid[y][x] == -1 {
                var around = Set<Int>()
                for (xx, yy) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where xx >= 0 && xx < n && yy >= 0 && yy < rows {
                    if grid[yy][xx] >= 0 { around.insert(grid[yy][xx]) }
                }
                return (cells, rows, Array(around))
            }
        }
        return (cells, rows, [])
    }
}

// MARK: - Eigene Anordnung (Modus „Anordnen“)

/// Das Board hat ein feines Raster: 8 Spalten am Mac/iPad, 4 am iPhone. Jedes Raster merkt sich seine eigene Anordnung.
nonisolated enum BoardGrid {
    static let maxHeight = 8
    static func columns(_ key: String) -> Int { key == "wide" ? 8 : 4 }

    /// Fertige Plätze für alle Kacheln. Noch nie angeordnet → lückenlose Collage.
    /// Sonst gelten die gespeicherten Plätze, neue Bilder kommen in die erste freie Lücke.
    static func cells(_ items: [Dream], key: String) -> [String: CollageCell] {
        let n = columns(key)
        var out: [String: CollageCell] = [:]
        guard items.contains(where: { $0.grid[key] != nil }) else {
            for (d, c) in zip(items, collage(items, n)) { out[d.id] = c }
            return out
        }
        for d in items { if let c = d.grid[key] { out[d.id] = clamp(c, n) } }
        out = settle(out, first: nil)
        for d in items where out[d.id] == nil {
            var c = CollageCell(x: 0, y: 0, w: d.span.w * 2, h: d.span.h * 2)
            while hits(c, out.values) {
                c.x += 1
                if c.x + c.w > n { c.x = 0; c.y += 1 }
            }
            out[d.id] = c
        }
        return settle(out, first: nil)
    }

    /// Platz für die „+“-Kachel: nur solange die Collage automatisch ist, sie füllt dort den Rest der letzten Zeile
    static func addCell(_ items: [Dream], key: String) -> CollageCell? {
        items.contains { $0.grid[key] != nil } ? nil : collage(items, columns(key)).last
    }
    /// Automatische Collage in ganzen Doppelfeldern, die letzte Zelle ist das „+“
    private static func collage(_ items: [Dream], _ n: Int) -> [CollageCell] {
        Collage.pack(items.map(\.span) + [CollageSpan(w: 1, h: 1)], columns: n / 2).cells
            .map { CollageCell(x: $0.x * 2, y: $0.y * 2, w: $0.w * 2, h: $0.h * 2) }
    }

    /// Lücken schließen: Reihenfolge und Größen bleiben so weit wie möglich, Kacheln neben Lücken wachsen
    static func filled(_ cells: [String: CollageCell], columns n: Int) -> [String: CollageCell] {
        let order = cells.sorted { ($0.value.y, $0.value.x, $0.key) < ($1.value.y, $1.value.x, $1.key) }
        let packed = Collage.pack(order.map { CollageSpan(w: $0.value.w, h: $0.value.h) }, columns: n).cells
        var out: [String: CollageCell] = [:]
        for (o, c) in zip(order, packed) { out[o.key] = c }
        return out
    }

    /// Kachel `id` an einen neuen Platz (oder auf eine neue Größe) setzen. Gleich große tauschen, andere weichen nach unten aus.
    static func put(_ id: String, at target: CollageCell, in base: [String: CollageCell], columns n: Int) -> [String: CollageCell] {
        guard let old = base[id] else { return base }
        let t = clamp(target, n)
        var next = base
        next[id] = t
        let under = base.filter { $0.key != id && overlap($0.value, t) }
        if under.count == 1, let other = under.first, other.value.w == t.w, other.value.h == t.h, old.w == t.w, old.h == t.h {
            next[other.key] = old
            next[id] = other.value
        }
        return settle(next, first: id)
    }

    /// Überschneidungen auflösen (nach unten schieben), dann alles nach oben aufrücken. `first` behält seinen Platz.
    static func settle(_ cells: [String: CollageCell], first: String?) -> [String: CollageCell] {
        func sorted(_ c: [String: CollageCell]) -> [(key: String, value: CollageCell)] {
            c.sorted { a, b in
                if (a.key == first) != (b.key == first) && a.value.y == b.value.y { return a.key == first }
                return (a.value.y, a.value.x, a.key) < (b.value.y, b.value.x, b.key)
            }
        }
        var placed: [String: CollageCell] = [:]
        if let first { placed[first] = cells[first] }
        for (id, cell) in sorted(cells) where id != first {
            var c = cell
            while hits(c, placed.values) { c.y += 1 }
            placed[id] = c
        }
        var up: [String: CollageCell] = [:]
        for (id, cell) in sorted(placed) {
            var c = cell
            while c.y > 0 {
                var above = c
                above.y -= 1
                if hits(above, up.values) { break }
                c = above
            }
            up[id] = c
        }
        return up
    }

    static func clamp(_ c: CollageCell, _ n: Int) -> CollageCell {
        let w = min(max(1, c.w), n), h = min(max(1, c.h), maxHeight)
        return CollageCell(x: min(max(0, c.x), n - w), y: max(0, c.y), w: w, h: h)
    }
    static func overlap(_ a: CollageCell, _ b: CollageCell) -> Bool {
        a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h
    }
    static func hits(_ c: CollageCell, _ others: Dictionary<String, CollageCell>.Values) -> Bool {
        others.contains { overlap(c, $0) }
    }
}

/// Setzt jede Kachel auf ihre Rasterfelder
nonisolated struct BoardLayout: Layout {
    var cells: [CollageCell]
    var columns: Int
    static let spacing: CGFloat = 8          // = Gap.item
    static let ratio: CGFloat = 0.86         // Höhe eines Felds im Verhältnis zur Breite

    static func cellSize(width: CGFloat, columns n: Int) -> CGSize {
        let w = max(1, (width - CGFloat(n - 1) * spacing) / CGFloat(n))
        return CGSize(width: w, height: (w * ratio).rounded())
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 360
        let rows = cells.map { $0.y + $0.h }.max() ?? 0
        let h = Self.cellSize(width: width, columns: columns).height
        return CGSize(width: width, height: CGFloat(rows) * h + CGFloat(max(0, rows - 1)) * Self.spacing)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let s = Self.cellSize(width: bounds.width, columns: columns), gap = Self.spacing
        for (i, c) in cells.enumerated() where i < subviews.count {
            let size = CGSize(width: CGFloat(c.w) * s.width + CGFloat(c.w - 1) * gap, height: CGFloat(c.h) * s.height + CGFloat(c.h - 1) * gap)
            let at = CGPoint(x: bounds.minX + CGFloat(c.x) * (s.width + gap), y: bounds.minY + CGFloat(c.y) * (s.height + gap))
            subviews[i].place(at: at, anchor: .topLeading, proposal: ProposedViewSize(size))
        }
    }
}
