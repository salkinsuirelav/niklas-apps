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
    static let radius: CGFloat = 18
}

/// Feste Abstände, damit alle Seiten gleich aussehen
enum Gap {
    static let section: CGFloat = 20   // zwischen Blöcken (Kopf, Karten-Gruppen, Abschnitte)
    static let head: CGFloat = 10      // Überschrift → erstes Element
    static let item: CGFloat = 8       // zwischen Karten
    #if os(macOS)
    static let page: CGFloat = 36      // Seitenrand links/rechts (main { padding: 28px 36px } am Desktop)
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
            .padding(.top, 12)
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
    static let pageTitle = Font.system(size: 30, weight: .bold)        // .head h1 (Desktop)
    #else
    static let pageTitle = Font.system(size: 28, weight: .bold)        // .head h1 (Handy)
    #endif
    static let sectionTitle = Font.system(size: 18, weight: .bold)     // „Projekt-Aufgaben“
    static let cardHeading = Font.system(size: 15, weight: .semibold)  // Überschrift in einer Karte
    static let taskTitle = Font.system(size: 15, weight: .medium)      // .tcard .t
    static let body15 = Font.system(size: 15)                          // body { font: 15px }
    static let small = Font.system(size: 13)                           // Untertitel, Zeiten
    static let meta = Font.system(size: 12)                            // Chips, Labels
    static let statValue = Font.system(size: 17, weight: .semibold)    // .daystats b
    static let bigNumber = Font.system(size: 26, weight: .semibold)    // .stat .big (Handy)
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

/// Großer Seitenkopf: Titel + Untertitel (wie head() in views.js)
struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.pageTitle)
                Text(subtitle).font(.small).foregroundStyle(.secondary)
            }
            Spacer()
            trailing
        }
        .padding(.top, 8)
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
