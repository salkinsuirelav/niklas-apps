import SwiftUI

/// Seite „News“: Top-Meldungen mit Bild, „Neueste Meldungen“ zweispaltig mit Rubriken und Eilmeldungen,
/// rechts Zentralbanken (Leitzins, letzte Änderung, nächste Sitzung) und die wichtigsten US-Termine.
struct NewsPage: View {
    @Environment(MakroStore.self) private var store
    @Environment(\.openURL) private var openURL
    @AppStorage("newsSaved") private var savedData = Data()
    @AppStorage("newsFilter") private var filter = NewsPage.all
    @State private var query = ""
    @State private var limit = 40
    private var og = OgImageCache.shared

    static let all = "Alle", hot = "Eilmeldungen", saved = "Gemerkt"

    var body: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            PageTitle(title: "News", sub: subtitle)
            #if os(macOS)
            HStack(alignment: .top, spacing: MT.gap) {
                VStack(spacing: MT.gap) {
                    if !featured.isEmpty {
                        HStack(alignment: .top, spacing: MT.gap) {
                            ForEach(featured) { n in FeaturedNewsCard(item: n, image: imageURL(n), saved: isSaved(n), toggleSave: { toggleSave(n) }) }
                        }
                    }
                    latest
                }
                // Nur so hoch wie der Inhalt (Karten strecken sich sonst auf die Höhe der Meldungsliste).
                VStack(spacing: MT.gap) {
                    CentralBanksCard()
                    KeyEventsCard()
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 330)
            }
            #else
            if !featured.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: MT.gap) {
                        ForEach(featured) { n in FeaturedNewsCard(item: n, image: imageURL(n), saved: isSaved(n), toggleSave: { toggleSave(n) }).frame(width: 290) }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollIndicators(.never)
                .scrollClipDisabled()
            }
            latest
            CentralBanksCard()
            KeyEventsCard()
            #endif
        }
        .environment(\.cardLift, false)
        .task(id: store.newsUpdated) { await og.load(Array(featured) + Array(shown.prefix(16))) }
    }

    // MARK: Daten

    private var subtitle: String {
        let day = store.news.filter { -$0.time.timeIntervalSinceNow < 86400 }.count
        let sources = Set(store.news.map(\.source)).count
        if store.news.isEmpty { return store.newsError ?? "Meldungen werden geladen …" }
        return "\(day) Meldungen in 24 h aus \(sources) Quellen · aktualisiert \(Fmt.ago(store.newsUpdated))"
    }

    /// Drei Top-Meldungen der letzten 12 h: Eilmeldungen und Makro zuerst, mit Bild bevorzugt, je Quelle höchstens eine.
    private var featured: [NewsItem] {
        let recent = store.news.filter { -$0.time.timeIntervalSinceNow < 12 * 3600 }
        func score(_ n: NewsItem) -> Double {
            var s = 0.0
            if n.breaking { s += 3 }
            if n.category == .makro || n.category == .maerkte { s += 1.5 }
            if n.image != nil || og.map[n.id] != nil { s += 2 }
            s -= -n.time.timeIntervalSinceNow / 3600 * 0.4
            return s
        }
        var sources = Set<String>()
        var out: [NewsItem] = []
        for n in recent.sorted(by: { score($0) > score($1) }) where sources.insert(n.source).inserted {
            out.append(n)
            if out.count == 3 { break }
        }
        return out.sorted { $0.time > $1.time }
    }

    private var savedItems: [NewsItem] { (try? JSONDecoder().decode([NewsItem].self, from: savedData)) ?? [] }
    private func isSaved(_ n: NewsItem) -> Bool { savedItems.contains { $0.id == n.id } }
    private func toggleSave(_ n: NewsItem) {
        var s = savedItems
        if let i = s.firstIndex(where: { $0.id == n.id }) { s.remove(at: i) } else { s.insert(n, at: 0) }
        savedData = (try? JSONEncoder().encode(Array(s.prefix(200)))) ?? Data()
    }

    private func imageURL(_ n: NewsItem) -> URL? { n.imageURL ?? og.map[n.id].flatMap(URL.init(string:)) }

    /// Liste nach Rubrik und Suche. Unter „Alle“ ohne die Top-Meldungen (stehen schon oben).
    private var shown: [NewsItem] {
        var list: [NewsItem]
        switch filter {
        case NewsPage.saved: list = savedItems
        case NewsPage.hot: list = store.news.filter(\.breaking)
        case NewsPage.all:
            let top = Set(featured.map(\.id))
            list = query.isEmpty ? store.news.filter { !top.contains($0.id) } : store.news
        default: list = store.news.filter { $0.category.rawValue == filter }
        }
        let q = query.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            list = list.filter { $0.title.localizedCaseInsensitiveContains(q) || $0.summary.localizedCaseInsensitiveContains(q) || $0.source.localizedCaseInsensitiveContains(q) }
        }
        return list
    }

    // MARK: Neueste Meldungen

    private var latest: some View {
        let list = shown
        #if os(macOS)
        let columns = [GridItem(.flexible(), spacing: 18, alignment: .top), GridItem(.flexible(), spacing: 18, alignment: .top)]
        #else
        let columns = [GridItem(.flexible(), alignment: .top)]
        #endif
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Neueste Meldungen").font(.system(size: 15, weight: .medium))
                Text("\(list.count)").font(.system(size: 12)).foregroundStyle(MT.muted)
                Spacer()
                searchField
            }
            chips
            if list.isEmpty {
                Text(filter == NewsPage.saved ? "Noch nichts gemerkt. Tippe bei einer Meldung auf das Lesezeichen." : store.news.isEmpty ? (store.newsError ?? "Meldungen werden geladen …") : "Keine Meldungen für diese Auswahl.")
                    .font(.system(size: 13)).foregroundStyle(MT.muted).padding(.vertical, 18)
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 0) {
                    ForEach(list.prefix(limit)) { n in
                        NewsRow(item: n, image: imageURL(n), saved: isSaved(n), toggleSave: { toggleSave(n) })
                    }
                }
                if list.count > limit {
                    Button { withAnimation(.smooth) { limit += 40 } } label: {
                        Text("Mehr laden (\(list.count - limit))").font(.system(size: 12.5, weight: .medium))
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .background(Capsule().fill(MT.shade(0.05)))
                    }
                    .buttonStyle(.soft)
                }
            }
        }
        .card()
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(MT.muted)
            TextField("Suchen", text: $query).textFieldStyle(.plain).font(.system(size: 12.5))
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(MT.muted) }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 11).frame(width: 190, height: 30)
        .background(Capsule().fill(MT.shade(0.05)))
    }

    private var chips: some View {
        let hotCount = store.news.filter(\.breaking).count
        let options = [NewsPage.all] + (hotCount > 0 ? [NewsPage.hot] : []) + NewsCategory.allCases.map(\.rawValue) + [NewsPage.saved]
        return ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(options, id: \.self) { o in
                    let on = filter == o
                    Button { withAnimation(.snappy(duration: 0.2)) { filter = o; limit = 40 } } label: {
                        HStack(spacing: 5) {
                            if o == NewsPage.hot { Image(systemName: "bolt.fill").font(.system(size: 9)) }
                            if o == NewsPage.saved { Image(systemName: "bookmark.fill").font(.system(size: 9)) }
                            Text(o == NewsPage.hot ? "Eilmeldungen \(hotCount)" : o)
                        }
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 11).frame(height: 28)
                        .background(Capsule().fill(on ? MT.ink : MT.shade(0.05)))
                        .foregroundStyle(on ? MT.onInk : (o == NewsPage.hot ? MT.neg : MT.ink))
                    }
                    .buttonStyle(.soft)
                }
            }
        }
        .scrollIndicators(.never)
    }
}

