// DreamsView.swift – Tab „Horizont“: oben der Sonnenaufgang, darunter Vision Board (Collage) oder Bucket List (Poster)
//
//   Vision Board  – Fotos und Sätze als Collage, frei anzuordnen (DreamBoard.swift).
//   Bucket List   – Wünsche als Poster, nach Kategorie filterbar. „Erlebt“ lässt die Sonne oben steigen.

import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct DreamsView: View {
    @State private var store = DreamStore()
    @AppStorage("dreamsMode") private var mode = "board"      // "board" | "list"
    @State private var filter: DreamCategory?
    @State private var editing: Dream?
    @State private var viewing: Dream?
    @State private var deleting: Dream?
    @State private var picking = false
    @State private var importing = false
    @State private var dropping = false
    /// So viele Bilder gehen auf einmal
    static let maxPhotos = 15
    @State private var picked: [PhotosPickerItem] = []
    @State private var party: Date?

    var body: some View {
        MaybeStack {
            ScrollView {
                DreamsPage(store: store, mode: $mode, filter: $filter, actions: actions)
                    .page()
                    .padding(.bottom, 30)
            }
            .background(Theme.background)
            .hideBarUnlessPushed()
        }
        .overlay { if let party { Confetti(start: party).ignoresSafeArea() } }
        .onAppear { store.start() }
        .onDisappear { store.stop() }
        .photosPicker(isPresented: $picking, selection: $picked, maxSelectionCount: Self.maxPhotos, matching: .images)
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            Task {
                // Nacheinander, damit die Reihenfolge der Auswahl stimmt
                for item in items {
                    guard let data = try? await item.loadTransferable(type: Data.self) else {
                        store.error = "Ein Foto konnte nicht geladen werden."
                        continue
                    }
                    await store.addPhoto(data)
                }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task { await store.addFiles(urls, limit: Self.maxPhotos) }
        }
        #if os(macOS)
        // Bilder direkt aus dem Finder aufs Board ziehen
        .dropDestination(for: URL.self) { urls, _ in
            guard mode == "board", !urls.isEmpty else { return false }
            Task { await store.addFiles(urls, limit: Self.maxPhotos) }
            return true
        } isTargeted: { dropping = $0 }
        .overlay {
            if dropping && mode == "board" {
                RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.accent, lineWidth: 3).allowsHitTesting(false)
            }
        }
        #endif
        .sheet(item: $editing) { d in DreamEditor(store: store, dream: d) }
        .sheet(item: $viewing) { d in
            DreamDetail(store: store, dreamId: d.id,
                        onDone: { x in viewing = nil; markDone(x) },
                        onEdit: { x in viewing = nil; later { editing = x } })
        }
        .confirmationDialog("Wirklich löschen?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { d in
            Button("Löschen", role: .destructive) { withAnimation(.snappy) { store.delete(d) } }
        } message: { d in
            Text(d.photo == nil ? "Der Eintrag ist danach weg." : "Der Eintrag und sein Foto sind danach weg.")
        }
        .sensoryFeedback(.success, trigger: party) { _, now in now != nil }
    }

    var actions: DreamActions {
        DreamActions(open: { viewing = $0 }, edit: { editing = $0 }, delete: { deleting = $0 },
                     toggleDone: { d in if d.done { store.setDone(d, false) } else { markDone(d) } },
                     addPhotos: { picking = true }, addFiles: { importing = true })
    }

    func markDone(_ d: Dream) {
        store.setDone(d, true)
        let now = Date()
        party = now
        Task {
            try? await Task.sleep(for: .seconds(Confetti.duration))
            if party == now { party = nil }
        }
    }

    /// Ein Blatt erst schließen lassen, dann das nächste öffnen
    func later(_ run: @escaping () -> Void) {
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            run()
        }
    }
}

struct DreamActions {
    var open: (Dream) -> Void = { _ in }
    var edit: (Dream) -> Void = { _ in }
    var delete: (Dream) -> Void = { _ in }
    var toggleDone: (Dream) -> Void = { _ in }
    var addPhotos: () -> Void = {}
    var addFiles: () -> Void = {}
}

// MARK: - Seiteninhalt

struct DreamsPage: View {
    let store: DreamStore
    @Binding var mode: String
    @Binding var filter: DreamCategory?
    let actions: DreamActions
    @State var arranging = false

