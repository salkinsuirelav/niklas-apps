// NotesFormat.swift – Aufzählungen in Notizen wie bei Claude/Notes:
//   "- " am Zeilenanfang wird zu "• "
//   Enter nach "• Text" → neue Zeile mit "• ", nach "3. Text" → "4. "
//   Enter in einer leeren Aufzählungszeile beendet die Liste
// Greift nur, wenn am Ende des Textes getippt wird (sonst würde der Cursor springen).

import Foundation

enum NotesFormat {
    static func apply(old: String, new: String) -> String {
        guard new.count == old.count + 1, new.hasPrefix(old), let typed = new.last else { return new }
        let lines = old.components(separatedBy: "\n")
        let line = lines.last ?? ""
        let head = String(old.dropLast(line.count))            // alles vor der aktuellen Zeile

        if typed == " " {
            // "-" oder "*" am Zeilenanfang + Leerzeichen → Punkt
            let t = line.trimmingCharacters(in: .whitespaces)
            if t == "-" || t == "*" {
                let indent = line.prefix { $0 == " " }
                return head + indent + "• "
            }
            return new
        }

        guard typed == "\n" else { return new }
        let indent = String(line.prefix { $0 == " " })
        let body = line.dropFirst(indent.count)

        if body.hasPrefix("• ") {
            if body == "• " { return head + indent }    // leere Zeile → Liste beenden
            return new + indent + "• "
        }
        if let dot = body.firstIndex(of: "."), let n = Int(body[..<dot]),
           body[body.index(after: dot)...].hasPrefix(" ") {
            let rest = body[body.index(dot, offsetBy: 2)...]
            if rest.trimmingCharacters(in: .whitespaces).isEmpty { return head + indent }
            return new + indent + "\(n + 1). "
        }
        return new
    }
}
