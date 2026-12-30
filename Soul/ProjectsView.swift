// ProjectsView.swift – Projekte: Übersicht, Detail, Anlegen/Bearbeiten (wie viewProjects()/viewProject() in views.js)

import SwiftUI
import FirebaseFirestore

// MARK: - Schreiben

extension TaskStore {
    nonisolated static func projectsRef(_ uid: String) -> CollectionReference {
        Firestore.firestore().collection("users").document(uid).collection("projects")
    }

    /// Neues Projekt (gleiche Felder wie save-project in der PWA). Gibt die neue ID zurück.
    @discardableResult
    func addProject(name: String, colorHex: String, icon: String?, goal: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let uid = currentUID else { return nil }
        let id = Self.newID(), now = Self.nowMs()
        Self.projectsRef(uid).document(id).setData([
            "id": id, "name": name, "color": colorHex, "icon": icon ?? NSNull(), "goal": goal, "notes": "",
            "archived": false, "createdAt": now, "updatedAt": now,
        ])
        return id
    }

    /// Einzelne Felder eines Projekts ändern (name, color, icon, goal, notes, archived)
    func patchProject(_ id: String, _ changes: [String: Any]) {
        guard let uid = currentUID else { return }
        var c = changes
        c["updatedAt"] = Self.nowMs()
        Self.projectsRef(uid).document(id).updateData(c)
    }

    /// Projekt löschen: Aufgaben bleiben, nur ohne Projekt
    func deleteProject(_ id: String) {
        guard let uid = currentUID else { return }
        let batch = Firestore.firestore().batch()
        let now = Self.nowMs()
        for t in tasks where t.projectId == id {
            batch.updateData(["projectId": NSNull(), "updatedAt": now], forDocument: Self.tasksRef(uid).document(t.id))
        }
        batch.deleteDocument(Self.projectsRef(uid).document(id))
        batch.commit()
    }

    func projectMs(_ id: String, from: String? = nil, to: String? = nil) -> Double {
        guard let from, let to else {
            return entries.filter { entryProject($0) == id }.reduce(0) { $0 + $1.ms() }
        }
        return tracked(from: from, to: to, project: .some(id))
    }
}

// MARK: - Übersicht

struct ProjectsView: View {
    let store: TaskStore
    @State private var showClosed = false
    @State private var creating = false
    @State private var creatingArea = false
    @State private var editingArea: Area?
    @State private var newInArea: String?? = nil
    @State private var editingRoutine: Routine?
    @State private var newRoutineArea: RoutinePreset?
    @AppStorage("projectsMode") private var mode = "list"     // "list" | "map"
    #if os(macOS)
    @Environment(MacRouter.self) private var router: MacRouter?
    #endif

