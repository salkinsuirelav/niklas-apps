import Foundation

/// Headlines aus RSS-Feeds (letzte 48 h), gefiltert wie newsKind() der Vorlage:
/// direkt (Instrument genannt) oder Makro (Fed, Inflation, Jobs …), ohne PR-Rauschen und ohne reines Ausland.
enum News {
    struct Item {
        var title: String
        var link: String
        var source: String
        var time: Date
    }

    nonisolated static let feeds: [(String, String)] = [
        ("CNBC", "https://www.cnbc.com/id/100003114/device/rss/rss.html"),
        ("CNBC", "https://www.cnbc.com/id/20910258/device/rss/rss.html"),
        ("MarketWatch", "https://feeds.content.dowjones.io/public/rss/mw_topstories"),
        ("MarketWatch", "https://feeds.content.dowjones.io/public/rss/mw_marketpulse"),
        ("investinglive", "https://investinglive.com/feed/"),
        ("Investing.com", "https://www.investing.com/rss/news_25.rss"),
        ("Investing.com", "https://www.investing.com/rss/news_95.rss"),
        ("Yahoo Finance", "https://finance.yahoo.com/news/rssindex"),
    ]

    nonisolated static func fetchAll() async -> [Item] {
        await withTaskGroup(of: [Item].self) { group in
            for (src, url) in feeds {
                group.addTask { (try? await fetch(src, url)) ?? [] }
            }
            var all: [Item] = []
            for await list in group { all += list }
            return all
        }
    }

    nonisolated static func fetch(_ source: String, _ url: String) async throws -> [Item] {
        var req = URLRequest(url: URL(string: url)!)
        req.timeoutInterval = 15
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        let xml = String(decoding: data, as: UTF8.self)
        let cutoff = Date().addingTimeInterval(-48 * 3600)
        return xml.components(separatedBy: "<item").dropFirst().compactMap { chunk -> Item? in
            guard let title = tag("title", chunk).map(clean), !title.isEmpty,
                  let date = tag("pubDate", chunk).flatMap(parseDate), date > cutoff else { return nil }
            return Item(title: title, link: tag("link", chunk).map(clean) ?? "", source: source, time: date)
        }
    }

    nonisolated private static func tag(_ name: String, _ s: String) -> String? {
        guard let open = s.range(of: "<\(name)"), let gt = s[open.upperBound...].firstIndex(of: ">"),
              let close = s.range(of: "</\(name)>", range: gt..<s.endIndex) else { return nil }
        return String(s[s.index(after: gt)..<close.lowerBound])
    }

    nonisolated private static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "<![CDATA[", with: "").replacingOccurrences(of: "]]>", with: "")
        t = t.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (a, b) in [("&amp;", "&"), ("&#039;", "'"), ("&#39;", "'"), ("&quot;", "\""), ("&lt;", "<"), ("&gt;", ">"), ("&#8217;", "’"), ("&#8216;", "‘"), ("&#8220;", "“"), ("&#8221;", "”"), ("&nbsp;", " ")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated private static func parseDate(_ s: String) -> Date? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for fmt in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "EEE, d MMM yyyy HH:mm:ss Z", "dd MMM yyyy HH:mm:ss Z"] {
            f.dateFormat = fmt
            if let d = f.date(from: t) { return d }
        }
        return ISO8601DateFormatter().date(from: t)
    }

    // MARK: Filter (Regeln aus der Vorlage)

    static let prNoise = #"\b(announces|to attend|to present at|to participate in|private placement|webinar|conference call|declares (quarterly )?dividend|investor (day|conference)|completes (drilling|acquisition|ip survey|survey)|appoints)\b"#
    static let macroNews = #"\bfed\b|federal reserve|fomc|powell|rate (cut|hike)s?|interest rates?|inflation|\bcpi\b|\bpce\b|payrolls|jobs report|jobless|unemployment|treasury yields?|bond yields?|\bgdp\b|recession|tariffs?"#
    static let foreign = #"\b(mexico|banxico|ecb|euro ?zone|europe'?s?|german|france|french|italy|spain|uk|britain|british|bank of england|boe|japan|boj|china|chinese|pboc|india|indian|australia|rba|canada|bank of canada|brazil|turkey|swiss|snb|indonesia|korea|south africa|new zealand|rbnz|poland|sweden|norway)\b"#
    static let usRef = #"\bu\.?s\.?\b|america|fed\b|federal reserve|fomc|powell|wall street|treasur"#

    static func core(_ sym: Instrument) -> String {
        switch sym {
        case .nq: #"nasdaq|\bndx\b|wall st(reet)?\b|stock market|(us|u\.s\.) stocks|stock futures|equity futures|tech(nology)? (stocks|shares|sector|giants|rally|selloff)|big tech|megacaps?|magnificent seven|nvidia|\bapple\b|microsoft|alphabet|google|amazon|\bmeta\b|tesla|broadcom|\bamd\b|netflix|semiconductors?|chipmakers?|\bchips?\b|\bai (stocks|trade|rally|bubble|spending|jitters)"#
        case .es: #"s&p 500|s&p500|\bs&p\b|\bspx\b|wall st(reet)?\b|stock market|(us|u\.s\.) stocks|stock futures|equity futures|equities|stocks? (rally|fall|slide|rise|drop|gain|climb|tumble)|dow jones|\bdow\b|earnings season|russell 2000|\bvix\b"#
        }
    }

    private static func has(_ s: String, _ p: String) -> Bool {
        s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func relevant(_ items: [Item], for sym: Instrument) -> [Headline] {
        var seen = Set<String>()
        return items.sorted { $0.time > $1.time }.compactMap { n -> Headline? in
            let key = n.title.lowercased()
            guard !seen.contains(key), !has(n.title, prNoise) else { return nil }
            let direct = has(n.title, core(sym))
            if !direct {
                guard has(n.title, macroNews) else { return nil }
                if has(n.title, foreign) && !has(n.title, usRef) { return nil }
            }
            seen.insert(key)
            return Headline(title: n.title, source: n.source, time: n.time, link: n.link, direct: direct)
        }
        .prefix(40).map { $0 }
    }
}
