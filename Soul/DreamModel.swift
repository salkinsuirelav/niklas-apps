// DreamModel.swift – „Horizont“: Vision Board + Bucket List (Daten, Kategorien, Collage-Raster)
//
// Firestore: users/<ID>/dreams/<id>
//   { kind "wish"|"photo"|"quote", title, note, category, emoji, target "2027"|"", size "s"|"w"|"t"|"l", color,
//     onBoard, photo {id,name,type,size,createdAt}, done, doneAt, order, createdAt, updatedAt }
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

    /// Größe auf dem Vision Board in Rasterfeldern
    var span: CollageSpan {
        switch size {
        case "w": CollageSpan(w: 2, h: 1)
        case "t": CollageSpan(w: 1, h: 2)
        case "l": CollageSpan(w: 2, h: 2)
        default: CollageSpan(w: 1, h: 1)
        }
    }
    static let sizes: [(String, String, String)] = [
        ("s", "Klein", "square"), ("w", "Breit", "rectangle"), ("t", "Hoch", "rectangle.portrait"), ("l", "Groß", "square.grid.2x2"),
    ]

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
nonisolated struct CollageCell: Equatable, Sendable { var x: Int; var y: Int; var w: Int; var h: Int }

nonisolated enum Collage {
    static func columns(width: CGFloat) -> Int { width < 520 ? 2 : max(3, Int(width / 210)) }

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

/// SwiftUI-Anordnung für das Vision Board. Die Spaltenzahl folgt aus der Breite (iPhone 2, Mac mehr).
nonisolated struct CollageLayout: Layout {
    var spans: [CollageSpan]
    var spacing: CGFloat = 8          // = Gap.item
    var ratio: CGFloat = 0.86          // Höhe eines Felds im Verhältnis zur Breite

    func metrics(_ width: CGFloat) -> (cells: [CollageCell], cell: CGSize, height: CGFloat) {
        let n = Collage.columns(width: width)
        let p = Collage.pack(spans, columns: n)
        let w = max(1, (width - CGFloat(n - 1) * spacing) / CGFloat(n))
        let h = (w * ratio).rounded()
        return (p.cells, CGSize(width: w, height: h), CGFloat(p.rows) * h + CGFloat(max(0, p.rows - 1)) * spacing)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 360
        return CGSize(width: width, height: metrics(width).height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let m = metrics(bounds.width)
        for (i, c) in m.cells.enumerated() where i < subviews.count {
            let size = CGSize(width: CGFloat(c.w) * m.cell.width + CGFloat(c.w - 1) * spacing,
                              height: CGFloat(c.h) * m.cell.height + CGFloat(c.h - 1) * spacing)
            let at = CGPoint(x: bounds.minX + CGFloat(c.x) * (m.cell.width + spacing), y: bounds.minY + CGFloat(c.y) * (m.cell.height + spacing))
            subviews[i].place(at: at, anchor: .topLeading, proposal: ProposedViewSize(size))
        }
    }
}