    var body: some View {
        let all = store.projects.sorted { $0.createdAt < $1.createdAt }
        let shown = all.filter { $0.archived == showClosed }
        let ws = TaskStore.weekStart(DateText.today())
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                #if os(macOS)
                // Wie viewProjects(): Kopf, 3 Kennzahlen, Reiter + „Neues Projekt“, dann gleich große Karten
                PageHeader(title: "Projekte", subtitle: "Gib deiner Zeit eine Richtung.") { EmptyView() }
                HStack(spacing: 14) {
                    statBox("Projekt-Stunden insgesamt", Fmt.hours(all.reduce(0) { $0 + store.projectMs($1.id) }))
                    statBox("In Arbeit", "\(all.filter { !$0.archived }.count)")
                    statBox("Abgeschlossen", "\(all.filter(\.archived).count)")
                }
                HStack {
                    PillSegment(options: [("list", "Liste"), ("map", "Mindmap")], selection: $mode)
                    if mode == "list" {
                        PillSegment(options: [("open", "Aktiv  \(all.filter { !$0.archived }.count)"), ("closed", "Abgeschlossen  \(all.filter(\.archived).count)")],
                                    selection: Binding(get: { showClosed ? "closed" : "open" }, set: { showClosed = $0 == "closed" }))
                    }
                    Spacer()
                    HeadButton(title: "Neuer Bereich", symbol: "square.stack.3d.up") { creatingArea = true }
                    HeadButton(title: "Neues Projekt", symbol: "plus", primary: true) { creating = true }
                }
                #else
                Picker("", selection: $mode) {
                    Text("Liste").tag("list")
                    Text("Mindmap").tag("map")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if mode == "list" {
                    Picker("", selection: $showClosed) {
                        Text("Aktiv \(all.filter { !$0.archived }.count)").tag(false)
                        Text("Abgeschlossen \(all.filter(\.archived).count)").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                #endif

                if mode == "map" {
                    MindMapView(store: store)
                        #if os(macOS)
                        .frame(height: 640)
                        #else
                        .frame(height: 560)
                        #endif
                } else if showClosed {

                    if shown.isEmpty {
                        Text("Noch nichts abgeschlossen. Öffne ein Projekt und tipp auf „Abschließen“, wenn es fertig ist.")
                            .foregroundStyle(.secondary).card()
                    }
                    grid(shown, ws: ws, addButton: false)
                } else {
                    // Aktiv: nach Bereichen gruppiert (Bereich → Projekte), dann „Ohne Bereich“
                    if store.areas.isEmpty && shown.isEmpty {
                        Text("Noch nichts angelegt. Leg zuerst einen Bereich an (z. B. Finance), dann Projekte darin.")
                            .foregroundStyle(.secondary).card()
                    }
                    ForEach(store.areas) { a in
                        VStack(alignment: .leading, spacing: 10) {
                            areaHeader(a)
                            let ps = store.projects(inArea: a.id)
                            let rs = store.routines.filter { $0.areaId == a.id }
                            if ps.isEmpty && rs.isEmpty {
                                Button { newInArea = .some(a.id) } label: {
                                    Label("Erstes Projekt in \(a.name)", systemImage: "plus").font(.small).foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            } else {
                                grid(ps, ws: ws, addButton: false, routines: rs, area: a)
                            }
                        }
                        .padding(.top, 6)
                    }
                    let loose = store.projects(inArea: nil)
                    if !loose.isEmpty || store.areas.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            if !store.areas.isEmpty {
                                Text("Ohne Bereich").font(.sectionTitle).foregroundStyle(.secondary)
                            }
                            grid(loose, ws: ws, addButton: true)
                        }
                        .padding(.top, 6)
                    }
                }
            }
            #if os(macOS)
            .padding(.bottom, 40)
            #else
            .padding(.vertical, 16)
            #endif
            .page(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle("Projekte")
        #if os(iOS)
        .toolbar {
            Menu {
                Button { creating = true } label: { Label("Neues Projekt", systemImage: "folder.badge.plus") }
                Button { creatingArea = true } label: { Label("Neuer Bereich", systemImage: "square.stack.3d.up") }
            } label: { Label("Neu", systemImage: "plus") }
        }
        #endif
        .sheet(isPresented: $creating) { ProjectEditor(store: store) }
        .sheet(isPresented: $creatingArea) { AreaEditor(store: store) }
        .sheet(item: $editingArea) { a in AreaEditor(store: store, area: a) }
        .sheet(item: $editingRoutine) { r in RoutineEditor(store: store, routine: r) }
        .sheet(item: $newRoutineArea) { p in RoutineEditor(store: store, presetArea: p.area) }
        .sheet(isPresented: Binding(get: { newInArea != nil }, set: { if !$0 { newInArea = nil } })) {
            ProjectEditor(store: store, presetArea: newInArea ?? nil)
        }
    }

    /// Routinen eines Bereichs als eigene Kachel im Raster neben den Projekten (gestrichelt, mit ↻ – wie in der Mindmap)
    func routinesTile(_ list: [Routine], area: Area?) -> some View {
        let t0 = DateText.today()
        let color = area?.color ?? Theme.accent
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 14, weight: .semibold)).foregroundStyle(color)
                Text("Routinen").font(.system(size: 14, weight: .semibold))
                Spacer()
                Text("\(list.filter { $0.isDue(t0) && !$0.isDoneNow(t0) }.count) heute offen").font(.meta).foregroundStyle(.secondary)
            }
            .padding(.bottom, 2)
            ForEach(list) { r in
                let done = r.isDoneNow(t0)
                HStack(spacing: 8) {
                    Button { store.toggleRoutine(r) } label: {
                        Image(systemName: done ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 17, weight: .light))
                            .foregroundStyle(done ? color : .secondary)
                    }
                    .buttonStyle(.plain)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(r.name).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
                        Text([store.project(r.projectId)?.name, r.rhythmLabel].compactMap { $0 }.joined(separator: " · "))
                            .font(.meta).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    let st = r.streak(t0)
                    if st > 0 { Text("🔥 \(st)").font(.meta.monospacedDigit().weight(.semibold)).foregroundStyle(st >= 3 ? Color.orange : .secondary) }
                }
                .contentShape(Rectangle())
                .onTapGesture { editingRoutine = r }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        #if os(macOS)
        .frame(maxWidth: .infinity, minHeight: ProjectCard.macHeight, alignment: .topLeading)
        #else
        .frame(maxWidth: .infinity, alignment: .topLeading)
        #endif
        .background(color.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
            .strokeBorder(color.opacity(0.45), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
    }

    /// Kopf eines Bereichs: Farbe · Name · Halbjahresziel · Bearbeiten / + Projekt
    func areaHeader(_ a: Area) -> some View {
        HStack(alignment: .center, spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(a.color).frame(width: 4, height: a.goal.isEmpty ? 22 : 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(a.name).font(.sectionTitle)
                if !a.goal.isEmpty { Text("🎯 \(a.goal)").font(.small).foregroundStyle(.secondary).lineLimit(2) }
            }
            CountBadge(count: store.projects(inArea: a.id).count)
            Spacer()
            Button { newInArea = .some(a.id) } label: {
                Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).frame(width: 30, height: 30)
                    .background(Theme.card, in: Circle())
            }
            .buttonStyle(.plain).help("Projekt in \(a.name) anlegen")
            Button { newRoutineArea = RoutinePreset(area: a.id, project: nil) } label: {
                Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 13, weight: .semibold)).frame(width: 30, height: 30)
                    .background(Theme.card, in: Circle())
            }
            .buttonStyle(.plain).help("Routine in \(a.name) anlegen")
            Button { editingArea = a } label: {
                Image(systemName: "pencil").font(.system(size: 13, weight: .semibold)).frame(width: 30, height: 30)
                    .background(Theme.card, in: Circle())
            }
            .buttonStyle(.plain).help("Bereich bearbeiten")
        }
    }

    /// Projekt-Karten im Raster (Mac: Klick öffnet im Tab, iPhone: Detailseite)
    func grid(_ list: [Project], ws: String, addButton: Bool, routines: [Routine] = [], area: Area? = nil) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 14)], spacing: 14) {
            // Routinen als erste Kachel: gehören zum Bereich, sind aber kein Projekt
            if !routines.isEmpty { routinesTile(routines, area: area) }
            ForEach(list) { p in
                #if os(macOS)
                Button { router?.open("project:\(p.id)") } label: {
                    ProjectCard(store: store, project: p, weekStart: ws)
                }
                .buttonStyle(.plain)
                #else
                NavigationLink { ProjectDetailView(store: store, projectId: p.id) } label: {
                    ProjectCard(store: store, project: p, weekStart: ws)
                }
                .buttonStyle(.plain)
                #endif
            }
            #if os(macOS)
            if addButton {
                Button { creating = true } label: {
                    Label("Projekt anlegen", systemImage: "plus")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: ProjectCard.macHeight)
                        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                            .strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            #endif
        }
    }

    func statBox(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            PanelLabel(label)
            Text(value).font(.system(size: 22, weight: .semibold))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

struct ProjectCard: View {
    let store: TaskStore
    let project: Project
    let weekStart: String

    var body: some View {
        let ts = store.tasks.filter { $0.projectId == project.id }
        let open = ts.filter { !$0.isDone && !$0.isEvent }.count
        let weeks = (0..<8).map { i -> Double in
            let a = DateText.addDays(weekStart, (i - 7) * 7)
            return store.projectMs(project.id, from: a, to: DateText.addDays(a, 7)) / 3_600_000
        }
        #if os(macOS)
        // .pcard: Kopf · Ziel (Zeile immer reserviert, damit alle Karten gleich hoch sind) · Zahl + Verlauf · Fuß
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: project.symbol).font(.system(size: 15)).foregroundStyle(project.color).frame(width: 20)
                Text(project.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if project.archived {
                    Text("✓ Abgeschlossen").font(.system(size: 12)).padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Theme.field, in: Capsule())
                }
            }
            Text(project.goal.isEmpty ? " " : "🎯 \(project.goal)")
                .font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                .padding(.top, 6).padding(.bottom, 12)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Fmt.hours(weeks.last! * 3_600_000)).font(.system(size: 20, weight: .semibold))
                    PanelLabel("diese Woche")
                }
                Spacer()
                Sparkline(values: weeks, color: project.color).frame(width: 120, height: 32)
            }
            Divider().padding(.top, 14)
            HStack {
                Text("\(Fmt.hours(store.projectMs(project.id))) insgesamt")
                Spacer()
                Text("\(open) offen · \(ts.count - open) erledigt")
            }
            .font(.system(size: 12.5).monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.top, 12)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: Self.macHeight, alignment: .topLeading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .hoverLift()
        .opacity(project.archived ? 0.8 : 1)
        #else
        VStack(alignment: .leading, spacing: 10) {
            Label(project.name, systemImage: project.symbol)
                .font(.cardHeading)
                .labelStyle(ChipLabelStyle(color: project.color))
                .lineLimit(1)
            if !project.goal.isEmpty {
                Text("🎯 \(project.goal)").font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading) {
                    Text(Fmt.hours(weeks.last! * 3_600_000)).font(.bigNumber)
                    Text("diese Woche").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Sparkline(values: weeks, color: project.color).frame(width: 110, height: 32)
            }
            Text("\(open) offen · \(ts.count - open) erledigt · \(Fmt.hours(store.projectMs(project.id))) gesamt")
                .font(.caption).foregroundStyle(.secondary)
        }
        .card()
        .overlay(alignment: .top) {
            UnevenRoundedRectangle(topLeadingRadius: Theme.radius, topTrailingRadius: Theme.radius)
                .fill(project.color).frame(height: 4)
        }
        .opacity(project.archived ? 0.7 : 1)
        #endif
    }

    static let macHeight: CGFloat = 168
}

