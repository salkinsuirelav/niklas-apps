import SwiftUI

/// Seite „Claude“: Lagebild an Claude schicken, Analyse lesen. Letzte Analyse bleibt gespeichert.
struct ClaudePage: View {
    @Environment(MakroStore.self) private var store
    @AppStorage(Pref.claudeModel) private var model = "claude-opus-5-5"
    @AppStorage(Pref.claudeAccess) private var access = ClaudeAccess.defaultValue.rawValue
    @AppStorage("claudeLast") private var last = ""
    @AppStorage("claudeLastAt") private var lastAt = 0.0
    @State private var hasKey = false
    @State private var running = false
    @State private var error: String?
    @Binding var autoStart: Bool

    static let system = """
    Du bist ein erfahrener Makro-Analyst für Index-Futures (ES und NQ). Antworte auf Deutsch, knapp. \
    Nutze nur die Daten aus der Nachricht, erfinde keine Zahlen. Keine Anlageberatung-Floskeln. \
    Formatiere GENAU so (Markdown, wird in der App als Karten dargestellt): \
    Erste Zeile „# “ + kurzer Titel mit Datum. Dann diese Abschnitte, jeweils als „## Name“ ohne Nummer: \
    „## Lage“ (2–3 Sätze, Fließtext), \
    „## Bias“ (je eine eigene Zeile „**ES: <Long/Short/Neutral> (<Wert>, Konfidenz <x> %)**“ und „**NQ: …**“, \
    darunter je 2–4 Bullets „- **Stichwort:** Text“, am Ende eine Zeile „**Fazit:** …“), \
    „## Termine“ (Bullets „- **Zeit KST · Termin:** was heiß/kühl bedeuten würde“), \
    „## Levels“ (Bullets „- **Name Wert:** was darüber/darunter zu erwarten ist“), \
    „## Risiken“ (2–4 Bullets). Kurze Sätze, keine Tabellen, keine weiteren Überschriften.
    """

    private var ready: Bool { access == ClaudeAccess.abo.rawValue || hasKey }
    private var accessLabel: String {
        let m = ClaudeAPI.models.first { $0.id == model }?.name ?? model
        return (access == ClaudeAccess.abo.rawValue ? "Abo über Claude Code" : "API") + " · " + m
    }

    var body: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            PageTitle(title: "Claude", sub: "Schickt das aktuelle Lagebild (Kurse, Bias, COT, Gamma, Termine, Headlines) an Claude · \(accessLabel)")
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    if !ready {
                        Text("Kein Zugang eingerichtet. In den Einstellungen Abo oder API-Key wählen.")
                            .font(.system(size: 12.5)).foregroundStyle(MT.muted)
                    } else if !last.isEmpty {
                        Label("Analyse vom \(Fmt.day(Date(timeIntervalSince1970: lastAt))) \(Fmt.time(Date(timeIntervalSince1970: lastAt)))", systemImage: "clock")
                            .font(.system(size: 12.5)).foregroundStyle(MT.muted)
                    } else if !running {
                        Text("Noch keine Analyse.").font(.system(size: 12.5)).foregroundStyle(MT.muted)
                    }
                    if running { ProgressView().controlSize(.small) }
                    Spacer()
                    Button { Task { await run() } } label: {
                        Label(running ? "Claude denkt …" : "Analyse erstellen", systemImage: "sparkle")
                            .font(.system(size: 12.5, weight: .medium))
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(Capsule().fill(ready ? MT.ink : MT.muted)).foregroundStyle(MT.onInk)
                            .symbolEffect(.pulse, isActive: running)
                    }
                    .buttonStyle(.soft)
                    .disabled(running || !ready)
                }
                if let error { Text(error).font(.system(size: 12.5)).foregroundStyle(MT.neg) }
            }
            .card()
            if !last.isEmpty {
                AnalysisView(text: last)
                    .transition(.opacity)
                    .animation(.smooth, value: last)
            }
        }
        .onAppear {
            hasKey = KeyStore.read() != nil
            if autoStart {
                autoStart = false
                if ready { Task { await run() } }
            }
        }
    }

    private func run() async {
        running = true
        error = nil
        defer { running = false }
        do {
            let prompt = store.claudeContext()
            #if os(macOS)
            if access == ClaudeAccess.abo.rawValue {
                last = try await ClaudeCLI.analyze(prompt: prompt, system: Self.system, model: model)
                lastAt = Date().timeIntervalSince1970
                return
            }
            #endif
            guard let k = KeyStore.read() else { hasKey = false; error = "Kein API-Key hinterlegt."; return }
            last = try await ClaudeAPI.analyze(prompt: prompt, system: Self.system, model: model, key: k)
            lastAt = Date().timeIntervalSince1970
        } catch {
            self.error = error.localizedDescription
        }
    }
}