// MARK: - Bausteine

/// Rubrik in Großbuchstaben (MÄRKTE, MAKRO …) in Rubrikfarbe.
struct NewsCategoryTag: View {
    var category: NewsCategory
    var body: some View {
        Text(category.rawValue.uppercased()).font(.system(size: 10, weight: .bold)).tracking(0.7).foregroundStyle(category.color)
    }
}

struct BreakingTag: View {
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "bolt.fill").font(.system(size: 8))
            Text("EILMELDUNG").font(.system(size: 9.5, weight: .bold)).tracking(0.6)
        }
        .padding(.horizontal, 6).padding(.vertical, 2.5)
        .background(Capsule().fill(MT.neg.opacity(0.13)))
        .foregroundStyle(MT.neg)
    }
}

/// Bild der Meldung; ohne Bild eine Fläche in Rubrikfarbe mit Symbol.
struct NewsImage: View {
    var url: URL?
    var category: NewsCategory
    var iconSize: CGFloat = 26
    var body: some View {
        ZStack {
            LinearGradient(colors: [category.color.opacity(0.32), category.color.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: category.icon).font(.system(size: iconSize, weight: .light)).foregroundStyle(category.color.opacity(0.8))
            if let url {
                AsyncImage(url: url, transaction: Transaction(animation: .smooth(duration: 0.3))) { phase in
                    if let img = phase.image {
                        Color.clear.overlay { img.resizable().scaledToFill() }.clipped().transition(.opacity)
                    }
                }
            }
        }
        .clipped()
    }
}

struct BookmarkButton: View {
    var saved: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: saved ? "bookmark.fill" : "bookmark").font(.system(size: 12, weight: .medium))
                .foregroundStyle(saved ? MT.ink : MT.muted)
                .frame(width: 26, height: 26)
        }
        .buttonStyle(.soft)
        .help(saved ? "Nicht mehr merken" : "Merken")
    }
}