/// Mini-Verlauf: Stunden der letzten Wochen als Linie
struct Sparkline: View {
    let values: [Double]
    let color: Color
    var body: some View {
        GeometryReader { g in
            let maxV = max(values.max() ?? 0, 0.0001)
            let pts = values.enumerated().map { i, v in
                CGPoint(x: g.size.width * CGFloat(i) / CGFloat(max(1, values.count - 1)),
                        y: g.size.height - 3 - CGFloat(v / maxV) * (g.size.height - 6))
            }
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: g.size.height))
                    pts.forEach { p.addLine(to: $0) }
                    p.addLine(to: CGPoint(x: g.size.width, y: g.size.height))
                }
                .fill(color.opacity(0.12))
                Path { p in p.addLines(pts) }
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

// MARK: - Detail

struct ProjectDetailView: View {
    let store: TaskStore
    let projectId: String
    @State private var newTitle = ""
    @State private var editing: TaskItem?
    @State private var editingProject = false
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss
    #if os(macOS)
    @Environment(MacRouter.self) private var router: MacRouter?
    #endif

    var body: some View {
        if let p = store.project(projectId) {
            content(p)
        } else {
            ContentUnavailableView("Projekt nicht gefunden", systemImage: "folder.badge.questionmark")
        }
    }

