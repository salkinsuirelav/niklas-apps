// Alternatives.swift – „Alternativen anzeigen“: Ersatzübung, wenn ein Gerät belegt ist
//
// Vorschläge = Übungen derselben Muskelgruppe aus der Bibliothek. Zuerst die mit gleicher Bewegung
// (Drücken, Fliegende, Rudern, Ziehen von oben, Kniebeuge, Hüftstreckung …), dann die, die du schon
// einmal gemacht hast. Tauschen ersetzt die Übung im heutigen Training an derselben Stelle.
// Das Ziel aus dem Plan wandert mit (gym_days.alt: neue Übung → ursprüngliche Übung).

import SwiftUI

private let patterns: [(String, [String])] = [
    ("fly", ["fliegende", "butterfly", "crossover", "pec deck", "fly"]),
    ("press", ["bankdrucken", "brustpresse", "schulterdrucken", "schulterpresse", "arnold", "liegestutz", "dips", "press"]),
    ("raise", ["seitheben", "frontheben", "reverse butterfly", "face pull"]),
    ("row", ["rudern", "row"]),
    ("vertical", ["latzug", "klimmzug", "uberzug", "pullover", "pulldown"]),
    ("squat", ["kniebeuge", "squat", "beinpresse", "hackenschmidt", "ausfallschritt", "step up", "lunge"]),
    ("hinge", ["kreuzheben", "good morning", "hip thrust", "glute bridge", "pull through", "hyperextension", "ruckenstrecker", "rack pull"]),
    ("legext", ["beinstrecker"]),
    ("legcurl", ["beinbeuger", "nordic"]),
    ("curl", ["curl"]),
    ("triceps", ["trizeps", "french press", "kickback", "enges bankdrucken"]),
    ("calf", ["waden"]),
]

private func pattern(_ name: String) -> String? {
    let n = Search.norm(name)
    return patterns.first { $0.1.contains { n.contains($0) } }?.0
}

extension PulseStore {
    /// Muskelgruppe einer Übung über die Bibliothek (nil = eigene Übung, unbekannt)
    func groupOf(_ exId: String) -> String? {
        let n = Search.norm(exName(exId))
        return ExerciseLibrary.all.first { Search.norm($0.name) == n }?.group
    }

    func alternatives(_ exId: String, date: String) -> [LibraryExercise] {
        guard let g = groupOf(exId) else { return [] }
        let me = Search.norm(exName(exId)), pat = pattern(exName(exId))
        let taken = Set(exIdsOfDay(date).map { Search.norm(exName($0)) })
        let done = Set(sessionsByEx.keys.map { Search.norm(exName($0)) })
        return ExerciseLibrary.all
            .filter { $0.group == g && Search.norm($0.name) != me && !taken.contains(Search.norm($0.name)) }
            .enumerated()
            .sorted { a, b in
                func score(_ l: LibraryExercise) -> Int {
                    (pat != nil && pattern(l.name) == pat ? 2 : 0) + (done.contains(Search.norm(l.name)) ? 1 : 0)
                }
                let sa = score(a.element), sb = score(b.element)
                return sa != sb ? sa > sb : a.offset < b.offset
            }
            .map(\.element)
    }

    /// Übung im Training ersetzen. Hat die alte schon Sätze, bleibt sie stehen und die neue kommt darüber.
    func swapEx(_ date: String, old: String, new: String) {
        var ids = exIdsOfDay(date).filter { $0 != new }
        guard let i = ids.firstIndex(of: old) else { addToDay(date, new); return }
        if setsOf(old, date: date).isEmpty { ids[i] = new } else { ids.insert(new, at: i) }
        var alt = days[date]?.alt ?? [:]
        alt[new] = alt[old] ?? old      // Ziel der ursprünglichen Planübung behalten
        saveDay(date, exIds: ids)
        put("gym_days", date, ["alt": alt])
        showToast("Getauscht: \(exName(new))")
    }
}

struct AlternativesSheet: View {
    @Environment(PulseStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let exId: String
    let date: String
    @State private var showPicker = false

    var body: some View {
        let list = store.alternatives(exId, date: date)
        let pat = pattern(store.exName(exId))
        SheetBody {
            SheetHead(title: "Statt \(store.exName(exId))")
            if list.isEmpty {
                Text("Für diese Übung kenne ich keine Muskelgruppe. Such dir unten eine beliebige Übung aus.")
                    .foregroundStyle(Theme.muted)
            } else {
                Text("Gleiche Muskelgruppe (\(store.groupOf(exId) ?? "")). Antippen tauscht die Übung im heutigen Training.")
                    .font(.system(size: 13)).foregroundStyle(Theme.muted)
                VStack(spacing: 0) {
                    ForEach(list, id: \.name) { l in
                        RowButton(action: { swap(store.pickNew(l.name)) }) {
                            HStack {
                                Text(l.name)
                                Spacer()
                                if pat != nil && pattern(l.name) == pat {
                                    Text("ähnlich").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
                                }
                            }
                        }
                    }
                }
            }
            Button { showPicker = true } label: { Label("Andere Übung suchen", systemImage: "magnifyingglass") }
                .buttonStyle(.pill(wide: true))
        }
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $showPicker) {
            ExercisePicker(title: "Ersatz wählen", exclude: store.exIdsOfDay(date)) { id in
                showPicker = false
                swap(id)
            }
        }
    }

    private func swap(_ new: String) {
        store.swapEx(date, old: exId, new: new)
        dismiss()
    }
}
