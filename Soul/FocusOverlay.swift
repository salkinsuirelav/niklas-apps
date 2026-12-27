// FocusOverlay.swift – Fokus-Modus über die ganze App + kleine Timer-Anzeige unten rechts
//
// Wie in der PWA:
//   focusHTML()  → FocusView: ganzer Bildschirm, ← oben links, Projekt-Chip, Titel, große Uhr,
//                  „LÄUFT · 1h 20m gesamt“, [Pausieren] [Abschließen]. Esc schließt.
//   timerPill()  → TimerPill: läuft ein Timer und der Fokus ist zu, unten rechts
//                  ● Titel 12:34 ■ – antippen öffnet den Fokus, ■ stoppt.
// Geöffnet wird der Fokus über store.focusTaskId (aus Heute oder dem Aufgaben-Blatt).
// Routinen (Timer aus dem Plan → TimerPill) laufen über dieselbe ID, der Termin steht in store.focusRoutineDay.

import SwiftUI
#if os(iOS)
import UIKit
#endif

extension View {
    /// Fokus-Ebene + Timer-Anzeige über die ganze App legen (einmal an der Wurzel)
    func focusLayer(_ store: TaskStore) -> some View { modifier(FocusLayer(store: store)) }
}

struct FocusLayer: ViewModifier {
    let store: TaskStore
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottomTrailing) {
                if store.focusTaskId == nil, !store.runningAll.isEmpty {
                    // Ein Streifen pro laufendem Timer, übereinander
                    VStack(alignment: .trailing, spacing: 8) {
                        ForEach(store.runningAll) { r in TimerPill(store: store, entry: r) }
                    }
                        #if os(iOS)
                        .padding(.trailing, 12).padding(.bottom, 64)   // über der Leiste
                        #else
                        .padding(.trailing, 28).padding(.bottom, 28)
                        #endif
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .overlay {
                if let id = store.focusTaskId {
                    FocusView(store: store, taskId: id) { store.focusTaskId = nil }
                        .transition(.opacity)
                }
            }
            .animation(.snappy(duration: 0.22), value: store.focusTaskId)
            .animation(.snappy(duration: 0.22), value: store.runningAll.map(\.id))
    }
}

// MARK: - Fokus (ganzer Bildschirm)

struct FocusView: View {
    let store: TaskStore
    let taskId: String
    let onClose: () -> Void

