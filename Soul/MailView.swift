// MailView.swift – Gmail-Posteingang: lesen, archivieren, löschen, antworten, neue Mail
//
// Einrichten (einmalig, ca. 3 Min): in der Google Cloud Console einen OAuth-Client vom Typ "iOS"
// mit der Bundle-ID com.niklasvalerius.soul anlegen und die Client-ID hier einfügen (Anleitung: ios/MAIL.md).

import SwiftUI
import AuthenticationServices

struct MailView: View {
    @State private var mail = MailStore()
    @State private var icloud = ICloudMail()
    @State private var composing: Compose?
    @State private var showAccounts = false

    var all: [MailItem] { (mail.items + icloud.items).sorted { $0.date > $1.date } }

    var body: some View {
        Group {
            if !mail.isSignedIn && !icloud.isSetUp {
                AccountsForm(mail: mail, icloud: icloud)
            } else {
                inbox
            }
        }
        .navigationTitle("Mail")
        .sheet(item: $composing) { c in ComposeView(mail: mail, icloud: icloud, compose: c) }
        .sheet(isPresented: $showAccounts) {
            NavigationStack {
                AccountsForm(mail: mail, icloud: icloud)
                    .toolbar { Button("Fertig") { showAccounts = false } }
            }
            #if os(macOS)
            .frame(minWidth: 460, minHeight: 480)
            #endif
        }
    }

    // MARK: Gemeinsamer Posteingang

    var inbox: some View {
        List {
            ForEach([mail.error, icloud.error].compactMap { $0 }, id: \.self) { e in
                Text(e).foregroundStyle(.red).font(.caption)
            }
            ForEach(all) { m in
                NavigationLink {
                    MailDetail(item: m,
                               loadBody: { if m.source == "icloud" { await icloud.body(m) } else { await mail.body(m) } },
                               onRead: { if m.source == "icloud" { await icloud.markRead(m) } else { await mail.markRead(m) } },
                               onArchive: { await archive(m) },
                               onTrash: { await trash(m) },
                               onReply: { composing = Compose(to: m.fromAddress, subject: reSubject(m.subject), replyTo: m, account: m.source) })
                } label: {
                    MailRow(item: m, showSource: mail.isSignedIn && icloud.isSetUp)
                }
                .swipeActions(edge: .leading) {
                    Button { Task { await archive(m) } } label: { Label("Archivieren", systemImage: "archivebox") }.tint(.green)
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { Task { await trash(m) } } label: { Label("Löschen", systemImage: "trash") }
                }
            }
        }
        .overlay {
            if all.isEmpty && !mail.loading { ContentUnavailableView("Posteingang leer", systemImage: "tray") }
            if mail.loading && all.isEmpty { ProgressView() }
        }
        .refreshable { await reload() }
        .task { if all.isEmpty { await reload() } }
        .toolbar {
            ToolbarItem {
                Button { composing = Compose(account: mail.isSignedIn ? "gmail" : "icloud") } label: { Label("Neue Mail", systemImage: "square.and.pencil") }
            }
            ToolbarItem {
                Button { showAccounts = true } label: { Label("Konten", systemImage: "person.crop.circle") }
            }
        }
    }

    func reload() async {
        async let a: Void = mail.refresh()
        async let b: Void = icloud.refresh()
        _ = await (a, b)
    }
    func archive(_ m: MailItem) async {
        if m.source == "icloud" { await icloud.archive(m) } else { await mail.archive(m) }
    }
    func trash(_ m: MailItem) async {
        if m.source == "icloud" { await icloud.trash(m) } else { await mail.trash(m) }
    }
    func reSubject(_ s: String) -> String { s.lowercased().hasPrefix("re:") ? s : "Re: \(s)" }
}

// MARK: - Konten: Gmail + iCloud

