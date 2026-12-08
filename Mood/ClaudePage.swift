import SwiftUI

/// Seite „Claude“: Lagebild an Claude schicken, Analyse lesen. Letzte Analyse bleibt gespeichert.
struct ClaudePage: View {
    @Environment(MakroStore.self) private var store
    @AppStorage("claudeModel") private var model = "claude-opus-5-5"
    @AppStorage("claudeLast") private var last = ""
    @AppStorage("claudeLastAt") private var lastAt = 0.0
    @State private var key = ""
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

    var body: some View {
        VStack(alignment: .leading, spacing: MT.gap) {
            PageTitle(title: "Claude", sub: "Schickt das aktuelle Lagebild (Kurse, Bias, COT, Gamma, Termine, Headlines) an Claude")
            if !hasKey { keyCard }
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    PillMenu(options: ClaudeAPI.models.map { ($0.id, $0.name) }, selection: $model)
                    Spacer()
                    if hasKey {
                        Button("Key ändern") { hasKey = false }.buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(MT.muted)
                    }
                    Button { Task { await run() } } label: {
                        Label(running ? "Claude denkt …" : "Analyse erstellen", systemImage: "sparkle")
                            .font(.system(size: 12.5, weight: .medium))
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(Capsule().fill(hasKey ? MT.ink : MT.muted)).foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(running || !hasKey)
                }
                if let error { Text(error).font(.system(size: 12.5)).foregroundStyle(MT.neg) }
                if running { ProgressView().controlSize(.small) }
                if !last.isEmpty {
                    Text("Analyse vom \(Fmt.day(Date(timeIntervalSince1970: lastAt))) \(Fmt.time(Date(timeIntervalSince1970: lastAt)))")
                        .font(.system(size: 11)).foregroundStyle(MT.muted)
                    Text(markdown(last)).font(.system(size: 14)).lineSpacing(4).textSelection(.enabled)
                        .frame(maxWidth: 900, alignment: .leading)
                } else if !running {
                    Text("Noch keine Analyse.").font(.system(size: 13)).foregroundStyle(MT.muted)
                }
            }
            .card()
        }
        .onAppear {
            hasKey = KeyStore.read() != nil
            if autoStart {
                autoStart = false
                if hasKey { Task { await run() } }
            }
        }
    }

    private var keyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Anthropic API-Key").font(.system(size: 15, weight: .medium))
            Text("Der Key bleibt im Schlüsselbund dieses Geräts. Erstellen unter platform.claude.com → Settings → API Keys.")
                .font(.system(size: 12)).foregroundStyle(MT.muted)
            HStack {
                SecureField("sk-ant-…", text: $key).textFieldStyle(.roundedBorder)
                Button("Speichern") {
                    KeyStore.save(key.trimmingCharacters(in: .whitespacesAndNewlines))
                    key = ""
                    hasKey = KeyStore.read() != nil
                }
                .buttonStyle(.plain).font(.system(size: 12.5, weight: .medium))
                .padding(.horizontal, 14).padding(.vertical, 7).background(Capsule().fill(MT.ink)).foregroundStyle(.white)
            }
        }
        .card(.warm)
    }

    private func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }

    private func run() async {
        guard let k = KeyStore.read() else { hasKey = false; return }
        running = true
        error = nil
        defer { running = false }
        do {
            last = try await ClaudeAPI.analyze(prompt: store.claudeContext(), system: Self.system, model: model, key: k)
            lastAt = Date().timeIntervalSince1970
        } catch {
            self.error = error.localizedDescription
        }
    }
}