    var body: some View {
        let task = store.task(taskId)
        let routine = task == nil ? store.routine(taskId) : nil
        let origin = store.focusRoutineDay ?? DateText.today()
        let live: TimeEntry? = routine == nil ? store.liveEntry(taskId) : routine.flatMap { store.liveRoutineEntry($0, origin: origin) }
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    Spacer()
                    if let p = store.project(task?.projectId ?? routine?.projectId) {
                        ProjectChip(project: p)
                    } else {
                        Text("Fokus").font(.meta.weight(.medium)).foregroundStyle(.secondary)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Theme.field, in: Capsule())
                    }
                    Text(task?.title ?? routine.map { "↻ " + $0.name } ?? "")
                        .font(.system(size: 26, weight: .medium))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 700)
                        .padding(.top, 18).padding(.bottom, 8)
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        let now = Clock.nowMs()
                        VStack(spacing: 0) {
                            Text(Fmt.clock(live.map { now - $0.start } ?? 0))
                                .font(.system(size: min(180, max(72, geo.size.width * 0.18)), weight: .semibold).monospacedDigit())
                                .kerning(-2)
                                .lineLimit(1).minimumScaleFactor(0.5)
                            Text("\(live == nil ? "PAUSIERT" : "LÄUFT") · \(Fmt.dur(store.tracked(task: taskId))) gesamt")
                                .font(.meta).kerning(1.4).foregroundStyle(.secondary)
                                .padding(.top, 14).padding(.bottom, 30)
                        }
                    }
                    HStack(spacing: 12) {
                        Button {
                            if let routine {
                                if live != nil { store.stopRoutineTimer(routine, origin: origin) }
                                else { store.startRoutineTimer(routine, origin: origin) }
                            } else if live != nil {
                                store.stopTimer(taskId)
                            } else if let task {
                                store.startTimer(task)
                            }
                        } label: {
                            Label(live == nil ? "Fortsetzen" : "Pausieren", systemImage: live == nil ? "play.fill" : "pause.fill")
                                .font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 22).frame(height: 46)
                                .background(Theme.accent, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        Button {
                            if let routine { store.finishRoutine(routine, origin: origin) }
                            else if let task, task.isEvent { store.stopTimer(task.id) }   // Termin: nur Timer beenden, nichts abhaken
                            else if let task, !task.isDone { store.toggleDone(task) }
                            onClose()
                        } label: {
                            Label("Abschließen", systemImage: "checkmark")
                                .font(.system(size: 16, weight: .medium)).foregroundStyle(Color.primary)
                                .padding(.horizontal, 22).frame(height: 46)
                                .background(Theme.field, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Button(action: onClose) {
                    Image(systemName: "arrow.left").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.primary)
                        .frame(width: 38, height: 38)
                        .background(Theme.field, in: Circle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                #if os(iOS)
                // Unter der Statusleiste: echter Abstand vom Fenster (geo kennt ihn hier nicht, weil oben randlos)
                .padding(.top, Self.topInset + 6).padding(.leading, 20)
                #else
                .padding(.top, 44).padding(.leading, 22)   // unter den Fenster-Knöpfen
                #endif
            }
        }
        .background {
            // Glas wie in der PWA (.focus::before): App verschwommen dahinter
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Theme.background.opacity(0.55)
            }
            .ignoresSafeArea()
        }
        .ignoresSafeArea(edges: .top)
        .contentShape(Rectangle())
        .onTapGesture { }   // Klicks nicht an die App dahinter durchreichen
        #if os(iOS)
        // Zusätzlich: nach unten wischen schließt den Fokus
        .gesture(DragGesture(minimumDistance: 30).onEnded { if $0.translation.height > 120 { onClose() } })
        #endif
    }

    #if os(iOS)
    /// Höhe von Statusleiste/Dynamic Island am aktuellen Fenster
    static var topInset: CGFloat {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        let top = (windows.first(where: \.isKeyWindow) ?? windows.first)?.safeAreaInsets.top ?? 0
        return max(top, 20)
    }
    #endif
}

// MARK: - Kleine Timer-Anzeige unten rechts

struct TimerPill: View {
    let store: TaskStore
    let entry: TimeEntry
    @State private var pulse = false

    var title: String {
        store.entryTitle(entry) ?? store.project(entry.projectId)?.name ?? "Timer"
    }

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(Color.red).frame(width: 8, height: 8)
                .opacity(pulse ? 0.35 : 1)
                .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulse)
                .onAppear { pulse = true }
            Text(title).font(.system(size: 14)).lineLimit(1).frame(maxWidth: 220, alignment: .leading).fixedSize(horizontal: true, vertical: false)
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(Fmt.clock(Clock.nowMs() - entry.start)).font(.system(size: 14, design: .monospaced))
            }
            Button { store.stopTimer(entry.taskId) } label: {
                Image(systemName: "stop.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Color.red, in: Circle())
            }
            .buttonStyle(.plain)
            .help("Stopp")
        }
        .foregroundStyle(Color(light: "#ffffff", dark: "#060607"))
        .padding(.leading, 16).padding(.trailing, 6).frame(height: 42)
        .background(Color(light: "#18181b", dark: "#fafafa"), in: Capsule())
        .shadow(color: .black.opacity(0.22), radius: 15, y: 10)
        .contentShape(Capsule())
        .onTapGesture {
            guard let id = entry.taskId else { return }
            store.focusRoutineDay = entry.routineDay
            store.focusTaskId = id
        }
    }
}
