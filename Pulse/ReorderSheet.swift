// ReorderSheet.swift – Reihenfolge per Ziehen ändern (Übungen eines Tages oder eines Plans).
// Native List im Bearbeiten-Modus: flüssiges Ziehen, gespeichert wird erst bei „Fertig“.

import SwiftUI

struct ReorderRow: Identifiable, Equatable {
    let id: Int          // Position in der Ausgangsliste
    let title: String
    let sub: String
}

struct ReorderSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    @State var rows: [ReorderRow]
    /// Neue Reihenfolge als Liste der Ausgangspositionen
    let onSave: ([Int]) -> Void

    var body: some View {
        NavigationStack {
            List {
                ForEach(rows) { r in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.title).font(.system(size: 16, weight: .medium))
                        if !r.sub.isEmpty { Text(r.sub).font(.system(size: 13)).foregroundStyle(.secondary) }
                    }
                    .padding(.vertical, 2)
                }
                .onMove { from, to in rows.move(fromOffsets: from, toOffset: to) }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") {
                        let order = rows.map(\.id)
                        if order != Array(0..<rows.count) { onSave(order) }
                        dismiss()
                    }.bold()
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sensoryFeedback(.selection, trigger: rows)
    }
}
