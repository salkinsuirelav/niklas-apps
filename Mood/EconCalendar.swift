import Foundation

/// Wirtschaftskalender von investing.com (nur USA, alle Wichtigkeiten; gefiltert wird in der App).
/// Gleiche Abfrage wie in der Vorlage-App: POST an getCalendarFilteredData, Antwort = JSON {"data": "<tr …>"}.
enum EconCalendar {
    nonisolated struct Row: Codable {
        var date: Date
        var name: String
        var bulls: Int
        var actual: String
        var forecast: String
        var previous: String
        var color: Int      // investing färbt „Ist“: +1 grün (besser), −1 rot (schlechter), 0 neutral
        var currency = ""   // USD, EUR … (Spalte mit Flagge)
    }

    enum Failure: Error { case http(Int), noData }

    /// investing.com liefert pro Anfrage nur eine begrenzte Zahl Zeilen. Mit allen Wichtigkeiten über drei Wochen
    /// wurde die Liste abgeschnitten (z. B. fehlte die Fed-Zinsentscheidung). Deshalb:
    /// ★★/★★★ über den ganzen Zeitraum, ★ nur für diese und nächste Woche, jeweils mit Nachladen weiterer Seiten.
    nonisolated static func fetch(now: Date = Date()) async throws -> [Row] {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        let from = cal.date(byAdding: .day, value: -16, to: now) ?? now
        let weekStart = cal.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        let to = cal.date(byAdding: .day, value: 13, to: weekStart) ?? now     // Sonntag nächster Woche
        let main = try await fetchRange(from: from, to: to, importance: [2, 3])
        let low = (try? await fetchRange(from: weekStart, to: to, importance: [1])) ?? []
        var seen = Set<String>()
        return (main + low).filter { seen.insert("\($0.date.timeIntervalSince1970)|\($0.name)").inserted }
            .sorted { $0.date < $1.date }
    }

    nonisolated static func fetchRange(from: Date, to: Date, importance: [Int], countries: [Int] = [5],
                                       extra: String = "", maxPages: Int = 6) async throws -> [Row] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let imp = importance.map { "&importance[]=\($0)" }.joined()
        let ctry = countries.map { "&country[]=\($0)" }.joined()
        var rows: [Row] = []
        var lastScope: String?
        for page in 0..<maxPages {
            var body = "dateFrom=\(f.string(from: from))&dateTo=\(f.string(from: to))&timeZone=58&timeFilter=timeOnly&currentTab=custom&limit_from=\(page)\(ctry)\(imp)\(extra)"
            if let lastScope { body += "&last_time_scope=\(lastScope)" }

            var req = URLRequest(url: URL(string: "https://www.investing.com/economic-calendar/Service/getCalendarFilteredData")!)
            req.httpMethod = "POST"
            req.httpBody = body.data(using: .utf8)
            req.timeoutInterval = 25
            req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
            req.setValue("*/*", forHTTPHeaderField: "Accept")
            req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
            req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
            req.setValue("https://www.investing.com/economic-calendar/", forHTTPHeaderField: "Referer")
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
                if page == 0 { throw Failure.http(http.statusCode) } else { break }
            }
            guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any], let html = obj["data"] as? String else {
                if page == 0 { throw Failure.noData } else { break }
            }
            let part = parse(html)
            let before = rows.count
            var seen = Set(rows.map { "\($0.date.timeIntervalSince1970)|\($0.name)" })
            rows += part.filter { seen.insert("\($0.date.timeIntervalSince1970)|\($0.name)").inserted }
            // Weitere Seite nur, wenn investing das anbietet und wirklich Neues kam.
            let more = (obj["bind_scroll_handler"] as? Bool) ?? ((obj["bind_scroll_handler"] as? Int) == 1)
            if let scope = obj["last_time_scope"] { lastScope = "\(scope)" }
            if !more || rows.count == before { break }
        }
        return rows
    }

    /// Zerlegt die HTML-Zeilen. Ohne DOM: jede Zeile einzeln per Regex.
    nonisolated static func parse(_ html: String) -> [Row] {
        let berlin = TimeZone(identifier: "Europe/Berlin") ?? .current
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = berlin                       // investing liefert bei timeZone=58 Frankfurter Zeit
        df.dateFormat = "yyyy/MM/dd HH:mm:ss"

        return html.components(separatedBy: "<tr").compactMap { chunk -> Row? in
            guard chunk.contains("js-event-item"),
                  let dt = first(#"data-event-datetime="([^"]+)""#, in: chunk),
                  let date = df.date(from: dt) else { return nil }
            let bulls = Int(first(#"data-img_key="bull(\d)""#, in: chunk) ?? "1") ?? 1
            let name = clean(first(#"<td[^>]*class="[^"]*\bevent\b[^"]*"[^>]*>([\s\S]*?)</td>"#, in: chunk) ?? "")
            let actCls = first(#"<td[^>]*class="([^"]*\bact\b[^"]*)""#, in: chunk) ?? ""
            let actual = clean(first(#"<td[^>]*class="[^"]*\bact\b[^"]*"[^>]*>([\s\S]*?)</td>"#, in: chunk) ?? "")
            let fore = clean(first(#"<td[^>]*class="[^"]*\bfore\b[^"]*"[^>]*>([\s\S]*?)</td>"#, in: chunk) ?? "")
            let prev = clean(first(#"<td[^>]*class="[^"]*\bprev\b[^"]*"[^>]*>([\s\S]*?)</td>"#, in: chunk) ?? "")
            let color = actCls.contains("greenFont") ? 1 : actCls.contains("redFont") ? -1 : 0
            let cur = first(#"flagCur[^>]*>[\s\S]*?</span>\s*(?:&nbsp;)?\s*([A-Z]{3})"#, in: chunk) ?? ""
            return Row(date: date, name: name, bulls: bulls, actual: actual, forecast: fore, previous: prev, color: color, currency: cur)
        }
    }

    nonisolated private static func first(_ pattern: String, in s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }

    nonisolated private static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (a, b) in [("&nbsp;", " "), ("&amp;", "&"), ("&#039;", "'"), ("&quot;", "\""), ("&lt;", "<"), ("&gt;", ">")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }
}
