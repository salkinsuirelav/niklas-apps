// JournalExport.swift – Journal als Markdown (Obsidian-tauglich)
//
// Ein Tag  → „2026-12-21.md“ mit Frontmatter (date, mood, energy, sleep, morning, evening, tags)
// Zeitraum → entweder eine Datei mit allen Tagen untereinander
//            oder ein Ordner mit einer Datei pro Tag (passt zu Obsidian-Daily-Notes)

import SwiftUI
import UniformTypeIdentifiers

// MARK: - Markdown

nonisolated enum JournalMarkdown {
    static let winNames = ["Körper", "Geist", "Seele"]

    nonisolated(unsafe) static let longFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.setLocalizedDateFormatFromTemplate("EEEE d MMMM yyyy")
        return f
    }()
    static func title(_ day: String) -> String {
        guard let d = DateText.date(from: day) else { return day }
        return longFormatter.string(from: d)
    }

    static func time(_ ms: Double?) -> String? {
        ms.map { DateText.timeString(from: Date(timeIntervalSince1970: $0 / 1000)) }
    }

    static func sleepText(_ h: Double) -> String {
        h.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(h)) h" : String(format: "%.1f h", h).replacingOccurrences(of: ".", with: ",")
    }

    static func moodText(_ m: Int) -> String { m > 0 ? "\(Mood.faces[m - 1]) \(Mood.labels[m - 1])" : "–" }

    /// Ein Tag. `level` = Ebene der Tages-Überschrift (1 bei Einzeldatei, 2 im Sammel-Export).
    static func day(_ e: JournalEntry, frontmatter: Bool = true, level: Int = 1) -> String {
        let h1 = String(repeating: "#", count: level)
        let h2 = h1 + "#"
        let h3 = h2 + "#"
        var o: [String] = []

        if frontmatter {
            o.append("---")
            o.append("date: \(e.date)")
            if e.mood > 0 { o.append("mood: \(e.mood)") }
            if e.eveningMood > 0 { o.append("evening_mood: \(e.eveningMood)") }
            if e.energy > 0 { o.append("energy: \(e.energy)") }
            if e.sleep > 0 { o.append("sleep: \(e.sleep)") }
            o.append("morning: \(e.done)")
            o.append("evening: \(e.eveningDone)")
            o.append("tags: [journal]")
            o.append("---")
            o.append("")
        }
        o.append("\(h1) \(title(e.date))")
        o.append("")

        // Morgen
        if e.hasMorning {
            o.append("\(h2) ☀️ Morgen" + (time(e.doneAt).map { " · \($0)" } ?? ""))
            o.append("")
            var stats: [String] = []
            if e.mood > 0 { stats.append("**Stimmung:** \(moodText(e.mood))") }
            if e.energy > 0 { stats.append("**Energie:** \(e.energy)/5") }
            if e.sleep > 0 { stats.append("**Schlaf:** \(sleepText(e.sleep))") }
            if !stats.isEmpty { o.append(stats.joined(separator: " · ")); o.append("") }

            if !e.good.isEmpty || !e.lesson.isEmpty {
                o.append("\(h3) Rückblick gestern")
                if !e.good.isEmpty { o.append("- **Lief gut:** \(e.good)") }
                if !e.lesson.isEmpty { o.append("- **Nehme ich mit:** \(e.lesson)") }
                o.append("")
            }
            let grat = e.gratitude.filter { !$0.isEmpty }
            if !grat.isEmpty {
                o.append("\(h3) Dankbar für")
                for (i, g) in grat.enumerated() { o.append("\(i + 1). \(g)") }
                o.append("")
            }
            if !e.focus.isEmpty || e.wins.contains(where: { !$0.isEmpty }) {
                o.append("\(h3) Heute")
                if !e.focus.isEmpty {
                    let state = e.focusDone == true ? " ✅" : e.focusDone == false ? " ↪︎ nicht ganz" : ""
                    o.append("**Die eine Sache:** \(e.focus)\(state)")
                    o.append("")
                }
                for i in 0..<3 where !e.wins[i].isEmpty {
                    o.append("- [\(e.winsDone[i] ? "x" : " ")] \(winNames[i]): \(e.wins[i])")
                }
                o.append("")
            }
            if !e.answer.isEmpty {
                o.append("\(h3) Frage des Tages")
                o.append("> \(DailyPrompt.of(e.date))")
                o.append("")
                o.append(e.answer)
                o.append("")
            }
        }

        // Abend
        if e.hasEvening {
            o.append("\(h2) 🌙 Abend" + (time(e.eveningDoneAt).map { " · \($0)" } ?? ""))
            o.append("")
            if e.eveningMood > 0 { o.append("**Wie war der Tag:** \(moodText(e.eveningMood))"); o.append("") }
            if !e.highlight.isEmpty { o.append("\(h3) Highlight"); o.append(e.highlight); o.append("") }
            if !e.drained.isEmpty { o.append("\(h3) Hat Energie gekostet"); o.append(e.drained); o.append("") }
            if !e.tomorrow.isEmpty { o.append("\(h3) Morgen wichtig"); o.append(e.tomorrow); o.append("") }
        }

        // Notizen
        if e.hasNotes {
            o.append("\(h2) 📝 Notizen")
            o.append("")
            o.append(e.notes.trimmingCharacters(in: .whitespacesAndNewlines))
            o.append("")
        }
        return o.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    /// Mehrere Tage in einer Datei
    static func combined(_ list: [JournalEntry], from a: String, to b: String) -> String {
        var o = ["---", "from: \(a)", "to: \(b)", "days: \(list.count)", "tags: [journal]", "---", "",
                 "# Journal \(DateText.label(a)) – \(DateText.label(b))", ""]
        for e in list {
            o.append(day(e, frontmatter: false, level: 2))
            o.append("---")
            o.append("")
        }
        return o.joined(separator: "\n")
    }
}

