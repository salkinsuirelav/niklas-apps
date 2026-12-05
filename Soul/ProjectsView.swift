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
                    PillSegment(options: [("open", "Aktiv  \(all.filter { !$0.archived }.count)"), ("closed", "Abgeschlossen  \(all.filter(\.archived).count)")],
                                selection: Binding(get: { showClosed ? "closed" : "open" }, set: { showClosed = $0 == "closed" }))
                    Spacer()
                    HeadButton(title: "Neues Projekt", symbol: "plus", primary: true) { creating = true }
                }
                #else
                Picker("", selection: $showClosed) {
                    Text("Aktiv \(all.filter { !$0.archived }.count)").tag(false)
                    Text("Abgeschlossen \(all.filter(\.archived).count)").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                #endif

                #if os(iOS)
                if shown.isEmpty {
                    Text(showClosed ? "Noch nichts abgeschlossen." : "Noch kein Projekt. Tipp oben auf +.")
                        .foregroundStyle(.secondary).card()
                }
                #else
                if shown.isEmpty && showClosed {
                    Text("Noch nichts abgeschlossen. Öffne ein Projekt und tipp auf „Abschließen“, wenn es fertig ist.")
                        .foregroundStyle(.secondary).card()
                }
                #endif
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 14)], spacing: 14) {
                    ForEach(shown) { p in
                        #if os(macOS)
                        // Mac: Projekt im aktiven Tab öffnen (wie #project/<id> in der PWA)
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
                    if !showClosed {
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
            Button { creating = true } label: { Label("Neues Projekt", systemImage: "plus") }
        }
        #endif
        .sheet(isPresented: $creating) { ProjectEditor(store: store) }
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
        let open = ts.filter { !$0.isDone }.count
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

    func content(_ p: Project) -> some View {
        let ts = store.tasks.filter { $0.projectId == p.id }
        let open = ts.filter { !$0.isDone }.sorted { ($0.date ?? "9999", Prio.rank($0.priority)) < ($1.date ?? "9999", Prio.rank($1.priority)) }
        let done = ts.filter(\.isDone).sorted { ($0.doneAt ?? 0) > ($1.doneAt ?? 0) }
        let ws = TaskStore.weekStart(DateText.today())
        #if os(macOS)
        // Mac: Kopf wie die PWA (zurück zu Projekte · Name · Menü), darunter die Liste
        let page = VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: p.name, subtitle: p.goal) {
                HeadButton(title: "Projekte", symbol: "chevron.left") { router?.open("projects") }
                Menu { projectActions(p) } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .padding(.horizontal, 10).frame(height: 32)
                    .background(Theme.field, in: Capsule())
            }
            .padding(.horizontal, Gap.page)
            detailList(p, open: open, done: done, ws: ws)
                .scrollContentBackground(.hidden)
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

    func detailList(_ p: Project, open: [TaskItem], done: [TaskItem], ws: String) -> some View {
        List {
            Section {
                HStack(spacing: 12) {
                    stat("Gesamt", Fmt.hours(store.projectMs(p.id)))
                    stat("Diese Woche", Fmt.hours(store.projectMs(p.id, from: ws, to: DateText.addDays(ws, 7))))
                    stat("Offen", "\(open.count)")
                }
                if !p.goal.isEmpty { Label(p.goal, systemImage: "target") }
                if !p.notes.isEmpty { Text(p.notes).foregroundStyle(.secondary) }
            }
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
                            Button(role: .destructive) { store.delete(t) } label: { Label("Löschen", systemImage: "trash") }
                            Button { store.move(t.id, to: DateText.today(), manual: false) } label: { Label("Heute", systemImage: "sun.max") }
                                .tint(Theme.accent)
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

// MARK: - Anlegen / Bearbeiten

struct ProjectEditor: View {
    let store: TaskStore
    var project: Project? = nil
    @State private var name = ""
    @State private var goal = ""
    @State private var notes = ""
    @State private var color = Project.colors[5]
    @State private var icon: String? = nil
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
                guard !loaded, let p = project else { return }
                loaded = true
                name = p.name; goal = p.goal; notes = p.notes; color = p.colorHex; icon = p.icon
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 480)
        #endif
    }

    func save() {
        if let p = project {
            store.patchProject(p.id, ["name": name.trimmingCharacters(in: .whitespaces), "goal": goal, "notes": notes,
                                      "color": color, "icon": icon ?? NSNull()])
        } else {
            let id = store.addProject(name: name, colorHex: color, icon: icon, goal: goal)
            if let id, !notes.isEmpty { store.patchProject(id, ["notes": notes]) }
        }
        dismiss()
    }
}
