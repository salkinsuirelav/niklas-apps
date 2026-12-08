import SwiftUI

enum AppPage: String, CaseIterable, Identifiable {
    case overview = "Übersicht", macro = "Makro & COT", chart = "Chart", claude = "Claude"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .macro: "globe"
        case .chart: "chart.bar"
        case .claude: "sparkle"
        }
    }
    var shortName: String { self == .macro ? "Makro" : rawValue }
}

struct RootView: View {
    @State private var page: AppPage = .overview

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            MacHeader(page: $page)
                .padding(.horizontal, 30).padding(.top, 14)
            ScrollView {
                content(page).padding(.horizontal, 30).padding(.bottom, 24)
            }
            .scrollIndicators(.never)
        }
        .background(AppBackground())
        .frame(minWidth: 1100, minHeight: 720)
        #else
        TabView(selection: $page) {
            ForEach(AppPage.allCases) { p in
                Tab(p.shortName, systemImage: p.icon, value: p) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            PhoneHeader()
                            content(p)
                        }
                        .padding(.horizontal, 16).padding(.bottom, 24)
                    }
                    .scrollIndicators(.never)
                    .background(AppBackground())
                }
            }
        }
        .tint(MT.ink)
        #endif
    }

    @ViewBuilder private func content(_ p: AppPage) -> some View {
        switch p {
        case .overview: DashboardView(openChart: { page = .chart }, openMacro: { page = .macro })
        case .macro: PlaceholderView(title: "Makro & COT", text: "Kommt mit den echten Kalender- und COT-Daten.")
        case .chart: PlaceholderView(title: "Chart", text: "Kerzen und Gamma-Levels kommen nach Zero Gamma.")
        case .claude: PlaceholderView(title: "Claude", text: "Die Claude-Analyse kommt zum Schluss.")
        }
    }
}

#if os(macOS)
struct MacHeader: View {
    @Binding var page: AppPage
    @Environment(MakroStore.self) private var store

    var body: some View {
        ZStack {
            HStack {
                HStack(alignment: .top, spacing: 2) {
                    Text("Makro Terminal").font(.system(size: 21, weight: .semibold)).tracking(-0.6)
                    Text("ES·NQ").font(.system(size: 9, weight: .medium)).foregroundStyle(MT.muted)
                }
                Spacer()
                HStack(spacing: 8) {
                    InstrumentPicker()
                    CircleButton(icon: "bell")
                    CircleButton(icon: "arrow.clockwise") { Task { await store.refresh() } }
                }
            }
            HStack(spacing: 6) {
                ForEach(AppPage.allCases) { p in
                    Button { page = p } label: {
                        Label(p.rawValue, systemImage: p.icon)
                            .font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(Capsule().fill(page == p ? MT.ink : Color.white.opacity(0.55)))
                            .foregroundStyle(page == p ? Color.white : MT.ink)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .foregroundStyle(MT.ink)
    }
}

struct CircleButton: View {
    var icon: String
    var action: () -> Void = {}
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium))
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.white.opacity(0.55)))
                .foregroundStyle(MT.ink)
        }
        .buttonStyle(.plain)
    }
}
#else
struct PhoneHeader: View {
    var body: some View {
        HStack {
            Text("Makro Terminal").font(.system(size: 17, weight: .semibold)).tracking(-0.3)
            Spacer()
            InstrumentPicker()
        }
        .foregroundStyle(MT.ink)
        .padding(.top, 8)
    }
}
#endif

struct PlaceholderView: View {
    var title: String
    var text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 15, weight: .medium))
            Text(text).font(.system(size: 13)).foregroundStyle(MT.muted)
        }
        .card()
        .frame(height: 140)
        .padding(.top, 24)
    }
}