    var year: Int { Dream.planningYear(DateText.today()) }

    var body: some View {
        let wishes = store.wishes
        VStack(alignment: .leading, spacing: Gap.section) {
            PageHeader(title: AppSection.dreams.title, subtitle: "Wo du hinwillst.") { addButtons }
            HorizonHero(done: wishes.filter(\.done).count, total: wishes.count, year: year)
            HStack(spacing: 10) {
                PillSegment(options: [("board", "Vision Board"), ("list", "Bucket List")], selection: $mode)
                Spacer(minLength: 0)
                if store.uploading > 0 {
                    ProgressView().controlSize(.small)
                    Text("Foto lädt…").font(.meta).foregroundStyle(.secondary)
                }
                if mode == "board" && !store.board.isEmpty {
                    HeadButton(title: arranging ? "Fertig" : "Anordnen", symbol: arranging ? "checkmark" : "square.grid.3x3.square", primary: arranging) {
                        withAnimation(.snappy(duration: 0.2)) { arranging.toggle() }
                    }
                }
            }
            if let error = store.error {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color(hex: "#e5484d"))
                    Text(error).font(.small)
                    Spacer(minLength: 0)
                    Button { store.error = nil } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)) }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
                .card()
            }
            if mode == "board" {
                VisionBoard(store: store, actions: actions, arranging: arranging)
            } else {
                BucketList(wishes: wishes, year: year, filter: $filter, actions: actions)
            }
        }
    }

    @ViewBuilder var addButtons: some View {
        if mode == "board" {
            HStack(spacing: 8) {
                HeadButton(title: "Satz", symbol: "text.quote") { actions.edit(newQuote) }
                #if os(macOS)
                HeadButton(title: "Fotos-App", symbol: "photo.on.rectangle") { actions.addPhotos() }
                HeadButton(title: "Finder", symbol: "folder.badge.plus", primary: true) { actions.addFiles() }
                #else
                HeadButton(title: "Fotos", symbol: "photo.badge.plus", primary: true) { actions.addPhotos() }
                #endif
            }
        } else {
            HeadButton(title: "Wunsch", symbol: "plus", primary: true) { actions.edit(newWish) }
        }
    }

    var newQuote: Dream {
        var d = Dream(kind: "quote")
        d.size = "w"
        d.colorIndex = store.board.filter(\.isQuote).count
        return d
    }
    var newWish: Dream {
        var d = Dream(kind: "wish")
        d.target = String(year)
        if let filter { d.category = filter.rawValue }
        return d
    }
}

// MARK: - Kachel auf dem Vision Board (das Board selbst: DreamBoard.swift)

