// RootView.swift – die Leiste unten (iPhone) bzw. oben (Mac): Heute · Plan · Kalender · Rückblick · Mehr

import SwiftUI

struct RootView: View {
    let store: TaskStore

    var body: some View {
        TabView {
            Tab("Heute", systemImage: "sun.max") { TodayView(store: store) }
            Tab("Plan", systemImage: "rectangle.split.3x1") { ComingSoonView(title: "Plan", text: "Das Wochen-Board baue ich als Nächstes.") }
            Tab("Kalender", systemImage: "calendar") { ComingSoonView(title: "Kalender", text: "Kommt nach dem Plan.") }
            Tab("Rückblick", systemImage: "chart.bar") { ReviewView(store: store) }
            Tab("Mehr", systemImage: "square.grid.2x2") { MoreView(store: store) }
        }
    }
}

struct ComingSoonView: View {
    let title: String
    let text: String
    var body: some View {
        NavigationStack {
            ContentUnavailableView(title, systemImage: "hammer", description: Text(text))
                .navigationTitle(title)
        }
    }
}