    /// Termine des Projekts ab heute (laufende Serien immer) – vergangene stehen nur noch im Kalender
    func upcomingEvents(_ p: Project) -> [TaskItem] {
        let t0 = DateText.today()
        return store.tasks
            .filter { $0.projectId == p.id && $0.isEvent && !$0.isDone && (($0.date ?? "") >= t0 || $0.hasFuture) }
            .sorted { $0.sortKey < $1.sortKey }
    }

    func content(_ p: Project) -> some View {
        let ts = store.tasks.filter { $0.projectId == p.id }
        let open = ts.filter { !$0.isDone && !$0.isEvent }.sorted { ($0.date ?? "9999", Prio.rank($0.priority)) < ($1.date ?? "9999", Prio.rank($1.priority)) }
        let done = ts.filter(\.isDone).sorted { ($0.doneAt ?? 0) > ($1.doneAt ?? 0) }
        let ws = TaskStore.weekStart(DateText.today())
        #if os(macOS)
        // Mac wie viewProject() der PWA: Kopf (← Projekte · Name · Abschließen · Löschen),
        // 3 Kennzahlen, links Eingabe + Offen/Erledigt als Karten, rechts Panel Name/Ziel/Notizen/Symbol/Farbe
        let page = VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: p.name, subtitle: "") {
                HeadButton(title: "Projekte", symbol: "chevron.left") { router?.open("projects") }
                if p.archived {
                    HeadButton(title: "Wieder aktivieren", symbol: "arrow.uturn.backward") { store.patchProject(p.id, ["archived": false]) }
                } else {
                    HeadButton(title: "Abschließen", symbol: "checkmark") { store.patchProject(p.id, ["archived": true]) }
                }
                Button { confirmDelete = true } label: {
                    Label("Löschen", systemImage: "trash").font(.system(size: 13, weight: .medium)).foregroundStyle(.red)
                        .padding(.horizontal, 14).frame(height: 32)
                        .background(Color.red.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, Gap.page)
            ScrollView { macDetail(p, open: open, done: done, ws: ws) }
        }
        .background(Theme.background)
        return sheets(page, p)
        #else
        let page = detailList(p, open: open, done: done, ws: ws)
            .navigationTitle(p.name)
            .toolbar {
                Menu { projectActions(p) } label: { Image(systemName: "ellipsis.circle") }
            }
        return sheets(page, p)
        #endif
    }

