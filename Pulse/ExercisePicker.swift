// ExercisePicker.swift – Übung auswählen: deine Übungen, Bibliothek nach Muskelgruppe, Suche, neu anlegen
// (exercisePicker aus gym/app.js)

import SwiftUI

struct ExercisePicker: View {
    @Environment(PulseStore.self) private var store
    let title: String
    let exclude: [String]
    let onPick: (String) -> Void
    @State private var q = ""
    @FocusState private var focused: Bool

    var body: some View {
        let ql = q.trimmingCharacters(in: .whitespaces)
        let used = Set(exclude)
        let ownNames = Set(store.exercisesById.values.map { Search.norm($0.name) })
        let lib: [String: LibraryExercise] = Dictionary(ExerciseLibrary.all.map { (Search.norm($0.name), $0) }, uniquingKeysWith: { a, _ in a })
        let recent: (String) -> String = { id in store.setsOf(id).last?.date ?? "" }
        let mine = store.exercises
            .filter { !used.contains($0.id) && (ql.isEmpty || Search.matches(ql, $0.name, lib[Search.norm($0.name)]?.alias ?? "")) }
            .sorted { let ra = recent($0.id), rb = recent($1.id); return ra != rb ? ra > rb : $0.name.localizedCompare($1.name) == .orderedAscending }
        let sugg = ExerciseLibrary.all.filter { !ownNames.contains(Search.norm($0.name)) && (ql.isEmpty || Search.matches(ql, $0.name, $0.alias, $0.group)) }
        let exact = !ql.isEmpty && (ownNames.contains(Search.norm(ql)) || lib[Search.norm(ql)] != nil)

        SheetBody {
            SheetHead(title: title)
            GlassField(placeholder: "Suchen oder neu anlegen…", text: $q)
                .focused($focused)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit {
                    if let first = mine.first { onPick(first.id) }
                    else if let s = sugg.first { onPick(store.pickNew(s.name)) }
                    else if !ql.isEmpty { onPick(store.pickNew(ql)) }
                }
            VStack(spacing: 0) {
                if !ql.isEmpty && !exact && mine.isEmpty && sugg.isEmpty { newRow(ql) }
                if !mine.isEmpty {
                    SectionLabel("Deine Übungen")
                    ForEach(mine) { e in
                        RowButton(action: { onPick(e.id) }) {
                            Text(e.name)
                            Spacer()
                            let r = recent(e.id)
                            if !r.isEmpty { Text(Day.label(r)).font(.system(size: 14)).foregroundStyle(Theme.muted) }
                        }
                    }
                }
                if !ql.isEmpty {
                    if !sugg.isEmpty {
                        SectionLabel("Bibliothek")
                        ForEach(sugg, id: \.self) { l in libRow(l, showGroup: true) }
                    }
                } else {
                    ForEach(ExerciseLibrary.groups, id: \.self) { g in
                        let items = sugg.filter { $0.group == g }
                        if !items.isEmpty {
                            SectionLabel(g)
                            ForEach(items, id: \.self) { l in libRow(l, showGroup: false) }
                        }
                    }
                }
                if !ql.isEmpty && !exact && (!mine.isEmpty || !sugg.isEmpty) {
                    SectionLabel("Nicht dabei?")
                    newRow(ql)
                }
            }
        }
        .presentationDetents([.large])
    }

    private func newRow(_ name: String) -> some View {
        RowButton(action: { onPick(store.pickNew(name)) }) {
            Image(systemName: "plus").foregroundStyle(Theme.accent)
            Text("„\(name)“ neu anlegen").foregroundStyle(Theme.accent)
        }
    }
    private func libRow(_ l: LibraryExercise, showGroup: Bool) -> some View {
        RowButton(action: { onPick(store.pickNew(l.name)) }) {
            Text(l.name)
            Spacer()
            if showGroup { Text(l.group).font(.system(size: 14)).foregroundStyle(Theme.muted) }
        }
    }
}
