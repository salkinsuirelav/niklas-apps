import SwiftUI
import UniformTypeIdentifiers

/// Einstellungen: Mac über ⌘, bzw. Zahnrad, iPhone als Blatt.
struct SettingsView: View {
    @AppStorage(Pref.instrument) private var instrument = "NQ"
    @AppStorage(Pref.refresh) private var refresh = 30
    @AppStorage("calMinStars") private var minStars = 2
    @AppStorage("calRange") private var range = CalRange.week.rawValue
    @AppStorage(Pref.gammaMode) private var gMode = GammaCalc.Mode.all.rawValue
    @AppStorage(Pref.gammaWeight) private var gWeight = GammaCalc.Weight.oi.rawValue
    @AppStorage(Pref.claudeAccess) private var access = ClaudeAccess.defaultValue.rawValue
    @AppStorage(Pref.claudeModel) private var model = "claude-opus-5-5"
    @AppStorage(ChartLevel.storageKey) private var levelsOff = ""
    @AppStorage(Appearance.key) private var appearance = Appearance.auto.rawValue
    @State private var key = ""
    @Environment(JournalStore.self) private var journal
    @State private var pickFolder = false
    @State private var confirmArchive = false
    @State private var editOptions = false
    @State private var archived: Int?
    @State private var hasKey = KeyStore.read() != nil
    @State private var cli: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        #if os(macOS)
        form.frame(width: 560, height: 680)
        #else
        NavigationStack {
            form
                .navigationTitle("Einstellungen")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
        #endif
    }

    private var form: some View {
        Form {
            Section("Allgemein") {
                Picker("Darstellung", selection: $appearance) {
                    ForEach(Appearance.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .onChange(of: appearance) { _, v in Appearance.apply(v) }
                Picker("Standard-Instrument", selection: $instrument) {
                    ForEach(Instrument.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                Picker("Auto-Update", selection: $refresh) {
                    Text("Alle 10 Sekunden").tag(10)
                    Text("Alle 30 Sekunden").tag(30)
                    Text("Jede Minute").tag(60)
                    Text("Alle 5 Minuten").tag(300)
                    Text("Aus").tag(0)
                }
                Text("Gilt für Kurse und Chart. News laden jede Minute, der Kalender alle 3 Minuten (rund um eine Veröffentlichung alle 30 s). Bremst investing.com, pausiert der Kalender 2 bis 30 Minuten. Gamma alle 5 Minuten, COT alle 6 Stunden.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Wirtschaftstermine") {
                Picker("Zeitraum", selection: $range) {
                    ForEach(CalRange.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                Picker("Wichtigkeit", selection: $minStars) {
                    Text("★ ab 1").tag(1); Text("★★ ab 2").tag(2); Text("★★★ nur 3").tag(3)
                }
            }
            Section("Zero Gamma") {
                Picker("Laufzeit", selection: $gMode) {
                    ForEach(GammaCalc.Mode.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                Picker("Gewichtung", selection: $gWeight) {
                    ForEach(GammaCalc.Weight.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                Text("„Nächster Verfall“ ist meist 0DTE und reagiert schneller. Volumen zeigt, wo heute gehandelt wird, Open Interest die stehenden Positionen.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Chart-Levels") {
                ForEach(ChartLevel.allCases) { l in
                    Toggle(l.title, isOn: ChartLevel.binding(l, $levelsOff))
                }
                Text("Gilt auch für das Levels-Menü über dem Chart. Vortag, Overnight, Cash-Open und VWAP rechnet Mood aus den Kerzen (Zeiten New York).")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Journal") {
                LabeledContent("Ordner", value: journal.folder?.path ?? "nicht gewählt")
                Button("Ordner wählen …") { pickFolder = true }
                Text("Der Ordner, in den der ATAS-Indikator die Trades schreibt (iCloud Drive → 03 Ressources → Trading Journal). Mood liest und schreibt dieselben Dateien wie die Journal-PWA.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Auswahl im Review bearbeiten (Setups, Emotionen, Fehler) …") { editOptions = true }
                    .disabled(journal.folder == nil)
                Text("Setups: \(journal.setups.joined(separator: ", "))")
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                Button("Neu starten: alte Einträge archivieren …") { confirmArchive = true }
                    .disabled(journal.folder == nil)
                if let archived { Text("\(archived) Dateien nach „Archiv/“ verschoben.").font(.footnote).foregroundStyle(.secondary) }
            }
            Section("Claude") {
                Picker("Zugang", selection: $access) {
                    ForEach(ClaudeAccess.available) { Text($0.label).tag($0.rawValue) }
                }
                Picker("Modell", selection: $model) {
                    ForEach(ClaudeAPI.models, id: \.id) { Text($0.name).tag($0.id) }
                }
                if access == ClaudeAccess.abo.rawValue {
                    #if os(macOS)
                    LabeledContent("Claude Code", value: cli ?? "wird gesucht …")
                    Text("Nutzt dein Claude-Abo über Claude Code auf diesem Mac (`claude -p`). Einmal im Terminal `claude` starten und anmelden, danach läuft es ohne API-Kosten.")
                        .font(.footnote).foregroundStyle(.secondary)
                    #endif
                } else {
                    if hasKey {
                        LabeledContent("API-Key", value: "im Schlüsselbund gespeichert")
                        Button("Key entfernen", role: .destructive) { KeyStore.save(""); hasKey = false }
                    } else {
                        SecureField("API-Key (sk-ant-…)", text: $key)
                        Button("Speichern") {
                            KeyStore.save(key.trimmingCharacters(in: .whitespacesAndNewlines))
                            key = ""
                            hasKey = KeyStore.read() != nil
                        }
                        .disabled(key.isEmpty)
                    }
                    Text("Kostet pro Analyse ein paar Cent. Key unter platform.claude.com → Settings → API Keys.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                #if os(iOS)
                Text("Das Claude-Abo geht nur in der Mac-App (über Claude Code). Am iPhone braucht Mood einen API-Key.")
                    .font(.footnote).foregroundStyle(.secondary)
                #endif
            }
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $pickFolder, allowedContentTypes: [.folder]) { r in
            if case let .success(url) = r { journal.choose(url) }
        }
        .sheet(isPresented: $editOptions) { JournalOptionsEditor().environment(journal) }
        .confirmationDialog("Altes Journal archivieren?", isPresented: $confirmArchive) {
            Button("Alles vor heute archivieren") {
                Task { archived = await journal.archive(before: JournalStore.nyDate()) }
            }
        } message: {
            Text("Trades, Reviews, Tagespläne und Screenshots vor heute werden in den Unterordner „Archiv“ verschoben. Gelöscht wird nichts, Strategien und Einstellungen bleiben. Zurück geht es, indem du die Dateien wieder herausziehst.")
        }
        .task {
            #if os(macOS)
            cli = await ClaudeCLI.locate() ?? "nicht gefunden"
            #endif
        }
    }
}

enum ClaudeAccess: String, CaseIterable, Identifiable {
    case abo, api
    var id: String { rawValue }
    var label: String { self == .abo ? "Abo (Claude Code)" : "API-Key" }
    static var available: [ClaudeAccess] {
        #if os(macOS)
        allCases
        #else
        [.api]
        #endif
    }
    static var defaultValue: ClaudeAccess {
        #if os(macOS)
        .abo
        #else
        .api
        #endif
    }
}
