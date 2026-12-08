import SwiftUI
import Observation

enum Instrument: String, CaseIterable, Identifiable {
    case es = "ES", nq = "NQ"
    var id: String { rawValue }
    var name: String { self == .es ? "S&P 500" : "Nasdaq 100" }
}

struct Quote {
    var price: Double
    var change: Double   // in %
}

/// Wirtschaftstermin (Quelle später: investing.com).
struct EconEvent: Identifiable {
    enum Effect { case positive, negative, inLine, open, none }
    let id = UUID()
    var date: Date
    var name: String
    var importance: Int          // 1…3
    var actual: String?
    var forecast: String
    var previous: String
    var effect: Effect
}

struct Headline: Identifiable {
    let id = UUID()
    var title: String
    var source: String
    var time: Date
}

/// Makro-Bias je Instrument (Score −100…+100).
struct Bias {
    var total: Int
    var week1: Int
    var week2: Int
    var cot: Int
    var confidence: Int
    var label: String { total > 15 ? "Long" : total < -15 ? "Short" : "Neutral" }
}

struct GammaLevels {
    var zeroGamma: Double
    var spot: Double
    var callWall: Double
    var putWall: Double
    var updated: Date
    /// Grobes Profil für die Mini-Balken (positiv = Call-Gamma).
    var profile: [Double]
}

/// Risk Tone −100…+100 und seine Bausteine.
struct RiskTone {
    var value: Int
    var vix: Double
    var equities: Double
    var gold: Double
    var aboveZeroGamma: Bool
    var label: String {
        value < -60 ? "Strong risk off" : value < -20 ? "Risk off" : value <= 20 ? "Neutral" : value <= 60 ? "Risk on" : "Strong risk on"
    }
}

@Observable
final class MakroStore {
    var instrument: Instrument = .es
    var quotes: [Instrument: Quote] = [:]
    var vix = Quote(price: 0, change: 0)
    var risk = RiskTone(value: 0, vix: 0, equities: 0, gold: 0, aboveZeroGamma: false)
    var bias: [Instrument: Bias] = [:]
    var gamma: [Instrument: GammaLevels] = [:]
    var events: [EconEvent] = []
    var headlines: [Headline] = []

    /// Status der echten Datenquellen (für kleine Hinweise in der Oberfläche).
    var calendarError: String?
    var calendarUpdated: Date?
    private var calendarRows: [EconCalendar.Row] = []
    var cot: [Instrument: [Cot.Report]] = [:]
    var cotError: String?

    init() { loadMock() }

    /// Lädt alle echten Quellen, die schon angebunden sind. Rest bleibt Testdaten.
    func refresh() async {
        async let cal: Void = refreshCalendar()
        async let cotLoad: Void = refreshCot()
        _ = await (cal, cotLoad)
        applyCalendar()
    }

    private func refreshCot() async {
        var failed = false
        for sym in Instrument.allCases {
            do { cot[sym] = try await Cot.fetch(code: Cot.code(sym)) } catch { failed = true }
        }
        cotError = failed ? "COT nicht erreichbar" : nil
    }

    private func refreshCalendar() async {
        do {
            let rows = try await EconCalendar.fetch()
            calendarRows = rows
            calendarUpdated = Date()
            calendarError = nil
        } catch {
            calendarError = "Kalender nicht erreichbar"
        }
    }

    private func applyCalendar() {
        events = calendarRows.map { r in
            EconEvent(date: r.date, name: r.name, importance: r.bulls, actual: r.actual.isEmpty ? nil : r.actual,
                      forecast: r.forecast.isEmpty ? "–" : r.forecast, previous: r.previous.isEmpty ? "–" : r.previous,
                      effect: MacroModel.effect(r))
        }
        guard !calendarRows.isEmpty || !cot.isEmpty else { return }
        for sym in Instrument.allCases {
            let c = Cot.analyze(cot[sym] ?? [])
            let m = MacroModel.evaluate(calendarRows, cot: c?.score)
            bias[sym] = Bias(total: Int((m.total * 100).rounded()), week1: Int((m.week1 * 100).rounded()),
                             week2: Int((m.week2 * 100).rounded()), cot: Int(((c?.score ?? 0) * 100).rounded()), confidence: m.confidence)
        }
    }

    var currentBias: Bias { bias[instrument] ?? Bias(total: 0, week1: 0, week2: 0, cot: 0, confidence: 0) }
    var currentGamma: GammaLevels? { gamma[instrument] }

    var todaysEvents: [EconEvent] {
        let cal = Calendar.current
        return events.filter { cal.isDateInToday($0.date) }.sorted { $0.date < $1.date }
    }

    /// Ein Satz für die Überschrift: „Risk on, Bias neutral.“
    var headline: String {
        "\(risk.label), Bias \(currentBias.label.lowercased())."
    }
}
