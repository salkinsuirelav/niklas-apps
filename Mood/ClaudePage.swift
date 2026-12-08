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
    Du bist ein erfahrener Makro-Analyst für Index-Futures (ES und NQ). Antworte auf Deutsch, knapp und gegliedert. \
    Nutze nur die Daten aus der Nachricht, erfinde keine Zahlen. Struktur: \
    1) Lage in einem Satz. 2) Bias für ES und NQ mit Begründung (Makro, COT, Gamma, Risk Tone). \
    3) Heute und morgen wichtige Termine und was ein heißer oder kühler Wert bedeuten würde. \
    4) Wichtige Levels (Zero Gamma, Call Wall, Put Wall) und was über oder unter ihnen zu erwarten ist. \
    5) Risiken, die den Bias kippen könnten. Keine Anlageberatung-Floskeln.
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
                    }
                    Spacer()
                    Button { Task { await run() } } label: {
                        Label(running ? "Claude denkt …" : "Analyse erstellen", systemImage: "sparkle")
                            .font(.system(size: 12.5, weight: .medium))
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(Capsule().fill(ready ? MT.ink : MT.muted)).foregroundStyle(.white)
                            .symbolEffect(.pulse, isActive: running)
                    }
                    .buttonStyle(.soft)
                    .disabled(running || !ready)
                }
                if let error { Text(error).font(.system(size: 12.5)).foregroundStyle(MT.neg) }
                if running { ProgressView().controlSize(.small) }
                if !last.isEmpty {
                    Text("Analyse vom \(Fmt.day(Date(timeIntervalSince1970: lastAt))) \(Fmt.time(Date(timeIntervalSince1970: lastAt)))")
                        .font(.system(size: 11)).foregroundStyle(MT.muted)
                    Text(markdown(last)).font(.system(size: 14)).lineSpacing(4).textSelection(.enabled)
                        .frame(maxWidth: 900, alignment: .leading)
                        .transition(.opacity)
                } else if !running {
                    Text("Noch keine Analyse.").font(.system(size: 13)).foregroundStyle(MT.muted)
                }
            }
            .card()
            .animation(.smooth, value: last)
        }
        .onAppear {
            hasKey = KeyStore.read() != nil
            if autoStart {
                autoStart = false
                if ready { Task { await run() } }
            }
        }
    }

    private func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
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
