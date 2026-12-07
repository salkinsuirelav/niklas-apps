// Theme.swift – Farben und Bausteine im Look der PWA (weiße Karten auf hellgrauem Grund)

import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

enum Theme {
    #if os(iOS)
    static let background = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let field = Color(uiColor: .tertiarySystemFill)
    static let fieldBox = Color(uiColor: .tertiarySystemGroupedBackground)
    #else
    // Mac: Farben 1:1 aus dem PWA-Design (hero.css) – die System-Farben vom Mac sind
    // im Dunkelmodus fast gleich, dann sieht man keine Karten mehr.
    static let background = Color(light: "#f5f5f5", dark: "#060607")   // --h-bg
    static let card = Color(light: "#ffffff", dark: "#18181b")         // --h-surface
    static let field = Color(light: "#ebebec", dark: "#27272a")        // --h-default
    static let fieldBox = Color(light: "#efeff0", dark: "#232325")     // --h-surface-2
    #endif
    static let accent = Color(hex: "#0090ff")
    #if os(macOS)
    static let radius: CGFloat = 16      // --h-r-md
    #else
    static let radius: CGFloat = 18
    #endif
}

/// Feste Abstände, damit alle Seiten gleich aussehen
enum Gap {
    static let section: CGFloat = 20   // zwischen Blöcken (Kopf, Karten-Gruppen, Abschnitte)
    static let head: CGFloat = 10      // Überschrift → erstes Element
    static let item: CGFloat = 8       // zwischen Karten
    #if os(macOS)
    static let page: CGFloat = 32      // Seitenrand links/rechts (hero: main { padding: 0 32px 40px })
    #else
    static let page: CGFloat = 16
    #endif
}

/// Seitenrand + Breite. iPhone: schmal und mittig. Mac: wie die PWA am Desktop – links bündig,
/// so breit wie das Fenster (optional mit Obergrenze `mac`, damit Text nicht endlos lang wird).
struct PageLayout: ViewModifier {
    var maxWidth: CGFloat = 760
    var mac: CGFloat = .infinity
    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .padding(.horizontal, Gap.page)
            .frame(maxWidth: mac, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        #else
        content
            .padding(.horizontal, Gap.page)
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
        #endif
    }
}
extension View {
    func page(maxWidth: CGFloat = 760, mac: CGFloat = .infinity) -> some View { modifier(PageLayout(maxWidth: maxWidth, mac: mac)) }
}

/// Farbe mit eigenem Wert für Hell und Dunkel (wie die CSS-Variablen der PWA)
extension Color {
    init(light: String, dark: String) {
        #if os(iOS)
        let l = UIColor(Color(hex: light)), d = UIColor(Color(hex: dark))
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? d : l })
        #else
        let l = NSColor(Color(hex: light)), d = NSColor(Color(hex: dark))
        self.init(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? d : l })
        #endif
    }
}

// MARK: - Hell / Dunkel / Auto (Einstellungen → Darstellung)

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String { ["system": "Auto", "light": "Hell", "dark": "Dunkel"][rawValue] ?? rawValue }
    var symbol: String { ["system": "circle.lefthalf.filled", "light": "sun.max", "dark": "moon"][rawValue] ?? "circle" }

    /// Auf alle Fenster anwenden – auch auf offene Blätter. (preferredColorScheme(nil) springt
    /// auf dem iPhone nicht zuverlässig zurück auf „System“, darum direkt am Fenster.)
    func apply() {
        #if os(iOS)
        let style: UIUserInterfaceStyle = self == .dark ? .dark : (self == .light ? .light : .unspecified)
        for scene in UIApplication.shared.connectedScenes {
            guard let ws = scene as? UIWindowScene else { continue }
            for w in ws.windows { w.overrideUserInterfaceStyle = style }
        }
        #else
        NSApplication.shared.appearance = self == .dark ? NSAppearance(named: .darkAqua) : (self == .light ? NSAppearance(named: .aqua) : nil)
        #endif
    }
}

