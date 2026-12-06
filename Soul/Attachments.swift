// Attachments.swift – Dateien und Fotos an Aufgaben (iPhone + Mac)
//
// Speicherort: deine iCloud (CloudKit, private Datenbank, Container iCloud.com.niklasvalerius.soul).
//   - Die Datei selbst liegt als CKRecord "Attachment" (Feld "file" = CKAsset) in iCloud.
//   - Die Aufgabe in Firebase merkt sich nur die Liste: attachments [{id, name, type, size, createdAt}].
//     Name des CKRecords = id → wir holen Dateien direkt per ID (keine Suche, kein Index nötig).
//   - Heruntergeladene Dateien liegen im Cache (Caches/attachments/<id>/<name>), damit sie schnell aufgehen.
// Die PWA sieht Anhänge nicht (Entscheidung Niklas, 06.12.).

import SwiftUI
import CloudKit
import PhotosUI
import QuickLook
import UniformTypeIdentifiers
import FirebaseFirestore
import FirebaseAuth
#if os(iOS)
import UIKit
#else
import AppKit
#endif

nonisolated struct Attachment: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let type: String        // UTType-Kennung, z. B. "public.jpeg"
    let size: Int           // Bytes
    let createdAt: Double

    init(id: String, name: String, type: String, size: Int, createdAt: Double) {
        self.id = id; self.name = name; self.type = type; self.size = size; self.createdAt = createdAt
    }

    init?(_ d: [String: Any]) {
        guard let id = d["id"] as? String, let name = d["name"] as? String else { return nil }
        self.id = id; self.name = name
        type = d["type"] as? String ?? "public.data"
        size = (d["size"] as? NSNumber)?.intValue ?? 0
        createdAt = (d["createdAt"] as? NSNumber)?.doubleValue ?? 0
    }

    var dict: [String: Any] { ["id": id, "name": name, "type": type, "size": size, "createdAt": createdAt] }

    var utType: UTType? { UTType(type) }
    var isImage: Bool { utType?.conforms(to: .image) ?? false }
    var symbol: String {
        guard let t = utType else { return "doc" }
        if t.conforms(to: .image) { return "photo" }
        if t.conforms(to: .pdf) { return "doc.richtext" }
        if t.conforms(to: .movie) { return "film" }
        if t.conforms(to: .audio) { return "waveform" }
        if t.conforms(to: .spreadsheet) { return "tablecells" }
        if t.conforms(to: .presentation) { return "rectangle.on.rectangle" }
        if t.conforms(to: .archive) { return "doc.zipper" }
        if t.conforms(to: .text) { return "doc.text" }
        return "doc"
    }
    var sizeText: String { ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file) }
}

enum AttachmentStore {
    static let container = CKContainer(identifier: "iCloud.com.niklasvalerius.soul")
    static var db: CKDatabase { container.privateCloudDatabase }
    static let maxBytes = 100 * 1024 * 1024       // 100 MB pro Datei

