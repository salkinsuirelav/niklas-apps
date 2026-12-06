// KeyboardDismiss.swift – iPhone: irgendwo daneben tippen schließt die Tastatur. Überall in der App.
//
// Ein Tipp-Erkenner hängt am ganzen Fenster (auch über Blättern/Sheets, die liegen im selben Fenster).
// Er nimmt den anderen Knöpfen nichts weg (cancelsTouchesInView = false) und
// reagiert nicht, wenn man in ein Textfeld tippt (dann soll die Tastatur ja offen bleiben).

#if os(iOS)
import SwiftUI
import UIKit

final class KeyboardDismisser: NSObject, UIGestureRecognizerDelegate {
    static let shared = KeyboardDismisser()

    /// An alle Fenster der App hängen (mehrfach aufrufen ist harmlos)
    func install() {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        for w in windows where !(w.gestureRecognizers ?? []).contains(where: { $0.name == "soul.keyboardDismiss" }) {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
            tap.name = "soul.keyboardDismiss"
            tap.cancelsTouchesInView = false
            tap.delegate = self
            w.addGestureRecognizer(tap)
        }
    }

    @objc func tapped(_ g: UITapGestureRecognizer) {
        g.view?.endEditing(true)
    }

    // Tipp in ein Textfeld → nicht schließen
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var v = touch.view
        while let cur = v {
            if cur is UITextField || cur is UITextView || cur is UISearchBar { return false }
            v = cur.superview
        }
        return true
    }

    // Läuft parallel zu allen anderen Gesten (Knöpfe, Scrollen, Ziehen)
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
#endif
