// Theme.swift – Farben und Bausteine im Look der PWA (weiße Karten auf hellgrauem Grund)

import SwiftUI

enum Theme {
    #if os(iOS)
    static let background = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let field = Color(uiColor: .tertiarySystemFill)
    #else
    static let background = Color(nsColor: .windowBackgroundColor)
    static let card = Color(nsColor: .controlBackgroundColor)
    static let field = Color(nsColor: .quaternaryLabelColor).opacity(0.5)
    #endif
    static let accent = Color(hex: "#0090ff")
    static let radius: CGFloat = 22
}

/// Weiße, abgerundete Karte (wie .panel / .stat in der PWA)
struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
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
        .frame(height: 8)
    }
}

/// Großer Seitenkopf: Titel + Untertitel (wie head() in views.js)
struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.largeTitle.bold())
                Text(subtitle).foregroundStyle(.secondary)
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
            .font(.caption)
            .foregroundStyle(.secondary)
            .labelStyle(ChipLabelStyle(color: project.color))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Theme.field, in: Capsule())
    }
}
struct ChipLabelStyle: LabelStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.foregroundStyle(color)
            configuration.title
        }
    }
}
