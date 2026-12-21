// MailView.swift – Gmail-Posteingang: lesen, archivieren, löschen, antworten, neue Mail
//
// Einrichten (einmalig, ca. 3 Min): in der Google Cloud Console einen OAuth-Client vom Typ "iOS"
// mit der Bundle-ID com.niklasvalerius.soul anlegen und die Client-ID hier einfügen (Anleitung: MAIL.md im Repo niklas-apps).

import SwiftUI
import AuthenticationServices

struct MailView: View {
    @State private var mail = MailStore()
    @State private var icloud = ICloudMail()
    @State private var composing: Compose?
    @State private var showAccounts = false
    @State private var selected: String?      // Mac: gewählte Mail (rechts im Lesebereich)

    var all: [MailItem] { (mail.items + icloud.items).sorted { $0.date > $1.date } }

    var body: some View {
        Group {
            if !mail.isSignedIn && !icloud.isSetUp {
                AccountsForm(mail: mail, icloud: icloud)
            } else {
                #if os(macOS)
                macInbox
                #else
                inbox
                #endif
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

    #if os(macOS)
    // MARK: Mac: Liste links, Mail rechts (wie .m-list + .m-reader in der PWA)

    var macInbox: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: "Mail", subtitle: "\(all.filter(\.unread).count) ungelesen") {
                HeadButton(title: "Aktualisieren", symbol: "arrow.clockwise") { Task { await reload() } }
                HeadButton(title: "Konten", symbol: "person.crop.circle") { showAccounts = true }
                HeadButton(title: "Neue Mail", symbol: "square.and.pencil", primary: true) {
                    composing = Compose(account: mail.isSignedIn ? "gmail" : "icloud")
                }
            }
            HStack(alignment: .top, spacing: 16) {
                List(selection: $selected) {
                    ForEach([mail.error, icloud.error].compactMap { $0 }, id: \.self) { e in
                        Text(e).foregroundStyle(.red).font(.caption)
                    }
                    ForEach(all) { m in
                        MailRow(item: m, showSource: mail.isSignedIn && icloud.isSetUp)
                            .tag(m.id)
                            .contextMenu {
                                Button { Task { await archive(m) } } label: { Label("Archivieren", systemImage: "archivebox") }
                                Button(role: .destructive) { Task { await trash(m) } } label: { Label("Löschen", systemImage: "trash") }
                            }
                    }
                }
                .scrollContentBackground(.hidden)
                .onDeleteCommand { if let m = all.first(where: { $0.id == selected }) { Task { await trash(m) } } }
                .overlay {
                    if all.isEmpty && !mail.loading { ContentUnavailableView("Posteingang leer", systemImage: "tray") }
                    if mail.loading && all.isEmpty { ProgressView() }
                }
                .frame(width: 380)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))

                Group {
                    if let m = all.first(where: { $0.id == selected }) {
                        detail(m).id(m.id)
                    } else {
                        ContentUnavailableView("Keine Mail gewählt", systemImage: "envelope")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            }
            .padding(.bottom, 16)
        }
        .padding(.horizontal, Gap.page)
        .background(Theme.background)
        .task { if all.isEmpty { await reload() } }
    }
    #endif

    func detail(_ m: MailItem) -> MailDetail {
        MailDetail(item: m,
                   loadBody: { if m.source == "icloud" { await icloud.body(m) } else { await mail.body(m) } },
                   onRead: { if m.source == "icloud" { await icloud.markRead(m) } else { await mail.markRead(m) } },
                   onArchive: { await archive(m) },
                   onTrash: { await trash(m) },
                   onReply: { composing = Compose(to: m.fromAddress, subject: reSubject(m.subject), replyTo: m, account: m.source) })
    }

    // MARK: Gemeinsamer Posteingang

    var inbox: some View {
        List {
            ForEach([mail.error, icloud.error].compactMap { $0 }, id: \.self) { e in
                Text(e).foregroundStyle(.red).font(.caption)
            }
            ForEach(all) { m in
                NavigationLink {
                    detail(m)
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
        selectNext(after: m)
        if m.source == "icloud" { await icloud.archive(m) } else { await mail.archive(m) }
    }
    func trash(_ m: MailItem) async {
        selectNext(after: m)
        if m.source == "icloud" { await icloud.trash(m) } else { await mail.trash(m) }
    }
    /// Mac: Nach Archivieren/Löschen gleich die nächste Mail öffnen (die darunter, sonst die darüber)
    func selectNext(after m: MailItem) {
        #if os(macOS)
        guard selected == m.id, let i = all.firstIndex(where: { $0.id == m.id }) else { return }
        selected = i + 1 < all.count ? all[i + 1].id : (i > 0 ? all[i - 1].id : nil)
        #endif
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
                Text("Einmalig: In der Google Cloud Console einen OAuth-Client vom Typ „iOS“ mit der Bundle-ID com.niklasvalerius.soul anlegen und die Client-ID hier einfügen (Anleitung: MAIL.md im Repo niklas-apps).")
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
                    if showSource { AccountTag(source: item.source) }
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

/// Schlichtes Konto-Kennzeichen: „Gmail“ oder „iCloud“ als kleine Kapsel
struct AccountTag: View {
    let source: String
    var body: some View {
        let icloud = source == "icloud"
        Text(icloud ? "iCloud" : "Gmail")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(icloud ? Color(hex: "#0a84ff") : Color(hex: "#d93025"))
            .padding(.horizontal, 6).padding(.vertical, 1.5)
            .background((icloud ? Color(hex: "#0a84ff") : Color(hex: "#d93025")).opacity(0.12), in: Capsule())
            .fixedSize()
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
                HStack(spacing: 8) {
                    Text(item.date.formatted(date: .long, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                    AccountTag(source: item.source)
                }
                Divider()
                if let text { Text(text).textSelection(.enabled) } else { ProgressView() }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        #if os(macOS)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 8) {
                if let onReply { HeadButton(title: "Antworten", symbol: "arrowshape.turn.up.left", action: onReply) }
                HeadButton(title: "Archivieren", symbol: "archivebox") { Task { await onArchive() } }
                HeadButton(title: "Löschen", symbol: "trash") { Task { await onTrash() } }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 4)
        }
        #else
        .toolbar {
            if let onReply { Button(action: onReply) { Label("Antworten", systemImage: "arrowshape.turn.up.left") } }
            Button { Task { await onArchive(); dismiss() } } label: { Label("Archivieren", systemImage: "archivebox") }
            Button(role: .destructive) { Task { await onTrash(); dismiss() } } label: { Label("Löschen", systemImage: "trash") }
        }
        #endif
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
