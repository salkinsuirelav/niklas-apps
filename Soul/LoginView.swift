// LoginView.swift – Anmelden mit deinem Tasks-Konto

import SwiftUI

struct LoginView: View {
    let store: TaskStore
    @State private var email = ""
    @State private var password = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Mit deinem Tasks-Konto anmelden") {
                    TextField("E-Mail", text: $email)
                        .textContentType(.username)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        #endif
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
    }
}
