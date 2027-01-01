// WhoopHistory.swift – Etappe 2: gespeicherten Verlauf vom Whoop-Band holen
//
// Ablauf (Whoop 5.0): cmd 22 SEND_HISTORICAL_DATA → Band streamt Typ-47-Pakete,
// dazwischen METADATA (49/56) mit Typ an payload[2]: 1 Start, 2 Ende eines Blocks, 3 komplett.
// Nach jedem Block-Ende: cmd 23 HISTORICAL_DATA_RESULT [1] + payload[13..<21] (Quittung, Band gibt Platz frei).
//
// Puls im Verlauf (Offsets im Payload, Header 13 Byte, Zeit u32 LE an 7):
//   k18 (Whoop 5.0 „normal history“) → Byte 14;  k9/12/24 → Byte 17 (wie Whoop 4.0 V24)
// Gespeichert wird lokal als Minuten-Mittel (Datei in Application Support), nicht in Firebase.

import SwiftUI
import Charts
#if canImport(UIKit)
import UIKit
#endif

@Observable
final class WhoopHistory {
    static let shared = WhoopHistory()

    /// Minute (Unix/60) → Ø bpm
    private(set) var minutes: [Int: Int] = [:]
    private(set) var lastSync: Date? = nil
    /// Fortschritt während des Syncs (gedrosselt aktualisiert)
    private(set) var progress = 0
    // Abgeleitet, bei Änderung neu berechnet (nie im body)
    private(set) var dayPoints: [HRPoint] = []
    private(set) var restingHR: Int? = nil
    private(set) var rangeText = "–"
    /// Ergebnis des letzten Syncs, sichtbar in der Karte
    private(set) var lastResult: String? = nil

    struct HRPoint: Identifiable { let date: Date; let bpm: Int; var id: Date { date } }

    @ObservationIgnored private var acc: [Int: (sum: Int, n: Int)] = [:]
    @ObservationIgnored private var packets = 0
    @ObservationIgnored private var hrSamples = 0
    @ObservationIgnored private var kCounts: [Int: Int] = [:]
    @ObservationIgnored private var rawByK: [Int: Int] = [:]
    @ObservationIgnored private var tsMin: Int? = nil
    @ObservationIgnored private var tsMax: Int? = nil
    @ObservationIgnored private var diag: [String] = []
    @ObservationIgnored var clockDrift: Int? = nil
    static let rtcOffsetKey = "whoop.rtcOffset"
    @ObservationIgnored private var liveMinute = 0
    @ObservationIgnored private var liveSum = 0
    @ObservationIgnored private var liveN = 0
    @ObservationIgnored private var badTs = 0
    // k18-Byte-Statistik je Offset (min/max/Summe), um Puls/RR/Bewegung im Verlauf sicher zuzuordnen
    @ObservationIgnored private var k18Min = [Int](repeating: 255, count: 112)
    @ObservationIgnored private var k18Max = [Int](repeating: 0, count: 112)
    @ObservationIgnored private var k18Sum = [Int](repeating: 0, count: 112)
    @ObservationIgnored private var k18N = 0
    @ObservationIgnored private var liveSeen: [Int] = []

