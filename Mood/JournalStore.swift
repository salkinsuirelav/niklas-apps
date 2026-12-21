import SwiftUI

/// Trading-Journal: liest und schreibt denselben iCloud-Ordner wie die Journal-PWA und der ATAS-Indikator.
/// Ordner: trades/*.json (vom ATAS-Indikator), notes/<trade>.json (Review), days/<yyyy-MM-dd>.json (Tagesplan),
/// strategies/<id>.json, screenshots/, settings.json. Unbekannte Felder bleiben beim Speichern erhalten.
@Observable
final class JournalStore {
    struct Trade: Identifiable, Sendable {
        var id: String               // Dateiname ohne .json, z. B. „2026-12-08 094316 MNQ Long“
        var side: String
        var instrument: String
        var qty: Double
        var entry: Double
        var exit: Double
        var dateNy: String
        var timeNy: String
        var points: Double
        var netUsd: Double
        var r: Double?
        var stop: Double?
        var mae: Double?
        var mfe: Double?
        var minSinceOpen: Double?
        var vwapSide: String?
        var rangePos: Double?
        var shotEntry: String?
        var shotExit: String?
        var account = ""
        var open: Date?
        var close: Date?
        var fees: Double = 0
        var riskPoints: Double?
        var bars: [MiniBar] = []
        var session = ""
        var orPosition: String?
        var deltaAlign: String?
        var relVol: Double?
        var chartType = ""
        var chartFrame = ""
        var long: Bool { side.lowercased() == "long" }
        var minutes: Double? { open.flatMap { o in close.map { $0.timeIntervalSince(o) / 60 } } }
        var win: Bool { netUsd > 0 }
        /// Minuten seit Mitternacht in New York (aus „HH:mm:ss“).
        var minuteOfDay: Int {
            let p = timeNy.split(separator: ":").compactMap { Int($0) }
            return p.count >= 2 ? p[0] * 60 + p[1] : 0
        }
    }

    /// Kerze aus dem Trade-Chart des ATAS-Indikators (Renko o. Ä.).
    struct MiniBar: Sendable, Identifiable {
        var id: Int
        var t: Date
        var o: Double, h: Double, l: Double, c: Double
    }

    typealias Doc = [String: Any]

    static let defaultPath = NSHomeDirectory().replacingOccurrences(of: "/Library/Containers/com.niklasvalerius.makro/Data", with: "")
        + "/Library/Mobile Documents/com~apple~CloudDocs/03 Ressources/Trading Journal"
    static let bookmarkKey = "journalBookmark"
    static let pathKey = "journalPath"

    private(set) var folder: URL?
    private(set) var trades: [Trade] = []
    private(set) var notes: [String: Doc] = [:]
    private(set) var days: [String: Doc] = [:]
    private(set) var strategies: [Doc] = []
    private(set) var settings: Doc = [:]
    private(set) var loaded: Date?
    var error: String?
    /// Tag, den Plan zeigt (Kalender springt hierher), und offener Trade im Detail.
    var planDate = JournalStore.nyDate()
    var openTrade: String?

    init() { resolveFolder() }

    // MARK: Ordner

    func resolveFolder() {
        if let data = UserDefaults.standard.data(forKey: Self.bookmarkKey) {
            var stale = false
            #if os(macOS)
            let opts: URL.BookmarkResolutionOptions = [.withSecurityScope]
            #else
            let opts: URL.BookmarkResolutionOptions = []
            #endif
            if let url = try? URL(resolvingBookmarkData: data, options: opts, relativeTo: nil, bookmarkDataIsStale: &stale) {
                _ = url.startAccessingSecurityScopedResource()
                folder = url
                if stale { remember(url) }
                return
            }
        }
        #if os(macOS)
        let path = UserDefaults.standard.string(forKey: Self.pathKey) ?? Self.defaultPath
        if FileManager.default.fileExists(atPath: path) { folder = URL(fileURLWithPath: path, isDirectory: true) }
        #endif
    }

