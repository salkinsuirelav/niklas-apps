// MoreView.swift – Mehr → Einstellungen: Sync, Whoop, Geräte & Versionen, Trainings-Timer-Projekt, Design, Ernährungsziele, Claude-Helfer, Übungen
// (settingsView aus gym/app.js)

import SwiftUI

struct MoreView: View {
    @Environment(PulseStore.self) private var store
    @AppStorage(Design.key) private var design = "glass"
    @State private var goals: [String: String] = [:]
    @State private var renameId: String? = nil
    @State private var newName = ""
    @FocusState private var goalFocus: String?

    var body: some View {
        Page {
                MoreSeg()
                TopHeader(title: "Einstellungen")

                section("Sync") {
                    Text((store.online ? "Synchronisiert" : "Offline – wird später hochgeladen") + (store.userEmail.map { " · \($0)" } ?? ""))
                        .font(.system(size: 14)).foregroundStyle(Theme.muted)
                    if let e = store.error { Text(e).font(.system(size: 14)).foregroundStyle(Theme.danger) }
                    Button("Abmelden") { store.logout() }.buttonStyle(.pill)
                }

                section("Whoop") {
                    NavigationLink { WhoopView() } label: {
                        HStack {
                            Image(systemName: "heart.text.square").foregroundStyle(Theme.accent)
                            Text("Band & Live-Puls").foregroundStyle(Theme.text)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
                        }
                        .font(.system(size: 15))
                    }
                }

                section("Trainings-Timer") {
                    Text("Projekt der Gym-Aufgabe in deiner Task-App").font(.system(size: 14)).foregroundStyle(Theme.muted)
                    Picker("Projekt", selection: Binding(get: { store.gymProjectId ?? "" }, set: { store.setGymProject($0.isEmpty ? nil : $0) })) {
                        Text("Kein Projekt").tag("")
                        ForEach(store.taskProjects) { p in Text(p.name).tag(p.id) }
                    }
                    .pickerStyle(.menu)
                    .tint(Theme.text)
                }

                section("Design") {
                    HStack(spacing: 10) {
                        ForEach([("glass", "Glass"), ("classic", "Klassisch")], id: \.0) { t in
                            Button { withAnimation { design = t.0 } } label: {
                                Text(t.1).font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 12)
                                    .foregroundStyle(Theme.text)
                                    .background(design == t.0 ? Theme.accent.opacity(0.16) : Theme.glassCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(design == t.0 ? Theme.accent : Theme.glassLine, lineWidth: design == t.0 ? 1.5 : 1))
                            }
                            .buttonStyle(PressScale(scale: 0.96))
                        }
                    }
                    Text("Gilt für dieses Gerät.").font(.system(size: 14)).foregroundStyle(Theme.muted)
                }

                section("Ernährungsziele") {
                    Text("Pro Tag. Startwert für Muskelaufbau + Fettabbau bei 1,89 m / 92 kg. Nach 2–3 Wochen am Gewichtstrend anpassen.")
                        .font(.system(size: 14)).foregroundStyle(Theme.muted)
                    Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                        GridRow { goalField("kcal", "Kalorien", "kcal"); goalField("p", "Protein", "g") }
                        GridRow { goalField("c", "Kohlenhydrate", "g"); goalField("f", "Fett", "g") }
                    }
                    Text("Claude (Foto/Text → Nährwerte)").font(.system(size: 16, weight: .bold)).padding(.top, 8)
                    Text(helperLine).font(.system(size: 14)).foregroundStyle(Theme.muted)
                }

                section("Übungen") {
                    if store.exercises.isEmpty { Text("Noch keine.").foregroundStyle(Theme.muted) }
                    VStack(spacing: 0) {
                        ForEach(store.exercises) { e in
                            HStack {
                                Text(e.name)
                                Spacer()
                                Button("Umbenennen") { newName = e.name; renameId = e.id }
                                    .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.accent)
                            }
                            .padding(.vertical, 9)
                            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hair).frame(height: 1) }
                        }
                    }
                }

                section("Geräte & Versionen") {
                    DeviceVersionsList(currentApp: "Pulse").tint(Theme.accent)
                    Text("„Update fehlt“ = auf GitHub gibt es neueren Code als auf dem Gerät. Dann git pull und in Xcode ▶.")
                        .font(.system(size: 13)).foregroundStyle(Theme.muted)
                }

                Text("Pulse · Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                    .font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity)
        }
        .onAppear { loadGoals() }
        .onChange(of: store.goals) { loadGoals() }
        .onChange(of: goalFocus) { old, _ in if let old { saveGoal(old) } }
        .alert("Neuer Name", isPresented: Binding(get: { renameId != nil }, set: { if !$0 { renameId = nil } })) {
            TextField("Name", text: $newName)
            Button("Speichern") {
                let n = newName.trimmingCharacters(in: .whitespaces)
                if let id = renameId, !n.isEmpty { store.renameExercise(id, n) }
                renameId = nil
            }
            Button("Abbrechen", role: .cancel) { renameId = nil }
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 16, weight: .bold))
            content()
        }
        .card()
    }

    private func goalField(_ key: String, _ label: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.muted)
            UnitField(placeholder: "", text: Binding(get: { goals[key] ?? "" }, set: { goals[key] = $0 }), unit: unit, decimal: false)
                .focused($goalFocus, equals: key)
        }
    }

    private func loadGoals() {
        let g = store.goals
        for k in ["kcal", "p", "c", "f"] where goalFocus != k { goals[k] = Num.r0(g[k]).replacingOccurrences(of: ".", with: "") }
    }
    private func saveGoal(_ key: String) {
        guard let v = Num.parse((goals[key] ?? "").replacingOccurrences(of: ".", with: "")).map({ $0.rounded() }), v > 0, v != store.goals[key] else { return }
        store.saveGoal(key, v)
        store.showToast("Ziel gespeichert")
    }

    private var helperLine: String {
        guard let h = store.helper else {
            return "Läuft über den Mac-Helfer der Task-App (dein Claude-Abo). Noch nicht eingerichtet: Anleitung in helper/README.md."
        }
        return (h.online ? "🟢 Mac-Helfer online" : "⚪️ Mac-Helfer offline") + (h.host.isEmpty ? "" : " (\(h.host))") + ". "
            + (h.canImage ? "Fotos + Text gehen." : "Text geht. Für Fotos den Helfer einmal updaten: Update-Befehl aus helper/README.md im Mac-Terminal ausführen.")
    }
}