    nonisolated private struct Saved: Codable { var minutes: [Int: Int]; var lastSync: Date? }

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("whoop-hr.json")
    }

    private init() {
        if let d = try? Data(contentsOf: Self.fileURL), let s = try? JSONDecoder().decode(Saved.self, from: d) {
            minutes = s.minutes
            lastSync = s.lastSync
        }
        rebuild()
    }

    // MARK: Sync

    func begin() {
        acc = [:]; packets = 0; hrSamples = 0; kCounts = [:]; rawByK = [:]; tsMin = nil; tsMax = nil; diag = []; badTs = 0
        k18Min = [Int](repeating: 255, count: 112); k18Max = [Int](repeating: 0, count: 112); k18Sum = [Int](repeating: 0, count: 112); k18N = 0
        progress = 0
    }

    func add(_ p: [UInt8]) {
        guard p.count >= 15 else { return }
        packets += 1
        let k = Int(p[1])
        kCounts[k, default: 0] += 1
        if rawByK[k, default: 0] < 3 {   // je Untertyp 3 Beispiele (ganzes Paket) für die Diagnose
            rawByK[k, default: 0] += 1
            diag.append("47/k\(k) (\(p.count) B): " + Self.hex(p.prefix(112)))
        }
        if k == 18 {
            k18N += 1
            for o in 13..<min(112, p.count) {
                let v = Int(p[o])
                k18Min[o] = min(k18Min[o], v); k18Max[o] = max(k18Max[o], v); k18Sum[o] += v
            }
        }
        // Band-Uhr kann falsch gehen (lange ohne Whoop-App) → mit der Abweichung aus dem Live-Puls korrigieren
        // Vor dem Uhr-Stellen aufgezeichnete Pakete (Zeit vor 2020) mit der gemerkten alten Abweichung verschieben
        let raw = Int(u32(p, 7))
        let ts = raw < 1_577_836_800 ? raw - UserDefaults.standard.integer(forKey: Self.rtcOffsetKey) : raw - (clockDrift ?? 0)
        let now = Int(Date.now.timeIntervalSince1970)
        guard ts > 1_600_000_000, ts < now + 86_400 else { badTs += 1; if packets % 200 == 0 { progress = packets }; return }
        tsMin = min(tsMin ?? ts, ts)
        tsMax = max(tsMax ?? ts, ts)
        var hr: Int? = nil
        switch k {
        case 18: hr = Int(p[14])
        case 9, 12, 24: if p.count > 17 { hr = Int(p[17]) }
        default: break
        }
        if let hr, (25...240).contains(hr) {
            hrSamples += 1
            let m = ts / 60
            let a = acc[m] ?? (0, 0)
            acc[m] = (a.sum + hr, a.n + 1)
        }
        if packets % 200 == 0 { progress = packets }
    }

    /// Live-Puls mitschreiben (Minuten-Mittel), damit der Verlauf auch ohne Band-Speicher wächst
    func addLive(_ bpm: Int) {
        let m = Int(Date.now.timeIntervalSince1970) / 60
        if m != liveMinute { flushLive(); liveMinute = m }
        liveSum += bpm; liveN += 1
        liveSeen.append(bpm)
        if liveSeen.count > 600 { liveSeen.removeFirst(liveSeen.count - 600) }
    }

    func flushLive() {
        guard liveN > 0, liveMinute > 0 else { return }
        minutes[liveMinute] = Int((Double(liveSum) / Double(liveN)).rounded())
        liveSum = 0; liveN = 0
        save(); rebuild()
    }

    func noteDiag(_ s: String) { if diag.count < 60 { diag.append(s) } }

    func noteMeta(_ p: [UInt8]) {
        let n = diag.filter({ $0.hasPrefix("meta") }).count
        if n == 0, p.count >= 7 {   // Band-Zeit aus METADATA (u32 LE an 3) – zeigt, ob die Uhr stimmt
            let t = Date(timeIntervalSince1970: TimeInterval(u32(p, 3)))
            diag.append("Band-Zeit: " + t.formatted(date: .numeric, time: .standard))
        }
        if n < 6 { diag.append("meta \(p.first ?? 0) (\(p.count) B): " + Self.hex(p.prefix(32))) }
    }

    /// Ergebnis übernehmen und speichern. Gibt eine Kurz-Zusammenfassung zurück.
    @discardableResult
    func commit() -> String {
        for (m, a) in acc where a.n > 0 { minutes[m] = Int((Double(a.sum) / Double(a.n)).rounded()) }
        let cutoff = Int(Date.now.timeIntervalSince1970) / 60 - 30 * 24 * 60   // 30 Tage behalten
        minutes = minutes.filter { $0.key >= cutoff }
        lastSync = .now
        progress = packets
        save()
        rebuild()
        let ks = kCounts.sorted { $0.key < $1.key }.map { "k\($0.key)×\($0.value)" }.joined(separator: " ")
        let r = "\(packets) Pakete, \(hrSamples) Puls-Werte, \(acc.count) Minuten" + (badTs > 0 ? ", \(badTs) mit ungültiger Zeit" : "") + (ks.isEmpty ? "" : " · \(ks)")
        lastResult = r
        return r
    }

    func clear() {
        minutes = [:]; lastSync = nil
        save(); rebuild()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(Saved(minutes: minutes, lastSync: lastSync)) { try? d.write(to: Self.fileURL, options: .atomic) }
    }

    /// Letzte 24 h in 5-Minuten-Mitteln + geschätzter Ruhepuls
    private func rebuild() {
        guard let last = minutes.keys.max() else { dayPoints = []; restingHR = nil; rangeText = "–"; return }
        let from = last - 24 * 60
        var buckets: [Int: (Int, Int)] = [:]
        var dayVals: [Int] = []
        for (m, v) in minutes where m > from {
            let b = m / 5
            let x = buckets[b] ?? (0, 0)
            buckets[b] = (x.0 + v, x.1 + 1)
            dayVals.append(v)
        }
        dayPoints = buckets.keys.sorted().map { b in
            let x = buckets[b]!
            return HRPoint(date: Date(timeIntervalSince1970: TimeInterval(b * 300)), bpm: x.0 / x.1)
        }
        // Ruhepuls ≈ Mittel der niedrigsten 10 % Minuten der letzten 24 h (mind. 30 Minuten Daten)
        if dayVals.count >= 30 {
            let s = dayVals.sorted()
            let low = s.prefix(max(3, s.count / 10))
            restingHR = Int((Double(low.reduce(0, +)) / Double(low.count)).rounded())
        } else { restingHR = nil }
        let first = minutes.keys.min() ?? last
        rangeText = Self.fmt.string(from: Date(timeIntervalSince1970: TimeInterval(first * 60))) + " – "
            + Self.fmt.string(from: Date(timeIntervalSince1970: TimeInterval(last * 60)))
    }

    var diagnosis: String {
        var l = ["Pulse Whoop-Diagnose", "Pakete: \(packets), Puls-Werte: \(hrSamples)"]
        l.append("k: " + kCounts.sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value)" }.joined(separator: " "))
        if let a = tsMin, let b = tsMax { l.append("Zeit: \(a) … \(b)") }
        if let d = clockDrift { l.append("Uhr-Abweichung Band: \(d) s") }
        if badTs > 0 { l.append("Ungültige Zeitstempel: \(badTs)") }
        l.append("Minuten gespeichert: \(minutes.count)")
        if !liveSeen.isEmpty {
            l.append("Live-Puls zuletzt: \(liveSeen.min()!)–\(liveSeen.max()!), ø \(liveSeen.reduce(0, +) / liveSeen.count)")
        }
        if k18N > 0 {   // nur Offsets, die sich ändern: o:min-max/ø
            let parts = (13..<112).compactMap { o -> String? in
                guard k18Max[o] > k18Min[o] else { return nil }
                return "\(o):\(k18Min[o])-\(k18Max[o])/\(k18Sum[o] / k18N)"
            }
            l.append("k18 Bytes (\(k18N)): " + parts.joined(separator: " "))
        }
        return (l + diag).joined(separator: "\n")
    }

    private static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "d.M. HH:mm"
        return f
    }()

    private func u32(_ b: [UInt8], _ o: Int) -> UInt32 {
        UInt32(b[o]) | UInt32(b[o + 1]) << 8 | UInt32(b[o + 2]) << 16 | UInt32(b[o + 3]) << 24
    }

    private static func hex(_ b: ArraySlice<UInt8>) -> String { b.map { String(format: "%02x", $0) }.joined() }
}