    /// Löschen-Rückfrage + Blätter (Aufgabe bearbeiten, Projekt bearbeiten)
    func sheets<V: View>(_ v: V, _ p: Project) -> some View {
        v
            .confirmationDialog("Projekt löschen? Die Aufgaben bleiben erhalten, nur ohne Projekt.", isPresented: $confirmDelete) {
                Button("Löschen", role: .destructive) { store.deleteProject(p.id); dismiss() }
            }
            .sheet(item: $editing) { t in
                TaskEditor(store: store, task: t, projects: store.activeProjects, onSave: { store.update($0) }, onDelete: { store.delete(t) })
            }
            .sheet(isPresented: $editingProject) { ProjectEditor(store: store, project: p) }
    }

    /// Bearbeiten · Abschließen/Aktivieren · Löschen
    @ViewBuilder func projectActions(_ p: Project) -> some View {
        Button { editingProject = true } label: { Label("Bearbeiten", systemImage: "pencil") }
        if p.archived {
            Button { store.patchProject(p.id, ["archived": false]) } label: { Label("Wieder aktivieren", systemImage: "arrow.uturn.backward") }
        } else {
            Button { store.patchProject(p.id, ["archived": true]); dismiss() } label: { Label("Abschließen", systemImage: "checkmark.seal") }
        }
        Button(role: .destructive) { confirmDelete = true } label: { Label("Löschen", systemImage: "trash") }
    }