struct AccountsForm: View {
    let mail: MailStore
    let icloud: ICloudMail
    @AppStorage("gmailClientId") private var clientId = ""
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var icloudUser = ""
    @State private var icloudPass = ""
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                if mail.isSignedIn {
                    LabeledContent("Angemeldet", value: mail.account ?? "Gmail")
                    Button("Gmail abmelden", role: .destructive) { mail.logout() }
                } else {
                    TextField("Client-ID (…apps.googleusercontent.com)", text: $clientId)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                    Button("Mit Google anmelden") { Task { await login() } }
                        .disabled(!clientId.hasSuffix(".apps.googleusercontent.com"))
                }
                if let e = mail.error { Text(e).foregroundStyle(.red) }
            } header: { Text("Gmail") } footer: {
                Text("Einmalig: In der Google Cloud Console einen OAuth-Client vom Typ „iOS“ mit der Bundle-ID com.niklasvalerius.soul anlegen und die Client-ID hier einfügen (Anleitung: ios/MAIL.md).")
            }

            Section {
                if icloud.isSetUp {
                    LabeledContent("Verbunden", value: icloud.user ?? "iCloud")
                    Button("iCloud entfernen", role: .destructive) { icloud.remove() }
                } else {
                    TextField("iCloud-Adresse (…@icloud.com)", text: $icloudUser)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        #endif
                    SecureField("App-spezifisches Passwort", text: $icloudPass)
                    Button(busy ? "Verbinde…" : "iCloud verbinden") {
                        busy = true
                        Task {
                            if await icloud.setUp(user: icloudUser, password: icloudPass) { icloudPass = "" }
                            busy = false
                        }
                    }
                    .disabled(busy || !icloudUser.contains("@") || icloudPass.count < 16)
                }
                if let e = icloud.error { Text(e).foregroundStyle(.red) }
            } header: { Text("iCloud") } footer: {
                Text("App-spezifisches Passwort: account.apple.com → Anmelden und Sicherheit → App-spezifische Passwörter. Es liegt nur im Schlüsselbund dieses Geräts.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Konten")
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
}

struct MailRow: View {
    let item: MailItem
    var showSource = false
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(item.unread ? Theme.accent : .clear).frame(width: 8, height: 8).padding(.top, 6)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(item.from).fontWeight(item.unread ? .semibold : .regular).lineLimit(1)
                    if showSource {
                        Image(systemName: item.source == "icloud" ? "icloud" : "envelope").font(.caption2).foregroundStyle(.secondary)
                    }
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
    let item: MailItem
    let loadBody: () async -> String
    let onRead: () async -> Void
    let onArchive: () async -> Void
    let onTrash: () async -> Void
    let onReply: (() -> Void)?
    @State private var text: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(item.subject).font(.system(size: 20, weight: .bold))
                HStack {
                    Text(item.from).bold()
                    Text(item.fromAddress).foregroundStyle(.secondary).lineLimit(1)
                }
                .font(.small)
                Text(item.date.formatted(date: .long, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                Divider()
                if let text { Text(text).textSelection(.enabled) } else { ProgressView() }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toolbar {
            if let onReply { Button(action: onReply) { Label("Antworten", systemImage: "arrowshape.turn.up.left") } }
            Button { Task { await onArchive(); dismiss() } } label: { Label("Archivieren", systemImage: "archivebox") }
            Button(role: .destructive) { Task { await onTrash(); dismiss() } } label: { Label("Löschen", systemImage: "trash") }
        }
        .task {
            text = await loadBody()
            await onRead()
        }
    }
}

struct Compose: Identifiable {
    let id = UUID()
    var to = ""
    var subject = ""
    var replyTo: MailItem? = nil
    var account = "gmail"      // gmail | icloud: worüber gesendet wird
}

struct ComposeView: View {
    let mail: MailStore
    let icloud: ICloudMail
    @State var compose: Compose
    @State private var text = ""
    @State private var sending = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if mail.isSignedIn && icloud.isSetUp && compose.replyTo == nil {
                    Picker("Von", selection: $compose.account) {
                        Text(mail.account ?? "Gmail").tag("gmail")
                        Text(icloud.user ?? "iCloud").tag("icloud")
                    }
                }
                TextField("An", text: $compose.to)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    #endif
                TextField("Betreff", text: $compose.subject)
                TextField("Nachricht", text: $text, axis: .vertical).lineLimit(8...30)
                if let e = compose.account == "icloud" ? icloud.error : mail.error { Text(e).foregroundStyle(.red) }
            }
            .formStyle(.grouped)
            .navigationTitle(compose.replyTo == nil ? "Neue Mail" : "Antworten")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Senden") {
                        sending = true
                        Task {
                            let ok: Bool
                            if compose.account == "icloud" {
                                ok = await icloud.send(to: compose.to, subject: compose.subject, text: text, replyTo: compose.replyTo)
                            } else {
                                ok = await mail.send(to: compose.to, subject: compose.subject, text: text, replyTo: compose.replyTo)
                            }
                            if ok { dismiss() }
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
