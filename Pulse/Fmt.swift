// Fmt.swift – Datum, Zahlen und Texte (wie die Helfer oben in gym/app.js)
//
// Datum ist überall ein Text 'YYYY-MM-DD' (wie in Firestore). Gerechnet wird mit Calendar,
// Formatter werden EINMAL angelegt (pro Aufruf neu anlegen macht Listen spürbar langsam).

import Foundation

enum Clock {
    /// Jetzt in Millisekunden (wie Date.now() in JavaScript)
    static func now() -> Double { (Date().timeIntervalSince1970 * 1000).rounded() }
}

enum Day {
    static let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.locale = Locale(identifier: "de_DE"); return c }()

    static func key(_ d: Date) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1)
    }
    static func today() -> String { key(Date()) }
    static func date(_ s: String) -> Date {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return Date() }
        return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 0)) ?? Date()
    }
    static func add(_ s: String, _ n: Int) -> String { key(cal.date(byAdding: .day, value: n, to: date(s)) ?? Date()) }
    /// 0 = Montag … 6 = Sonntag
    static func weekday(_ s: String) -> Int { (cal.component(.weekday, from: date(s)) + 5) % 7 }
    static func monday(_ s: String) -> String { add(s, -weekday(s)) }
    static func ms(_ s: String) -> Double { date(s).timeIntervalSince1970 * 1000 }
    static func dayNum(_ s: String) -> Int { Int(s.suffix(2)) ?? 1 }

    static let wd = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
    static let wdLong = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
    private static let months = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"]
    private static let monthsShort = ["Jan", "Feb", "März", "Apr", "Mai", "Juni", "Juli", "Aug", "Sept", "Okt", "Nov", "Dez"]

    /// Heute / Gestern / Morgen / „Di, 3. Dez“
    static func label(_ s: String) -> String {
        let t = today()
        if s == t { return "Heute" }
        if s == add(t, -1) { return "Gestern" }
        if s == add(t, 1) { return "Morgen" }
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return s }
        return "\(wd[weekday(s)]), \(p[2]). \(monthsShort[p[1] - 1])"
    }
    /// „3.12.“
    static func short(_ s: String) -> String {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return s }
        return "\(p[2]).\(p[1])."
    }
    /// 'YYYY-MM' → „Dezember 2026“
    static func monthLabel(_ ym: String) -> String {
        let p = ym.split(separator: "-").compactMap { Int($0) }
        guard p.count >= 2 else { return ym }
        return "\(months[p[1] - 1]) \(p[0])"
    }
    static func addMonth(_ ym: String, _ n: Int) -> String {
        let p = ym.split(separator: "-").compactMap { Int($0) }
        guard p.count >= 2 else { return ym }
        let total = p[0] * 12 + (p[1] - 1) + n
        return String(format: "%04d-%02d", total / 12, total % 12 + 1)
    }
    static func daysInMonth(_ ym: String) -> Int {
        let d = date(ym + "-01")
        return cal.range(of: .day, in: .month, for: d)?.count ?? 30
    }
}

enum Num {
    private static let de: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.numberStyle = .decimal
        f.maximumFractionDigits = 2
        return f
    }()
    private static let de0: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f
    }()
    /// 82,5 – bis zu 2 Nachkommastellen, deutsches Komma
    static func kg(_ n: Double) -> String { de.string(from: NSNumber(value: (n * 100).rounded() / 100)) ?? "\(n)" }
    /// ganze Zahl mit Tausenderpunkt: 2.600
    static func r0(_ n: Double) -> String { de0.string(from: NSNumber(value: n.rounded())) ?? "\(Int(n))" }
    /// eine Nachkommastelle: 92,4
    static func r1(_ n: Double) -> String { de.string(from: NSNumber(value: (n * 10).rounded() / 10)) ?? "\(n)" }
    /// Eingabe lesen: „82,5“ → 82.5
    static func parse(_ s: String) -> Double? {
        let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        // wie parseFloat: Zahl am Anfang lesen
        var out = ""
        for ch in t { if ch.isNumber || (ch == "." && !out.contains(".")) || (ch == "-" && out.isEmpty) { out.append(ch) } else { break } }
        return Double(out)
    }
    static func pad(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
    /// 45 s / 1:30 min
    static func sec(_ s: Double) -> String { s < 60 ? "\(kg(s)) s" : "\(Int(s) / 60):\(pad(Int(s.rounded()) % 60)) min" }
    /// Laufende Uhr: 12:05 / 1:02:05
    static func clock(_ ms: Double) -> String {
        let s = max(0, Int(ms / 1000)), h = s / 3600, m = (s % 3600) / 60
        return h > 0 ? "\(h):\(pad(m)):\(pad(s % 60))" : "\(m):\(pad(s % 60))"
    }
    /// 45 min / 1h 05m
    static func dur(_ ms: Double) -> String {
        let m = Int((ms / 60000).rounded())
        return m < 60 ? "\(m) min" : "\(m / 60)h \(pad(m % 60))m"
    }
    /// Uhrzeit aus Zeitstempel: 18:30
    static func hm(_ ts: Double) -> String {
        let c = Day.cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: ts / 1000))
        return "\(pad(c.hour ?? 0)):\(pad(c.minute ?? 0))"
    }
}

/// Neue ID wie uid() in der PWA (Zeit in Base36 + Zufall)
func newId() -> String {
    let t = String(Int(Date().timeIntervalSince1970 * 1000), radix: 36)
    let chars = Array("abcdefghijklmnopqrstuvwxyz0123456789")
    return t + String((0..<6).map { _ in chars.randomElement()! })
}

/// Suche wie norm()/matches() in exercises.js: ignoriert Groß/klein, Umlaute, Bindestriche; alle Wörter müssen vorkommen
enum Search {
    static func norm(_ s: String) -> String {
        var t = s.lowercased().replacingOccurrences(of: "ß", with: "ss")
        t = t.folding(options: .diacriticInsensitive, locale: Locale(identifier: "de_DE"))
        for ch in ["-", "_", "'", "’", ".", "&"] { t = t.replacingOccurrences(of: ch, with: " ") }
        return t.split(separator: " ").joined(separator: " ")
    }
    private static let short = ["kh": "kurzhantel", "lh": "langhantel", "db": "dumbbell", "bb": "barbell"]
    static func matches(_ q: String, _ texts: String...) -> Bool {
        let hay = norm(texts.joined(separator: " ")), tight = hay.replacingOccurrences(of: " ", with: "")
        return norm(q).split(separator: " ").allSatisfy { w in
            let x = short[String(w)] ?? String(w)
            return hay.contains(x) || tight.contains(x)
        }
    }
}
