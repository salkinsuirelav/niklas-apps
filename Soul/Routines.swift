// Routines.swift – Routinen: wiederkehrende Gewohnheiten, getrennt von Aufgaben
//
// Warum eigene Sammlung (statt wiederholender Aufgaben): Eine Aufgabe wird irgendwann fertig, eine Routine nie.
// Bei Routinen zählt nicht „erledigt?“, sondern „wie konstant?“ → Streak statt Haken-Liste.
//
// Firestore: users/<ID>/routines/<id>
//   { name, areaId, projectId (optional, z. B. Trading), rhythm "daily" | "weekdays" | "weekly",
//     weekday 0–6 (nur weekly, 0 = Montag), done ["YYYY-MM-DD", …], order, createdAt,
//     moves { "<ursprünglicher Tag>": "<neuer Tag>" }  – einzelne Termine im Plan verschoben,
//     dayOrder { "<tag>": n }                         – Position in der Plan-Spalte dieses Tages }
//
// Ein Termin bleibt über seinen URSPRÜNGLICHEN Tag erkennbar: Abhaken schreibt diesen Tag in done,
// damit die Streak auch nach dem Verschieben stimmt. Zeiterfassung: entries mit taskId = Routinen-ID.
//
// Fällig: täglich = jeden Tag, Werktage = Mo–Fr, wöchentlich = ab dem gewählten Wochentag bis erledigt (in dieser Woche).
// Streak: wie viele Zeiträume (Tage bzw. Wochen) am Stück erledigt. Ein heute noch offener Tag bricht sie nicht.

import SwiftUI
import FirebaseFirestore