    /// Ordner aus dem Auswahldialog übernehmen (iPhone: Pflicht, Mac: optional).
    func choose(_ url: URL) {
        _ = url.startAccessingSecurityScopedResource()
        remember(url)
        folder = url
        UserDefaults.standard.set(url.path, forKey: Self.pathKey)
        Task { await load() }
    }

    private func remember(_ url: URL) {
        #if os(macOS)
        let opts: URL.BookmarkCreationOptions = [.withSecurityScope]
        #else
        let opts: URL.BookmarkCreationOptions = []
        #endif
        if let data = try? url.bookmarkData(options: opts, includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(data, forKey: Self.bookmarkKey)
        }
    }

    var folderName: String { folder?.lastPathComponent ?? "kein Ordner" }

    // MARK: Laden

    struct Snapshot: @unchecked Sendable {
        var trades: [Trade]
        var notes: [String: Doc]
        var days: [String: Doc]
        var strategies: [Doc]
        var settings: Doc
    }

    func load() async {
        guard let folder else { error = "Journal-Ordner wählen (Einstellungen → Journal)."; return }
        do {
            let snap = try await Self.read(folder)
            trades = snap.trades
            notes = snap.notes
            days = snap.days
            strategies = snap.strategies
            settings = snap.settings
            loaded = Date()
            error = nil
            if snap.trades.isEmpty && !FileManager.default.fileExists(atPath: folder.appendingPathComponent("trades").path) {
                error = "Im Ordner „\(folder.lastPathComponent)“ gibt es keinen Unterordner „trades“. Bitte den Ordner „Trading Journal“ wählen."
            }
        } catch {
            self.error = "Journal nicht lesbar: \(error.localizedDescription)"
        }
    }

