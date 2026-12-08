import SwiftUI

/// Level-Gruppen im Chart. Jede lässt sich in den Einstellungen und im Chart-Menü ausschalten.
enum ChartLevel: String, CaseIterable, Identifiable {
    case zeroGamma, walls, major, oi, implied, prevDay, overnight, rthOpen, vwap
    var id: String { rawValue }

    var title: String {
        switch self {
        case .zeroGamma: "Zero Gamma"
        case .walls: "Call- und Put-Wall"
        case .major: "Major + / − (größtes Netto-GEX)"
        case .oi: "Open-Interest-Strikes"
        case .implied: "Implied Move 1 T / 5 T"
        case .prevDay: "Vortag Hoch, Tief, Schluss"
        case .overnight: "Overnight Hoch und Tief"
        case .rthOpen: "Cash-Open 9:30 NY"
        case .vwap: "VWAP"
        }
    }

    /// Ausgeschaltete Gruppen, kommagetrennt in UserDefaults (leer = alles an).
    static let storageKey = "chartLevelsOff"

    static func isOn(_ l: ChartLevel, _ off: String) -> Bool {
        !off.split(separator: ",").contains(Substring(l.rawValue))
    }

    static func toggled(_ l: ChartLevel, _ off: String) -> String {
        var set = Set(off.split(separator: ",").map(String.init))
        if set.contains(l.rawValue) { set.remove(l.rawValue) } else { set.insert(l.rawValue) }
        return set.sorted().joined(separator: ",")
    }

    /// Binding für Toggles (Einstellungen und Menü teilen sich denselben Wert).
    static func binding(_ l: ChartLevel, _ off: Binding<String>) -> Binding<Bool> {
        Binding(get: { isOn(l, off.wrappedValue) },
                set: { on in if on != isOn(l, off.wrappedValue) { off.wrappedValue = toggled(l, off.wrappedValue) } })
    }
}

/// Session-Levels aus den Kerzen (Zeiten in New York): Vortag, Overnight, Cash-Open, VWAP.
struct SessionLevels {
    var pdh: Double?, pdl: Double?, pdc: Double?
    var onh: Double?, onl: Double?
    var rthOpen: Double?
    /// VWAP-Verlauf der laufenden Session (ab 9:30 NY, vorher ab 18:00 NY).
    var vwap: [(t: Date, v: Double)] = []

    static let ny = TimeZone(identifier: "America/New_York")!

    static func compute(bars: [Yahoo.Bar], daily: [Yahoo.Bar], now: Date = .now) -> SessionLevels {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = ny
        var out = SessionLevels()

        // Handelstag: ab 18:00 NY zählt schon der nächste Tag.
        let hour = cal.component(.hour, from: now)
        let tradeDay = cal.startOfDay(for: hour >= 18 ? cal.date(byAdding: .day, value: 1, to: now)! : now)
        let globexStart = cal.date(byAdding: .hour, value: -6, to: tradeDay)!          // 18:00 Vortag
        let rthStart = cal.date(byAdding: .minute, value: 9 * 60 + 30, to: tradeDay)!  // 9:30

        // Vortag aus Tageskerzen: letzte Kerze vor dem laufenden Handelstag.
        if let prev = daily.last(where: { cal.startOfDay(for: $0.t) < tradeDay }) {
            out.pdh = prev.h; out.pdl = prev.l; out.pdc = prev.c
        }

        // Overnight = 18:00 bis 9:30 des laufenden Handelstags.
        let on = bars.filter { $0.t >= globexStart && $0.t < rthStart }
        if !on.isEmpty { out.onh = on.map(\.h).max(); out.onl = on.map(\.l).min() }

        let rth = bars.filter { $0.t >= rthStart }
        out.rthOpen = rth.first?.o

        // VWAP mit typischem Preis (H+L+C)/3.
        let session = rth.isEmpty ? bars.filter { $0.t >= globexStart } : rth
        var pv = 0.0, vol = 0.0
        for b in session where b.v > 0 {
            pv += (b.h + b.l + b.c) / 3 * b.v
            vol += b.v
            out.vwap.append((b.t, pv / vol))
        }
        return out
    }
}
