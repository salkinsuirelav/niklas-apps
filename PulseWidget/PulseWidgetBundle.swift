// PulseWidgetBundle.swift – Startpunkt der Widget Extension (wie PulseApp.swift für die App)

import WidgetKit
import SwiftUI

@main
struct PulseWidgetBundle: WidgetBundle {
    var body: some Widget {
        PulseActivityWidget()
    }
}
