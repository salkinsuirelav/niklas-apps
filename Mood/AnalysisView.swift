import SwiftUI

/// Zeigt Claudes Markdown-Antwort als Karten: „# Titel“ oben, jeder „## Abschnitt“ eine Karte.
/// Der erste Abschnitt (Lage) steht groß in einer dunklen Karte, die übrigen im Raster.
/// Zeilen wie „**ES: moderat Long (+30)**“ werden zu farbigen Bias-Zeilen.
struct AnalysisView: View {
    var text: String

    struct Section: Identifiable {
        var id: Int
        var title: String
        var lines: [String]
    }

    private var parsed: (title: String?, sections: [Section]) {
        var title: String?
        var sections: [Section] = []
        var current = Section(id: 0, title: "", lines: [])
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("# ") {
                title = String(line.dropFirst(2))
            } else if line.hasPrefix("## ") {
                if !current.title.isEmpty || current.lines.contains(where: { !$0.isEmpty }) { sections.append(current) }
                current = Section(id: sections.count + 1, title: Self.cleanHeading(String(line.dropFirst(3))), lines: [])
            } else {
                current.lines.append(line)
            }
        }
        if !current.title.isEmpty || current.lines.contains(where: { !$0.isEmpty }) { sections.append(current) }
        return (title, sections)
    }

    /// „1) Lage“ / „1. Lage“ → „Lage“.
    static func cleanHeading(_ s: String) -> String {
        s.replacingOccurrences(of: #"^\d+[\)\.]\s*"#, with: "", options: .regularExpression)
    }

    var body: some View {
        let p = parsed
        let sections = p.sections
        VStack(alignment: .leading, spacing: MT.gap) {
            if let t = p.title {
                Text(inline(t)).font(.system(size: 20, weight: .semibold)).tracking(-0.3)
            }
            if let first = sections.first {
                SectionCard(section: first, dark: true)
            }
            #if os(macOS)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: MT.gap, alignment: .top), GridItem(.flexible(), spacing: MT.gap, alignment: .top)],
                      alignment: .leading, spacing: MT.gap) {
                ForEach(sections.dropFirst()) { SectionCard(section: $0, dark: false) }
            }
            #else
            ForEach(sections.dropFirst()) { SectionCard(section: $0, dark: false) }
            #endif
        }
        .textSelection(.enabled)
    }
}

/// Inline-Markdown (fett, kursiv, Code) als AttributedString.
func inline(_ s: String) -> AttributedString {
    (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
}

private struct SectionCard: View {
    var section: AnalysisView.Section
    var dark: Bool

    private var ink: Color { dark ? .white : MT.ink }
    private var muted: Color { dark ? MT.darkMuted : MT.muted }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(dark ? MT.lime : Color.black.opacity(0.05)))
                    .foregroundStyle(dark ? MT.dark : MT.ink)
                Text(section.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(ink)
            }
            .padding(.bottom, 2)
            ForEach(blocks.indices, id: \.self) { i in block(blocks[i]) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(dark ? .dark : .white)
    }

    private var icon: String {
        let t = section.title.lowercased()
        if t.contains("lage") { return "sparkle" }
        if t.contains("bias") { return "arrow.up.arrow.down" }
        if t.contains("termin") { return "calendar" }
        if t.contains("level") { return "ruler" }
        if t.contains("risik") { return "exclamationmark.triangle" }
        if t.contains("fazit") || t.contains("plan") { return "checkmark" }
        return "text.alignleft"
    }

    enum Block {
        case paragraph(String)
        case bullet(String)
        case sub(String)
        case bias(String, String)      // Instrument, Rest
    }

    private var blocks: [Block] {
        section.lines.compactMap { l in
            if l.isEmpty { return nil }
            if l.hasPrefix("### ") { return .sub(String(l.dropFirst(4))) }
            if l.hasPrefix("- ") || l.hasPrefix("* ") || l.hasPrefix("• ") { return .bullet(String(l.dropFirst(2))) }
            // „**ES: moderat Long (+30 …)**“ oder „ES: …“ am Zeilenanfang.
            let plain = l.replacingOccurrences(of: "**", with: "")
            for inst in ["ES", "NQ"] where plain.hasPrefix(inst + ":") {
                return .bias(inst, String(plain.dropFirst(inst.count + 1)).trimmingCharacters(in: .whitespaces))
            }
            return .paragraph(l)
        }
    }

    @ViewBuilder
    private func block(_ b: Block) -> some View {
        switch b {
        case let .paragraph(s):
            Text(inline(s)).font(.system(size: dark ? 15 : 13.5)).foregroundStyle(ink).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        case let .sub(s):
            Text(inline(s)).font(.system(size: 13, weight: .semibold)).foregroundStyle(ink).padding(.top, 4)
        case let .bullet(s):
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Circle().fill(dark ? MT.lime : MT.ink.opacity(0.35)).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                Text(inline(s)).font(.system(size: 13.5)).foregroundStyle(ink).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case let .bias(inst, rest):
            let tone = Self.tone(rest)
            HStack(alignment: .center, spacing: 10) {
                Text(inst).font(.system(size: 12, weight: .bold))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(MT.ink)).foregroundStyle(.white)
                Text(rest).font(.system(size: 14, weight: .semibold)).foregroundStyle(tone)
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 14).fill(tone.opacity(0.08)))
            .padding(.top, 6)
        }
    }

    static func tone(_ s: String) -> Color {
        let t = s.lowercased()
        if t.contains("long") || t.contains("bullish") || t.contains("kauf") { return MT.pos }
        if t.contains("short") || t.contains("bearish") || t.contains("verkauf") { return MT.neg }
        return MT.amber
    }
}