/// Top-Meldung mit großem Bild.
struct FeaturedNewsCard: View {
    var item: NewsItem
    var image: URL?
    var saved: Bool
    var toggleSave: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NewsImage(url: image, category: item.category, iconSize: 34)
                .frame(height: 150).frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    NewsCategoryTag(category: item.category)
                    if item.breaking { BreakingTag() }
                    Spacer(minLength: 0)
                    Text(Fmt.ago(item.time)).font(.system(size: 11)).foregroundStyle(MT.muted)
                }
                Text(item.title).font(.system(size: 16, weight: .semibold)).tracking(-0.2)
                    .lineLimit(3).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                if !item.summary.isEmpty {
                    Text(item.summary).font(.system(size: 12.5)).foregroundStyle(MT.muted).lineLimit(2)
                }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Text(item.source).font(.system(size: 11.5, weight: .medium))
                    if let a = item.author { Text("· " + a).font(.system(size: 11.5)).foregroundStyle(MT.muted).lineLimit(1) }
                    Spacer(minLength: 0)
                    BookmarkButton(saved: saved, action: toggleSave)
                }
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: 340)
        .background(MT.surface(0.85))
        .clipShape(RoundedRectangle(cornerRadius: MT.radius, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 14, y: 8)
        .foregroundStyle(MT.ink)
        .contentShape(RoundedRectangle(cornerRadius: MT.radius, style: .continuous))
        .onTapGesture { open() }
        .hoverLift()
        .contextMenu { NewsMenu(item: item, saved: saved, toggleSave: toggleSave) }
        #if os(macOS)
        .pointerStyle(.link)
        #endif
    }

    private func open() { if let u = URL(string: item.link) { openURL(u) } }
}

/// Zeile in „Neueste Meldungen“: Uhrzeit, Rubrik, Titel, Quelle, Vorschaubild, Lesezeichen.
struct NewsRow: View {
    var item: NewsItem
    var image: URL?
    var saved: Bool
    var toggleSave: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(Fmt.time(item.time)).font(.system(size: 12, weight: .medium)).monospacedDigit()
                .foregroundStyle(MT.muted).frame(width: 38, alignment: .leading).padding(.top, 1)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    NewsCategoryTag(category: item.category)
                    if item.breaking { BreakingTag() }
                }
                Text(item.title).font(.system(size: 13.5, weight: .semibold)).lineLimit(3)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 4) {
                    Text(item.source).fontWeight(.medium)
                    Text("· " + Fmt.ago(item.time))
                }
                .font(.system(size: 11)).foregroundStyle(MT.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 4) {
                if image != nil {
                    NewsImage(url: image, category: item.category, iconSize: 16)
                        .frame(width: 76, height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                BookmarkButton(saved: saved, action: toggleSave)
            }
        }
        .padding(.vertical, 11).padding(.horizontal, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(MT.line).frame(height: 1) }
        .contentShape(Rectangle())
        .onTapGesture { if let u = URL(string: item.link) { openURL(u) } }
        .hoverRow()
        .contextMenu { NewsMenu(item: item, saved: saved, toggleSave: toggleSave) }
    }
}

struct NewsMenu: View {
    var item: NewsItem
    var saved: Bool
    var toggleSave: () -> Void
    @Environment(\.openURL) private var openURL
    var body: some View {
        if let u = URL(string: item.link) {
            Button("Im Browser öffnen", systemImage: "safari") { openURL(u) }
            ShareLink("Teilen …", item: u)
        }
        Button(saved ? "Nicht mehr merken" : "Merken", systemImage: saved ? "bookmark.slash" : "bookmark", action: toggleSave)
    }
}

// MARK: - Seitenleiste