// MARK: - Datei für fileExporter (einzelne .md oder Ordner mit vielen .md)

nonisolated struct JournalExportFile: FileDocument {
    static let markdown = UTType(filenameExtension: "md", conformingTo: .plainText) ?? .plainText
    static var readableContentTypes: [UTType] { [markdown, .plainText] }
    static var writableContentTypes: [UTType] { [markdown, .plainText, .folder] }

    var text: String?                    // eine Datei
    var files: [String: String] = [:]    // Ordner: Dateiname → Inhalt

    var isFolder: Bool { text == nil }
    var contentType: UTType { isFolder ? .folder : Self.markdown }

    init(text: String) { self.text = text }
    init(files: [String: String]) { self.files = files }

    init(configuration: ReadConfiguration) throws {
        text = configuration.file.regularFileContents.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        if let text { return FileWrapper(regularFileWithContents: Data(text.utf8)) }
        var children: [String: FileWrapper] = [:]
        for (name, body) in files {
            let w = FileWrapper(regularFileWithContents: Data(body.utf8))
            w.preferredFilename = name
            children[name] = w
        }
        return FileWrapper(directoryWithFileWrappers: children)
    }
}

// MARK: - Export-Blatt: Zeitraum wählen

struct JournalExportSheet: View {
    let journal: JournalStore
    @Environment(\.dismiss) private var dismiss

    @State private var range = "week"
    @State private var from = Date()
    @State private var to = Date()
    @State private var asFolder = false
    @State private var file: JournalExportFile?
    @State private var exporting = false
    @State private var result: String?

    static let ranges: [(String, String)] = [
        ("week", "Diese Woche"), ("lastWeek", "Letzte Woche"), ("month", "Dieser Monat"),
        ("30", "30 Tage"), ("custom", "Eigener"),
    ]

    var bounds: (String, String) {
        let t = DateText.today()
        let monday = DateText.addDays(t, -DateText.weekday(t))
        switch range {
        case "lastWeek": return (DateText.addDays(monday, -7), DateText.addDays(monday, -1))
        case "month": return (String(t.prefix(8)) + "01", t)
        case "30": return (DateText.addDays(t, -29), t)
        case "custom":
            let a = DateText.string(from: from), b = DateText.string(from: to)
            return a <= b ? (a, b) : (b, a)
        default: return (monday, t)
        }
    }

    var body: some View {
        let (a, b) = bounds
        let list = journal.inRange(from: a, to: b)
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Journal exportieren").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold))
                        .frame(width: 28, height: 28).background(Theme.field, in: Circle())
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 8) {
                CardLabel("Zeitraum")
                ScrollView(.horizontal, showsIndicators: false) {
                    PillSegment(options: Self.ranges, selection: $range)
                }
                if range == "custom" {
                    HStack(spacing: 12) {
                        DatePicker("Von", selection: $from, displayedComponents: .date)
                        DatePicker("Bis", selection: $to, displayedComponents: .date)
                    }
                    .environment(\.locale, Locale(identifier: "de_DE"))
                    .font(.small)
                }
                Text("\(DateText.label(a)) – \(DateText.label(b)) · \(list.count) \(list.count == 1 ? "Eintrag" : "Einträge")")
                    .font(.meta).foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                CardLabel("Format")
                PillSegment(options: [("one", "Eine Datei"), ("many", "Datei pro Tag")],
                            selection: Binding(get: { asFolder ? "many" : "one" }, set: { asFolder = $0 == "many" }))
                Text(asFolder ? "Ein Ordner mit einer .md pro Tag – passt direkt in deinen Obsidian-Daily-Notes-Ordner."
                              : "Alle Tage untereinander in einer .md-Datei.")
                    .font(.meta).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let result { Text(result).font(.meta).foregroundStyle(.secondary) }

            Button {
                if asFolder {
                    file = JournalExportFile(files: Dictionary(uniqueKeysWithValues: list.map { ("\($0.date).md", JournalMarkdown.day($0)) }))
                } else {
                    file = JournalExportFile(text: JournalMarkdown.combined(list, from: a, to: b))
                }
                exporting = true
            } label: {
                Label("Exportieren", systemImage: "square.and.arrow.up")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .foregroundStyle(.white)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(list.isEmpty)
            .opacity(list.isEmpty ? 0.4 : 1)
        }
        .padding(22)
        #if os(macOS)
        .frame(width: 460)
        #else
        .presentationDetents([.medium, .large])
        #endif
        .fileExporter(isPresented: $exporting, document: file, contentType: file?.contentType ?? JournalExportFile.markdown,
                      defaultFilename: asFolder ? "Journal \(a) bis \(b)" : "Journal \(a) bis \(b).md") { r in
            switch r {
            case .success: dismiss()
            case .failure(let err): result = "Export fehlgeschlagen: \(err.localizedDescription)"
            }
        }
    }
}