    @concurrent nonisolated static func read(_ folder: URL) async throws -> Snapshot {
        let fm = FileManager.default
        /// JSON-Dateien eines Unterordners. iCloud-Platzhalter („.name.json.icloud“) zählen mit ihrem echten Namen,
        /// der koordinierte Lesezugriff unten lädt sie dann herunter.
        func files(_ sub: String) -> [URL] {
            let dir = folder.appendingPathComponent(sub, isDirectory: true)
            let all = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            var out: [URL] = []
            for u in all {
                let n = u.lastPathComponent
                if n.hasPrefix("."), n.hasSuffix(".icloud") {
                    try? fm.startDownloadingUbiquitousItem(at: u)
                    let real = String(n.dropFirst().dropLast(7))
                    if real.hasSuffix(".json") { out.append(dir.appendingPathComponent(real)) }
                } else if u.pathExtension == "json" {
                    out.append(u)
                }
            }
            return out
        }
        func doc(_ u: URL) -> Doc? {
            #if os(iOS)
            // iPhone: Dateien aus iCloud Drive (File Provider) nur koordiniert lesen, sonst sind sie leer bzw. nicht geladen.
            var data: Data?
            var err: NSError?
            NSFileCoordinator().coordinate(readingItemAt: u, options: [], error: &err) { url in data = try? Data(contentsOf: url) }
            guard let data else { return nil }
            #else
            guard let data = try? Data(contentsOf: u) else { return nil }
            #endif
            return (try? JSONSerialization.jsonObject(with: data)) as? Doc
        }
        func num(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        let isoF = ISO8601DateFormatter()
        isoF.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoP = ISO8601DateFormatter()
        func iso(_ s: String) -> Date? { isoF.date(from: s) ?? isoP.date(from: s) }
        func bars(_ chart: Doc?) -> [MiniBar] {
            guard let raw = chart?["bars"] as? [[Any]] else { return [] }
            var out: [MiniBar] = []
            for (i, b) in raw.enumerated() where b.count >= 5 {
                guard let ts = b[0] as? String, let t = iso(ts),
                      let o = num(b[1]), let h = num(b[2]), let l = num(b[3]), let c = num(b[4]) else { continue }
                out.append(MiniBar(id: i, t: t, o: o, h: h, l: l, c: c))
            }
            return out
        }

        /// Netto = Brutto (pnlUsd) minus Gebühren. Der ATAS-Indikator liefert `fees` negativ und rechnet
        /// `netUsd` als pnlUsd − fees, also Brutto PLUS Gebühren. Darum hier selbst aus Brutto rechnen.
        func net(_ d: Doc) -> Double {
            let fees = abs(num(d["fees"]) ?? 0)
            if let gross = num(d["pnlUsd"]) { return gross - fees }
            return num(d["netUsd"]) ?? 0
        }

        guard fm.fileExists(atPath: folder.path) else { throw CocoaError(.fileNoSuchFile) }
        var trades: [Trade] = []
        for u in files("trades") {
            guard let d = doc(u) else { continue }
            let ctx = d["context"] as? Doc ?? [:]
            let shots = d["screenshots"] as? Doc ?? [:]
            trades.append(Trade(
                id: u.deletingPathExtension().lastPathComponent,
                side: d["side"] as? String ?? "",
                instrument: d["instrument"] as? String ?? "",
                qty: num(d["qty"]) ?? 0, entry: num(d["entry"]) ?? 0, exit: num(d["exit"]) ?? 0,
                dateNy: d["dateNy"] as? String ?? String(u.lastPathComponent.prefix(10)),
                timeNy: d["timeNy"] as? String ?? "",
                points: num(d["points"]) ?? 0, netUsd: net(d),
                r: num(d["r"]), stop: num(d["stop"]), mae: num(d["mae"]), mfe: num(d["mfe"]),
                minSinceOpen: num(d["minSinceOpen"]),
                vwapSide: ctx["vwapSide"] as? String, rangePos: num(ctx["rangePos"]),
                shotEntry: shots["entry"] as? String, shotExit: shots["exit"] as? String,
                account: d["account"] as? String ?? "",
                open: (d["openUtc"] as? String).flatMap(iso), close: (d["closeUtc"] as? String).flatMap(iso),
                fees: num(d["fees"]) ?? 0, riskPoints: num(d["riskPoints"]),
                bars: bars(d["chart"] as? Doc),
                session: d["session"] as? String ?? "",
                orPosition: d["orPosition"] as? String,
                deltaAlign: ctx["deltaAlign"] as? String,
                relVol: num(ctx["relVol"]),
                chartType: (d["chart"] as? Doc)?["type"] as? String ?? "",
                chartFrame: "\((d["chart"] as? Doc)?["timeFrame"] ?? "")"))
        }
        trades.sort { ($0.dateNy, $0.timeNy) > ($1.dateNy, $1.timeNy) }
        var notes: [String: Doc] = [:]
        for u in files("notes") { if let d = doc(u) { notes[u.deletingPathExtension().lastPathComponent] = d } }
        var days: [String: Doc] = [:]
        for u in files("days") { if let d = doc(u) { days[u.deletingPathExtension().lastPathComponent] = d } }
        var strategies = files("strategies").compactMap(doc)
        strategies.sort { (num($0["order"]) ?? 99) < (num($1["order"]) ?? 99) }
        let settings = doc(folder.appendingPathComponent("settings.json")) ?? [:]
        return Snapshot(trades: trades, notes: notes, days: days, strategies: strategies, settings: settings)
    }

    // MARK: Schreiben

    static func stamp() -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: Date())
    }

    private func write(_ doc: Doc, _ sub: String, _ name: String) {
        guard let folder else { return }
        var d = doc
        d["updated"] = Self.stamp()
        let dir = folder.appendingPathComponent(sub, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: d, options: [.prettyPrinted, .withoutEscapingSlashes])
            try data.write(to: dir.appendingPathComponent(name + ".json"), options: .atomic)
            error = nil
        } catch {
            self.error = "Speichern fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    func saveNote(_ tradeId: String, _ doc: Doc) {
        notes[tradeId] = doc
        write(doc, "notes", tradeId)
    }

    func saveDay(_ date: String, _ doc: Doc) {
        days[date] = doc
        write(doc, "days", date)
    }

    func saveStrategy(_ doc: Doc) {
        guard let id = doc["id"] as? String else { return }
        if let i = strategies.firstIndex(where: { $0["id"] as? String == id }) { strategies[i] = doc } else { strategies.append(doc) }
        write(doc, "strategies", id)
    }

    func newStrategy() -> Doc {
        let f = DateFormatter(); f.dateFormat = "yyyyMMddHHmmssSSS"
        let doc: Doc = ["id": "s" + f.string(from: Date()), "name": "Neue Strategie", "status": "aktiv",
                        "order": strategies.count + 1, "checklist": [String](), "images": [String]()]
        saveStrategy(doc)
        return doc
    }

    /// Speichert ein Bild in screenshots/ und gibt den Dateinamen zurück (z. B. „Plan 2026-12-09 161203.png“).
    func saveImage(_ data: Data, ext: String, prefix: String) -> String? {
        guard let folder else { return nil }
        let dir = folder.appendingPathComponent("screenshots", isDirectory: true)
        let f = DateFormatter(); f.dateFormat = "HHmmss"
        var name = "\(prefix) \(f.string(from: Date())).\(ext.isEmpty ? "png" : ext.lowercased())"
        var n = 2
        while FileManager.default.fileExists(atPath: dir.appendingPathComponent(name).path) {
            name = "\(prefix) \(f.string(from: Date()))-\(n).\(ext.isEmpty ? "png" : ext.lowercased())"; n += 1
        }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: dir.appendingPathComponent(name), options: .atomic)
            return name
        } catch {
            self.error = "Bild speichern fehlgeschlagen: \(error.localizedDescription)"
            return nil
        }
    }

    /// Schreibt settings.json (Auswahl-Listen, Limits); andere Felder der PWA bleiben erhalten.
    func saveSettings(_ change: (inout Doc) -> Void) {
        guard let folder else { return }
        var d = settings
        change(&d)
        settings = d
        do {
            let data = try JSONSerialization.data(withJSONObject: d, options: [.prettyPrinted, .withoutEscapingSlashes])
            try data.write(to: folder.appendingPathComponent("settings.json"), options: .atomic)
            error = nil
        } catch {
            self.error = "Einstellungen speichern fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    func imageURL(_ name: String) -> URL? {
        folder?.appendingPathComponent("screenshots", isDirectory: true).appendingPathComponent(name)
    }

    // MARK: Löschen (Papierkorb wie in der PWA)

    /// Verschiebt Trades nach Papierkorb/<id>/ (trade.json, note.json, screenshots/, deleted.txt) – gleiches Format wie die PWA.
    /// Nichts wird endgültig gelöscht; zum Wiederherstellen die Dateien zurück in trades/, notes/, screenshots/ legen.
    @discardableResult
    func trash(_ ids: [String]) -> Int {
        guard let folder else { return 0 }
        let fm = FileManager.default
        let bin = folder.appendingPathComponent("Papierkorb", isDirectory: true)
        let shotsDir = folder.appendingPathComponent("screenshots", isDirectory: true)
        let allShots = (try? fm.contentsOfDirectory(atPath: shotsDir.path)) ?? []
        var done = 0
        for id in ids {
            let src = folder.appendingPathComponent("trades", isDirectory: true).appendingPathComponent(id + ".json")
            guard fm.fileExists(atPath: src.path) else { continue }
            var dst = bin.appendingPathComponent(id, isDirectory: true)
            var n = 2
            while fm.fileExists(atPath: dst.path) { dst = bin.appendingPathComponent("\(id) (\(n))", isDirectory: true); n += 1 }
            do {
                try fm.createDirectory(at: dst.appendingPathComponent("screenshots", isDirectory: true), withIntermediateDirectories: true)
                try fm.moveItem(at: src, to: dst.appendingPathComponent("trade.json"))
                let note = folder.appendingPathComponent("notes", isDirectory: true).appendingPathComponent(id + ".json")
                if fm.fileExists(atPath: note.path) { try? fm.moveItem(at: note, to: dst.appendingPathComponent("note.json")) }
                let t = trades.first { $0.id == id }
                var names = Set(allShots.filter { $0.hasPrefix(id + " ") })
                if let e = t?.shotEntry { names.insert(e) }
                if let x = t?.shotExit { names.insert(x) }
                for name in names where fm.fileExists(atPath: shotsDir.appendingPathComponent(name).path) {
                    try? fm.moveItem(at: shotsDir.appendingPathComponent(name), to: dst.appendingPathComponent("screenshots").appendingPathComponent(name))
                }
                try? Data(Self.stamp().utf8).write(to: dst.appendingPathComponent("deleted.txt"))
                done += 1
            } catch {
                self.error = "Löschen fehlgeschlagen: \(error.localizedDescription)"
            }
        }
        let gone = Set(ids)
        trades.removeAll { gone.contains($0.id) }
        for id in ids { notes[id] = nil }
        if let o = openTrade, gone.contains(o) { openTrade = nil }
        return done
    }

    // MARK: Neustart

    /// Verschiebt Trades, Notizen, Pläne und Screenshots vor `date` (NY-Datum) nach „Archiv/“. Nichts wird gelöscht.
    /// Strategien und settings.json bleiben, der ATAS-Indikator schreibt weiter in denselben Ordner.
    func archive(before date: String) async -> Int {
        guard let folder else { return 0 }
        let fm = FileManager.default
        let archive = folder.appendingPathComponent("Archiv", isDirectory: true)
        var moved = 0
        for sub in ["trades", "notes", "days", "screenshots"] {
            let src = folder.appendingPathComponent(sub, isDirectory: true)
            let dst = archive.appendingPathComponent(sub, isDirectory: true)
            try? fm.createDirectory(at: dst, withIntermediateDirectories: true)
            let items = (try? fm.contentsOfDirectory(at: src, includingPropertiesForKeys: nil)) ?? []
            for u in items {
                let name = u.lastPathComponent
                // Datei-Datum: „2026-11-30 …“ oder „Plan 2026-11-30 …“; Strategie-Bilder bleiben.
                guard !name.hasPrefix("Strategie"),
                      let r = name.range(of: #"\d{4}-\d{2}-\d{2}"#, options: .regularExpression),
                      String(name[r]) < date else { continue }
                if (try? fm.moveItem(at: u, to: dst.appendingPathComponent(name))) != nil { moved += 1 }
            }
        }
        await load()
        return moved
    }

    // MARK: Auswertung

    struct DayGroup: Identifiable {
        var id: String { day }
        var day: String
        var trades: [Trade]
    }

    var tradesByDay: [DayGroup] {
        var out: [DayGroup] = []
        for t in trades {
            if let i = out.firstIndex(where: { $0.day == t.dateNy }) { out[i].trades.append(t) } else { out.append(DayGroup(day: t.dateNy, trades: [t])) }
        }
        return out
    }

    func list(_ key: String, fallback: [String]) -> [String] {
        (settings[key] as? [String]).flatMap { $0.isEmpty ? nil : $0 } ?? fallback
    }
    var setups: [String] { list("setups", fallback: strategies.compactMap { $0["name"] as? String }) }
    var emotions: [String] { list("emotions", fallback: ["ruhig", "ungeduldig", "FOMO", "Angst", "Rache"]) }
    var mistakes: [String] { list("mistakes", fallback: ["zu früh", "zu spät", "Stop verschoben", "kein Setup", "gegen den Plan"]) }
    var dailyLossLimit: Double? { (settings["dailyLossLimit"] as? NSNumber)?.doubleValue }
    var maxTradesPerDay: Int? { (settings["maxTradesPerDay"] as? NSNumber)?.intValue }

    func checklist(for setup: String) -> [String] {
        strategies.first { $0["name"] as? String == setup }?["checklist"] as? [String] ?? []
    }

    /// Handelstag in New York (Journal-Dateien sind nach NY-Datum benannt).
    static func nyDate(_ d: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "America/New_York")
        return f.string(from: d)
    }
}
