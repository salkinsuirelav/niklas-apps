// KeyboardDismiss.swift – irgendwo daneben tippen schließt die Tastatur (wie in Soul)
//
// Ein Tipp-Erkenner hängt am ganzen Fenster. Er nimmt Knöpfen nichts weg (cancelsTouchesInView = false)
// und reagiert nicht, wenn man in ein Textfeld tippt.

import SwiftUI
import UIKit

final class KeyboardDismisser: NSObject, UIGestureRecognizerDelegate {
    static let shared = KeyboardDismisser()

    func install() {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        for w in windows where !(w.gestureRecognizers ?? []).contains(where: { $0.name == "pulse.keyboardDismiss" }) {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
            tap.name = "pulse.keyboardDismiss"
            tap.cancelsTouchesInView = false
            tap.delegate = self
            w.addGestureRecognizer(tap)
        }
    }

    @objc func tapped(_ g: UITapGestureRecognizer) { g.view?.endEditing(true) }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var v = touch.view
        while let cur = v {
            if cur is UITextField || cur is UITextView || cur is UISearchBar { return false }
            v = cur.superview
        }
        return true
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
