// Areas.swift – Bereiche (Areas): die oberste Ebene über den Projekten
//
// Aufbau (Niklas' Planung 2027):
//   1. Bereich (Area)  – z. B. Finance, Health, Social. Kein Enddatum, optional ein Halbjahresziel.
//   2. Projekt         – hat ein Ergebnis, gehört zu einem Bereich (project.areaId)
//   3. Aufgabe (Task)  – wie bisher, gehört zu einem Projekt (task.projectId)
//
// Firestore: users/<ID>/areas/<id> { name, color, goal, order, mapX, mapY, createdAt }
// Projekte bekommen zusätzlich areaId, mapX, mapY. Neue Felder, die PWA ignoriert sie.

import SwiftUI
import FirebaseFirestore

nonisolated struct Area: Identifiable, Sendable, Equatable {
    let id: String
    var name: String
    var colorHex: String
    var goal: String
    var order: Double
    var mapX: Double?
    var mapY: Double?
    var createdAt: Double

    init(id: String, data d: [String: Any]) {
        self.id = id
        name = d["name"] as? String ?? "Bereich"
        colorHex = d["color"] as? String ?? "#0090ff"
        goal = d["goal"] as? String ?? ""
        order = (d["order"] as? NSNumber)?.doubleValue ?? 0
        mapX = (d["mapX"] as? NSNumber)?.doubleValue
        mapY = (d["mapY"] as? NSNumber)?.doubleValue
        createdAt = (d["createdAt"] as? NSNumber)?.doubleValue ?? 0
    }

    var color: Color { Color(hex: colorHex) }
}

extension TaskStore {
    nonisolated static func areasRef(_ uid: String) -> CollectionReference {
        Firestore.firestore().collection("users").document(uid).collection("areas")
    }

    func area(_ id: String?) -> Area? { id.flatMap { i in areas.first { $0.id == i } } }

    /// Aktive Projekte eines Bereichs (nil = ohne Bereich bzw. Bereich gibt es nicht mehr)
    func projects(inArea id: String?) -> [Project] {
        let known = Set(areas.map(\.id))
        return projects
            .filter { !$0.archived && (id == nil ? ($0.areaId == nil || !known.contains($0.areaId!)) : $0.areaId == id) }
            .sorted { $0.createdAt < $1.createdAt }
    }

    @discardableResult
    func addArea(name: String, colorHex: String, goal: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let uid = currentUID else { return nil }
        let id = Self.newID(), now = Self.nowMs()
        Self.areasRef(uid).document(id).setData([
            "id": id, "name": name, "color": colorHex, "goal": goal,
            "order": (areas.map(\.order).max() ?? -1) + 1, "createdAt": now, "updatedAt": now,
        ])
        return id
    }

    func patchArea(_ id: String, _ changes: [String: Any]) {
        guard let uid = currentUID else { return }
        var c = changes
        c["updatedAt"] = Self.nowMs()
        Self.areasRef(uid).document(id).updateData(c)
    }

    /// Bereich löschen: Projekte bleiben, nur ohne Bereich
    func deleteArea(_ id: String) {
        guard let uid = currentUID else { return }
        let batch = Firestore.firestore().batch()
        let now = Self.nowMs()
        for p in projects where p.areaId == id {
            batch.updateData(["areaId": NSNull(), "updatedAt": now], forDocument: Self.projectsRef(uid).document(p.id))
        }
        batch.deleteDocument(Self.areasRef(uid).document(id))
        batch.commit()
    }

    func setProjectArea(_ projectId: String, _ areaId: String?) {
        patchProject(projectId, ["areaId": areaId ?? NSNull()])
    }

    /// Mindmap: alle eigenen Positionen löschen → wieder automatisch anordnen
    func resetMapLayout() {
        guard let uid = currentUID else { return }
        let batch = Firestore.firestore().batch()
        for a in areas where a.mapX != nil {
            batch.updateData(["mapX": FieldValue.delete(), "mapY": FieldValue.delete()], forDocument: Self.areasRef(uid).document(a.id))
        }
        for p in projects where p.mapX != nil {
            batch.updateData(["mapX": FieldValue.delete(), "mapY": FieldValue.delete()], forDocument: Self.projectsRef(uid).document(p.id))
        }
        batch.commit()
    }
}

// MARK: - Bereich anlegen / bearbeiten

struct AreaEditor: View {
    let store: TaskStore
    var area: Area? = nil
    @State private var name = ""
    @State private var goal = ""
    @State private var color = Project.colors[5]
    @State private var loaded = false
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, z. B. Finance", text: $name)
                    TextField("Halbjahresziel (optional)", text: $goal, axis: .vertical).lineLimit(1...4)
                } footer: { Text("Ein Bereich läuft dauerhaft. Darunter hängen die Projekte, darunter die Aufgaben.") }
                Section("Farbe") {
                    HStack {
                        ForEach(Project.colors, id: \.self) { c in
                            Circle().fill(Color(hex: c)).frame(width: 28, height: 28)
                                .overlay { if c == color { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                                .onTapGesture { color = c }
                        }
                    }
                }
                if let area {
                    Section {
                        Button("Bereich löschen", role: .destructive) { confirmDelete = true }
                    } footer: { Text("Die Projekte bleiben erhalten, nur ohne Bereich.") }
                    .confirmationDialog("„\(area.name)“ löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Löschen", role: .destructive) { store.deleteArea(area.id); dismiss() }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(area == nil ? "Neuer Bereich" : "Bereich bearbeiten")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                guard !loaded, let a = area else { return }
                loaded = true
                name = a.name; goal = a.goal; color = a.colorHex
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 380)
        #endif
    }

    func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        if let area {
            store.patchArea(area.id, ["name": n, "goal": goal, "color": color])
        } else {
            store.addArea(name: n, colorHex: color, goal: goal)
        }
        dismiss()
    }
}
