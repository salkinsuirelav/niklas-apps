// DreamEditor.swift – Wunsch, Foto oder Satz groß ansehen und bearbeiten (mit Live-Vorschau)

import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Groß ansehen

struct DreamDetail: View {
    let store: DreamStore
    let dreamId: String
    let onDone: (Dream) -> Void
    let onEdit: (Dream) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // Immer den aktuellen Stand zeigen; wird der Eintrag woanders gelöscht, schließt sich das Blatt
        Group {
            if let d = store.dream(dreamId) { content(d) } else { Color.clear.onAppear { dismiss() } }
        }
        #if os(macOS)
        .frame(width: 560, height: 640)
        #else
        .presentationDragIndicator(.visible)
        #endif
    }

    func content(_ d: Dream) -> some View {
        VStack(spacing: 0) {
            DreamPicture(dream: d)
                .overlay {
                    if d.isQuote {
                        Text(d.title).font(.system(size: 34, weight: .bold)).kerning(-0.5)
                            .minimumScaleFactor(0.5).foregroundStyle(.white).padding(28)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 32, height: 32).background(.black.opacity(0.4), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Schließen")
                    .padding(16)
                }
            VStack(alignment: .leading, spacing: 12) {
                if d.isWish {
                    HStack(spacing: 6) {
                        Image(systemName: d.cat.symbol).foregroundStyle(d.cat.color)
                        Text(d.cat.label + " · " + (d.done ? "Erlebt im \(d.doneText)" : (d.target.isEmpty ? "Irgendwann" : d.target)))
                    }
                    .font(.small.weight(.medium)).foregroundStyle(.secondary)
                }
                if !d.isQuote && !d.title.isEmpty {
                    Text(d.title).font(.system(size: 24, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                }
                if !d.note.isEmpty {
                    ScrollView { Text(d.note).font(.body15).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 120)
                }
                HStack(spacing: 8) {
                    if d.isWish {
                        if d.done {
                            HeadButton(title: "Doch noch offen", symbol: "arrow.uturn.backward") { store.setDone(d, false) }
                        } else {
                            HeadButton(title: "Erlebt!", symbol: "checkmark.seal.fill", primary: true) { onDone(d) }
                        }
                    }
                    Spacer(minLength: 0)
                    HeadButton(title: "Bearbeiten", symbol: "pencil") { onEdit(d) }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card)
        }
        .background(Theme.card)
    }
}

// MARK: - Bearbeiten

struct DreamEditor: View {
    let store: DreamStore
    @State var dream: Dream
    @State private var item: PhotosPickerItem?
    @State private var importing = false
    @State private var data: Data?
    @State private var fresh: CGImage?
    @State private var removed = false
    @State private var saving = false
    @State private var failed: String?
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    init(store: DreamStore, dream: Dream) {
        self.store = store
        _dream = State(initialValue: dream)
    }

    var isNew: Bool { dream.id.isEmpty }
    var hasPhoto: Bool { fresh != nil || (dream.photo != nil && !removed) }
    /// Vorschau mit dem gerade gewählten Stand
    var preview: Dream {
        var d = dream
        if removed { d.photo = nil }
        return d
    }
    var canSave: Bool {
        if saving { return false }
        return dream.kind == "photo" ? hasPhoto : !dream.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section { previewTile.frame(maxWidth: .infinity) }
                    .listRowBackground(Color.clear)
                Section {
                    TextField(dream.isQuote ? "Dein Satz, z. B. Ich lebe, wo ich will." : (dream.isWish ? "Was willst du erleben?" : "Bildunterschrift (optional)"),
                              text: $dream.title, axis: .vertical).lineLimit(1...4)
                    if !dream.isQuote {
                        TextField(dream.isWish ? "Warum ist dir das wichtig? (optional)" : "Notiz (optional)", text: $dream.note, axis: .vertical).lineLimit(1...5)
                    }
                }
                if dream.isWish {
                    Section("Kategorie") { categories }
                    Section("Wann") { years }
                }
                if dream.isQuote { Section("Farbe") { gradients } }
                if !dream.isQuote { photoSection }
                if dream.isWish {
                    Section { Toggle("Auch aufs Vision Board", isOn: $dream.onBoard) }
                }
                if dream.isOnBoard {
                    Section("Größe auf dem Board") {
                        Picker("Größe", selection: $dream.size) {
                            ForEach(Dream.sizes, id: \.0) { s in Text(s.1).tag(s.0) }
                        }
                        .pickerStyle(.segmented).labelsHidden()
                    }
                }
                if let failed { Section { Text(failed).font(.small).foregroundStyle(.red) } }
                if !isNew {
                    Section {
                        Button("Löschen", role: .destructive) { confirmDelete = true }
                    }
                    .confirmationDialog("Wirklich löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Löschen", role: .destructive) { store.delete(dream); dismiss() }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(titleText)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView().controlSize(.small) } else { Button("Sichern") { save() }.disabled(!canSave) }
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            use(try? Data(contentsOf: url))
        }
        .onChange(of: item) { _, picked in
            guard let picked else { return }
            item = nil
            Task { use(try? await picked.loadTransferable(type: Data.self)) }
        }
        #if os(macOS)
        .frame(width: 480, height: 680)
        #endif
    }

    var titleText: String {
        switch dream.kind {
        case "quote": isNew ? "Neuer Satz" : "Satz bearbeiten"
        case "photo": "Foto bearbeiten"
        default: isNew ? "Neuer Wunsch" : "Wunsch bearbeiten"
        }
    }

    @ViewBuilder var previewTile: some View {
        if dream.isWish {
            WishPoster(dream: preview, fresh: fresh).frame(width: 190)
        } else if dream.isQuote {
            BoardTile(dream: preview).frame(width: 260, height: 150)
        } else {
            DreamPicture(dream: preview, fresh: fresh).frame(width: 260, height: 190)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
    }

    var categories: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(DreamCategory.allCases) { c in
                let on = dream.cat == c
                Button { dream.category = c.rawValue } label: {
                    VStack(spacing: 6) {
                        Image(systemName: c.symbol).font(.system(size: 18, weight: .semibold)).frame(height: 22)
                        Text(c.label).font(.meta.weight(.medium))
                    }
                    .foregroundStyle(on ? Color.white : c.color)
                    .frame(maxWidth: .infinity).frame(height: 62)
                    .background(on ? c.color : c.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    var years: some View {
        let y = Dream.planningYear(DateText.today())
        var options = (0..<3).map { String(y + $0) }
        // Älteres oder späteres Zieljahr nicht verlieren
        if !dream.target.isEmpty && !options.contains(dream.target) { options.insert(dream.target, at: 0) }
        return Picker("Wann", selection: $dream.target) {
            ForEach(options, id: \.self) { Text($0).tag($0) }
            Text("Irgendwann").tag("")
        }
        .pickerStyle(.segmented).labelsHidden()
    }

    var gradients: some View {
        HStack(spacing: 10) {
            ForEach(DreamGradient.all.indices, id: \.self) { i in
                let on = dream.colorIndex % DreamGradient.all.count == i
                Button { dream.colorIndex = i } label: {
                    Circle().fill(LinearGradient(colors: DreamGradient.colors(i), startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 32, height: 32)
                        .overlay { if on { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Farbe \(i + 1)")
            }
        }
    }

    var photoSection: some View {
        Section {
            PhotosPicker(selection: $item, matching: .images) {
                Label(hasPhoto ? "Anderes Foto wählen" : "Foto wählen", systemImage: "photo")
            }
            Button { importing = true } label: { Label("Bilddatei wählen", systemImage: "folder") }
            if dream.isWish {
                if hasPhoto {
                    Button(role: .destructive) { data = nil; fresh = nil; removed = true } label: { Label("Foto entfernen", systemImage: "xmark") }
                } else {
                    TextField("Emoji statt Symbol (optional)", text: Binding(get: { dream.emoji }, set: { dream.emoji = String($0.suffix(1)) }))
                }
            }
        } header: { Text("Bild") }
    }

    func use(_ d: Data?) {
        guard let d, let img = DreamPhotos.thumbnail(d, maxSide: 1200) else {
            failed = "Das Bild konnte nicht gelesen werden."
            return
        }
        failed = nil
        data = d
        fresh = img
        removed = false
    }

    func save() {
        saving = true
        failed = nil
        Task {
            let ok = await store.save(dream, image: data, removePhoto: removed)
            saving = false
            if ok { dismiss() } else {
                failed = store.error ?? "Speichern hat nicht geklappt."
                store.error = nil
            }
        }
    }
}