nonisolated struct Routine: Identifiable, Sendable, Equatable {
    let id: String
    var name: String
    var areaId: String?
    var projectId: String?
    var rhythm: String          // daily | weekdays | weekly
    var weekday: Int            // 0 = Mo … 6 = So (nur weekly)
    var done: [String]
    var order: Double
    var createdAt: Double
    var moves: [String: String] = [:]
    var dayOrder: [String: Double] = [:]

    init(id: String, data d: [String: Any]) {
        self.id = id
        name = d["name"] as? String ?? "Routine"
        areaId = d["areaId"] as? String
        projectId = d["projectId"] as? String
        rhythm = d["rhythm"] as? String ?? "daily"
        weekday = (d["weekday"] as? NSNumber)?.intValue ?? 6
        done = d["done"] as? [String] ?? []
        order = (d["order"] as? NSNumber)?.doubleValue ?? 0
        createdAt = (d["createdAt"] as? NSNumber)?.doubleValue ?? 0
        moves = d["moves"] as? [String: String] ?? [:]
        dayOrder = (d["dayOrder"] as? [String: Any])?.compactMapValues { ($0 as? NSNumber)?.doubleValue } ?? [:]
    }

    /// Plan: Steht an diesem Tag von Natur aus ein Termin? (wöchentlich nur am gewählten Wochentag)
    func naturallyOn(_ day: String) -> Bool {
        switch rhythm {
        case "weekdays": DateText.weekday(day) < 5
        case "weekly": DateText.weekday(day) == weekday
        default: true
        }
    }

    /// Ursprüngliche Tage aller Termine, die im Plan an `day` stehen (inkl. hierher verschobener)
    func origins(showingOn day: String) -> [String] {
        var list = naturallyOn(day) && moves[day] == nil ? [day] : []
        list += moves.filter { $0.value == day && $0.key != day }.map(\.key).sorted()
        return list
    }

    /// Termin (über seinen ursprünglichen Tag) erledigt?
    func isOccurrenceDone(_ origin: String) -> Bool { isDoneNow(origin) }

    static let rhythms: [(String, String)] = [("daily", "Täglich"), ("weekdays", "Werktage"), ("weekly", "Wöchentlich")]
    var rhythmLabel: String {
        if rhythm == "weekly" { return "Wöchentlich · " + ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"][max(0, min(6, weekday))] }
        return Self.rhythms.first { $0.0 == rhythm }?.1 ?? "Täglich"
    }

    func isDone(on day: String) -> Bool { done.contains(day) }
    func doneInWeek(of day: String) -> Bool {
        let ws = DateText.addDays(day, -DateText.weekday(day))
        return (0..<7).contains { done.contains(DateText.addDays(ws, $0)) }
    }

    /// Steht die Routine heute auf dem Plan?
    func isDue(_ day: String) -> Bool {
        switch rhythm {
        case "weekdays": DateText.weekday(day) < 5
        case "weekly": DateText.weekday(day) >= weekday
        default: true
        }
    }

    /// Für heute erledigt? (wöchentlich: irgendwann in dieser Woche)
    func isDoneNow(_ day: String) -> Bool { rhythm == "weekly" ? doneInWeek(of: day) : isDone(on: day) }

    /// Zeiträume am Stück erledigt (heute bzw. diese Woche zählt mit, wenn erledigt – offen bricht nicht)
    func streak(_ today: String = DateText.today()) -> Int {
        var n = 0
        if rhythm == "weekly" {
            var w = DateText.addDays(today, -DateText.weekday(today))
            if !doneInWeek(of: w) { w = DateText.addDays(w, -7) }
            while doneInWeek(of: w) && n < 520 { n += 1; w = DateText.addDays(w, -7) }
            return n
        }
        var d = isDone(on: today) ? today : DateText.addDays(today, -1)
        var guardCount = 0
        while guardCount < 1000 {
            guardCount += 1
            if rhythm == "weekdays" && DateText.weekday(d) >= 5 { d = DateText.addDays(d, -1); continue }   // Wochenende überspringen
            guard isDone(on: d) else { break }
            n += 1
            d = DateText.addDays(d, -1)
        }
        return n
    }

    var unit: String { rhythm == "weekly" ? "Wo." : "T." }
}

extension TaskStore {
    nonisolated static func routinesRef(_ uid: String) -> CollectionReference {
        Firestore.firestore().collection("users").document(uid).collection("routines")
    }

    /// Routinen eines Bereichs, die NICHT an einem Projekt hängen
    func routines(inArea id: String?) -> [Routine] {
        let known = Set(areas.map(\.id))
        return routines.filter { r in
            r.projectId == nil && (id == nil ? (r.areaId == nil || !known.contains(r.areaId!)) : r.areaId == id)
        }
    }
    func routines(inProject id: String) -> [Routine] { routines.filter { $0.projectId == id } }

    /// Heute fällig (inkl. schon erledigte, damit man den Haken sieht)
    var routinesToday: [Routine] {
        let d = DateText.today()
        return routines.filter { ($0.isDue(d) && $0.moves[d] == nil) || $0.moves.values.contains(d) }
    }

    func routine(_ id: String?) -> Routine? { id.flatMap { i in routines.first { $0.id == i } } }

    /// Titel eines Zeiteintrags: Aufgabe oder Routine
    func entryTitle(_ e: TimeEntry) -> String? { task(e.taskId)?.title ?? routine(e.taskId).map { "↻ " + $0.name } }

    /// Läuft der Timer für GENAU diesen Termin? (alle Termine einer Routine teilen sich die ID)
    func isRoutineLive(_ r: Routine, origin: String) -> Bool {
        liveRoutineEntry(r, origin: origin) != nil
    }
    func liveRoutineEntry(_ r: Routine, origin: String) -> TimeEntry? {
        let t0 = DateText.today()
        return runningAll.first { $0.taskId == r.id && ($0.routineDay ?? t0) == origin }
    }

    /// Termin abschließen (Fokus-Modus): Timer stoppen und abhaken. Ein schon gesetzter Haken bleibt.
    func finishRoutine(_ r: Routine, origin: String) {
        stopRoutineTimer(r, origin: origin)
        if !r.isOccurrenceDone(origin) { toggleRoutine(r, on: origin) }
    }

    /// Timer für einen Routine-Termin (Eintrag mit taskId = Routinen-ID, routineDay = Tag, Projekt der Routine)
    func startRoutineTimer(_ r: Routine, origin: String = DateText.today()) {
        guard let uid = currentUID, !isRoutineLive(r, origin: origin) else { return }
        let id = Self.newID(), now = Self.nowMs()
        Firestore.firestore().collection("users").document(uid).collection("entries").document(id).setData([
            "id": id, "taskId": r.id, "routineId": r.id, "routineDay": origin, "projectId": r.projectId ?? NSNull(),
            "start": now, "end": NSNull(), "createdAt": now, "updatedAt": now,
        ])
    }

    /// Timer eines Routine-Termins stoppen (andere Termine/Timer laufen weiter)
    func stopRoutineTimer(_ r: Routine, origin: String) {
        guard let uid = currentUID else { return }
        let now = Self.nowMs()
        for e in runningAll where e.taskId == r.id && (e.routineDay ?? DateText.today()) == origin {
            Firestore.firestore().collection("users").document(uid).collection("entries").document(e.id)
                .updateData(["end": now, "updatedAt": now])
        }
    }

    /// Einen Termin im Plan auf einen anderen Tag legen (zurück auf den Ursprung = Verschiebung löschen)
    func moveRoutine(_ r: Routine, origin: String, to day: String) {
        guard let uid = currentUID else { return }
        let value: Any = day == origin ? FieldValue.delete() : day
        let fields: [AnyHashable: Any] = [FieldPath(["moves", origin]): value, "updatedAt": Self.nowMs()]
        Self.routinesRef(uid).document(r.id).updateData(fields)
    }

    func addRoutine(name: String, areaId: String?, projectId: String?, rhythm: String, weekday: Int) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let uid = currentUID else { return }
        let id = Self.newID(), now = Self.nowMs()
        Self.routinesRef(uid).document(id).setData([
            "id": id, "name": name, "areaId": areaId ?? NSNull(), "projectId": projectId ?? NSNull(),
            "rhythm": rhythm, "weekday": weekday, "done": [String](),
            "order": (routines.map(\.order).max() ?? -1) + 1, "createdAt": now, "updatedAt": now,
        ])
    }

    func patchRoutine(_ id: String, _ changes: [String: Any]) {
        guard let uid = currentUID else { return }
        var c = changes
        c["updatedAt"] = Self.nowMs()
        Self.routinesRef(uid).document(id).updateData(c)
    }

    func deleteRoutine(_ id: String) {
        guard let uid = currentUID else { return }
        Self.routinesRef(uid).document(id).delete()
    }

    /// Haken für heute setzen/entfernen (wöchentlich: entfernt den Haken dieser Woche)
    func toggleRoutine(_ r: Routine) { toggleRoutine(r, on: DateText.today()) }

    /// Abhaken für einen bestimmten Tag (Plan-Spalten). Wöchentlich: Haken gilt für die ganze Woche.
    func toggleRoutine(_ r: Routine, on t0: String) {
        guard let uid = currentUID else { return }
        let ref = Self.routinesRef(uid).document(r.id)
        if r.isDoneNow(t0) {
            let ws = DateText.addDays(t0, -DateText.weekday(t0))
            let remove = r.rhythm == "weekly" ? (0..<7).map { DateText.addDays(ws, $0) } : [t0]
            ref.updateData(["done": FieldValue.arrayRemove(remove), "updatedAt": Self.nowMs()])
        } else {
            ref.updateData(["done": FieldValue.arrayUnion([t0]), "updatedAt": Self.nowMs()])
        }
    }

    /// Journal abgeschlossen → passende Routine („Check-In“) für heute abhaken
    func markCheckInRoutineDone() {
        guard let uid = currentUID else { return }
        let t0 = DateText.today()
        for r in routines where !r.isDone(on: t0) {
            let s = r.name.lowercased()
            if s.contains("check-in") || s.contains("check in") || s.contains("checkin") {
                Self.routinesRef(uid).document(r.id).updateData(["done": FieldValue.arrayUnion([t0]), "updatedAt": Self.nowMs()])
            }
        }
    }
}