    static var cacheDir: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("attachments", isDirectory: true)
    }
    static func cacheURL(_ a: Attachment) -> URL {
        cacheDir.appendingPathComponent(a.id, isDirectory: true).appendingPathComponent(a.name)
    }

    /// Datei hochladen und an die Aufgabe hängen
    static func add(taskId: String, file: URL, name: String, type: UTType?) async throws -> Attachment {
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.intValue ?? 0
        guard size <= maxBytes else { throw AttachmentError.tooBig }
        let clean = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let a = Attachment(id: TaskStore.newID(), name: clean.isEmpty ? "Datei" : clean,
                           type: (type ?? UTType(filenameExtension: file.pathExtension) ?? .data).identifier,
                           size: size, createdAt: TaskStore.nowMs())
        // Erst in den Cache kopieren (dann geht sie sofort auf, auch ohne Download)
        let local = cacheURL(a)
        try FileManager.default.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: local)
        try FileManager.default.copyItem(at: file, to: local)

        let rec = CKRecord(recordType: "Attachment", recordID: CKRecord.ID(recordName: a.id))
        rec["file"] = CKAsset(fileURL: local)
        rec["name"] = a.name as CKRecordValue
        rec["taskId"] = taskId as CKRecordValue
        _ = try await db.save(rec)

        if let uid = Auth.auth().currentUser?.uid {
            try await TaskStore.tasksRef(uid).document(taskId).updateData([
                "attachments": FieldValue.arrayUnion([a.dict]), "updatedAt": TaskStore.nowMs(),
            ])
        }
        return a
    }

    /// Fotos aus der Mediathek: Daten → temporäre Datei → add()
    static func add(taskId: String, photo item: PhotosPickerItem) async throws {
        guard let data = try await item.loadTransferable(type: Data.self) else { return }
        let type = item.supportedContentTypes.first(where: { $0.conforms(to: .image) }) ?? .jpeg
        let ext = type.preferredFilenameExtension ?? "jpg"
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let stamp = f.string(from: Date())
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + ext)
        try data.write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        _ = try await add(taskId: taskId, file: tmp, name: "Foto \(stamp).\(ext)", type: type)
    }

    /// Datei aus „Dateien“/Finder (sicherheitsbeschränkte URL → kurz Zugriff holen)
    static func add(taskId: String, picked url: URL) async throws {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
        _ = try await add(taskId: taskId, file: url, name: url.lastPathComponent, type: type)
    }

    /// Lokale Datei holen (aus dem Cache oder aus iCloud laden)
    static func load(_ a: Attachment) async throws -> URL {
        let local = cacheURL(a)
        if FileManager.default.fileExists(atPath: local.path) { return local }
        let rec = try await db.record(for: CKRecord.ID(recordName: a.id))
        guard let asset = rec["file"] as? CKAsset, let src = asset.fileURL else { throw AttachmentError.missing }
        try FileManager.default.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: local)
        try FileManager.default.copyItem(at: src, to: local)
        return local
    }

    /// Anhang entfernen: aus der Aufgabe, aus iCloud und aus dem Cache
    static func remove(_ a: Attachment, taskId: String) async {
        if let uid = Auth.auth().currentUser?.uid {
            try? await TaskStore.tasksRef(uid).document(taskId).updateData([
                "attachments": FieldValue.arrayRemove([a.dict]), "updatedAt": TaskStore.nowMs(),
            ])
        }
        await deleteFile(a)
    }

    /// Nur die Datei löschen (z. B. wenn die ganze Aufgabe gelöscht wird)
    static func deleteFile(_ a: Attachment) async {
        _ = try? await db.deleteRecord(withID: CKRecord.ID(recordName: a.id))
        try? FileManager.default.removeItem(at: cacheURL(a).deletingLastPathComponent())
    }

    /// Kleines Vorschaubild für Fotos
    static func thumbnail(_ url: URL, side: CGFloat = 120) -> Image? {
        #if os(iOS)
        guard let img = UIImage(contentsOfFile: url.path) else { return nil }
        let s = min(1, side * 2 / max(img.size.width, img.size.height, 1))
        let size = CGSize(width: img.size.width * s, height: img.size.height * s)
        return (img.preparingThumbnail(of: size) ?? img).swiftUI
        #else
        guard let img = NSImage(contentsOf: url) else { return nil }
        return Image(nsImage: img)
        #endif
    }

    /// Verständliche Fehlermeldung
    static func message(_ error: Error) -> String {
        if let e = error as? AttachmentError { return e.text }
        if let ck = error as? CKError {
            switch ck.code {
            case .notAuthenticated: return "Bitte auf diesem Gerät bei iCloud anmelden."
            case .quotaExceeded: return "Dein iCloud-Speicher ist voll."
            case .networkUnavailable, .networkFailure: return "Keine Verbindung zu iCloud."
            case .unknownItem: return "Datei ist nicht mehr in iCloud."
            default: break
            }
        }
        return error.localizedDescription
    }
}

