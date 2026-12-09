import Foundation

/// Nachrichten aus frei zugänglichen RSS-Feeds (letzte 48 h).
/// Für die Headlines-Karte gefiltert wie newsKind() der Vorlage: direkt (Instrument genannt) oder Makro
/// (Fed, Inflation, Jobs …), ohne PR-Rauschen und ohne reines Ausland. Die News-Seite zeigt alles, sortiert nach Rubrik.
enum News {
    struct Item {
        var title: String
        var link: String
        var source: String
        var time: Date
        var summary = ""
        var image: String?
        var author: String?
        var hint: NewsCategory?
    }

    /// Quellen (Dezember 2026 geprüft, alle ohne Anmeldung). Bilder liefern MarketWatch, Yahoo, BBC, CoinDesk
    /// (media:content/thumbnail), FXStreet und Investing.com (enclosure); CNBC und investinglive nur Text.
    nonisolated static let feeds: [(String, String, NewsCategory?)] = [
        ("CNBC", "https://www.cnbc.com/id/100003114/device/rss/rss.html", nil),
        ("CNBC", "https://www.cnbc.com/id/20910258/device/rss/rss.html", .makro),
        ("CNBC", "https://www.cnbc.com/id/19854910/device/rss/rss.html", .tech),
        ("MarketWatch", "https://feeds.content.dowjones.io/public/rss/mw_topstories", nil),
        ("MarketWatch", "https://feeds.content.dowjones.io/public/rss/mw_marketpulse", .maerkte),
        ("investinglive", "https://investinglive.com/feed/", nil),
        ("Investing.com", "https://www.investing.com/rss/news_25.rss", .maerkte),
        ("Investing.com", "https://www.investing.com/rss/news_95.rss", .makro),
        ("Investing.com", "https://www.investing.com/rss/news_1.rss", .fx),
        ("Investing.com", "https://www.investing.com/rss/news_11.rss", .rohstoffe),
        ("Yahoo Finance", "https://finance.yahoo.com/news/rssindex", nil),
        ("FXStreet", "https://www.fxstreet.com/rss/news", .fx),
        ("BBC", "https://feeds.bbci.co.uk/news/business/rss.xml", nil),
        ("CoinDesk", "https://www.coindesk.com/arc/outboundfeeds/rss/", .krypto),
        ("Federal Reserve", "https://www.federalreserve.gov/feeds/press_monetary.xml", .makro),
        ("EZB", "https://www.ecb.europa.eu/rss/press.html", .makro),
    ]

    nonisolated static func fetchAll() async -> [Item] {
        await withTaskGroup(of: [Item].self) { group in
            for (src, url, hint) in feeds {
                group.addTask { ((try? await fetch(src, url)) ?? []).map { var i = $0; i.hint = hint; return i } }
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
            let raw = tag("description", chunk) ?? ""
            var summary = clean(raw)
            if summary.count > 260 { summary = String(summary.prefix(257)) + " …" }
            let author = (tag("dc:creator", chunk) ?? tag("author", chunk)).map(clean).flatMap { $0.isEmpty ? nil : $0 }
            return Item(title: title, link: tag("link", chunk).map(clean) ?? "", source: source, time: date,
                        summary: summary == title ? "" : summary, image: image(in: chunk, description: raw), author: author)
        }
    }

    /// Bild eines Eintrags: media:content/thumbnail, enclosure oder das erste <img> der Beschreibung.
    nonisolated private static func image(in chunk: String, description: String) -> String? {
        let patterns = [#"<media:(?:content|thumbnail)[^>]*\burl=["']([^"']+)["']"#,
                        #"<enclosure[^>]*\burl=["']([^"']+\.(?:jpe?g|png|webp|gif)[^"']*)["']"#,
                        #"<enclosure[^>]*type=["']image[^>]*\burl=["']([^"']+)["']"#]
        for p in patterns {
            if let u = first(p, in: chunk) { return decode(u) }
        }
        let html = description.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
        return first(#"<img[^>]*\bsrc=["']([^"']+)["']"#, in: html).map(decode)
    }

    nonisolated private static func decode(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespaces)
    }

    nonisolated static func first(_ pattern: String, in s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }

    /// Vorschaubild eines Artikels (og:image), für Top-Meldungen ohne Bild im Feed.
    nonisolated static func ogImage(_ link: String) async -> String? {
        guard let url = URL(string: link) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return nil }
        let html = String(decoding: data.prefix(400_000), as: UTF8.self)
        let u = first(#"<meta[^>]+(?:property|name)=["'](?:og:image|twitter:image)["'][^>]*content=["']([^"']+)["']"#, in: html)
            ?? first(#"<meta[^>]+content=["']([^"']+)["'][^>]*(?:property|name)=["'](?:og:image|twitter:image)["']"#, in: html)
        return u.map(decode)
    }

    nonisolated private static func tag(_ name: String, _ s: String) -> String? {
        guard let open = s.range(of: "<\(name)"), let gt = s[open.upperBound...].firstIndex(of: ">"),
              let close = s.range(of: "</\(name)>", range: gt..<s.endIndex) else { return nil }
        return String(s[s.index(after: gt)..<close.lowerBound])
    }

    nonisolated private static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "<![CDATA[", with: "").replacingOccurrences(of: "]]>", with: "")
        t = t.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
        t = t.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        // Zweimal, weil manche Feeds doppelt maskieren („&amp;#x2019;“).
        t = entities(entities(t))
        t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// HTML-Entities: benannte und numerische (&#8217; &#x2019;).
    nonisolated private static func entities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var t = s
        for (a, b) in [("&amp;", "&"), ("&quot;", "\""), ("&apos;", "'"), ("&rsquo;", "’"), ("&lsquo;", "‘"), ("&ldquo;", "“"), ("&rdquo;", "”"),
                       ("&mdash;", "—"), ("&ndash;", "–"), ("&hellip;", "…"), ("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        guard let re = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);", options: [.caseInsensitive]) else { return t }
        let ns = t as NSString
        var out = "", last = 0
        for m in re.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let hex = ns.substring(with: m.range(at: 1)).lowercased() == "x"
            let num = ns.substring(with: m.range(at: 2))
            if let v = UInt32(num, radix: hex ? 16 : 10), let u = Unicode.Scalar(v) {
                out += String(Character(u))
            } else {
                out += ns.substring(with: m.range)
            }
            last = m.range.location + m.range.length
        }
        return out + ns.substring(from: last)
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
