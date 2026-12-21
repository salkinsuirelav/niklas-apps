// Coach.swift – Tab „Coach“: Chat mit Claude über Training, Ernährung, Gewicht
//
// Ablauf (gleicher Weg wie „✨ Claude“ in der Ernährung, also dein Abo, keine API-Kosten):
//   1. Frage → users/<uid>/jobs { type "coach", text = Frage, prompt = Kontext + Verlauf + Frage, status "queued" }
//   2. Mac-Helfer setzt "running", fragt Claude, schreibt "done" + result (oder "error")
//   3. Der Chat sind einfach die coach-Aufträge, alt → neu. „Neuer Chat“ löscht sie.
// Kontext: Ziele, Ernährung der letzten 7 Tage, Training/Sport der letzten 14 Tage, Gewicht 30 Tage.

import SwiftUI

extension PulseStore {
    func sendCoach(_ text: String) {
        let prompt = Self.coachPrompt(question: text, context: coachContext(), history: coachJobs.filter { $0.status == "done" }.suffix(6))
        create("jobs", nil, ["type": "coach", "prompt": prompt, "image": NSNull(), "text": text, "status": "queued",
                             "result": NSNull(), "error": NSNull(), "applied": true, "date": Day.today()])
    }

    func clearCoach() {
        for j in coachJobs { remove("jobs", j.id) }
    }

    /// Kurze Zusammenfassung der Daten als Text für Claude
    func coachContext() -> String {
        let today = Day.today()
        var out: [String] = []
        let g = goals
        out.append("Heute: \(Day.wdLong[Day.weekday(today)]), \(today)")
        out.append("Ziele pro Tag: \(Num.r0(g.kcal)) kcal, \(Num.r0(g.p)) g Protein, \(Num.r0(g.c)) g KH, \(Num.r0(g.f)) g Fett")

        var nut: [String] = []
        for i in 0..<7 {
            let d = Day.add(today, -i)
            let list = logOf(d)
            guard !list.isEmpty else { continue }
            let m = sum(list)
            nut.append("- \(d): \(Num.r0(m.kcal)) kcal, P \(Num.r0(m.p)), KH \(Num.r0(m.c)), F \(Num.r0(m.f))" + (i == 0 ? " (heute, Tag läuft noch)" : ""))
        }
        out.append("Ernährung letzte 7 Tage:\n" + (nut.isEmpty ? "- nichts eingetragen" : nut.joined(separator: "\n")))
        let todayFoods = logOf(today).map { "\($0.name) \(Num.r0($0.g)) \($0.unit.isEmpty ? "g" : $0.unit)" }
        if !todayFoods.isEmpty { out.append("Heute gegessen: " + todayFoods.joined(separator: ", ")) }

        var train: [String] = []
        for i in 0..<14 {
            let d = Day.add(today, -i)
            var parts: [String] = []
            let sets = setsOfDay(d)
            if !sets.isEmpty {
                let byEx = Dictionary(grouping: sets, by: \.exId)
                let order = exIdsOfDay(d).filter { byEx[$0] != nil } + byEx.keys.filter { !exIdsOfDay(d).contains($0) }
                parts.append("Gym: " + order.map { "\(exName($0)) [\(setsLine(byEx[$0] ?? []))]" }.joined(separator: "; "))
            }
            for a in activitiesOf(d) { parts.append(sport(a.type).name + (a.min.map { " \(Num.r0($0)) min" } ?? "")) }
            if !parts.isEmpty { train.append("- \(d): " + parts.joined(separator: " | ")) }
        }
        out.append("Training/Sport letzte 14 Tage:\n" + (train.isEmpty ? "- nichts eingetragen" : train.joined(separator: "\n")))

        let from = Day.add(today, -30)
        let w = weights.filter { $0.id >= from }
        out.append("Gewicht letzte 30 Tage: " + (w.isEmpty ? "keine Einträge" : w.map { "\($0.id) \(Num.r1($0.kg)) kg" }.joined(separator: ", ")))
        return out.joined(separator: "\n\n")
    }

    static func coachPrompt(question: String, context: String, history: some Sequence<Job>) -> String {
        var p = """
        Du bist der persönliche Fitness- und Ernährungscoach von Niklas in seiner App „Pulse“. \
        Niklas: 23, 1,89 m, Ziel Recomp (Fett runter, Muskeln rauf), lebt in Seoul. \
        Antworte auf Deutsch, locker und direkt, kurz und mit Bullet Points, Ergebnis zuerst. \
        Nutze seine Daten unten konkret (Zahlen nennen). Sei ehrlich und fordernd statt nur bestätigend. \
        Erfinde keine Daten; wenn etwas fehlt, sag es. Kein Markdown außer **fett** und Aufzählungen mit „- “.

        ## Daten aus der App
        \(context)
        """
        let h = Array(history)
        if !h.isEmpty {
            p += "\n\n## Bisheriger Chat"
            for j in h { p += "\n\nNiklas: \(j.text)\nCoach: \(String((j.result ?? "").prefix(1500)))" }
        }
        p += "\n\n## Neue Frage von Niklas\n\(question)"
        return p
    }
}