// MARK: - Karte in der Whoop-Ansicht

struct WhoopHistoryCard: View {
    @State private var band = WhoopBand.shared
    @State private var hist = WhoopHistory.shared
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Verlauf (letzte 24 h)").font(.system(size: 16, weight: .bold))
                Spacer()
                if let r = hist.restingHR {
                    Text("Ruhepuls ~\(r)").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent)
                }
            }

            if hist.dayPoints.isEmpty {
                Text(hist.lastSync == nil
                     ? "Noch kein Verlauf. Band verbinden und „Verlauf holen“ tippen. Solange das Band verbunden ist, wird der Live-Puls auch hier mitgeschrieben."
                     : "Das Band hat keinen verwertbaren Puls geschickt. Unten steht, was ankam – bitte „Diagnose kopieren“ und an Claude schicken. Der Live-Puls wird ab jetzt mitgeschrieben.")
                    .font(.system(size: 14)).foregroundStyle(Theme.muted)
            } else {
                Chart(hist.dayPoints) { p in
                    LineMark(x: .value("Zeit", p.date), y: .value("bpm", p.bpm))
                        .foregroundStyle(Theme.accent)
                        .interpolationMethod(.monotone)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                        AxisGridLine().foregroundStyle(Theme.hair)
                        AxisValueLabel(format: .dateTime.hour())
                    }
                }
                .frame(height: 160)
                Text(hist.rangeText).font(.system(size: 12)).foregroundStyle(Theme.muted)
            }

            HStack(spacing: 10) {
                Button(band.syncing ? "Lade … \(hist.progress)" : "Verlauf holen") { band.syncHistory() }
                    .buttonStyle(.pill)
                    .disabled(band.state != .connected || band.syncing)
                Spacer()
                Button(copied ? "Kopiert" : "Diagnose kopieren") {
                    #if canImport(UIKit)
                    UIPasteboard.general.string = hist.diagnosis
                    #endif
                    copied = true
                }
                .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.accent)
            }
            if band.syncing {
                Text("Band sendet … (\(hist.progress) Pakete)").font(.system(size: 12)).foregroundStyle(Theme.muted)
            } else if let r = hist.lastResult {
                Text("Letzter Sync: \(r)").font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            if let d = hist.lastSync {
                Text("Zuletzt geholt: \(d.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