struct BoardTile: View {
    let dream: Dream

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        DreamPicture(dream: dream)
            .overlay {
                if dream.isQuote {
                    Text(dream.title)
                        .font(.system(size: 24, weight: .bold)).kerning(-0.3)
                        .minimumScaleFactor(0.5)
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(.white)
                        .padding(16)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                } else if !dream.title.isEmpty {
                    CaptionShade()
                    Text(dream.title)
                        .font(.system(size: 15, weight: .semibold)).lineLimit(2)
                        .foregroundStyle(.white)
                        .padding(12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            }
            .overlay(alignment: .topTrailing) { if dream.done { DoneStamp().padding(10) } }
            .clipShape(shape)
            .contentShape(shape)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(dream.title.isEmpty ? "Foto" : dream.title)
            .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Bucket List

struct BucketList: View {
    let wishes: [Dream]
    let year: Int
    @Binding var filter: DreamCategory?
    let actions: DreamActions

    #if os(macOS)
    static let columns = [GridItem(.adaptive(minimum: 180, maximum: 260), spacing: 12)]
    static let spacing: CGFloat = 12
    #else
    static let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
    static let spacing: CGFloat = 10
    #endif

    var body: some View {
        if wishes.isEmpty {
            ideas
        } else {
            let shown = wishes.filter { filter == nil || $0.cat == filter }
            // Nächstes Jahr zuerst, „Irgendwann“ zuletzt
            let open = shown.filter { !$0.done }.sorted { ($0.target.isEmpty ? "9999" : $0.target, $0.order) < ($1.target.isEmpty ? "9999" : $1.target, $1.order) }
            let done = shown.filter(\.done).sorted { ($0.doneAt ?? 0) > ($1.doneAt ?? 0) }
            VStack(alignment: .leading, spacing: Gap.section) {
                filters
                if shown.isEmpty {
                    Text("Hier ist noch nichts.").font(.small).foregroundStyle(.secondary).card()
                }
                if !open.isEmpty { section("Noch vor dir", open) }
                if !done.isEmpty { section("Erlebt", done) }
            }
        }
    }

    func section(_ title: String, _ items: [Dream]) -> some View {
        VStack(alignment: .leading, spacing: Gap.head) {
            HStack(spacing: 6) {
                Text(title).font(.sectionTitle)
                Text("\(items.count)").font(.small).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: Self.columns, alignment: .leading, spacing: Self.spacing) {
                ForEach(items) { d in
                    WishPoster(dream: d)
                        .hoverLift()
                        .onTapGesture { actions.open(d) }
                        .contextMenu {
                            Button { actions.toggleDone(d) } label: {
                                Label(d.done ? "Doch noch offen" : "Erlebt!", systemImage: d.done ? "arrow.uturn.backward" : "checkmark.seal")
                            }
                            Button { actions.edit(d) } label: { Label("Bearbeiten", systemImage: "pencil") }
                            Button(role: .destructive) { actions.delete(d) } label: { Label("Löschen", systemImage: "trash") }
                        }
                }
            }
        }
    }

    var filters: some View {
        let used = DreamCategory.allCases.filter { c in wishes.contains { $0.cat == c } }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                CategoryChip(title: "Alle", symbol: "square.grid.2x2.fill", color: Theme.accent, on: filter == nil) { filter = nil }
                ForEach(used) { c in
                    CategoryChip(title: c.label, symbol: c.symbol, color: c.color, on: filter == c) { filter = filter == c ? nil : c }
                }
            }
        }
        .scrollClipDisabled()
    }

    /// Leere Liste: Ideen als Poster, Antippen übernimmt sie in den Editor
    var ideas: some View {
        VStack(alignment: .leading, spacing: Gap.head) {
            Text("Ideen zum Start").font(.sectionTitle)
            Text("Tipp eine an oder leg mit „Wunsch“ deinen eigenen an.").font(.small).foregroundStyle(.secondary)
            LazyVGrid(columns: Self.columns, alignment: .leading, spacing: Self.spacing) {
                ForEach(DreamIdeas.all.indices, id: \.self) { i in
                    WishPoster(dream: DreamIdeas.dream(i))
                        .opacity(0.75)
                        .hoverLift()
                        .onTapGesture {
                            var d = DreamIdeas.dream(i)
                            d.target = String(year)
                            actions.edit(d)
                        }
                }
            }
        }
    }
}

struct CategoryChip: View {
    let title: String
    let symbol: String
    let color: Color
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button { withAnimation(.snappy(duration: 0.2)) { action() } } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(on ? Color.white : color)
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(on ? Color.white : Color.primary)
            }
            .padding(.horizontal, 12).frame(height: 32)
            .background(on ? color : Theme.card, in: Capsule())
            .hoverTint(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Ein Wunsch als Poster (3:4)
struct WishPoster: View {
    let dream: Dream
    var fresh: CGImage? = nil

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        DreamPicture(dream: dream, fresh: fresh)
            .overlay { CaptionShade() }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(dream.title.isEmpty ? "Dein Wunsch" : dream.title)
                        .font(.system(size: 16, weight: .bold)).lineLimit(3)
                        .minimumScaleFactor(0.8)
                    HStack(spacing: 5) {
                        Image(systemName: dream.cat.symbol).font(.system(size: 10, weight: .semibold))
                        Text(dream.done ? dream.doneText : (dream.target.isEmpty ? "Irgendwann" : dream.target))
                            .font(.system(size: 12, weight: .medium))
                    }
                    .opacity(0.85)
                }
                .foregroundStyle(.white)
                .padding(12)
            }
            .overlay(alignment: .topTrailing) { if dream.done { DoneStamp().padding(10) } }
            .aspectRatio(3 / 4, contentMode: .fit)
            .clipShape(shape)
            .contentShape(shape)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
    }
}