struct CoachView: View {
    @Environment(PulseStore.self) private var store
    @State private var input = ""
    @State private var confirmClear = false
    @FocusState private var focused: Bool

    private let starters = [
        "Wie lief meine Woche – Training und Ernährung?",
        "Was soll ich heute noch essen, um meine Makros zu treffen?",
        "Wie entwickelt sich mein Gewicht?",
        "Woran soll ich im nächsten Training arbeiten?",
    ]

    var body: some View {
        let jobs = store.coachJobs
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TopHeader(title: "Coach", sub: helperLine) {
                        EmptyView()
                    } trailing: {
                        if !jobs.isEmpty { IconButton(symbol: "square.and.pencil") { confirmClear = true } }
                    }
                    if jobs.isEmpty {
                        intro
                    }
                    ForEach(jobs) { j in
                        bubble(j.text, mine: true)
                        answer(j)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppBackground())
            .safeAreaInset(edge: .bottom) { inputBar }
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: jobs) { withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
            .onChange(of: focused) { if focused { withAnimation { proxy.scrollTo("end", anchor: .bottom) } } }
        }
        .confirmationDialog("Neuen Chat starten? Der bisherige Verlauf wird gelöscht.", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Neuer Chat", role: .destructive) { store.clearCoach() }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Frag mich alles zu Training, Ernährung und Gewicht. Ich sehe deine Einträge der letzten Wochen.")
                .font(.system(size: 15)).foregroundStyle(Theme.text)
            ForEach(starters, id: \.self) { s in
                Button { send(s) } label: {
                    HStack {
                        Text(s).multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.up.circle.fill").foregroundStyle(Theme.accent)
                    }
                    .font(.system(size: 15)).foregroundStyle(Theme.text)
                    .card(radius: 18, padding: 12)
                }
                .buttonStyle(PressScale(scale: 0.97))
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private func answer(_ j: Job) -> some View {
        switch j.status {
        case "done":
            bubble(j.result ?? "", mine: false)
        case "error":
            VStack(alignment: .leading, spacing: 6) {
                Text("Fehler: \(j.error ?? "unbekannt")").font(.system(size: 14)).foregroundStyle(Theme.danger)
                Button("Nochmal fragen") { store.remove("jobs", j.id); send(j.text) }
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent)
            }
        default:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(j.status == "running" ? "Coach denkt nach …" : (store.helper?.online == true ? "Wartet auf den Mac-Helfer …" : "Mac-Helfer offline – Antwort kommt, sobald dein Mac läuft"))
                    .font(.system(size: 14)).foregroundStyle(Theme.muted)
            }
            .padding(.vertical, 4)
        }
    }

    private func bubble(_ text: String, mine: Bool) -> some View {
        HStack {
            if mine { Spacer(minLength: 48) }
            Text(Self.md(text))
                .font(.system(size: 15))
                .foregroundStyle(mine ? Theme.primaryText : Theme.text)
                .textSelection(.enabled)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(mine ? AnyShapeStyle(Theme.primary) : AnyShapeStyle(Theme.glassFill),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    if !mine { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.glassLine) }
                }
            if !mine { Spacer(minLength: 24) }
        }
    }

    private var inputBar: some View {
        let busy = store.coachJobs.contains { $0.status == "queued" || $0.status == "running" }
        let empty = input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(alignment: .bottom, spacing: 8) {
            TextField("Frag deinen Coach …", text: $input, axis: .vertical)
                .lineLimit(1...5)
                .focused($focused)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Theme.glassFill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.glassLine))
            Button { send(input) } label: {
                Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.primaryText)
                    .frame(width: 40, height: 40)
                    .background(empty || busy ? Theme.faint : Theme.accent, in: Circle())
            }
            .disabled(empty || busy)
        }
        .frame(maxWidth: 560)
        .padding(.horizontal, 16).padding(.vertical, 8)
        .frame(maxWidth: .infinity)
    }

    private var helperLine: String {
        guard let h = store.helper else { return "Mac-Helfer nicht eingerichtet" }
        return h.online ? "über dein Claude-Abo · Mac online" : "Mac-Helfer offline"
    }

    private func send(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        store.sendCoach(t)
        input = ""
    }

    /// **fett** und Zeilenumbrüche behalten
    static func md(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}
