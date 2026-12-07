// ClaudeJobs.swift – Aufgaben an Claude geben
//
// Ablauf (gleicher Weg wie in der PWA, der Mac-Helfer arbeitet die Aufträge ab):
//   1. Wischen nach rechts → sendToClaude(): Auftrag in users/<uid>/jobs (type "task", status "queued")
//   2. Mac-Helfer (helper/claude-helper.mjs) setzt "running", fragt Claude über das Abo, schreibt "done" + result
//   3. Soul sieht den fertigen Auftrag und hängt die kurze Antwort an die Notizen der Aufgabe (einmalig, "applied")
// Solange ein Auftrag läuft, steht die Aufgaben-ID in store.aiBusy → die Karte bekommt die laufende Linie.

import Foundation
import FirebaseAuth
import FirebaseFirestore

nonisolated struct ClaudeJob: Sendable {
    let id: String
    let taskId: String?
    let status: String          // queued | running | done | error
    let result: String?
    let error: String?
    let applied: Bool
    let fromSoul: Bool
    let createdAt: Double

    init(id: String, data d: [String: Any]) {
        self.id = id
        taskId = d["taskId"] as? String
        status = d["status"] as? String ?? "queued"
        result = d["result"] as? String
        error = d["error"] as? String
        applied = d["applied"] as? Bool ?? false
        fromSoul = (d["source"] as? String) == "soul"
        createdAt = (d["createdAt"] as? NSNumber)?.doubleValue ?? 0
    }

    var isBusy: Bool { status == "queued" || status == "running" }
}

extension TaskStore {
    nonisolated static func jobsRef(_ uid: String) -> CollectionReference {
        Firestore.firestore().collection("users").document(uid).collection("jobs")
    }

    /// Listener für die Claude-Aufträge (wird in startListening() mit angemeldet)
    func listenToJobs(uid: String) -> ListenerRegistration {
        Self.jobsRef(uid).whereField("type", isEqualTo: "task").addSnapshotListener { [weak self] snap, _ in
            let jobs = snap?.documents.map { ClaudeJob(id: $0.documentID, data: $0.data()) }
            Task { @MainActor in if let jobs { self?.setJobs(jobs, uid: uid) } }
        }
    }

    func setJobs(_ jobs: [ClaudeJob], uid: String) {
        let cutoff = Self.nowMs() - 6 * 3_600_000      // alte, hängengebliebene Aufträge nicht ewig anzeigen
        let busy = Set(jobs.filter { $0.isBusy && $0.createdAt > cutoff }.compactMap(\.taskId))
        if busy != aiBusy { aiBusy = busy }
        // Fertige Aufträge aus Soul einmalig in die Notizen schreiben
        for j in jobs where j.fromSoul && !j.applied && (j.status == "done" || j.status == "error") {
            Task { await Self.applyJob(uid: uid, jobId: j.id) }
        }
    }

    /// Aufgabe an Claude übergeben
    func sendToClaude(_ t: TaskItem) {
        guard let uid = Auth.auth().currentUser?.uid, !aiBusy.contains(t.id) else { return }
        let id = Self.newID(), now = Self.nowMs()
        aiBusy.insert(t.id)      // Linie sofort zeigen, nicht erst nach der Antwort von Firestore
        let batch = Firestore.firestore().batch()
        batch.setData([
            "id": id, "type": "task", "taskId": t.id, "prompt": Self.claudePrompt(t, project: project(t.projectId)),
            "status": "queued", "result": NSNull(), "error": NSNull(), "applied": false, "source": "soul",
            "createdAt": now, "updatedAt": now,
        ], forDocument: Self.jobsRef(uid).document(id))
        batch.updateData(["ai": true, "updatedAt": now], forDocument: Self.tasksRef(uid).document(t.id))
        batch.commit()
    }

    /// Kurzer Auftrag: nur Titel, Projekt, Notizen – Antwort wirklich knapp, weil sie in die Notizen kommt
    static func claudePrompt(_ t: TaskItem, project: Project?) -> String {
        var s = "Erledige diese Aufgabe für mich, so weit du kannst.\n\nAufgabe: \(t.title)"
        if let project { s += "\nProjekt: \(project.name)" }
        let notes = t.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notes.isEmpty { s += "\nNotizen:\n\(notes)" }
        s += """


        Antwort-Regeln (sie landet als Notiz in meiner Aufgaben-App):
        - Deutsch, so kurz wie möglich, höchstens 60 Wörter. Nur das Nötigste.
        - Keine Einleitung, keine Wiederholung der Aufgabe, kein Markdown (keine ** oder #).
        - Ergebnis zuerst. Höchstens 4 Punkte, jeder beginnt mit "• ". Links als nackte URL.
        - Nur wenn wirklich etwas fehlt: eine letzte Zeile "Frage: …".
        """
        return s
    }

    /// Ergebnis in die Notizen schreiben. Transaktion → auch wenn iPhone und Mac gleichzeitig offen sind, nur einmal.
    nonisolated static func applyJob(uid: String, jobId: String) async {
        let db = Firestore.firestore()
        let jobRef = jobsRef(uid).document(jobId)
        _ = try? await db.runTransaction { tx, _ -> Any? in
            guard let job = try? tx.getDocument(jobRef), let d = job.data(),
                  d["applied"] as? Bool != true, let taskId = d["taskId"] as? String else { return nil }
            let status = d["status"] as? String ?? ""
            let text: String
            if status == "done" {
                text = (d["result"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                text = "Hat nicht geklappt: " + (d["error"] as? String ?? "unbekannter Fehler")
            }
            let taskRef = tasksRef(uid).document(taskId)
            if let task = try? tx.getDocument(taskRef), task.exists, !text.isEmpty {
                let old = (task.data()?["notes"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let block = "✨ Claude:\n" + text
                tx.updateData(["notes": old.isEmpty ? block : old + "\n\n" + block, "updatedAt": nowMs()], forDocument: taskRef)
            }
            tx.updateData(["applied": true, "updatedAt": nowMs()], forDocument: jobRef)
            return nil
        }
    }
}
