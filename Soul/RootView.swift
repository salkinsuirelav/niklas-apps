// RootView.swift – die Leiste unten (iPhone) bzw. oben (Mac): Heute · Plan · Kalender · Rückblick · Mehr

import SwiftUI

struct RootView: View {
    let store: TaskStore

    var body: some View {
        TabView {
            Tab("Heute", systemImage: "sun.max") { TodayView(store: store) }
            Tab("Plan", systemImage: "rectangle.split.3x1") { PlanView(store: store) }
            Tab("Kalender", systemImage: "calendar") { CalendarView(store: store) }
            Tab("Rückblick", systemImage: "chart.bar") { ReviewView(store: store) }
            Tab("Mehr", systemImage: "square.grid.2x2") { MoreView(store: store) }
        }
        // Grundschrift wie die PWA (15 pt) und nicht größer als "Standard", auch wenn
        // am iPhone eine größere Textgröße eingestellt ist – sonst wird alles riesig.
        .font(.body15)
        .dynamicTypeSize(...DynamicTypeSize.large)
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
