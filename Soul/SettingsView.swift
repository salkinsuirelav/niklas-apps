// SettingsView.swift – Einstellungen (wie viewSettings() in der PWA)
//
// Diese Werte liegen nur auf diesem Gerät (@AppStorage), wie in der PWA im Browser-Speicher.
// Ausnahme: Erinnerungen (meta/pushprefs) – die teilen sich App und PWA über Firebase.

import SwiftUI
import FirebaseFirestore
import AuthenticationServices

extension TaskStore {
    /// Standard-Vorlauf für Erinnerungen speichern (gilt auch für die Push-Erinnerungen der PWA)
    func savePushPrefs(enabled: Bool, lead: Int) {
        guard let uid = currentUID else { return }
        Firestore.firestore().collection("users").document(uid).collection("meta").document("pushprefs")
            .setData(["enabled": enabled, "lead": lead], merge: true)
        Task { await replanReminders(force: true) }
    }
}

struct SettingsView: View {
    let store: TaskStore
    @AppStorage("weeklyGoal") private var weeklyGoal = 20
    @AppStorage("workStart") private var workStart = 9
    @AppStorage("workEnd") private var workEnd = 17
    @AppStorage("dayStart") private var dayStart = 7
    @AppStorage("dayEnd") private var dayEnd = 23
    @AppStorage("sortMode") private var sortRaw = PlanSort.time.rawValue
    @AppStorage("appearance") private var appearance = Appearance.system.rawValue
    @AppStorage(WidgetSync.hideRepeatKey, store: WidgetSync.defaults) private var widgetHideRepeat = false
    @State private var remindOn = true
    @State private var lead = 10
    @State private var loaded = false
    @State private var editingOrder = false
    var showHeader = false        // Mac: eigener Seitenkopf (wenn die Einstellungen als Seite offen sind)
    @State private var gcal = GoogleCalendarSync.shared
    @Environment(\.webAuthenticationSession) private var webAuth

    var body: some View {
        #if os(macOS)
        if showHeader {
            VStack(alignment: .leading, spacing: 0) {
                PageHeader(title: "Einstellungen", subtitle: "").padding(.horizontal, Gap.page)
                form
            }
            .background(Theme.background)
        } else {
            form
        }
        #else
        form
        #endif
    }

