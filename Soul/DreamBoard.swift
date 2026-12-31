// DreamBoard.swift – Vision Board mit eigener Anordnung
//
//   Ansehen   – Antippen öffnet groß, Kontextmenü bearbeitet.
//   Anordnen  – Kachel verschieben (Mac: überall anfassen, iPhone: am Griff oben links), Größe am Griff unten rechts ziehen.
//               Die anderen Kacheln machen Platz, gespeichert wird beim Loslassen. Mac/iPad und iPhone haben je eine eigene Anordnung.

import SwiftUI

struct VisionBoard: View {
    let store: DreamStore
    let actions: DreamActions
    let arranging: Bool
    @State private var width: CGFloat = 0
    @State private var hold: Hold?
    @State private var confirmReset = false
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// Was gerade gezogen wird, mit der Anordnung vom Anfang des Ziehens
    struct Hold {
        let id: String
        let resizing: Bool
        let base: [String: CollageCell]
        var offset: CGSize
    }

    var gridKey: String {
        #if os(macOS)
        "wide"
        #else
        sizeClass == .regular ? "wide" : "phone"
        #endif
    }

    var body: some View {
        if store.board.isEmpty { emptyBoard } else { board }
    }

    var board: some View {
        let items = store.board
        let n = BoardGrid.columns(gridKey)
        let now = current(items, n)
        // Eine verschobene Kachel folgt dem Finger ab ihrem alten Platz, am Ziel steht der Platzhalter
        let moving = hold.flatMap { $0.resizing ? nil : $0 }
        let cells = items.map { d in (moving?.id == d.id ? moving?.base[d.id] : now[d.id]) ?? CollageCell(x: 0, y: 0, w: 2, h: 2) }
        let ghost = moving.flatMap { now[$0.id] }
        let plus = arranging ? nil : BoardGrid.addCell(items, key: gridKey)
        return VStack(alignment: .leading, spacing: 12) {
            if arranging { hint }
            BoardLayout(cells: cells + [ghost, plus].compactMap { $0 }, columns: n) {
                ForEach(items) { d in tile(d, items: items, columns: n) }
                if ghost != nil {
                    RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                        .fill(Theme.accent.opacity(0.12))
                        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                            .strokeBorder(Theme.accent.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
                        .zIndex(-1)
                }
                if plus != nil { addTile }
            }
            .coordinateSpace(.named("board"))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .animation(.snappy(duration: 0.25), value: now)
        }
        .onChange(of: arranging) { hold = nil }
        .confirmationDialog("Eigene Anordnung verwerfen und automatisch anordnen?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Automatisch anordnen") { store.resetGrid(key: gridKey) }
        }
    }

    var hint: some View {
        HStack(spacing: 10) {
            #if os(macOS)
            Text("Kachel ziehen zum Verschieben, Ecke unten rechts für die Größe.")
            #else
            Text("Ziehen an den Griffen").lineLimit(1)
            #endif
            Spacer(minLength: 0)
            Button("Lücken füllen") {
                let items = store.board
                withAnimation(.snappy(duration: 0.3)) {
                    store.saveGrid(BoardGrid.filled(BoardGrid.cells(items, key: gridKey), columns: BoardGrid.columns(gridKey)), key: gridKey)
                }
            }
            .buttonStyle(.plain).foregroundStyle(Theme.accent)
            Button("Automatisch") { confirmReset = true }.buttonStyle(.plain).foregroundStyle(Theme.accent)
        }
        .font(.small).foregroundStyle(.secondary)
    }

    @ViewBuilder func tile(_ d: Dream, items: [Dream], columns n: Int) -> some View {
        let held = hold?.id == d.id
        let offset = held && hold?.resizing == false ? (hold?.offset ?? .zero) : .zero
        BoardTile(dream: d)
            .overlay(alignment: .topLeading) {
                #if os(iOS)
                if arranging { grip("arrow.up.and.down.and.arrow.left.and.right").highPriorityGesture(drag(d, items, n, resizing: false)) }
                #endif
            }
            .overlay(alignment: .bottomTrailing) {
                if arranging {
                    grip("arrow.up.left.and.arrow.down.right")
                        .highPriorityGesture(drag(d, items, n, resizing: true))
                        .accessibilityLabel("Größe ändern")
                }
            }
            .shadow(color: .black.opacity(held ? 0.25 : 0), radius: held ? 16 : 0, y: held ? 8 : 0)
            .hoverLift()
            .offset(offset)
            .transaction { t in if held && hold?.resizing == false { t.animation = nil } }   // klebt am Finger
            .zIndex(held ? 1 : 0)
            .onTapGesture { if !arranging { actions.open(d) } }
            #if os(macOS)
            .gesture(drag(d, items, n, resizing: false), isEnabled: arranging)
            #endif
            .contextMenu { if !arranging { menu(d) } }
    }

