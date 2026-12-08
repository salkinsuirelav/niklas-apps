import Foundation

// Testdaten, bis die echten Quellen angebunden sind. Keine echten Kurse.
extension MakroStore {
    func loadMock() {
        let now = Date()
        let cal = Calendar.current
        func at(_ dayOffset: Int, _ h: Int, _ m: Int) -> Date {
            let d = cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: now)) ?? now
            return cal.date(bySettingHour: h, minute: m, second: 0, of: d) ?? d
        }
        quotes = [.es: Quote(price: 6842.50, change: 0.42), .nq: Quote(price: 25510.25, change: 0.61)]
        vix = Quote(price: 15.42, change: -4.1)
        risk = RiskTone(value: 38, vix: 15.42, equities: 0.5, gold: -0.2, aboveZeroGamma: true)
        bias = [.es: Bias(total: 16, week1: 23, week2: 12, cot: -4, confidence: 53),
                .nq: Bias(total: 31, week1: 28, week2: 33, cot: 12, confidence: 79)]
        gamma = [.es: GammaLevels(zeroGamma: 6848, spot: 6843, callWall: 6945, putWall: 6706, updated: now.addingTimeInterval(-60),
                                  profile: [0.62, 0.84, 0.45, -0.2, -0.36, -0.58]),
                 .nq: GammaLevels(zeroGamma: 25380, spot: 25510, callWall: 25800, putWall: 25000, updated: now.addingTimeInterval(-60),
                                  profile: [0.7, 0.9, 0.5, 0.2, -0.3, -0.4])]
        events = [
            EconEvent(date: at(-3, 22, 30), name: "Nonfarm Payrolls", importance: 3, actual: "188K", forecast: "160K", previous: "142K", effect: .positive),
            EconEvent(date: at(-3, 22, 30), name: "Unemployment Rate", importance: 3, actual: "4,2 %", forecast: "4,2 %", previous: "4,3 %", effect: .inLine),
            EconEvent(date: at(-2, 0, 0), name: "ISM Services PMI", importance: 3, actual: "52,4", forecast: "53,0", previous: "52,8", effect: .negative),
            EconEvent(date: at(0, 22, 30), name: "Core PCE Price Index", importance: 3, actual: nil, forecast: "0,2 %", previous: "0,3 %", effect: .open),
            EconEvent(date: at(0, 23, 59), name: "JOLTS Job Openings", importance: 2, actual: nil, forecast: "7,40 M", previous: "7,44 M", effect: .open),
            EconEvent(date: at(2, 4, 0), name: "Fed Zinsentscheid", importance: 3, actual: nil, forecast: "3,75 %", previous: "4,00 %", effect: .open),
        ]
        headlines = [
            Headline(title: "Futures edge higher ahead of key PCE data", source: "CNBC", time: now.addingTimeInterval(-6 * 60)),
            Headline(title: "Powell signals patience on further cuts", source: "MarketWatch", time: now.addingTimeInterval(-24 * 60)),
            Headline(title: "Nvidia leads megacap rally, NQ +0,6 %", source: "investinglive", time: now.addingTimeInterval(-47 * 60)),
            Headline(title: "Yields slip as traders price a December cut", source: "Reuters", time: now.addingTimeInterval(-95 * 60)),
        ]
    }
}
