import SwiftUI

/// Bearbeitet die Auswahl-Punkte des Reviews (Setups, Emotionen, Fehler) und die Tageslimits.
/// Gespeichert in settings.json im Journal-Ordner, also dieselbe Liste wie in der Journal-PWA.
struct JournalOptionsEditor: View {
    @Environment(JournalStore.self) private var journal
    @Environment(\.dismiss) private var dismiss
    @State private var setups: [String] = []
    @State private var emotions: [String] = []
    @State private var mistakes: [String] = []
    @State private var lossLimit = ""
    @State private var maxTrades = ""
    @State private var loaded = false

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            HStack {
                Text("Journal-Auswahl").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("Abbrechen") { dismiss() }
                Button("Sichern") { save(); dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(16)
            Divider()
            form
        }
        .frame(width: 520, height: 640)
        .onAppear(perform: load)
        #else
        NavigationStack {
            form
                .navigationTitle("Journal-Auswahl")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Sichern") { save(); dismiss() } }
                }
        }
        .onAppear(perform: load)
        #endif
    }

    private var form: some View {
        Form {
            listSection("Setups", $setups, prompt: "Neues Setup")
            listSection("Emotionen", $emotions, prompt: "Neue Emotion")
            listSection("Fehler", $mistakes, prompt: "Neuer Fehler")
            Section("Tageslimits") {
                TextField("Verlustlimit pro Tag ($)", text: $lossLimit)
                TextField("Max. Trades pro Tag", text: $maxTrades)
                Text("Die Statistik zählt Tage über dem Limit. Leer lassen = kein Limit.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                Text("Umbenennen ändert alte Reviews nicht: Trades mit dem alten Namen tauchen in der Statistik weiter unter dem alten Namen auf. Checklisten pro Setup legst du im Tab Strategien an.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func listSection(_ title: String, _ items: Binding<[String]>, prompt: String) -> some View {
        Section(title) {
            ForEach(items.wrappedValue.indices, id: \.self) { i in
                HStack(spacing: 8) {
                    TextField(title, text: Binding(get: { items.wrappedValue.indices.contains(i) ? items.wrappedValue[i] : "" },
                                                   set: { if items.wrappedValue.indices.contains(i) { items.wrappedValue[i] = $0 } }))
                        .labelsHidden()
                    Spacer(minLength: 0)
                    Button { move(items, i, -1) } label: { Image(systemName: "chevron.up") }
                        .buttonStyle(.borderless).disabled(i == 0)
                    Button { move(items, i, 1) } label: { Image(systemName: "chevron.down") }
                        .buttonStyle(.borderless).disabled(i == items.wrappedValue.count - 1)
                    Button(role: .destructive) { items.wrappedValue.remove(at: i) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                }
            }
            Button { items.wrappedValue.append(prompt) } label: { Label("Hinzufügen", systemImage: "plus") }
                .buttonStyle(.borderless)
        }
    }

    private func move(_ items: Binding<[String]>, _ i: Int, _ d: Int) {
        let j = i + d
        guard items.wrappedValue.indices.contains(j) else { return }
        items.wrappedValue.swapAt(i, j)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        setups = journal.setups
        emotions = journal.emotions
        mistakes = journal.mistakes
        lossLimit = journal.dailyLossLimit.map { Fmt.num($0) } ?? ""
        maxTrades = journal.maxTradesPerDay.map { "\($0)" } ?? ""
    }

    private func save() {
        func clean(_ l: [String]) -> [String] {
            var seen = Set<String>()
            return l.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && seen.insert($0).inserted }
        }
        let s = clean(setups), e = clean(emotions), m = clean(mistakes)
        let ll = Double(lossLimit.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "."))
        let mt = Int(maxTrades)
        journal.saveSettings { d in
            d["setups"] = s
            d["emotions"] = e
            d["mistakes"] = m
            if let ll { d["dailyLossLimit"] = ll } else { d.removeValue(forKey: "dailyLossLimit") }
            if let mt { d["maxTradesPerDay"] = mt } else { d.removeValue(forKey: "maxTradesPerDay") }
        }
    }
}
