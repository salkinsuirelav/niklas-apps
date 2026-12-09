import SwiftUI

/// Rubriken der News-Seite (wie die Vorlage: MÄRKTE, MAKRO, FX …).
nonisolated enum NewsCategory: String, CaseIterable, Identifiable, Codable {
    case makro = "Makro", maerkte = "Märkte", tech = "Technologie", fx = "FX", rohstoffe = "Rohstoffe", krypto = "Krypto", politik = "Politik"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .makro: "building.columns"
        case .maerkte: "chart.line.uptrend.xyaxis"
        case .tech: "cpu"
        case .fx: "dollarsign.arrow.circlepath"
        case .rohstoffe: "drop"
        case .krypto: "bitcoinsign.circle"
        case .politik: "flag"
        }
    }
    @MainActor var color: Color {
        switch self {
        case .makro: MT.amber
        case .maerkte: MT.pos
        case .tech: Color(red: 0.42, green: 0.36, blue: 0.82)
        case .fx: Color(red: 0.16, green: 0.47, blue: 0.75)
        case .rohstoffe: Color(red: 0.72, green: 0.45, blue: 0.2)
        case .krypto: Color(red: 0.93, green: 0.55, blue: 0.13)
        case .politik: MT.neg
        }
    }
}

/// Eine Meldung der News-Seite.
nonisolated struct NewsItem: Identifiable, Codable, Hashable {
    var id: String { link.isEmpty ? title : link }
    var title: String
    var summary: String
    var link: String
    var source: String
    var author: String?
    var time: Date
    var image: String?
    var category: NewsCategory
    /// Frische, marktbewegende Meldung (Notenbank, Daten, Zölle …) der letzten 45 Minuten.
    var breaking: Bool

    var imageURL: URL? { image.flatMap(URL.init(string:)) }
}

