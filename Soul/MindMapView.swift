// MindMapView.swift – grafische Ansicht: Bereich → Projekte → Aufgaben (wie Niklas' Skizze im Notizbuch)
//
// • Entsteht automatisch aus den Daten: links die Bereiche, daneben ihre Projekte, rechts die offenen Aufgaben.
// • Manuell bearbeitbar:
//     – Bereiche und Projekte ziehen → Position wird gespeichert (mapX/mapY, auf allen Geräten gleich)
//     – Antippen → bearbeiten (Name, Ziel, Farbe, Bereich)
//     – „+“ am Knoten → neues Projekt im Bereich bzw. neue Aufgabe im Projekt
//     – Kontextmenü → Projekt in einen anderen Bereich verschieben
//     – „Neu anordnen“ → eigene Positionen verwerfen

import SwiftUI

struct MindMapView: View {
    let store: TaskStore
    @AppStorage("mapShowTasks") private var showTasks = true
    @State private var drag: (id: String, offset: CGSize)? = nil
    @State private var editingArea: Area?
    @State private var editingProject: Project?
    @State private var newProjectArea: String??          // .some(nil) = neues Projekt ohne Bereich
    @State private var creatingTask: TaskItem?
    @State private var editingTask: TaskItem?
    @State private var confirmReset = false
    @State private var editingRoutine: Routine?
    @State private var newRoutine: RoutinePreset?

    // Maße der Knoten
    static let colX: [CGFloat] = [24, 260, 520]
    static let areaSize = CGSize(width: 180, height: 56)
    static let projectSize = CGSize(width: 210, height: 46)
    static let taskSize = CGSize(width: 220, height: 32)
    static let routineSize = CGSize(width: 210, height: 34)
    static let maxTasks = 4