// MARK: - Block „Routinen“ oben in Heute

struct RoutinesBlock: View {
    let store: TaskStore
    @State private var editing: Routine?
    @State private var creating = false

    var body: some View {
        let t0 = DateText.today()
        let list = store.routinesToday
        VStack(alignment: .leading, spacing: Gap.head) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent)
                Text("Routinen").font(.sectionTitle)
                CountBadge(count: list.filter { !$0.isDoneNow(t0) }.count)
                Spacer()
                Button { creating = true } label: {
                    Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                        .frame(width: 30, height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Neue Routine")
            }
            if list.isEmpty {
                Text("Noch keine Routine für heute. Leg mit + eine an, z. B. Daily Analyse oder Weekly Review.")
                    .font(.small).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, r in
                        if i > 0 { Divider() }
                        RoutineRow(store: store, routine: r, day: t0) { editing = r }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 4)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            }
        }
        .sheet(item: $editing) { r in RoutineEditor(store: store, routine: r) }
        .sheet(isPresented: $creating) { RoutineEditor(store: store) }
    }
}

struct RoutineRow: View {
    let store: TaskStore
    let routine: Routine
    let day: String
    let onOpen: () -> Void

    var body: some View {
        let done = routine.isDoneNow(day)
        let streak = routine.streak(day)
        let color = store.project(routine.projectId)?.color ?? store.area(routine.areaId)?.color ?? Theme.accent
        HStack(spacing: 10) {
            Button { store.toggleRoutine(routine) } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(done ? color : .secondary)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 2) {
                Text(routine.name).font(.body15).foregroundStyle(done ? .secondary : .primary)
                Text(where_).font(.meta).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if streak > 0 {
                Text("🔥 \(streak)").font(.small.monospacedDigit().weight(.semibold))
                    .foregroundStyle(streak >= 3 ? Color.orange : .secondary)
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
    }

    var where_: String {
        var parts: [String] = []
        if let a = store.area(routine.areaId) { parts.append(a.name) }
        if let p = store.project(routine.projectId) { parts.append(p.name) }
        parts.append(routine.rhythmLabel)
        return parts.joined(separator: " · ")
    }
}

// MARK: - Routine anlegen / bearbeiten

struct RoutineEditor: View {
    let store: TaskStore
    var routine: Routine? = nil
    var presetArea: String? = nil
    var presetProject: String? = nil
    @State private var name = ""
    @State private var areaId: String? = nil
    @State private var projectId: String? = nil
    @State private var rhythm = "daily"
    @State private var weekday = 6
    @State private var loaded = false
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, z. B. Daily Analyse", text: $name)
                } footer: { Text("Eine Routine wird nie „fertig“. Gezählt wird, wie oft am Stück du sie schaffst (Streak).") }
                Section {
                    Picker("Rhythmus", selection: $rhythm) {
                        ForEach(Routine.rhythms, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    if rhythm == "weekly" {
                        Picker("Ab Wochentag", selection: $weekday) {
                            ForEach(0..<7, id: \.self) { Text(["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"][$0]).tag($0) }
                        }
                    }
                }
                Section {
                    Picker("Bereich", selection: $areaId) {
                        Text("Ohne Bereich").tag(String?.none)
                        ForEach(store.areas) { a in Text(a.name).tag(Optional(a.id)) }
                    }
                    Picker("Projekt (optional)", selection: $projectId) {
                        Text("Keins").tag(String?.none)
                        ForEach(store.activeProjects.filter { areaId == nil || $0.areaId == areaId }) { p in Text(p.name).tag(Optional(p.id)) }
                    }
                } footer: { Text("Meist hängt eine Routine am Bereich. Nur bei Dauerprojekten wie Trading auch am Projekt. Für Übergreifendes (Weekly Review) einen Bereich „System“ anlegen.") }
                if let r = routine {
                    Section {
                        LabeledContent("Streak", value: "\(r.streak()) \(r.rhythm == "weekly" ? "Wochen" : "Tage")")
                        LabeledContent("Insgesamt erledigt", value: "\(r.done.count)×")
                    }
                    Section {
                        Button("Routine löschen", role: .destructive) { confirmDelete = true }
                    }
                    .confirmationDialog("„\(r.name)“ löschen? Die Streak geht verloren.", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Löschen", role: .destructive) { store.deleteRoutine(r.id); dismiss() }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(routine == nil ? "Neue Routine" : "Routine")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if let r = routine {
                    name = r.name; areaId = r.areaId; projectId = r.projectId; rhythm = r.rhythm; weekday = r.weekday
                } else {
                    projectId = presetProject
                    areaId = presetArea ?? store.project(presetProject)?.areaId
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 440)
        #endif
    }

    func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        if let r = routine {
            store.patchRoutine(r.id, ["name": n, "areaId": areaId ?? NSNull(), "projectId": projectId ?? NSNull(),
                                      "rhythm": rhythm, "weekday": weekday])
        } else {
            store.addRoutine(name: n, areaId: areaId, projectId: projectId, rhythm: rhythm, weekday: weekday)
        }
        dismiss()
    }
}


/// Routine in einer Plan-Spalte: gestrichelte Kapsel mit ↻, Haken, Timer und Streak. Ziehbar wie Aufgaben.
struct PlanRoutineCard: View {
    let store: TaskStore
    let routine: Routine
    let day: String          // Spalte, in der die Karte steht
    let origin: String       // ursprünglicher Tag des Termins (für Haken + Streak)
    let onOpen: () -> Void

    var body: some View {
        let done = routine.isOccurrenceDone(origin)
        let canCheck = day <= DateText.today()
        let color = store.area(routine.areaId)?.color ?? Theme.accent
        let live = store.isRoutineLive(routine, origin: origin)
        let isToday = day == DateText.today()
        let project = store.project(routine.projectId)
        let area = store.area(routine.areaId)
        HStack(spacing: 8) {
            Button {
                if canCheck { store.toggleRoutine(routine, on: origin) }
            } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(done ? color : .secondary)
                    .opacity(canCheck ? 1 : 0.4)
            }
            .buttonStyle(.plain)
            Text("↻").font(.small).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 1) {
                Text(routine.name)
                    .font(.small)
                    .strikethrough(done)
                    .foregroundStyle(done ? .secondary : .primary)
                    .lineLimit(1)
                // Wozu gehört die Routine? Projekt (mit Symbol), sonst Bereich
                HStack(spacing: 3) {
                    if let project {
                        Image(systemName: project.symbol).foregroundStyle(project.color)
                        Text(project.name).lineLimit(1)
                    } else if let area {
                        Circle().fill(area.color).frame(width: 6, height: 6)
                        Text(area.name).lineLimit(1)
                    }
                    if origin != day {
                        Text((project != nil || area != nil ? "· " : "") + "verschoben von "
                             + ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"][DateText.weekday(origin)])
                    }
                }
                .font(.meta).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            let st = routine.streak(DateText.today())
            if st > 1 { Text("🔥\(st)").font(.small.monospacedDigit()).foregroundStyle(.secondary) }
            // Timer nur am heutigen Tag (oder wenn er schon läuft) – sonst starten alle künftigen Termine mit
            if !done && (isToday || live) {
                Button { live ? store.stopRoutineTimer(routine, origin: origin) : store.startRoutineTimer(routine, origin: origin) } label: {
                    Image(systemName: live ? "stop.fill" : "play")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(live ? .white : .secondary)
                        .frame(width: 22, height: 22)
                        .background(live ? color : .clear, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(live ? "Timer stoppen" : "Timer starten")
            }
        }
        .padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 6)
        .background(color.opacity(0.06), in: Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(live ? 0.9 : 0.45), style: StrokeStyle(lineWidth: live ? 1.5 : 1, dash: [4, 3])))
        .opacity(done ? 0.7 : 1)
        .contentShape(Capsule())
        .onTapGesture(perform: onOpen)
        .draggable("rt|\(routine.id)|\(origin)")
        .contextMenu {
            Button(action: onOpen) { Label("Bearbeiten", systemImage: "pencil") }
            if origin != day {
                Button { store.moveRoutine(routine, origin: origin, to: origin) } label: {
                    Label("Zurück auf ursprünglichen Tag", systemImage: "arrow.uturn.backward")
                }
            }
        }
    }
}