    #if os(macOS)
    func macDetail(_ p: Project, open: [TaskItem], done: [TaskItem], ws: String) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 20) {
                statBox("Stunden gesamt", Fmt.hours(store.projectMs(p.id)))
                statBox("Diese Woche", Fmt.hours(store.projectMs(p.id, from: ws, to: DateText.addDays(ws, 7))))
                statBox("Aufgaben", "\(open.count)", small: "offen · \(done.count) erledigt")
            }
            // Zwei feste Spalten: links Ziel → Gewohnheiten → Aufgaben, rechts Zeit pro Woche → Projekt-Panel
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: Gap.item) {
                    GoalHero(store: store, project: p, open: open.count, done: done.count).padding(.bottom, 12)
                    HabitsCard(store: store, project: p).padding(.bottom, 12)
                    HStack(spacing: 8) {
                        Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                        TextField("Aufgabe für dieses Projekt… Enter", text: $newTitle)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14))
                            .onSubmit {
                                let t = newTitle.trimmingCharacters(in: .whitespaces)
                                guard !t.isEmpty else { return }
                                store.add(title: t, date: nil, time: nil, projectId: p.id)
                                newTitle = ""
                            }
                    }
                    .padding(.horizontal, 16).frame(height: 40)
                    .background(Theme.card, in: Capsule())
                    .shadow(color: .black.opacity(0.04), radius: 1, y: 1)
                    .padding(.bottom, 12)

                    GroupTitle("Offen  \(open.count)")
                    if open.isEmpty {
                        Text("Keine offenen Aufgaben.").font(.small).foregroundStyle(.secondary).padding(.vertical, 6)
                    }
                    ForEach(open) { t in
                        TaskCard(store: store, task: t, onOpen: { editing = t }, onFocus: { store.focusTaskId = t.id })
                    }
                    let events = upcomingEvents(p)
                    if !events.isEmpty {
                        GroupTitle("Termine  \(events.count)").padding(.top, 14)
                        ForEach(events) { t in TaskCard(store: store, task: t, onOpen: { editing = t }) }
                    }
                    if !done.isEmpty {
                        GroupTitle("Erledigt  \(done.count)").padding(.top, 14)
                        ForEach(done.prefix(30)) { t in
                            TaskCard(store: store, task: t, onOpen: { editing = t }).opacity(0.6)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                VStack(spacing: 20) {
                    WeeklyHoursCard(store: store, project: p)
                    ProjectSidePanel(store: store, project: p)
                }
                .frame(width: 320)
            }
        }
        .padding(.horizontal, Gap.page).padding(.bottom, Gap.page)
    }

    func statBox(_ label: String, _ value: String, small: String = "") -> some View {
        VStack(alignment: .leading, spacing: 6) {
            PanelLabel(label)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value).font(.system(size: 22, weight: .semibold))
                if !small.isEmpty { Text(small).font(.small).foregroundStyle(.secondary) }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
    #endif

    func detailList(_ p: Project, open: [TaskItem], done: [TaskItem], ws: String) -> some View {
        List {
            Section {
                HStack(spacing: 12) {
                    stat("Gesamt", Fmt.hours(store.projectMs(p.id)))
                    stat("Diese Woche", Fmt.hours(store.projectMs(p.id, from: ws, to: DateText.addDays(ws, 7))))
                    stat("Offen", "\(open.count)")
                }
                if !p.notes.isEmpty { Text(p.notes).foregroundStyle(.secondary) }
            }
            // Weg zum Ziel: Ziel + Ringe, Gewohnheiten mit Raster, Stunden pro Woche
            Section {
                GoalHero(store: store, project: p, open: open.count, done: done.count)
                HabitsCard(store: store, project: p)
                WeeklyHoursCard(store: store, project: p)
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            Section("Offen") {
                TextField("Aufgabe für dieses Projekt…", text: $newTitle)
                    .onSubmit {
                        store.add(title: newTitle, date: nil, time: nil, projectId: p.id)
                        newTitle = ""
                    }
                ForEach(open) { t in
                    TaskRow(task: t) { store.toggleDone(t) }
                        .contentShape(Rectangle())
                        .onTapGesture { editing = t }
                        .swipeActions {
                            Button(role: t.isOpenSeries ? nil : .destructive) { store.requestDelete(t) } label: { Label("Löschen", systemImage: "trash") }
                                .tint(.red)
                            Button { store.move(t.id, to: DateText.today(), manual: false) } label: { Label("Heute", systemImage: "sun.max") }
                                .tint(Theme.accent)
                        }
                }
            }
            let events = upcomingEvents(p)
            if !events.isEmpty {
                Section("Termine") {
                    ForEach(events) { t in
                        TaskRow(task: t) {}
                            .contentShape(Rectangle())
                            .onTapGesture { editing = t }
                            .swipeActions {
                                Button(role: t.isOpenSeries ? nil : .destructive) { store.requestDelete(t) } label: { Label("Löschen", systemImage: "trash") }
                                    .tint(.red)
                            }
                    }
                }
            }
            if !done.isEmpty {
                Section("Erledigt") {
                    ForEach(done.prefix(30)) { t in
                        TaskRow(task: t) { store.toggleDone(t) }.opacity(0.6)
                    }
                }
            }
        }
    }

    func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.cardHeading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#if os(macOS)
/// Rechtes Panel der Projektseite (wie .panel in viewProject): direkt bearbeiten, speichert von selbst
struct ProjectSidePanel: View {
    let store: TaskStore
    let project: Project
    @State private var name = ""
    @State private var goal = ""
    @State private var notes = ""
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PanelLabel("Name")
            TextField("Projektname", text: $name).textFieldStyle(.plain).modifier(FieldBox()).padding(.bottom, 12)
            PanelLabel("Ziel")
            TextField("Woran merkst du, dass das Projekt fertig ist?", text: $goal, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(1...4).modifier(FieldBox()).padding(.bottom, 12)
            PanelLabel("Notizen")
            TextField("Worum geht's? Links, Ideen…", text: $notes, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(7...20).modifier(FieldBox()).padding(.bottom, 12)
            PanelLabel("Symbol")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                ForEach(Project.icons, id: \.self) { i in
                    let on = (project.icon ?? "folder") == i
                    Button { store.patchProject(project.id, ["icon": i]) } label: {
                        Image(systemName: Project.symbol(for: i)).font(.system(size: 15))
                            .frame(maxWidth: .infinity).frame(height: 38)
                            .foregroundStyle(on ? Color.white : project.color)
                            .background(on ? project.color : Theme.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 12)
            PanelLabel("Farbe")
            HStack(spacing: 8) {
                ForEach(Project.colors, id: \.self) { c in
                    Button { store.patchProject(project.id, ["color": c]) } label: {
                        Circle().fill(Color(hex: c)).frame(width: 24, height: 24)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(c == project.colorHex ? 0.8 : 0), lineWidth: 2).padding(-3))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 4)
        }
        .font(.system(size: 14))
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .onAppear {
            guard !loaded else { return }
            loaded = true
            name = project.name; goal = project.goal; notes = project.notes
        }
        // Tippen → nach kurzer Pause speichern (nicht bei jedem Buchstaben schreiben)
        .task(id: name + "\u{1}" + goal + "\u{1}" + notes) {
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { save() }
        }
        .onDisappear(perform: save)
    }

    func save() {
        guard loaded else { return }
        var patch: [String: Any] = [:]
        let n = name.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty, n != project.name { patch["name"] = n }
        if goal != project.goal { patch["goal"] = goal }
        if notes != project.notes { patch["notes"] = notes }
        if !patch.isEmpty { store.patchProject(project.id, patch) }
    }
}
#endif

// MARK: - Anlegen / Bearbeiten

struct ProjectEditor: View {
    let store: TaskStore
    var project: Project? = nil
    var presetArea: String? = nil         // neues Projekt direkt in diesem Bereich (aus der Mindmap)
    @State private var name = ""
    @State private var goal = ""
    @State private var notes = ""
    @State private var color = Project.colors[5]
    @State private var icon: String? = nil
    @State private var areaId: String? = nil
    @State private var loaded = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Ziel: Woran merkst du, dass es fertig ist?", text: $goal)
                    TextField("Notizen", text: $notes, axis: .vertical).lineLimit(2...6)
                }
                Section {
                    Picker("Bereich", selection: $areaId) {
                        Text("Ohne Bereich").tag(String?.none)
                        ForEach(store.areas) { a in Text(a.name).tag(Optional(a.id)) }
                    }
                }
                Section("Farbe") {
                    HStack {
                        ForEach(Project.colors, id: \.self) { c in
                            Circle().fill(Color(hex: c)).frame(width: 28, height: 28)
                                .overlay { if c == color { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                                .onTapGesture { color = c }
                        }
                    }
                }
                Section("Symbol") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                        ForEach(Project.icons, id: \.self) { i in
                            Image(systemName: Project.symbol(for: i))
                                .frame(width: 40, height: 40)
                                .foregroundStyle(icon == i || (icon == nil && i == "folder") ? .white : Color(hex: color))
                                .background(icon == i || (icon == nil && i == "folder") ? Color(hex: color) : Theme.field,
                                            in: RoundedRectangle(cornerRadius: 10))
                                .onTapGesture { icon = i }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(project == nil ? "Neues Projekt" : "Projekt bearbeiten")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                guard let p = project else {
                    areaId = presetArea
                    if let a = store.area(presetArea) { color = a.colorHex }
                    return
                }
                name = p.name; goal = p.goal; notes = p.notes; color = p.colorHex; icon = p.icon; areaId = p.areaId
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 480)
        #endif
    }

    func save() {
        if let p = project {
            store.patchProject(p.id, ["name": name.trimmingCharacters(in: .whitespaces), "goal": goal, "notes": notes,
                                      "color": color, "icon": icon ?? NSNull(), "areaId": areaId ?? NSNull()])
        } else {
            let id = store.addProject(name: name, colorHex: color, icon: icon, goal: goal)
            if let id, !notes.isEmpty || areaId != nil { store.patchProject(id, ["notes": notes, "areaId": areaId ?? NSNull()]) }
        }
        dismiss()
    }
}