/// Schriftgrößen wie in der PWA (app.css). Feste Größen statt .title3 & Co.,
/// weil die System-Stile auf dem iPhone deutlich größer sind als die Web-App.
extension Font {
    #if os(macOS)
    // Mac wie die PWA am Desktop (hero.css): Grundschrift 14, Kopf 20, Abschnitte 16
    static let pageTitle = Font.system(size: 20, weight: .semibold)    // .head h1 (Desktop)
    static let sectionTitle = Font.system(size: 16, weight: .semibold) // .tsec-title
    static let cardHeading = Font.system(size: 14, weight: .semibold)
    static let taskTitle = Font.system(size: 14, weight: .medium)
    static let body15 = Font.system(size: 14)                          // body { font-size: 14px }
    static let small = Font.system(size: 13)
    static let meta = Font.system(size: 12)
    static let statValue = Font.system(size: 16, weight: .semibold)    // .daystats b
    static let bigNumber = Font.system(size: 24, weight: .semibold)    // .stat .big
    #else
    static let pageTitle = Font.system(size: 28, weight: .bold)        // .head h1 (Handy)
    static let sectionTitle = Font.system(size: 18, weight: .bold)     // „Projekt-Aufgaben“
    static let cardHeading = Font.system(size: 15, weight: .semibold)  // Überschrift in einer Karte
    static let taskTitle = Font.system(size: 15, weight: .medium)      // .tcard .t
    static let body15 = Font.system(size: 15)                          // body { font: 15px }
    static let small = Font.system(size: 13)                           // Untertitel, Zeiten
    static let meta = Font.system(size: 12)                            // Chips, Labels
    static let statValue = Font.system(size: 17, weight: .semibold)    // .daystats b
    static let bigNumber = Font.system(size: 26, weight: .semibold)    // .stat .big (Handy)
    #endif
}

/// Weiße, abgerundete Karte (wie .panel / .stat in der PWA)
struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .shadow(color: .black.opacity(0.04), radius: 6, y: 1)
    }
}
extension View {
    func card() -> some View { modifier(CardBackground()) }
}

/// Dünner Fortschrittsbalken
struct ProgressBar: View {
    let value: Double          // 0…1
    var color: Color = Theme.accent
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.15))
                Capsule().fill(color).frame(width: g.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: 6)
    }
}

/// Kleiner Umschalter wie .seg.mini in der PWA: graue Kapsel 32 hoch, gewählter Teil als weiße Kapsel
struct MiniSeg: View {
    let options: [(Int, String)]
    @Binding var selection: Int
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                let v = options[i].0
                Button { selection = v } label: {
                    Text(options[i].1)
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 10)
                        .frame(minWidth: 40, minHeight: 26)
                        .background {
                            if selection == v {
                                Capsule().fill(Theme.card).shadow(color: .black.opacity(0.08), radius: 1.5, y: 1)
                            }
                        }
                        .hoverTint(Capsule(), selection == v ? 0 : 0.06)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Theme.field, in: Capsule())
    }
}

/// Großer Seitenkopf: Titel + Untertitel (wie head() in views.js)
struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing
    var body: some View {
        #if os(macOS)
        // Desktop-Kopf (hero.css): Titel 20 + Untertitel 14 in einer Zeile, Knöpfe rechts, 72 hoch
        HStack(alignment: .center, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).font(.pageTitle).lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            trailing
        }
        .frame(height: 56)
        .padding(.top, 16)
        #else
        // iPhone: Knöpfe rechts behalten ihre Breite (kein Umbruch), Titel wird notfalls etwas kleiner
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.pageTitle).lineLimit(1).minimumScaleFactor(0.7)
                Text(subtitle).font(.small).foregroundStyle(.secondary).lineLimit(1)
            }
            .layoutPriority(0)
            Spacer(minLength: 8)
            trailing.fixedSize().layoutPriority(1)
        }
        .padding(.top, 8)
        #endif
    }
}
extension PageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String) { self.init(title: title, subtitle: subtitle, trailing: { EmptyView() }) }
}

/// Kleiner Chip mit Projekt-Symbol + Name
struct ProjectChip: View {
    let project: Project
    var body: some View {
        Label(project.name, systemImage: project.symbol)
            .font(.meta)
            .foregroundStyle(.secondary)
            .labelStyle(ChipLabelStyle(color: project.color))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Theme.field, in: Capsule())
    }
}
struct ChipLabelStyle: LabelStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.foregroundStyle(color)
            configuration.title
        }
    }
}

