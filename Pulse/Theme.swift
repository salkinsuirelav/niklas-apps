// Theme.swift – Farben und Bausteine im Look der Health-PWA (gym/app.css, Glass-Design)
//
// Glass (Standard): farbiger, ruhiger Hintergrund + milchige Glas-Karten.
// Klassisch: heller/dunkler Grund mit weißen Karten. Umschalten unter „Mehr“ (pro Gerät).

import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255, opacity: alpha)
    }
    /// Eine Farbe für hell, eine für dunkel
    init(light: Color, dark: Color) {
        let l = UIColor(light), d = UIColor(dark)
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? d : l })
    }
}

enum Theme {
    static let accent = Color(light: Color(hex: 0xd9692b), dark: Color(hex: 0xf0955a))
    static let accentSoft = Color(light: Color(hex: 0xd9692b, alpha: 0.14), dark: Color(hex: 0xf0955a, alpha: 0.16))
    static let bg = Color(light: Color(hex: 0xf4f3ef), dark: Color(hex: 0x121211))
    static let glassBg = Color(light: Color(hex: 0xf2efea), dark: Color(hex: 0x0f0f12))
    static let card = Color(light: .white, dark: Color(hex: 0x20201e))
    static let glassCard = Color(light: Color.white.opacity(0.58), dark: Color(hex: 0x302e34, alpha: 0.48))
    static let line = Color(light: Color(hex: 0xe6e4de), dark: Color(hex: 0x2e2d2a))
    static let glassLine = Color(light: Color.white.opacity(0.75), dark: Color.white.opacity(0.12))
    static let hair = Color(light: Color(hex: 0x3c3228, alpha: 0.10), dark: Color.white.opacity(0.08))
    static let text = Color(light: Color(hex: 0x1c1c1a), dark: Color(hex: 0xecebe7))
    static let muted = Color(light: Color(hex: 0x85827a), dark: Color(hex: 0x9a978f))
    static let faint = Color(light: Color(hex: 0xb3b0a7), dark: Color(hex: 0x66635c))
    static let primary = Color(light: Color(hex: 0x1c1c1a), dark: Color(hex: 0xecebe7))
    static let primaryText = Color(light: .white, dark: Color(hex: 0x121211))
    static let danger = Color(light: Color(hex: 0xc2362f), dark: Color(hex: 0xef6b63))
}

/// Design pro Gerät: "glass" oder "classic"
enum Design { static let key = "gym-theme" }

/// Hintergrund: im Glass-Design vier weiche Farbflecken (wie body::before in der PWA)
struct AppBackground: View {
    @AppStorage(Design.key) private var design = "glass"
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if design == "glass" {
            GeometryReader { geo in
                let m = max(geo.size.width, geo.size.height)
                let dark = scheme == .dark
                ZStack {
                    Theme.glassBg
                    blob(dark ? Color(hex: 0xd9692b, alpha: 0.35) : Color(hex: 0xffa666, alpha: 0.55), m * 0.4, x: 0.12, y: 0.08, geo.size)
                    blob(dark ? Color(hex: 0x466edc, alpha: 0.30) : Color(hex: 0x78aaff, alpha: 0.40), m * 0.38, x: 0.92, y: 0.22, geo.size)
                    blob(dark ? Color(hex: 0xbe466e, alpha: 0.22) : Color(hex: 0xff7896, alpha: 0.30), m * 0.42, x: 0.70, y: 0.92, geo.size)
                    blob(dark ? Color(hex: 0x3c966e, alpha: 0.22) : Color(hex: 0x96dcb4, alpha: 0.35), m * 0.36, x: 0.08, y: 0.78, geo.size)
                }
            }
            .ignoresSafeArea()
        } else {
            Theme.bg.ignoresSafeArea()
        }
    }

    private func blob(_ c: Color, _ r: CGFloat, x: CGFloat, y: CGFloat, _ size: CGSize) -> some View {
        RadialGradient(colors: [c, c.opacity(0)], center: UnitPoint(x: x, y: y), startRadius: 0, endRadius: r)
    }
}

/// Karte (.card): Glas mit hellem Rand oder klassisch weiß
struct CardStyle: ViewModifier {
    @AppStorage(Design.key) private var design = "glass"
    var radius: CGFloat = 24
    var padding: CGFloat = 14
    var tint: Color? = nil

    func body(content: Content) -> some View {
        let glass = design == "glass"
        let shape = RoundedRectangle(cornerRadius: glass ? radius : 16, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if glass {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(Theme.glassCard)
                    if let tint { shape.fill(tint) }
                } else {
                    shape.fill(Theme.card)
                    if let tint { shape.fill(tint) }
                }
            }
            .overlay(shape.strokeBorder(glass ? Theme.glassLine : Theme.line, lineWidth: 1))
            .shadow(color: .black.opacity(glass ? 0.07 : 0.04), radius: glass ? 14 : 8, y: glass ? 6 : 2)
    }
}
extension View {
    func card(radius: CGFloat = 24, padding: CGFloat = 14, tint: Color? = nil) -> some View {
        modifier(CardStyle(radius: radius, padding: padding, tint: tint))
    }
}

/// Knöpfe: .btn (Glas-Pille) und .btn.primary (dunkel)
struct PillButtonStyle: ButtonStyle {
    var primary = false
    var wide = false
    var danger = false
    @AppStorage(Design.key) private var design = "glass"