struct CentralBanksCard: View {
    @Environment(MakroStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardHeader(title: "Zentralbanken")
            Text("Leitzinsen und nächste Sitzungen").font(.system(size: 12)).foregroundStyle(MT.muted).padding(.top, 3)
            if store.banks.isEmpty {
                Text(store.calendarError ?? "Wird geladen …").font(.system(size: 13))
                    .foregroundStyle(store.calendarError == nil ? MT.muted : MT.neg).padding(.vertical, 16)
            } else {
                VStack(spacing: 0) {
                    ForEach(store.banks) { row($0) }
                }
                .padding(.top, 8)
            }
        }
        .card()
    }

    private func row(_ b: CentralBanks.Bank) -> some View {
        let soon = b.next.map { $0.timeIntervalSinceNow < 7 * 86400 } ?? false
        return HStack(spacing: 10) {
            Text(b.flag).font(.system(size: 20))
            VStack(alignment: .leading, spacing: 2) {
                Text(b.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(nextText(b)).font(.system(size: 11)).foregroundStyle(soon ? MT.amber : MT.muted).lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text(b.rate.map { Fmt.num($0, 2) + " %" } ?? "–").font(.system(size: 15, weight: .semibold)).monospacedDigit()
                Text(changeText(b.change)).font(.system(size: 11, weight: .medium)).foregroundStyle(changeColor(b.change))
            }
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) { Rectangle().fill(MT.line).frame(height: 1) }
    }

    private func nextText(_ b: CentralBanks.Bank) -> String {
        guard let n = b.next else { return b.last.map { "Zuletzt " + Fmt.day($0) } ?? "" }
        var t = "Nächste " + Fmt.day(n)
        if let f = b.forecast, let r = b.rate, abs(f - r) > 0.001 { t += " · erw. " + Fmt.num(f, 2) + " %" }
        return t
    }

    private func changeText(_ c: Double?) -> String {
        guard let c else { return " " }
        let bp = Int((c * 100).rounded())
        return bp == 0 ? "unverändert" : (bp > 0 ? "+" : "−") + "\(abs(bp)) bp"
    }

    private func changeColor(_ c: Double?) -> Color {
        guard let c, abs(c) > 0.001 else { return MT.muted }
        return c < 0 ? MT.pos : MT.neg
    }
}

/// Die nächsten ★★★-Termine (USA) aus dem Wirtschaftskalender.
struct KeyEventsCard: View {
    @Environment(MakroStore.self) private var store

    var body: some View {
        let now = Date()
        let list = store.events.filter { $0.importance >= 3 && $0.date > now.addingTimeInterval(-3600) && $0.date < now.addingTimeInterval(4 * 86400) }
            .sorted { $0.date < $1.date }.prefix(6)
        VStack(alignment: .leading, spacing: 0) {
            CardHeader(title: "Wichtige Termine")
            Text("USA ★★★ · nächste 4 Tage").font(.system(size: 12)).foregroundStyle(MT.muted).padding(.top, 3)
            if list.isEmpty {
                Text(store.events.isEmpty ? (store.calendarError ?? "Termine werden geladen …") : "Keine Top-Termine in den nächsten Tagen.")
                    .font(.system(size: 13)).foregroundStyle(store.events.isEmpty && store.calendarError != nil ? MT.neg : MT.muted).padding(.vertical, 14)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(list)) { e in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(Fmt.day(e.date)).font(.system(size: 10.5)).foregroundStyle(MT.muted)
                                Text(Fmt.time(e.date)).font(.system(size: 12.5, weight: .medium)).monospacedDigit()
                            }
                            .frame(width: 58, alignment: .leading)
                            Text(e.name).font(.system(size: 12.5)).lineLimit(2)
                            Spacer(minLength: 0)
                            if let a = e.actual, !a.isEmpty {
                                Text(a).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                            } else if !e.forecast.isEmpty && e.forecast != "–" {
                                Text("erw. " + e.forecast).font(.system(size: 11)).foregroundStyle(MT.muted)
                            }
                        }
                        .padding(.vertical, 8)
                        .overlay(alignment: .bottom) { Rectangle().fill(MT.line).frame(height: 1) }
                    }
                }
                .padding(.top, 6)
            }
        }
        .card()
    }
}

/// Vorschaubilder (og:image) für Meldungen, deren Feed kein Bild mitliefert. Bleibt über Seitenwechsel erhalten.
@Observable
final class OgImageCache {
    static let shared = OgImageCache()
    var map: [String: String] = [:]
    @ObservationIgnored private var tried = Set<String>()

    func load(_ items: [NewsItem]) async {
        let todo = items.filter { $0.image == nil && !$0.link.isEmpty && !tried.contains($0.id) }
        guard !todo.isEmpty else { return }
        for n in todo { tried.insert(n.id) }
        await withTaskGroup(of: (String, String?).self) { group in
            for n in todo {
                let id = n.id, link = n.link
                group.addTask { (id, await News.ogImage(link)) }
            }
            for await (id, url) in group {
                if let url { map[id] = url }
            }
        }
    }
}