    var body: some View {
        let layout = computeLayout()
        VStack(alignment: .leading, spacing: 10) {
            toolbar
            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    // Linien zuerst, damit sie hinter den Knoten liegen
                    Canvas { ctx, _ in
                        for link in layout.links {
                            guard let a = layout.frame(link.from, drag), let b = layout.frame(link.to, drag) else { continue }
                            let p0 = CGPoint(x: a.maxX, y: a.midY), p1 = CGPoint(x: b.minX, y: b.midY)
                            var path = Path()
                            path.move(to: p0)
                            let dx = max(30, (p1.x - p0.x) / 2)
                            path.addCurve(to: p1, control1: CGPoint(x: p0.x + dx, y: p0.y), control2: CGPoint(x: p1.x - dx, y: p1.y))
                            ctx.stroke(path, with: .color(link.color.opacity(0.55)), lineWidth: link.thick ? 2 : 1.2)
                        }
                    }
                    .frame(width: layout.size.width, height: layout.size.height)
                    .allowsHitTesting(false)

                    ForEach(layout.nodes) { n in
                        node(n)
                            .frame(width: n.size.width, height: n.size.height)
                            .position(x: layout.frame(n.id, drag)!.midX, y: layout.frame(n.id, drag)!.midY)
                    }
                }
                .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
            }
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
        .sheet(item: $editingArea) { a in AreaEditor(store: store, area: a) }
        .sheet(item: $editingProject) { p in ProjectEditor(store: store, project: p) }
        .sheet(isPresented: Binding(get: { newProjectArea != nil }, set: { if !$0 { newProjectArea = nil } })) {
            ProjectEditor(store: store, presetArea: newProjectArea ?? nil)
        }
        .sheet(item: $creatingTask) { t in
            TaskEditor(store: store, task: t, projects: store.activeProjects) { store.add($0) }
        }
        .sheet(item: $editingTask) { t in
            TaskEditor(store: store, task: t, projects: store.activeProjects,
                       onSave: { store.update($0) }, onDelete: { store.delete(t) })
        }
        .sheet(item: $editingRoutine) { r in RoutineEditor(store: store, routine: r) }
        .sheet(item: $newRoutine) { p in RoutineEditor(store: store, presetArea: p.area, presetProject: p.project) }
        .confirmationDialog("Alle eigenen Positionen verwerfen und automatisch anordnen?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Neu anordnen") { store.resetMapLayout() }
        }
    }

    var toolbar: some View {
        HStack(spacing: 8) {
            Toggle(isOn: $showTasks) { Text("Aufgaben").font(.small) }
                .toggleStyle(.button)
                .buttonStyle(.bordered)
            Spacer()
            Button { confirmReset = true } label: { Label("Neu anordnen", systemImage: "wand.and.stars").font(.small) }
                .buttonStyle(.bordered)
        }
    }

    // MARK: Knoten

    @ViewBuilder func node(_ n: MapNode) -> some View {
        switch n.kind {
        case .area(let a):
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.name).font(.system(size: 16, weight: .bold)).lineLimit(1)
                    if !a.goal.isEmpty { Text(a.goal).font(.meta).lineLimit(1).opacity(0.85) }
                }
                Spacer(minLength: 0)
                plusButton(.white) { newProjectArea = .some(a.id) }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(a.color, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: a.color.opacity(0.3), radius: 6, y: 2)
            .contentShape(Rectangle())
            .onTapGesture { editingArea = a }
            .gesture(dragGesture(n.id) { p in store.patchArea(a.id, ["mapX": p.x, "mapY": p.y]) })
            .contextMenu {
                Button { newProjectArea = .some(a.id) } label: { Label("Projekt hinzufügen", systemImage: "plus") }
                Button { newRoutine = RoutinePreset(area: a.id, project: nil) } label: { Label("Routine hinzufügen", systemImage: "arrow.triangle.2.circlepath") }
                Button { editingArea = a } label: { Label("Bearbeiten", systemImage: "pencil") }
            }
        case .noArea:
            Text("Ohne Bereich").font(.system(size: 15, weight: .semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
        case .project(let p):
            HStack(spacing: 6) {
                Image(systemName: p.symbol).font(.system(size: 13)).foregroundStyle(p.color)
                Text(p.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                plusButton(.secondary) { var t = TaskItem(id: "", title: ""); t.projectId = p.id; creatingTask = t }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(p.color, lineWidth: 1.5))
            .contentShape(Rectangle())
            .onTapGesture { editingProject = p }
            .gesture(dragGesture(n.id) { pt in store.patchProject(p.id, ["mapX": pt.x, "mapY": pt.y]) })
            .contextMenu {
                Button { var t = TaskItem(id: "", title: ""); t.projectId = p.id; creatingTask = t } label: { Label("Aufgabe hinzufügen", systemImage: "plus") }
                Button { newRoutine = RoutinePreset(area: p.areaId, project: p.id) } label: { Label("Routine hinzufügen", systemImage: "arrow.triangle.2.circlepath") }
                Button { editingProject = p } label: { Label("Bearbeiten", systemImage: "pencil") }
                Menu {
                    ForEach(store.areas) { a in
                        Button { store.setProjectArea(p.id, a.id) } label: {
                            if p.areaId == a.id { Label(a.name, systemImage: "checkmark") } else { Text(a.name) }
                        }
                    }
                    Divider()
                    Button("Ohne Bereich") { store.setProjectArea(p.id, nil) }
                } label: { Label("Bereich", systemImage: "square.stack.3d.up") }
            }
        case .task(let t):
            HStack(spacing: 6) {
                Circle().fill(Color.secondary.opacity(0.5)).frame(width: 6, height: 6)
                Text(t.title).font(.small).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Theme.fieldBox, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { editingTask = t }
        case .routine(let r):
            // Andere Form als Projekte: Kapsel, gestrichelt, mit ↻ und Streak
            let color = store.project(r.projectId)?.color ?? store.area(r.areaId)?.color ?? Theme.accent
            let done = r.isDoneNow(DateText.today())
            HStack(spacing: 6) {
                Image(systemName: done ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
                Text(r.name).font(.small.weight(.medium)).lineLimit(1)
                Spacer(minLength: 0)
                let st = r.streak()
                if st > 0 { Text("🔥\(st)").font(.meta.monospacedDigit()).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(color.opacity(0.10), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.7), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])))
            .contentShape(Capsule())
            .onTapGesture { editingRoutine = r }
            .contextMenu {
                Button { store.toggleRoutine(r) } label: { Label(done ? "Haken entfernen" : "Heute erledigt", systemImage: "checkmark") }
                Button { editingRoutine = r } label: { Label("Bearbeiten", systemImage: "pencil") }
            }
        case .more(let count, let p):
            Text("+ \(count) weitere").font(.meta).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.leading, 8)
                .contentShape(Rectangle())
                .onTapGesture { editingProject = p }
        }
    }

    func plusButton(_ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(color)
                .frame(width: 22, height: 22)
                .background(color.opacity(0.18), in: Circle())
        }
        .buttonStyle(.plain)
    }

    /// Ziehen verschiebt den Knoten; beim Loslassen wird die neue Position (oben links) gespeichert
    func dragGesture(_ id: String, save: @escaping (CGPoint) -> Void) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { v in drag = (id, v.translation) }
            .onEnded { v in
                let layout = computeLayout()
                if let f = layout.frame(id, nil) {
                    save(CGPoint(x: max(0, (f.minX + v.translation.width).rounded()), y: max(0, (f.minY + v.translation.height).rounded())))
                }
                drag = nil
            }
    }

    // MARK: Automatische Anordnung (+ eigene Positionen)

    func computeLayout() -> MapLayout {
        var nodes: [MapNode] = [], links: [MapLink] = []
        var auto: [String: CGPoint] = [:]       // automatische Position (oben links)
        var stored: [String: CGPoint] = [:]     // eigene Position aus Firestore
        var parentOf: [String: String] = [:]    // Aufgabe → Projekt (Aufgaben wandern mit ihrem Projekt mit)
        var y: CGFloat = 24
        let rowGap: CGFloat = 12, groupGap: CGFloat = 28

        var groups: [(node: MapNode, color: Color, projects: [Project])] =
            store.areas.map { (MapNode(id: "a:" + $0.id, kind: .area($0), size: Self.areaSize), $0.color, store.projects(inArea: $0.id)) }
        let loose = store.projects(inArea: nil)
        if !loose.isEmpty || !store.routines(inArea: nil).isEmpty { groups.append((MapNode(id: "a:none", kind: .noArea, size: Self.areaSize), .secondary, loose)) }

        for g in groups {
            let top = y
            let areaRoutines: [Routine] = {
                if case .area(let a) = g.node.kind { return store.routines(inArea: a.id) }
                return store.routines(inArea: nil)
            }()
            if g.projects.isEmpty && areaRoutines.isEmpty { y += Self.areaSize.height }
            for p in g.projects {
                let pid = "p:" + p.id
                let open = showTasks ? store.tasks.filter { $0.projectId == p.id && !$0.isDone && !$0.isEvent }.sorted { $0.sortKey < $1.sortKey } : []
                let shown = Array(open.prefix(Self.maxTasks))
                let projRoutines = store.routines(inProject: p.id)
                let rows = projRoutines.count + shown.count + (open.count > shown.count ? 1 : 0)
                let blockH = max(Self.projectSize.height, CGFloat(rows) * (Self.taskSize.height + 6) - 6)
                auto[pid] = CGPoint(x: Self.colX[1], y: y + (blockH - Self.projectSize.height) / 2)
                if let x = p.mapX, let yy = p.mapY { stored[pid] = CGPoint(x: x, y: yy) }
                nodes.append(MapNode(id: pid, kind: .project(p), size: Self.projectSize))
                links.append(MapLink(from: g.node.id, to: pid, color: g.color, thick: true))
                var ty = y
                for r in projRoutines {
                    let rid = "r:" + r.id
                    auto[rid] = CGPoint(x: Self.colX[2], y: ty)
                    parentOf[rid] = pid
                    nodes.append(MapNode(id: rid, kind: .routine(r), size: Self.taskSize))
                    links.append(MapLink(from: pid, to: rid, color: p.color, thick: false))
                    ty += Self.taskSize.height + 6
                }
                for t in shown {
                    let tid = "t:" + t.id
                    auto[tid] = CGPoint(x: Self.colX[2], y: ty)
                    parentOf[tid] = pid
                    nodes.append(MapNode(id: tid, kind: .task(t), size: Self.taskSize))
                    links.append(MapLink(from: pid, to: tid, color: p.color, thick: false))
                    ty += Self.taskSize.height + 6
                }
                if open.count > shown.count {
                    let mid = "m:" + p.id
                    auto[mid] = CGPoint(x: Self.colX[2], y: ty)
                    parentOf[mid] = pid
                    nodes.append(MapNode(id: mid, kind: .more(open.count - shown.count, p), size: Self.taskSize))
                }
                y += blockH + rowGap
            }
            // Routinen des Bereichs unter seinen Projekten (eigene Form)
            for r in areaRoutines {
                let rid = "r:" + r.id
                auto[rid] = CGPoint(x: Self.colX[1], y: y)
                nodes.append(MapNode(id: rid, kind: .routine(r), size: Self.routineSize))
                links.append(MapLink(from: g.node.id, to: rid, color: g.color, thick: false))
                y += Self.routineSize.height + rowGap
            }
            if !g.projects.isEmpty || !areaRoutines.isEmpty { y -= rowGap }
            auto[g.node.id] = CGPoint(x: Self.colX[0], y: (top + y) / 2 - Self.areaSize.height / 2)
            if case .area(let a) = g.node.kind, let x = a.mapX, let yy = a.mapY { stored[g.node.id] = CGPoint(x: x, y: yy) }
            nodes.insert(g.node, at: 0)
            y += groupGap
        }

        // Endgültige Positionen: eigene vor automatischer; Aufgaben folgen der Verschiebung ihres Projekts
        var origin: [String: CGPoint] = [:]
        for n in nodes {
            let a = auto[n.id] ?? .zero
            if let s = stored[n.id] { origin[n.id] = s }
            else if let pid = parentOf[n.id], let ps = stored[pid], let pa = auto[pid] {
                origin[n.id] = CGPoint(x: a.x + ps.x - pa.x, y: a.y + ps.y - pa.y)
            } else { origin[n.id] = a }
        }
        var frames: [String: CGRect] = [:]
        for n in nodes { frames[n.id] = CGRect(origin: origin[n.id]!, size: n.size) }
        let maxX = (frames.values.map(\.maxX).max() ?? 400) + 60
        let maxY = (frames.values.map(\.maxY).max() ?? 300) + 60
        return MapLayout(nodes: nodes, links: links, frames: frames, parentOf: parentOf,
                         size: CGSize(width: max(maxX, 600), height: max(maxY, 360)))
    }
}

struct MapNode: Identifiable {
    enum Kind { case area(Area), noArea, project(Project), task(TaskItem), routine(Routine), more(Int, Project) }
    let id: String
    let kind: Kind
    let size: CGSize
}

struct MapLink { let from: String; let to: String; let color: Color; let thick: Bool }

struct MapLayout {
    let nodes: [MapNode]
    let links: [MapLink]
    let frames: [String: CGRect]
    let parentOf: [String: String]
    let size: CGSize

    /// Rahmen eines Knotens, inkl. laufendem Ziehen (Aufgaben ziehen mit ihrem Projekt mit)
    func frame(_ id: String, _ drag: (id: String, offset: CGSize)?) -> CGRect? {
        guard var f = frames[id] else { return nil }
        if let drag, drag.id == id || parentOf[id] == drag.id { f = f.offsetBy(dx: drag.offset.width, dy: drag.offset.height) }
        return f
    }
}

/// Neue Routine aus der Mindmap: vorbelegter Bereich bzw. Projekt
struct RoutinePreset: Identifiable {
    let area: String?
    let project: String?
    var id: String { (area ?? "-") + "|" + (project ?? "-") }
}
