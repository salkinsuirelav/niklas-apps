// SoulWidgetBundle.swift – Startpunkt der Widget Extension (wie SoulApp.swift für die App)

import WidgetKit
import SwiftUI

@main
struct SoulWidgetBundle: WidgetBundle {
    var body: some Widget {
        SoulTodayWidget()
    }
}
