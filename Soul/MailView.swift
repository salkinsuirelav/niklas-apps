// MailView.swift – Gmail-Posteingang: lesen, archivieren, löschen, antworten, neue Mail
//
// Einrichten (einmalig, ca. 3 Min): in der Google Cloud Console einen OAuth-Client vom Typ "iOS"
// mit der Bundle-ID com.niklasvalerius.soul anlegen und die Client-ID hier einfügen (Anleitung: ios/MAIL.md).

import SwiftUI
import AuthenticationServices

struct MailView: View {
    @State private var mail = MailStore()
    @State private var composing: Compose?
    @AppStorage("gmailClientId") private var clientId = ""
    @Environment(\.webAuthenticationSession) private var webAuth

    var body: some View {
        Group {
            if !mail.isSignedIn {
                setup
            } else {
                inbox
            }
        }
        .navigationTitle("Mail")
        .sheet(item: $composing) { c in ComposeView(mail: mail, compose: c) }
    }

    // MARK: Einrichten + Anmelden

    var setup: some View {
        Form {
            Section {
                TextField("Client-ID (…apps.googleusercontent.com)", text: $clientId)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                Button("Mit Google anmelden") { Task { await login() } }
                    .disabled(!clientId.hasSuffix(".apps.googleusercontent.com"))
            } header: {
                Text("Gmail verbinden")
            } footer: {
                Text("Einmalig: In der Google Cloud Console einen OAuth-Client vom Typ „iOS“ mit der Bundle-ID com.niklasvalerius.soul anlegen und die Client-ID hier einfügen. Die Anleitung steht in ios/MAIL.md. Deine Mails laufen direkt zwischen Gerät und Google.")
            }
            if let e = mail.error { Text(e).foregroundStyle(.red) }
        }
        .formStyle(.grouped)
    }

    func login() async {
        guard let req = mail.loginRequest() else { return }
        do {
            let callback = try await webAuth.authenticate(using: req.url, callbackURLScheme: req.scheme)
            await mail.finishLogin(callback: callback, verifier: req.verifier)
        } catch {
            mail.error = error.localizedDescription
        }
    }

    // MARK: Posteingang

    var inbox: some View {
        List {
            if let e = mail.error { Text(e).foregroundStyle(.red).font(.caption) }
            ForEach(mail.items) { m in
                NavigationLink {
                    MailDetail(mail: mail, item: m) { composing = Compose(to: m.fromAddress, subject: reSubject(m.subject), replyTo: m) }
                } label: {
                    MailRow(item: m)
                }
                .swipeActions(edge: .leading) {
                    Button { Task { await mail.archive(m) } } label: { Label("Archivieren", systemImage: "archivebox") }.tint(.green)
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { Task { await mail.trash(m) } } label: { Label("Löschen", systemImage: "trash") }
                }
            }
        }
        .overlay {
            if mail.items.isEmpty && !mail.loading { ContentUnavailableView("Posteingang leer", systemImage: "tray") }
            if mail.loading && mail.items.isEmpty { ProgressView() }
        }
        .refreshable { await mail.refresh() }
        .task { if mail.items.isEmpty { await mail.refresh() } }
        .toolbar {
            ToolbarItem { Button { composing = Compose() } label: { Label("Neue Mail", systemImage: "square.and.pencil") } }
            ToolbarItem {
                Menu {
                    if let a = mail.account { Text(a) }
                    Button("Abmelden", role: .destructive) { mail.logout() }
                } label: { Label("Konto", systemImage: "person.crop.circle") }
            }
        }
    }

    func reSubject(_ s: String) -> String { s.lowercased().hasPrefix("re:") ? s : "Re: \(s)" }
}

struct MailRow: View {
    let item: MailItem
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(item.unread ? Theme.accent : .clear).frame(width: 8, height: 8).padding(.top, 6)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(item.from).fontWeight(item.unread ? .semibold : .regular).lineLimit(1)
                    Spacer()
                    Text(item.date, format: Calendar.current.isDateInToday(item.date) ? .dateTime.hour().minute() : .dateTime.day().month(.abbreviated))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text(item.subject).font(.subheadline).lineLimit(1)
                Text(item.snippet).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(.vertical, 2)
    }
}

struct MailDetail: View {
    let mail: MailStore
    let item: MailItem
    let onReply: () -> Void
    @State private var text: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(item.subject).font(.title2.bold())
                HStack {
                    Text(item.from).bold()
                    Text(item.fromAddress).foregroundStyle(.secondary).lineLimit(1)
                }
                .font(.callout)
                Text(item.date.formatted(date: .long, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                Divider()
                if let text { Text(text).textSelection(.enabled) } else { ProgressView() }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toolbar {
            Button(action: onReply) { Label("Antworten", systemImage: "arrowshape.turn.up.left") }
            Button { Task { await mail.archive(item); dismiss() } } label: { Label("Archivieren", systemImage: "archivebox") }
            Button(role: .destructive) { Task { await mail.trash(item); dismiss() } } label: { Label("Löschen", systemImage: "trash") }
        }
        .task {
            text = await mail.body(item)
            await mail.markRead(item)
        }
    }
}

struct Compose: Identifiable {
    let id = UUID()
    var to = ""
    var subject = ""
    var replyTo: MailItem? = nil
}

struct ComposeView: View {
    let mail: MailStore
    @State var compose: Compose
    @State private var text = ""
    @State private var sending = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("An", text: $compose.to)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    #endif
                TextField("Betreff", text: $compose.subject)
                TextField("Nachricht", text: $text, axis: .vertical).lineLimit(8...30)
                if let e = mail.error { Text(e).foregroundStyle(.red) }
            }
            .formStyle(.grouped)
            .navigationTitle(compose.replyTo == nil ? "Neue Mail" : "Antworten")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Senden") {
                        sending = true
                        Task {
                            if await mail.send(to: compose.to, subject: compose.subject, text: text, replyTo: compose.replyTo) { dismiss() }
                            sending = false
                        }
                    }
                    .disabled(sending || !compose.to.contains("@"))
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 480)
        #endif
    }
}
