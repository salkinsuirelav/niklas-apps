import SwiftUI

/// Farben und Maße im hellen, schlichten Stil (Vorlage: Fleeto).
enum MT {
    static let ink = Color(red: 0.07, green: 0.08, blue: 0.07)        // #121412
    static let muted = Color(red: 0.53, green: 0.55, blue: 0.52)      // #868b84
    static let faint = Color(red: 0.60, green: 0.62, blue: 0.59)      // Hero grau
    static let line = Color.black.opacity(0.07)
    static let lime = Color(red: 0.765, green: 0.941, blue: 0.298)    // #c3f04c
    static let pos = Color(red: 0.235, green: 0.541, blue: 0.118)     // #3c8a1e
    static let neg = Color(red: 0.847, green: 0.251, blue: 0.184)     // #d8402f
    static let amber = Color(red: 0.816, green: 0.541, blue: 0.071)   // #d08a12
    static let dark = Color(red: 0.082, green: 0.09, blue: 0.082)     // #151715
    static let darkMuted = Color(red: 0.545, green: 0.565, blue: 0.529)
    static let bg = Color(red: 0.906, green: 0.914, blue: 0.894)      // #e7e9e4

    #if os(macOS)
    static let radius: CGFloat = 28
    static let pad: CGFloat = 22
    static let gap: CGFloat = 16
    #else
    static let radius: CGFloat = 24
    static let pad: CGFloat = 16
    static let gap: CGFloat = 10
    #endif
}

/// Hintergrund: helles Grau mit weichen Grün-Flächen oben rechts.
struct AppBackground: View {
    var body: some View {
        ZStack {
            MT.bg
            RadialGradient(colors: [Color(red: 0.78, green: 0.9, blue: 0.59).opacity(0.55), .clear],
                           center: UnitPoint(x: 0.6, y: 0), startRadius: 0, endRadius: 600)
            RadialGradient(colors: [Color(red: 0.27, green: 0.43, blue: 0.31).opacity(0.3), .clear],
                           center: UnitPoint(x: 0.85, y: 0.15), startRadius: 0, endRadius: 420)
        }
        .ignoresSafeArea()
    }
}

enum CardStyle { case white, glass, warm, dark }

struct CardBackground: ViewModifier {
    var style: CardStyle
    func body(content: Content) -> some View {
        content
            .padding(MT.pad)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: MT.radius, style: .continuous))
            .shadow(color: .black.opacity(0.05), radius: 14, y: 8)
            .foregroundStyle(style == .dark ? Color.white : MT.ink)
    }

    @ViewBuilder private var background: some View {
        switch style {
        case .white: Color.white.opacity(0.85)
        case .glass:
            LinearGradient(colors: [.white.opacity(0.92), Color(red: 0.89, green: 0.93, blue: 0.84), Color(red: 0.76, green: 0.79, blue: 0.73)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        case .warm:
            LinearGradient(colors: [.white.opacity(0.92), Color(red: 0.98, green: 0.965, blue: 0.885)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        case .dark:
            ZStack {
                MT.dark
                RadialGradient(colors: [MT.lime.opacity(0.3), .clear], center: UnitPoint(x: 0.75, y: 0.8), startRadius: 0, endRadius: 220)
            }
        }
    }
}

extension View {
    func card(_ style: CardStyle = .white) -> some View { modifier(CardBackground(style: style)) }
}

/// Kartentitel + optionaler runder Pfeil-Knopf rechts.
struct CardHeader: View {
    var title: String
    var accent: String? = nil
    var dark = false
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(title).font(.system(size: 15, weight: .medium))
            if let accent {
                Text("· " + accent).font(.system(size: 12)).foregroundStyle(MT.neg)
            }
            Spacer()
            if let action {
                Button(action: action) {
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(dark ? MT.lime : Color.white))
                        .foregroundStyle(MT.ink)
                        .shadow(color: .black.opacity(dark ? 0 : 0.08), radius: 4, y: 2)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Kleiner Status-Punkt mit Text (z. B. „Live · vor 1 min“).
struct LiveLabel: View {
    var text: String
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(MT.lime).frame(width: 6, height: 6)
            Text(text).font(.system(size: 11.5))
        }
        .foregroundStyle(MT.darkMuted)
    }
}

/// ES | NQ Umschalter.
struct InstrumentPicker: View {
    @Environment(MakroStore.self) private var store

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Instrument.allCases) { sym in
                Button { store.instrument = sym } label: {
                    Text(sym.rawValue)
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Capsule().fill(store.instrument == sym ? Color.white : .clear))
                        .foregroundStyle(store.instrument == sym ? MT.ink : MT.muted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.white.opacity(0.55)))
    }
}

/// Zahlen deutsch formatiert (6.842,50).
enum Fmt {
    static func num(_ v: Double, _ digits: Int = 0) -> String {
        v.formatted(.number.precision(.fractionLength(digits)).locale(Locale(identifier: "de_DE")))
    }
    static func signed(_ v: Double, _ digits: Int = 0) -> String {
        (v > 0 ? "+" : v < 0 ? "−" : "") + num(abs(v), digits)
    }
    static func pct(_ v: Double) -> String { signed(v, 2) + " %" }

    private static let timeF: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "HH:mm"; return f
    }()
    private static let dayF: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "EE d.M."; return f
    }()
    /// 08:30
    static func time(_ d: Date) -> String { timeF.string(from: d) }
    /// Di 8.12.
    static func day(_ d: Date) -> String { dayF.string(from: d) }
    /// „vor 3 min“
    static func ago(_ d: Date?, now: Date = Date()) -> String {
        guard let d else { return "lädt …" }
        let s = Int(now.timeIntervalSince(d))
        return s < 60 ? "gerade eben" : s < 3600 ? "vor \(s / 60) min" : "vor \(s / 3600) h"
    }
}
