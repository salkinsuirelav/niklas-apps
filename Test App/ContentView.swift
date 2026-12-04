// ContentView.swift – der Bildschirm (Schritt 3c)
// Ersetzt den kompletten Inhalt deiner bisherigen ContentView.swift.
//
// Nicht eingeloggt → Login-Formular. Eingeloggt → Liste deiner offenen Tasks.

import SwiftUI

struct ContentView: View {
    @State private var store = TaskStore()   // unser "Gehirn" aus TaskStore.swift
    @State private var email = ""
    @State private var password = ""
    @Environment(\.scenePhase) private var scenePhase   // NEU: merkt, wenn du die App wieder öffnest

    var body: some View {
        NavigationStack {
            if store.userEmail == nil {
                loginForm
            } else {
                taskList
            }
        }
    }

    // --- Login ---
    var loginForm: some View {
        Form {
            Section("Mit deinem Tasks-Konto anmelden") {
                TextField("E-Mail", text: $email)
                    .textContentType(.username)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Passwort", text: $password)
                    .textContentType(.password)
                Button("Anmelden") {
                    Task { await store.login(email: email, password: password) }
                }
            }
            if let error = store.error {
                Text(error).foregroundStyle(.red)
            }
        }
        .navigationTitle("Tasks")
    }

    // --- Liste ---
    var taskList: some View {
        List {
            if let error = store.error {
                Text(error).foregroundStyle(.red)
            }
            // NEU: zeigt, wie viele Erinnerungen das iPhone gerade geplant hat
            Label("\(store.plannedCount) Erinnerungen geplant", systemImage: "bell.badge")
                .foregroundStyle(.secondary)
            ForEach(store.openTasks) { task in
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title)
                    if let when = task.whenText {
                        Text(when).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .overlay { if store.isLoading && store.tasks.isEmpty { ProgressView() } }
        .navigationTitle("\(store.openTasks.count) offen")
        .refreshable { await store.load() }      // Liste runterziehen = neu laden
        .task { await store.load() }             // beim Öffnen einmal laden
        // NEU: jedes Mal neu laden, wenn du aus dem Hintergrund zurück in die App kommst
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await store.load() } }
        }
        .toolbar {
            Button("Abmelden") { store.logout() }
        }
    }
}