extension News {
    static let catPatterns: [(NewsCategory, String)] = [
        (.krypto, #"bitcoin|\bcrypto|\bbtc\b|ether(eum)?\b|stablecoin|\bsolana\b|coinbase|blockchain"#),
        (.makro, #"\bfed\b|federal reserve|fomc|powell|central bank|\becb\b|lagarde|bank of (england|japan|canada)|\bboe\b|\bboj\b|\bsnb\b|\brba\b|rate (cut|hike|decision)s?|interest rates?|inflation|\bcpi\b|\bppi\b|\bpce\b|payrolls|jobs report|jobless|unemployment|labor market|\bgdp\b|recession|retail sales|\bism\b|\bpmi\b|consumer (confidence|sentiment)|treasury yields?|bond yields?|\byields?\b|deficit|economy|economic"#),
        (.politik, #"trump|white house|congress|senate|election|shutdown|tariffs?|trade (war|deal|talks)|sanctions|geopolitic|ukraine|russia|china trade|beijing|middle east|israel|iran"#),
        (.fx, #"\bdollar\b|\byen\b|\beuro\b|sterling|\bpound\b|franc|\bforex\b|currenc|\b(eur|gbp|usd|aud|nzd|cad|chf)/(usd|jpy|chf|cad|gbp)\b|\bdxy\b"#),
        (.rohstoffe, #"\boil\b|crude|brent|\bwti\b|opec|\bgold\b|silver|copper|natural gas|commodit|wheat|lithium"#),
        (.tech, #"nvidia|apple|microsoft|alphabet|google|amazon|\bmeta\b|tesla|broadcom|\bamd\b|netflix|semiconductor|chipmaker|\bchips?\b|\bai\b|artificial intelligence|openai|anthropic|software|big tech|magnificent seven"#),
        (.maerkte, #"s&p|nasdaq|\bdow\b|wall street|stocks?|shares|equit|futures|earnings|ipo\b|rally|sell-?off|index"#),
    ]
    static let breakingPattern = #"^breaking|\bbreaking\b|just in|\bflash\b|\bfed (cuts|raises|holds|leaves)|\b(cuts|raises|holds) rates?\b|rate decision|fomc statement|\bcpi\b|payrolls|jobs report|\bgdp\b|\bpce\b|tariff|powell|lagarde|\bhalted\b|plunge|surge|crash"#

    static func category(_ i: Item) -> NewsCategory {
        let text = i.title
        // Feeds mit klarer Rubrik (FX, Krypto, Rohstoffe, Notenbanken) behalten sie, außer der Titel ist eindeutig anders.
        if let h = i.hint, h != .maerkte, h != .makro { return h }
        if i.source == "Federal Reserve" || i.source == "EZB" { return .makro }
        for (c, p) in catPatterns where text.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil {
            return c
        }
        return i.hint ?? .maerkte
    }

    /// Ratgeber, Promis, Gesundheit (v. a. MarketWatch/CNBC-Topstories): kein Markt-Thema.
    static let lifestyle = #"\bI[’']m \d{2}\b|\bwe[’']re \d{2}\b|my (wife|husband|mortgage|son|daughter|mother|father|parents|boyfriend|girlfriend|sister|brother)|retire(d|ment)\b.*\?|should I\b|\bsells? .*\b(home|house|mansion|estate)\b|celebrity|\bfda\b|patients?\b|treatment|recipe|wedding|divorce|lottery"#

    /// Alle Feeds → eine Liste ohne Doppelte (gleicher Link oder Titel), neueste zuerst.
    static func feed(_ items: [Item], now: Date = Date()) -> [NewsItem] {
        var seen = Set<String>()
        return items.sorted { $0.time > $1.time }.compactMap { i -> NewsItem? in
            let key = i.title.lowercased().filter { $0.isLetter || $0.isNumber }
            guard !key.isEmpty, seen.insert(key).inserted, i.link.isEmpty || seen.insert(i.link).inserted,
                  i.title.range(of: prNoise, options: [.regularExpression, .caseInsensitive]) == nil,
                  i.title.range(of: lifestyle, options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
            let official = i.source == "Federal Reserve" || i.source == "EZB"
            let fresh = now.timeIntervalSince(i.time) < (official ? 3 * 3600 : 45 * 60)
            let hot = official || i.title.range(of: breakingPattern, options: [.regularExpression, .caseInsensitive]) != nil
            return NewsItem(title: i.title, summary: i.summary, link: i.link, source: i.source, author: i.author, time: i.time,
                            image: i.image, category: category(i), breaking: fresh && hot)
        }
        .prefix(240).map { $0 }
    }
}

// MARK: - Zentralbanken

/// Leitzinsen und nächste Sitzungen aus dem investing.com-Kalender (gleiche Quelle wie die Wirtschaftstermine):
/// letzter Zinsentscheid = aktueller Satz und Änderung, nächster Termin = nächste Sitzung mit Prognose.
enum CentralBanks {
    nonisolated struct Bank: Identifiable, Codable {
        var id: String { currency }
        var currency: String
        var name: String
        var flag: String
        var rate: Double?
        var change: Double?          // Prozentpunkte beim letzten Entscheid
        var last: Date?
        var next: Date?
        var forecast: Double?
    }

    /// (Währung, investing-Länder-ID, Name, Flagge, Name des Termins)
    nonisolated static let list: [(String, Int, String, String, String)] = [
        ("USD", 5, "Fed", "🇺🇸", "fed interest rate decision"),
        ("EUR", 72, "EZB", "🇪🇺", "deposit facility rate"),
        ("GBP", 4, "Bank of England", "🇬🇧", "boe interest rate decision"),
        ("JPY", 35, "Bank of Japan", "🇯🇵", "boj interest rate decision"),
        ("CHF", 12, "SNB", "🇨🇭", "snb interest rate decision"),
        ("CAD", 6, "Bank of Canada", "🇨🇦", "boc interest rate decision"),
        ("AUD", 25, "RBA", "🇦🇺", "rba interest rate decision"),
        ("NZD", 43, "RBNZ", "🇳🇿", "rbnz interest rate decision"),
        ("KRW", 11, "Bank of Korea", "🇰🇷", "interest rate decision"),
    ]

    /// EINE Anfrage für alle Länder, nur Rubrik Zentralbanken (investing-Filter `category[]=_centralBanks`).
    /// Früher je Land parallel mit Nachladen: das waren bis zu 50 Anfragen, danach sperrte investing auch den Kalender.
    nonisolated static func fetch(now: Date = Date()) async -> [Bank] {
        let from = now.addingTimeInterval(-120 * 86400), to = now.addingTimeInterval(120 * 86400)
        guard let rows = try? await EconCalendar.fetchRange(from: from, to: to, importance: [2, 3],
                                                             countries: list.map(\.1), extra: "&category[]=_centralBanks", maxPages: 3)
        else { return [] }
        var out: [Bank] = []
        for (cur, _, name, flag, event) in list {
            // Währung aus der Flaggen-Spalte; fehlt sie, reicht ein eindeutiger Name (Fed/BoE/…), nicht aber der allgemeine.
            let generic = event == "interest rate decision"
            let hits = rows.filter { r in
                r.name.lowercased().contains(event) && (r.currency == cur || (r.currency.isEmpty && !generic))
            }.sorted { $0.date < $1.date }
            guard !hits.isEmpty else { continue }
            let past = hits.last { !$0.actual.isEmpty && $0.date <= now }
            let next = hits.first { $0.date > now || $0.actual.isEmpty }
            let rate = past.flatMap { percent($0.actual) } ?? next.flatMap { percent($0.previous) }
            var change: Double?
            if let past, let a = percent(past.actual), let p = percent(past.previous) { change = a - p }
            out.append(Bank(currency: cur, name: name, flag: flag, rate: rate, change: change,
                            last: past?.date, next: next?.date, forecast: next.flatMap { percent($0.forecast) }))
        }
        return out.sorted { ($0.next ?? .distantFuture) < ($1.next ?? .distantFuture) }
    }

    nonisolated static func percent(_ s: String) -> Double? {
        Double(s.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
    }
}
