// DreamStore.swift – Wünsche und Bilder laden/speichern (Firestore „dreams“ + Bilddateien in iCloud)

import SwiftUI
import CloudKit
import ImageIO
import UniformTypeIdentifiers
import FirebaseAuth
import FirebaseFirestore

@MainActor
@Observable
final class DreamStore {
    private(set) var dreams: [Dream] = []
    private(set) var loaded = false
    var error: String?
    /// Fotos, die gerade hochgeladen werden
    private(set) var uploading = 0
    private var listener: ListenerRegistration?

    func start() {
        guard listener == nil, let r = ref() else { return }
        listener = r.addSnapshotListener { [weak self] snap, err in
            let items = snap?.documents.map { Dream(id: $0.documentID, data: $0.data()) }
            let message = err?.localizedDescription
            Task { @MainActor in
                guard let self else { return }
                if let items {
                    self.dreams = items.sorted { ($0.order, $0.createdAt) < ($1.order, $1.createdAt) }
                    self.loaded = true
                }
                if let message { self.error = message }
            }
        }
    }
    func stop() {
        listener?.remove()
        listener = nil
    }

    var wishes: [Dream] { dreams.filter(\.isWish) }
    var board: [Dream] { dreams.filter(\.isOnBoard) }
    func dream(_ id: String) -> Dream? { dreams.first { $0.id == id } }

    /// Anlegen (leere id) oder ändern. `image` = neues Foto, wird zuerst hochgeladen.
    /// Gibt false zurück, wenn etwas schiefging (Meldung steht dann in `error`).
    func save(_ dream: Dream, image: Data? = nil, removePhoto: Bool = false) async -> Bool {
        guard let r = ref() else { return false }
        error = nil
        var d = dream
        let old = dream.photo
        if let image {
            uploading += 1
            defer { uploading -= 1 }
            do { d.photo = try await DreamPhotos.upload(image, dreamId: d.id) } catch {
                self.error = AttachmentStore.message(error)
                return false
            }
        } else if removePhoto { d.photo = nil }

        let now = TaskStore.nowMs()
        var data: [String: Any] = [
            "kind": d.kind, "title": d.title.trimmingCharacters(in: .whitespacesAndNewlines), "note": d.note,
            "category": d.category, "emoji": d.emoji, "target": d.target, "size": d.size, "color": d.colorIndex,
            "onBoard": d.onBoard, "photo": d.photo?.dict ?? NSNull(), "updatedAt": now,
        ]
        let isNew = d.id.isEmpty
        if isNew {
            d.id = TaskStore.newID()
            data["id"] = d.id
            data["done"] = false
            data["doneAt"] = NSNull()
            data["order"] = (dreams.map(\.order).max() ?? -1) + 1
            data["createdAt"] = now
        }
        // merge: Felder, die hier nicht stehen (order, done …), bleiben erhalten
        r.document(d.id).setData(data, merge: true, completion: report)
        if let old, old.id != d.photo?.id { Task { await AttachmentStore.deleteFile(old) } }
        return true
    }

    /// Bilddateien aus dem Finder / aus „Dateien“, der Reihe nach. Mehr als `limit` auf einmal werden nicht genommen.
    func addFiles(_ urls: [URL], limit: Int) async {
        let images = urls.filter { url in
            UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false
        }
        var problem: String?
        if images.count < urls.count { problem = "Nur Bilder kommen aufs Board, andere Dateien habe ich ausgelassen." }
        if images.count > limit { problem = "Es gehen \(limit) Bilder auf einmal. Die ersten \(limit) sind drin, wähl den Rest danach." }
        for url in images.prefix(limit) {
            let data = await Task.detached { () -> Data? in
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                return try? Data(contentsOf: url)
            }.value
            guard let data else { problem = "„\(url.lastPathComponent)“ konnte nicht gelesen werden."; continue }
            await addPhoto(data)
            if let error { problem = error }
        }
        if let problem { error = problem }
    }

    /// Ein Foto aufs Vision Board
    func addPhoto(_ image: Data) async {
        var d = Dream(kind: "photo")
        d.size = Dream.size(forAspect: DreamPhotos.aspect(image) ?? 1)
        _ = await save(d, image: image)
    }

    func setDone(_ d: Dream, _ done: Bool) {
        ref()?.document(d.id).updateData(["done": done, "doneAt": done ? TaskStore.nowMs() : NSNull(), "updatedAt": TaskStore.nowMs()], completion: report)
    }
    func removeFromBoard(_ d: Dream) {
        ref()?.document(d.id).updateData(["onBoard": false, "updatedAt": TaskStore.nowMs()], completion: report)
    }
    func delete(_ d: Dream) {
        ref()?.document(d.id).delete(completion: report)
        if let p = d.photo { Task { await AttachmentStore.deleteFile(p) } }
    }

