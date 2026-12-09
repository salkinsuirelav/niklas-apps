import SwiftUI

enum AppPage: String, CaseIterable, Identifiable {
    case overview = "Übersicht", macro = "Makro & COT", chart = "Chart", journal = "Journal", news = "News", claude = "Claude"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .macro: "globe"
        case .chart: "chart.bar"
        case .journal: "book.closed"
        case .news: "newspaper"
        case .claude: "sparkle"
        }
    }
    var shortName: String { self == .macro ? "Makro" : rawValue }
}

struct RootView: View {
    @State private var page: AppPage = .overview
    @State private var claudeAutoStart = false
    @Environment(MakroStore.self) private var store
    @AppStorage(Appearance.key) private var appearance = Appearance.auto.rawValue

    var body: some View {
        shell
            .onAppear { Appearance.apply(appearance) }
            .onChange(of: appearance) { _, v in Appearance.apply(v) }
    }

    @ViewBuilder private var shell: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            MacHeader(page: $page)
                .padding(.horizontal, 30).padding(.top, 14)
            ScrollView {
                content(page)
                    .id(page)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 10)), removal: .opacity))
                    .padding(.horizontal, 30).padding(.top, 12).padding(.bottom, 24)
            }
            .scrollIndicators(.never)
            // Inhalt blendet unter der Kopfzeile weich aus statt hart abgeschnitten zu werden.
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 28)
                    Color.black
                }
            }
            .animation(.smooth(duration: 0.3), value: page)
        }
        .background(AppBackground())
        .frame(minWidth: 1100, minHeight: 720)
        .focusEffectDisabled()
        .animation(.smooth(duration: 0.3), value: store.instrument)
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
                    .refreshable { await store.refresh() }
                }
            }
        }
        .tint(MT.ink)
        .sensoryFeedback(.selection, trigger: page)
        .sensoryFeedback(.selection, trigger: store.instrument)
        .animation(.smooth(duration: 0.3), value: store.instrument)
        #endif
    }

    @ViewBuilder private func content(_ p: AppPage) -> some View {
        switch p {
        case .overview: DashboardView(openChart: { page = .chart }, openMacro: { page = .macro }, openClaude: openClaude)
        case .macro: MacroPage(openClaude: openClaude)
        case .chart: ChartPage()
        case .journal: JournalPage()
        case .news: NewsPage()
        case .claude: ClaudePage(autoStart: $claudeAutoStart)
        }
    }

    private func openClaude() {
        claudeAutoStart = true
        page = .claude
    }
}

/// Uhrzeit hier + New York und US-Kassa-Status (wie die Uhr im Aenigma-Board).
struct SessionClock: View {
    var compact = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let s = Session.state(ctx.date)
            HStack(spacing: 10) {
                if !compact {
                    Text(Session.time(ctx.date, TimeZone.current)).monospacedDigit()
                    Text("NY " + Session.time(ctx.date, Session.ny)).monospacedDigit().foregroundStyle(MT.muted)
                }
                HStack(spacing: 5) {
                    Circle().fill(s.color).frame(width: 6, height: 6)
                    Text(s.label)
                }
                .foregroundStyle(MT.muted)
            }
            .font(.system(size: 11.5, weight: .medium))
        }
    }
}

enum Session {
    static let ny = TimeZone(identifier: "America/New_York") ?? .current
    static func time(_ d: Date, _ tz: TimeZone) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        f.timeZone = tz
        return f.string(from: d)
    }
    /// US-Kassa 9:30–16:00 ET, Premarket ab 4:00 ET, Mo–Fr.
    static func state(_ d: Date) -> (label: String, color: Color) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = ny
        let c = cal.dateComponents([.weekday, .hour, .minute], from: d)
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0), wd = c.weekday ?? 1
        let weekday = wd >= 2 && wd <= 6
        if weekday && m >= 570 && m < 960 { return ("US-Kassa offen", MT.pos) }
        if weekday && m >= 240 && m < 570 { return ("Premarket", MT.amber) }
        return ("US-Kassa zu", MT.muted)
    }
}

#if os(macOS)
struct MacHeader: View {
    @Binding var page: AppPage
    @Environment(MakroStore.self) private var store
    @Environment(\.openSettings) private var openSettings
    @Namespace private var nav
    @State private var spinning = false

    var body: some View {
        ZStack {
            HStack(spacing: 18) {
                HStack(alignment: .top, spacing: 2) {
                    Text("Mood").font(.system(size: 21, weight: .semibold)).tracking(-0.6)
                    Text("ES·NQ").font(.system(size: 9, weight: .medium)).foregroundStyle(MT.muted)
                }
                SessionClock()
                Spacer()
                HStack(spacing: 8) {
                    InstrumentPicker()
                    CircleButton(icon: "arrow.clockwise", rotation: spinning ? 360 : 0) {
                        Task {
                            withAnimation(.linear(duration: 0.8)) { spinning = true }
                            await store.refresh()
                            spinning = false
                        }
                    }
                    .help("Jetzt aktualisieren")
                    CircleButton(icon: "gearshape") { openSettings() }
                        .help("Einstellungen (⌘,)")
                }
            }
            HStack(spacing: 6) {
                ForEach(AppPage.allCases) { p in
                    Button { page = p } label: {
                        Label(p.shortName, systemImage: p.icon)
                            .font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .background {
                                if page == p {
                                    Capsule().fill(MT.ink).matchedGeometryEffect(id: "pill", in: nav)
                                } else {
                                    Capsule().fill(MT.surface(0.55))
                                }
                            }
                            .foregroundStyle(page == p ? MT.onInk : MT.ink)
                    }
                    .buttonStyle(.soft)
                    .focusable(false)
                    .keyboardShortcut(KeyEquivalent(Character("\(AppPage.allCases.firstIndex(of: p)! + 1)")), modifiers: .command)
                }
            }
            .animation(.snappy(duration: 0.3), value: page)
        }
        .foregroundStyle(MT.ink)
    }
}

struct CircleButton: View {
    var icon: String
    var rotation: Double = 0
    var action: () -> Void = {}
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium))
                .rotationEffect(.degrees(rotation))
                .frame(width: 36, height: 36)
                .background(Circle().fill(MT.surface(0.55)))
                .foregroundStyle(MT.ink)
        }
        .buttonStyle(.soft)
    }
}
#else
struct PhoneHeader: View {
    @Environment(JournalStore.self) private var journal
    @Environment(MakroStore.self) private var store
    @State private var settings = false
    var body: some View {
        HStack(spacing: 10) {
            Text("Mood").font(.system(size: 17, weight: .semibold)).tracking(-0.3)
            SessionClock(compact: true)
            Spacer()
            InstrumentPicker()
            Button { settings = true } label: {
                Image(systemName: "gearshape").font(.system(size: 14, weight: .medium))
                    .frame(width: 32, height: 32).background(Circle().fill(MT.surface(0.55)))
            }
            .buttonStyle(.soft)
        }
        .foregroundStyle(MT.ink)
        .padding(.top, 8)
        .sheet(isPresented: $settings) { SettingsView().environment(journal).environment(store) }
    }
}
#endif
