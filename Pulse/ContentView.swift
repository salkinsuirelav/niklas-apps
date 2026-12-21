// ContentView.swift – Login oder die App mit fünf Tabs: Übersicht · Training · Ernährung · Coach · Mehr (Verlauf + Einstellungen)
//
// UIState hält, was in der PWA im Objekt `ui` steht: aktueller Tab, gewählter Tag, Verlauf-Ansicht …
// Training und Ernährung teilen sich den Tag (wie ui.date in der PWA).

import SwiftUI

enum AppTab: Hashable { case overview, train, food, coach, more }

@MainActor
@Observable
final class UIState {
    var tab: AppTab = .overview
    var trainSeg = "train"           // Training | Pläne
    var date = Day.today()
    var histMode = "cal"             // Kalender | Übungen | Trainingstage
    var moreSeg = "history"          // Mehr: Verlauf | Einstellungen
    var historyPath: [String] = []   // geöffnete Übung (Detail)
    var plansPath: [String] = []     // geöffneter Plan
    var calMonth = String(Day.today().prefix(7))

    /// Tag im Training öffnen (aus Verlauf/Kalender)
    func openDay(_ d: String) {
        date = d
        trainSeg = "train"
        tab = .train
    }
    /// Übungs-Verlauf öffnen (aus dem Training)
    func openDetail(_ exId: String) {
        historyPath = [exId]
        moreSeg = "history"
        tab = .more
    }
}

struct ContentView: View {
    let store: PulseStore
    @State private var ui = UIState()

    var body: some View {
        Group {
            if store.userEmail == nil {
                LoginView(store: store)
            } else {
                tabs
            }
        }
        .environment(store)
        .environment(ui)
        .tint(Theme.accent)
        .overlay(alignment: .bottom) { ToastView(store: store) }
    }

    private var tabs: some View {
        TabView(selection: $ui.tab) {
            Tab("Übersicht", systemImage: "circle.circle", value: AppTab.overview) {
                OverviewView()
            }
            Tab("Training", systemImage: "dumbbell", value: AppTab.train) {
                TrainingTab()
            }
            Tab("Ernährung", systemImage: "fork.knife", value: AppTab.food) {
                FoodView()
            }
            Tab("Coach", systemImage: "sparkles", value: AppTab.coach) {
                CoachView()
            }
            Tab("Mehr", systemImage: "ellipsis", value: AppTab.more) {
                MoreTab()
            }
        }
        .onAppear { store.startListening() }
    }
}

/// Seite: Hintergrund + scrollbarer Inhalt, max. 560 breit, Platz unten für die Tab-Leiste
struct Page<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) { content() }
                .frame(maxWidth: 560)
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
                .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(AppBackground())
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// Hinweis unten (#toast), optional mit „Rückgängig“
struct ToastView: View {
    let store: PulseStore
    var body: some View {
        if let t = store.toast {
            HStack(spacing: 12) {
                Text(t.text).font(.system(size: 15, weight: .medium))
                if t.hasUndo {
                    Button("Rückgängig") { store.runUndo() }
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.accent)
                }
            }
            .foregroundStyle(Theme.primaryText)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(Theme.primary.opacity(0.92), in: Capsule())
            .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
            .padding(.bottom, 96)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .id(t.id)
        }
    }
}

struct LoginView: View {
    let store: PulseStore
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 14) {
                Text("Pulse").font(.system(size: 34, weight: .bold))
                Text("Gleicher Login wie in deiner Task-App.").font(.system(size: 14)).foregroundStyle(Theme.muted)
                VStack(spacing: 10) {
                    GlassField(placeholder: "E-Mail", text: $email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Passwort", text: $password)
                        .textContentType(.password)
                        .padding(.horizontal, 12).padding(.vertical, 11)
                        .background(Theme.glassFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Button {
                        busy = true
                        Task { await store.login(email: email, password: password); busy = false }
                    } label: {
                        Text(busy ? "Melde an …" : "Anmelden")
                    }
                    .buttonStyle(.pill(primary: true, wide: true))
                    .disabled(busy)
                }
                .card()
                if let e = store.error { Text(e).font(.system(size: 14)).foregroundStyle(Theme.danger) }
            }
            .padding(24)
            .frame(maxWidth: 440)
        }
    }
}