    var form: some View {
        Form {
            Section {
                HStack(spacing: 10) {
                    ForEach(Appearance.allCases) { a in
                        let on = appearance == a.rawValue
                        Button { appearance = a.rawValue } label: {
                            VStack(spacing: 6) {
                                Image(systemName: a.symbol).font(.system(size: 18))
                                Text(a.label).font(.small.weight(.medium))
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .foregroundStyle(on ? Theme.accent : Color.primary)
                            .background(on ? Theme.accent.opacity(0.12) : Theme.fieldBox, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(on ? Theme.accent : .clear, lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            } header: { Text("Darstellung") } footer: { Text("„Auto“ folgt der Einstellung deines iPhones bzw. Macs.") }
            .onChange(of: appearance) { (Appearance(rawValue: appearance) ?? .system).apply() }

            Section {
                #if os(macOS)
                // Mac: kein Navigations-Stapel → Reihenfolge in einem eigenen Fenster-Blatt
                Button { editingOrder = true } label: { Label(TabBarEditor.title, systemImage: "list.bullet") }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $editingOrder) {
                        NavigationStack {
                            TabBarEditor().toolbar { Button("Fertig") { editingOrder = false } }
                        }
                        .frame(minWidth: 380, minHeight: 420)
                    }
                #else
                NavigationLink { TabBarEditor() } label: { Label(TabBarEditor.title, systemImage: "list.bullet") }
                #endif
            } header: { Text("Leiste") } footer: {
                #if os(macOS)
                Text("Reihenfolge der Bereiche in der Seitenleiste.")
                #else
                Text("Welche Bereiche unten in der Leiste stehen. Der Rest ist unter „Mehr“.")
                #endif
            }

            Section("Zeit") {
                Stepper("Wochenziel: \(weeklyGoal) h", value: $weeklyGoal, in: 1...80)
                Stepper("Arbeitsbeginn: \(hour(workStart))", value: $workStart, in: 0...(workEnd - 1))
                Stepper("Arbeitsende: \(hour(workEnd))", value: $workEnd, in: (workStart + 1)...24)
            }
            Section {
                Stepper("Tag beginnt: \(hour(dayStart))", value: $dayStart, in: 0...(dayEnd - 1))
                Stepper("Tag endet: \(hour(dayEnd))", value: $dayEnd, in: (dayStart + 1)...30)
            } header: { Text("Kalender") } footer: { Text("Über 24 = bis in die Nacht (z. B. 26 = 02:00).") }
            Section("Plan") {
                Picker("Sortierung", selection: Binding(get: { PlanSort.from(sortRaw).rawValue }, set: { sortRaw = $0 })) {
                    ForEach(PlanSort.allCases) { Text($0.label).tag($0.rawValue) }
                }
            }
            #if os(iOS)
            Section {
                Toggle("Wiederkehrende ausblenden", isOn: $widgetHideRepeat)
            } header: { Text("Widget") } footer: { Text("Das Widget „Soul – Heute“ zeigt die offenen Aufgaben von heute in der Reihenfolge aus dem Plan.") }
            .onChange(of: widgetHideRepeat) { WidgetSync.reload() }
            #endif
            Section {
                Toggle("Erinnerungen", isOn: $remindOn)
                if remindOn {
                    Picker("Vorlauf", selection: $lead) {
                        ForEach([0, 5, 10, 15, 30, 60], id: \.self) { Text($0 == 0 ? "Zur Startzeit" : "\($0) Min vorher").tag($0) }
                    }
                }
                LabeledContent("Geplant auf diesem Gerät", value: "\(store.plannedCount)")
            } header: { Text("Erinnerungen") } footer: { Text("Gilt für Termine mit Uhrzeit. Wird mit der Web-App geteilt.") }
            .onChange(of: remindOn) { if loaded { store.savePushPrefs(enabled: remindOn, lead: lead) } }
            .onChange(of: lead) { if loaded { store.savePushPrefs(enabled: remindOn, lead: lead) } }

            Section {
                if gcal.isSignedIn {
                    LabeledContent("Verbunden", value: gcal.account ?? "Google")
                    if let d = gcal.lastSync {
                        LabeledContent("Zuletzt abgeglichen", value: d.formatted(date: .omitted, time: .shortened))
                    }
                    Button(gcal.syncing ? "Gleiche ab…" : "Jetzt abgleichen") { Task { await gcal.sync(store) } }
                        .disabled(gcal.syncing)
                    Button("Trennen", role: .destructive) { gcal.logout() }
                } else if gcal.clientId.isEmpty {
                    Text("Zuerst unter Mail → Konten die Google-Client-ID eintragen.").foregroundStyle(.secondary)
                } else {
                    Button("Mit Google Kalender verbinden") { Task { await connectCalendar() } }
                }
                if let e = gcal.error { Text(e).foregroundStyle(.red) }
            } header: { Text("Google Kalender") } footer: {
                Text("Soul legt einen eigenen Kalender „Soul“ an und spiegelt dorthin alle Termine mit Uhrzeit (7 Tage zurück, 90 voraus). Nur Soul → Google. So können ChatGPT, Claude & Co. deinen Kalender lesen. Pro Gerät einmal verbinden.")
            }

            Section("Konto") {
                if let mail = store.userEmail { LabeledContent("Angemeldet als", value: mail) }
                Button("Abmelden", role: .destructive) { store.logout() }
            }
            Section {
                DeviceVersionsList(currentApp: "Soul")
            } header: { Text("Geräte & Versionen") } footer: {
                Text("„Update fehlt“ = auf GitHub gibt es neueren Code als auf dem Gerät. Dann im Terminal git pull und in Xcode ▶.")
            }
        }
        .formStyle(.grouped)
        #if os(macOS)
        .frame(maxWidth: 680)                              // wie .settings { max-width: 640px }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background)
        .scrollContentBackground(.hidden)
        #endif
        .navigationTitle("Einstellungen")
        .task {
            guard !loaded, let uid = store.currentUID else { return }
            // nil = ausgeschaltet. Klappt das Laden nicht (offline), bleiben die Standardwerte.
            do {
                let l = try await TaskStore.fetchDefaultLead(uid: uid)
                remindOn = l != nil
                lead = l ?? 10
            } catch {}
            loaded = true
        }
    }

    func connectCalendar() async {
        guard let req = gcal.loginRequest() else { return }
        do {
            let callback = try await webAuth.authenticate(using: req.url, callbackURLScheme: req.scheme)
            await gcal.finishLogin(callback: callback, verifier: req.verifier, store: store)
        } catch {
            gcal.error = error.localizedDescription
        }
    }

    func hour(_ h: Int) -> String { String(format: "%02d:00", h % 24) }
}