/// Kleines graues Label in Großbuchstaben (wie .stat .lbl / .panel h4 in der PWA)
struct CardLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .medium))
            .kerning(0.9)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
}

/// Pillen-Umschalter wie .tabs in der PWA (graue Pille, gewählter Teil als Karte)
struct PillSegment: View {
    let options: [(String, String)]     // (Wert, Beschriftung)
    @Binding var selection: String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                let o = options[i]
                let on = o.0 == selection
                Button { withAnimation(.snappy(duration: 0.2)) { selection = o.0 } } label: {
                    Text(o.1)
                        .font(.system(size: 13, weight: on ? .medium : .regular))
                        .foregroundStyle(on ? Color.primary : Color.secondary)
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .background {
                            if on {
                                Capsule().fill(Theme.card).shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                            }
                        }
                        .hoverTint(Capsule(), on ? 0 : 0.06)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Theme.field, in: Capsule())
    }
}

/// Knopf im Seitenkopf (.head .btn: 32 hoch, Pille; primary = blau)
struct HeadButton: View {
    let title: String
    var symbol: String = ""
    var primary = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if symbol.isEmpty { Text(title) } else { Label(title, systemImage: symbol) }
            }
                .font(.system(size: 14, weight: .medium))
                .padding(.horizontal, 12)
                .frame(height: 32)
                .foregroundStyle(primary ? Color.white : Color.primary)
                .background(primary ? Theme.accent : Theme.field, in: Capsule())
                .hoverTint(Capsule(), color: primary ? .white : .primary, primary ? 0.12 : 0.07)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Hover-Effekte (wie :hover in der PWA, nur mit Maus/Trackpad sichtbar)

/// Fläche beim Drüberfahren leicht einfärben (.btn:hover, .row:hover …)
struct HoverTint<S: Shape>: ViewModifier {
    let shape: S
    var color: Color = .primary
    var amount: Double = 0.06
    @State private var hover = false
    func body(content: Content) -> some View {
        content
            .overlay { shape.fill(color.opacity(hover ? amount : 0)).allowsHitTesting(false) }
            .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}

/// Karte beim Drüberfahren anheben (Schatten wie .pcard:hover)
struct HoverLift: ViewModifier {
    @State private var hover = false
    func body(content: Content) -> some View {
        content
            .shadow(color: .black.opacity(hover ? 0.12 : 0), radius: hover ? 16 : 0, y: hover ? 8 : 0)
            .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}

extension View {
    func hoverTint<S: Shape>(_ shape: S, color: Color = .primary, _ amount: Double = 0.06) -> some View {
        modifier(HoverTint(shape: shape, color: color, amount: amount))
    }
    func hoverLift() -> some View { modifier(HoverLift()) }
}

// MARK: - Laufende Linie um eine Karte (Timer läuft oder Claude arbeitet)

extension Theme {
    /// Claude-Orange für alles, was Claude gerade macht
    static let claude = Color(hex: "#d97757")
}

/// Ein heller Lichtstreifen läuft am Rand der Karte entlang. Darunter ein ruhiger, blasser Rand.
struct RunningBorder: ViewModifier {
    let active: Bool
    var color: Color = Theme.accent
    var radius: CGFloat = Theme.radius
    var lineWidth: CGFloat = 2

    func body(content: Content) -> some View {
        content.overlay {
            if active {
                let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
                // 30 Bilder pro Sekunde reichen und schonen den Akku
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                    let t = ctx.date.timeIntervalSinceReferenceDate
                    let angle = t.truncatingRemainder(dividingBy: 2.6) / 2.6 * 360
                    ZStack {
                        shape.strokeBorder(color.opacity(0.22), lineWidth: lineWidth)
                        shape.strokeBorder(
                            AngularGradient(stops: [
                                .init(color: color.opacity(0), location: 0),
                                .init(color: color.opacity(0), location: 0.6),
                                .init(color: color, location: 0.92),
                                .init(color: color.opacity(0), location: 1),
                            ], center: .center, angle: .degrees(angle)),
                            lineWidth: lineWidth)
                    }
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
    }
}

extension View {
    func runningBorder(_ active: Bool, color: Color = Theme.accent, radius: CGFloat = Theme.radius) -> some View {
        modifier(RunningBorder(active: active, color: color, radius: radius))
    }
}