    // MARK: Eigene Anordnung

    /// Plätze aller Kacheln für ein Raster sichern (nur was sich geändert hat)
    func saveGrid(_ cells: [String: CollageCell], key: String) {
        guard let r = ref() else { return }
        let batch = Firestore.firestore().batch()
        var changed = false
        for i in dreams.indices {
            guard let c = cells[dreams[i].id], dreams[i].grid[key] != c else { continue }
            dreams[i].grid[key] = c               // sofort lokal, damit beim Loslassen nichts springt
            batch.updateData(["grid.\(key)": c.dict, "updatedAt": TaskStore.nowMs()], forDocument: r.document(dreams[i].id))
            changed = true
        }
        if changed { batch.commit(completion: report) }
    }

    /// Eigene Anordnung verwerfen → wieder automatische Collage
    func resetGrid(key: String) {
        guard let r = ref() else { return }
        let batch = Firestore.firestore().batch()
        var changed = false
        for i in dreams.indices where dreams[i].grid[key] != nil {
            dreams[i].grid[key] = nil
            batch.updateData(["grid.\(key)": FieldValue.delete(), "updatedAt": TaskStore.nowMs()], forDocument: r.document(dreams[i].id))
            changed = true
        }
        if changed { batch.commit(completion: report) }
    }

    private var report: @Sendable (Error?) -> Void {
        { [weak self] err in
            guard let message = err?.localizedDescription else { return }
            Task { @MainActor in self?.error = message }
        }
    }
    private func ref() -> CollectionReference? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        return Firestore.firestore().collection("users").document(uid).collection("dreams")
    }
}

// MARK: - Bilddateien

enum DreamPhotos {
    /// Fertig verkleinerte Bilder im Speicher, damit beim Scrollen nichts neu geladen wird
    static let memory: NSCache<NSString, CGImage> = {
        let c = NSCache<NSString, CGImage>()
        c.countLimit = 120
        return c
    }()

    /// Verkleinern (längste Seite 2000), als JPEG in den Cache und nach iCloud.
    /// Gleicher Datensatz-Typ wie Anhänge → am CloudKit-Schema ändert sich nichts.
    static func upload(_ data: Data, dreamId: String) async throws -> Attachment {
        guard let jpeg = await Task.detached(operation: { DreamPhotos.jpeg(data, maxSide: 2000) }).value else { throw AttachmentError.missing }
        let id = TaskStore.newID()
        let a = Attachment(id: id, name: "Horizont-\(id).jpg", type: UTType.jpeg.identifier, size: jpeg.count, createdAt: TaskStore.nowMs())
        let local = AttachmentStore.cacheURL(a)
        try FileManager.default.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
        try jpeg.write(to: local)
        let rec = CKRecord(recordType: "Attachment", recordID: CKRecord.ID(recordName: a.id))
        rec["file"] = CKAsset(fileURL: local)
        rec["name"] = a.name as CKRecordValue
        rec["taskId"] = ("dream:" + dreamId) as CKRecordValue
        _ = try await AttachmentStore.db.save(rec)
        return a
    }

    static func image(_ a: Attachment) async -> CGImage? {
        if let hit = memory.object(forKey: a.id as NSString) { return hit }
        guard let url = try? await AttachmentStore.load(a),
              let img = await Task.detached(operation: { DreamPhotos.thumbnail(url, maxSide: 1400) }).value else { return nil }
        memory.setObject(img, forKey: a.id as NSString)
        return img
    }

    nonisolated static func thumbnail(_ url: URL, maxSide: Int) -> CGImage? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { thumbnail($0, maxSide: maxSide) }
    }
    nonisolated static func thumbnail(_ data: Data, maxSide: Int) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { thumbnail($0, maxSide: maxSide) }
    }
    nonisolated static func thumbnail(_ src: CGImageSource, maxSide: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(src, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,      // Drehung aus der Kamera übernehmen
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ] as CFDictionary)
    }
    nonisolated static func jpeg(_ data: Data, maxSide: Int) -> Data? {
        guard let img = thumbnail(data, maxSide: maxSide) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }
    nonisolated static func aspect(_ data: Data) -> CGFloat? {
        thumbnail(data, maxSide: 64).map { CGFloat($0.width) / CGFloat(max(1, $0.height)) }
    }
}