    var addTile: some View {
        Button {
            #if os(macOS)
            actions.addFiles()
            #else
            actions.addPhotos()
            #endif
        } label: {
            VStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 20, weight: .semibold))
                Text("Fotos hinzufügen").font(.meta.weight(.medium))
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.field.opacity(0.6), in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1.2, dash: [6, 5])))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    func grip(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(.black.opacity(0.5), in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1))
            .padding(6)
            .contentShape(Rectangle())
    }

    @ViewBuilder func menu(_ d: Dream) -> some View {
        Button { actions.edit(d) } label: { Label("Bearbeiten", systemImage: "pencil") }
        if d.isWish {
            Button { store.removeFromBoard(d) } label: { Label("Vom Board nehmen", systemImage: "rectangle.badge.minus") }
        } else {
            Button(role: .destructive) { actions.delete(d) } label: { Label("Löschen", systemImage: "trash") }
        }
    }

    // MARK: Ziehen

    /// Anordnung mit dem gerade gezogenen Stand
    func current(_ items: [Dream], _ n: Int) -> [String: CollageCell] {
        guard let hold, let start = hold.base[hold.id] else { return BoardGrid.cells(items, key: gridKey) }
        let s = BoardLayout.cellSize(width: width, columns: n)
        let dx = Int((hold.offset.width / (s.width + BoardLayout.spacing)).rounded())
        let dy = Int((hold.offset.height / (s.height + BoardLayout.spacing)).rounded())
        var target = start
        if hold.resizing {
            target.w = min(max(1, start.w + dx), n - start.x)
            target.h = start.h + dy
        } else {
            target.x += dx
            target.y += dy
        }
        return BoardGrid.put(hold.id, at: target, in: hold.base, columns: n)
    }

    func drag(_ d: Dream, _ items: [Dream], _ n: Int, resizing: Bool) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("board"))
            .onChanged { v in
                if hold == nil { hold = Hold(id: d.id, resizing: resizing, base: BoardGrid.cells(items, key: gridKey), offset: .zero) }
                guard hold?.id == d.id, hold?.resizing == resizing else { return }
                hold?.offset = v.translation
            }
            .onEnded { v in
                guard hold?.id == d.id, hold?.resizing == resizing else { return }
                hold?.offset = v.translation
                let result = current(items, n)
                withAnimation(.snappy(duration: 0.25)) {
                    store.saveGrid(result, key: gridKey)
                    hold = nil
                }
            }
    }

    // MARK: Leeres Board: blasse Collage zeigt, wie es aussehen wird

    var emptyBoard: some View {
        let n = BoardGrid.columns(gridKey)
        let spans = [CollageSpan(w: 2, h: 1), CollageSpan(w: 1, h: 2), CollageSpan(w: 1, h: 1), CollageSpan(w: 1, h: 1)]
        return BoardLayout(cells: Collage.pack(spans, columns: n / 2).cells, columns: n / 2) {
            ForEach(0..<4, id: \.self) { i in
                DreamCover(category: DreamCategory.allCases[i])
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                    .opacity(0.28)
            }
        }
        .accessibilityHidden(true)
        .overlay {
            VStack(spacing: 12) {
                Text("Dein Board wartet auf Bilder").font(.sectionTitle)
                Text("Wähl 5 bis 15 Fotos, die zeigen, wie dein Leben aussehen soll.")
                    .font(.small).foregroundStyle(.secondary).multilineTextAlignment(.center)
                #if os(macOS)
                HStack(spacing: 8) {
                    HeadButton(title: "Fotos-App", symbol: "photo.on.rectangle") { actions.addPhotos() }
                    HeadButton(title: "Finder", symbol: "folder.badge.plus", primary: true) { actions.addFiles() }
                }
                Text("oder Bilder hierher ziehen").font(.meta).foregroundStyle(.secondary)
                #else
                HeadButton(title: "Fotos wählen", symbol: "photo.badge.plus", primary: true) { actions.addPhotos() }
                #endif
            }
            .padding(20)
            .frame(maxWidth: 300)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 18, y: 8)
        }
    }
}