    func makeBody(configuration: Configuration) -> some View {
        let glass = design == "glass"
        let shape = RoundedRectangle(cornerRadius: glass ? 999 : 12, style: .continuous)
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(primary ? Theme.primaryText : danger ? Theme.danger : Theme.text)
            .padding(.horizontal, 16)
            .padding(.vertical, wide ? 14 : 10)
            .frame(maxWidth: wide ? .infinity : nil)
            .background {
                if primary { shape.fill(Theme.primary) }
                else if glass { shape.fill(.ultraThinMaterial); shape.fill(Theme.glassCard) }
                else { shape.fill(Theme.card) }
            }
            .overlay { if !primary { shape.strokeBorder(glass ? Theme.glassLine : Theme.line) } }
            .shadow(color: .black.opacity(primary ? 0.18 : 0.06), radius: primary ? 9 : 6, y: primary ? 6 : 2)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.4), value: configuration.isPressed)
    }
}
extension ButtonStyle where Self == PillButtonStyle {
    static var pill: PillButtonStyle { PillButtonStyle() }
    static var primaryPill: PillButtonStyle { PillButtonStyle(primary: true) }
    static func pill(primary: Bool = false, wide: Bool = false, danger: Bool = false) -> PillButtonStyle { PillButtonStyle(primary: primary, wide: wide, danger: danger) }
}

/// Kleiner runder Icon-Knopf (.icon-btn)
struct IconButton: View {
    let symbol: String
    var size: CGFloat = 40
    var faint = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size > 34 ? 18 : 14, weight: .semibold))
                .foregroundStyle(faint ? Theme.faint : Theme.text)
                .frame(width: size, height: size)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
    }
}

/// Drücken = kurz kleiner werden
struct PressScale: ButtonStyle {
    var scale: CGFloat = 0.88
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.spring(duration: 0.25, bounce: 0.4), value: configuration.isPressed)
    }
}

/// Segment-Umschalter als Glas-Pille, die zur Auswahl gleitet (.seg)
struct Seg: View {
    let options: [(String, String)]   // (Wert, Beschriftung)
    @Binding var selection: String
    @Namespace private var ns
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { o in
                let on = o.0 == selection
                Button {
                    withAnimation(.spring(duration: 0.4, bounce: 0.25)) { selection = o.0 }
                } label: {
                    Text(o.1)
                        .font(.system(size: 14, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? Theme.text : Theme.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background {
                            if on {
                                Capsule().fill(scheme == .dark ? Color.white.opacity(0.16) : Color.white.opacity(0.85))
                                    .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
                                    .matchedGeometryEffect(id: "pill", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(.ultraThinMaterial, in: Capsule())
        .background(Theme.glassCard, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.glassLine))
    }
}

/// Seitenkopf: ‹ Titel/Untertitel › (.top)
struct TopHeader<Leading: View, Trailing: View>: View {
    let title: String
    var sub: String? = nil
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 8) {
            leading().frame(width: 40)
            VStack(spacing: 1) {
                Text(title).font(.system(size: 22, weight: .bold)).lineLimit(1)
                if let sub { Text(sub).font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(1) }
            }
            .frame(maxWidth: .infinity)
            .contentTransition(.numericText())
            trailing().frame(width: 40)
        }
        .padding(.top, 8).padding(.bottom, 12)
    }
}
extension TopHeader where Leading == EmptyView, Trailing == EmptyView {
    init(title: String, sub: String? = nil) {
        self.title = title; self.sub = sub; leading = { EmptyView() }; trailing = { EmptyView() }
    }
}

/// Kleine Überschrift über Listen (.label)
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 12, weight: .semibold)).tracking(0.5)
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 14).padding(.bottom, 6).padding(.horizontal, 4)
    }
}

/// Eingabefeld mit Einheit rechts (label > input + span)
struct UnitField: View {
    let placeholder: String
    @Binding var text: String
    let unit: String
    var decimal = true
    var body: some View {
        HStack(spacing: 6) {
            TextField(placeholder, text: $text)
                .keyboardType(decimal ? .decimalPad : .numberPad)
                .font(.system(size: 17, weight: .medium).monospacedDigit())
            Text(unit).font(.system(size: 13)).foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .background(Theme.glassCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.glassLine))
    }
}

/// Normales Textfeld im gleichen Look
struct GlassField: View {
    let placeholder: String
    @Binding var text: String
    var body: some View {
        TextField(placeholder, text: $text)
            .padding(.horizontal, 12).padding(.vertical, 11)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .background(Theme.glassCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.glassLine))
    }
}

/// Zeile in Listen (.row): ganze Breite antippbar
struct RowButton<Content: View>: View {
    let action: () -> Void
    @ViewBuilder var content: () -> Content
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 11).padding(.horizontal, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hair).frame(height: 1) }
    }
}

/// Leerer Zustand (.empty)
struct EmptyHint: View {
    var symbol: String? = nil
    let text: String
    var body: some View {
        VStack(spacing: 10) {
            if let symbol { Image(systemName: symbol).font(.system(size: 28)).foregroundStyle(Theme.faint) }
            Text(text).font(.system(size: 14)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 28).padding(.horizontal, 20)
    }
}

/// Kopf in Bottom-Sheets: Titel + Schließen
struct SheetHead: View {
    let title: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        HStack {
            Text(title).font(.system(size: 19, weight: .bold)).lineLimit(2)
            Spacer()
            IconButton(symbol: "xmark", size: 32) { dismiss() }
        }
        .padding(.bottom, 8)
    }
}

/// Inhalt eines Bottom-Sheets: Hintergrund, Abstände, scrollbar
struct SheetBody<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) { content() }
                .padding(.horizontal, 18).padding(.top, 20).padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .presentationBackground(.regularMaterial)
    }
}