enum AttachmentError: Error {
    case tooBig, missing
    var text: String {
        switch self {
        case .tooBig: return "Datei ist größer als 100 MB."
        case .missing: return "Datei ist nicht mehr in iCloud."
        }
    }
}

#if os(iOS)
private extension UIImage { var swiftUI: Image { Image(uiImage: self) } }
#endif

// MARK: - Bereich „Anhänge“ im Aufgaben-Blatt

struct AttachmentsSection: View {
    let store: TaskStore
    let taskId: String
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var importing = false
    @State private var busy = 0
    @State private var error: String?
    @State private var preview: URL?
    @State private var opening: String?

    var items: [Attachment] { store.task(taskId)?.attachments ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(items) { a in
                AttachmentRow(attachment: a, loading: opening == a.id, onOpen: { open(a) }) {
                    Task { await AttachmentStore.remove(a, taskId: taskId) }
                }
            }
            HStack(spacing: 8) {
                PhotosPicker(selection: $photoItems, maxSelectionCount: 10, matching: .images) {
                    chip("Foto", "photo")
                }
                .buttonStyle(.plain)
                Button { importing = true } label: { chip("Datei", "paperclip") }
                    .buttonStyle(.plain)
                if busy > 0 {
                    ProgressView().controlSize(.small)
                    Text("Lädt hoch…").font(.meta).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if let error {
                Text(error).font(.meta).foregroundStyle(.red)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            for url in urls { upload { try await AttachmentStore.add(taskId: taskId, picked: url) } }
        }
        .onChange(of: photoItems) { _, picked in
            guard !picked.isEmpty else { return }
            photoItems = []
            for item in picked { upload { try await AttachmentStore.add(taskId: taskId, photo: item) } }
        }
        .quickLookPreview($preview)
    }

    func upload(_ job: @escaping () async throws -> Void) {
        busy += 1; error = nil
        Task {
            do { try await job() } catch { self.error = AttachmentStore.message(error) }
            busy -= 1
        }
    }

    func open(_ a: Attachment) {
        opening = a.id; error = nil
        Task {
            do { preview = try await AttachmentStore.load(a) } catch { self.error = AttachmentStore.message(error) }
            opening = nil
        }
    }

    func chip(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.small.weight(.medium))
            .padding(.horizontal, 12).frame(height: 32)
            .background(Theme.fieldBox, in: Capsule())
            .hoverTint(Capsule())
            .contentShape(Capsule())
    }
}

struct AttachmentRow: View {
    let attachment: Attachment
    var loading = false
    let onOpen: () -> Void
    let onDelete: () -> Void
    @State private var thumb: Image?

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.field)
                if let thumb {
                    thumb.resizable().scaledToFill()
                } else {
                    Image(systemName: attachment.symbol).font(.system(size: 15)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 38, height: 38)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(attachment.name).font(.small.weight(.medium)).lineLimit(1).truncationMode(.middle)
                Text(attachment.sizeText).font(.meta).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if loading { ProgressView().controlSize(.small) }
            Button(action: onDelete) {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(width: 26, height: 26).background(Theme.field, in: Circle())
            }
            .buttonStyle(.plain)
            .help("Anhang entfernen")
        }
        .padding(8)
        .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .hoverTint(RoundedRectangle(cornerRadius: 12, style: .continuous), 0.04)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .contextMenu {
            Button(action: onOpen) { Label("Öffnen", systemImage: "eye") }
            Button(role: .destructive, action: onDelete) { Label("Entfernen", systemImage: "trash") }
        }
        .task(id: attachment.id) {
            guard attachment.isImage, thumb == nil, let url = try? await AttachmentStore.load(attachment) else { return }
            thumb = AttachmentStore.thumbnail(url)
        }
    }
}
