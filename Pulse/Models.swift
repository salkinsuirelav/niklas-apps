// Models.swift – die Daten, genau wie die PWA sie in Firestore speichert (users/<uid>/…)
//
//   gym_exercises  { id, name, archived?, kind? }
//   gym_sets       { id, exId, date 'YYYY-MM-DD', t, w?, r?, sec?, min?, lvl? }
//   gym_days       { id = Datum, exIds, planId?, taskId? }
//   gym_plans      { id, name, days [0 = Mo … 6 = So], items [{ exId, sets, reps }] }
//   gym_activities { id, date, type, min?, note, t }
//   gym_meta/settings { projectId?, nut { kcal, p, c, f } }
//   nut_foods      { id, name, brand, code, kcal, p, c, f (pro 100), serving, unit, src, lastUsed, uses }
//   nut_log        { id, date, meal, foodId, name, brand, unit, per { kcal, p, c, f }, g, t }
//   nut_weight     { id = Datum, kg }
//   jobs           { type 'nutrition' | 'coach', prompt, image, text, status, result, error, meal, date }
//   tasks / entries / projects: nur das, was der Trainings-Timer braucht
//
// Jede Struktur hat init(id:data:) – das übersetzt ein Firestore-Dokument ([String: Any]) in Swift.

import Foundation

/// Zahl aus Firestore lesen (kann Int, Double oder sogar Text sein)
func dbl(_ v: Any?) -> Double? {
    if let n = v as? NSNumber { return n.doubleValue }
    if let s = v as? String { return Double(s.replacingOccurrences(of: ",", with: ".")) }
    return nil
}
func str(_ v: Any?) -> String? {
    if let s = v as? String { return s }
    if let n = v as? NSNumber { return n.stringValue }
    return nil
}

enum Kind: String, CaseIterable {
    case weight, reps, time, cardio
    var label: String {
        switch self {
        case .weight: return "Kraft (kg × Wdh)"
        case .reps: return "Körpergewicht (Wdh, optional +kg)"
        case .time: return "Auf Zeit (Sekunden)"
        case .cardio: return "Cardio (Minuten + Stufe)"
        }
    }
}

struct Exercise: Identifiable, Equatable {
    let id: String
    var name: String
    var archived: Bool
    var kind: Kind?
    var rest: Int?          // eigene Satzpause in Sekunden (0 = keine), nil = Empfehlung
    init(id: String, data d: [String: Any]) {
        self.id = id
        name = d["name"] as? String ?? "?"
        rest = (d["rest"] as? NSNumber)?.intValue
        archived = d["archived"] as? Bool ?? false
        kind = (d["kind"] as? String).flatMap(Kind.init(rawValue:))
    }
}

struct GymSet: Identifiable, Equatable {
    let id: String
    var exId: String
    var date: String
    var t: Double
    var w: Double?
    var r: Double?
    var sec: Double?
    var min: Double?
    var lvl: Double?
    init(id: String, data d: [String: Any]) {
        self.id = id
        exId = d["exId"] as? String ?? ""
        date = d["date"] as? String ?? ""
        t = dbl(d["t"]) ?? 0
        w = dbl(d["w"]); r = dbl(d["r"]); sec = dbl(d["sec"]); min = dbl(d["min"]); lvl = dbl(d["lvl"])
    }
    var isCardio: Bool { min != nil && w == nil }
    var isTime: Bool { sec != nil }
    var isRep: Bool { r != nil }   // kg × Wdh oder Körpergewicht (w = Zusatz-kg)
}

struct GymDay: Equatable {
    let id: String
    var exIds: [String]
    var planId: String?
    var taskId: String?
    var alt: [String: String]       // getauschte Übung → ursprüngliche Planübung (Alternatives.swift)
    var createdAt: Double
    init(id: String, data d: [String: Any]) {
        self.id = id
        exIds = d["exIds"] as? [String] ?? []
        alt = d["alt"] as? [String: String] ?? [:]
        planId = d["planId"] as? String
        taskId = d["taskId"] as? String
        createdAt = dbl(d["createdAt"]) ?? 0
    }
}

struct PlanItem: Equatable {
    var exId: String
    var sets: Int?
    var reps: String?
    init(exId: String, sets: Int?, reps: String?) { self.exId = exId; self.sets = sets; self.reps = reps }
    init(_ d: [String: Any]) {
        exId = d["exId"] as? String ?? ""
        sets = dbl(d["sets"]).map { Int($0) }
        reps = str(d["reps"])
    }
    var dict: [String: Any] { ["exId": exId, "sets": sets.map { $0 as Any } ?? NSNull(), "reps": reps ?? NSNull()] }
    /// "8–10" → 8 (wie parseInt in der PWA)
    var repsInt: Int? { reps.flatMap { Int($0.prefix { $0.isNumber }) } }
}

struct GymPlan: Identifiable, Equatable {
    let id: String
    var name: String
    var days: [Int]
    var items: [PlanItem]
    var createdAt: Double
    init(id: String, data d: [String: Any]) {
        self.id = id
        name = d["name"] as? String ?? "Plan"
        days = (d["days"] as? [Any])?.compactMap { dbl($0).map { Int($0) } } ?? []
        items = (d["items"] as? [[String: Any]])?.map(PlanItem.init) ?? []
        createdAt = dbl(d["createdAt"]) ?? 0
    }
}

struct Activity: Identifiable, Equatable {
    let id: String
    var date: String
    var type: String
    var min: Double?
    var note: String
    var t: Double
    init(id: String, data d: [String: Any]) {
        self.id = id
        date = d["date"] as? String ?? ""
        type = d["type"] as? String ?? "sonst"
        min = dbl(d["min"])
        note = d["note"] as? String ?? ""
        t = dbl(d["t"]) ?? 0
    }
}

struct Macros: Equatable {
    var kcal = 0.0, p = 0.0, c = 0.0, f = 0.0
    init(kcal: Double = 0, p: Double = 0, c: Double = 0, f: Double = 0) { self.kcal = kcal; self.p = p; self.c = c; self.f = f }
    init(_ d: [String: Any]?) {
        kcal = dbl(d?["kcal"]) ?? 0; p = dbl(d?["p"]) ?? 0; c = dbl(d?["c"]) ?? 0; f = dbl(d?["f"]) ?? 0
    }
    var dict: [String: Any] { ["kcal": kcal, "p": p, "c": c, "f": f] }
    static func + (a: Macros, b: Macros) -> Macros { Macros(kcal: a.kcal + b.kcal, p: a.p + b.p, c: a.c + b.c, f: a.f + b.f) }
    func scaled(_ k: Double) -> Macros { Macros(kcal: kcal * k, p: p * k, c: c * k, f: f * k) }
    subscript(key: String) -> Double {
        switch key { case "kcal": return kcal; case "p": return p; case "c": return c; default: return f }
    }
}

struct Food: Identifiable, Equatable {
    let id: String
    var name: String
    var brand: String = ""
    var code: String = ""
    var alias: String = ""
    var kcal: Double
    var p: Double
    var c: Double
    var f: Double
    var serving: Double?
    var unit: String = "g"
    var src: String = "own"
    var lastUsed: Double?
    var uses: Double = 0

    init(id: String, name: String, brand: String = "", code: String = "", alias: String = "",
         kcal: Double, p: Double, c: Double, f: Double, serving: Double? = nil, unit: String = "g", src: String = "own") {
        self.id = id; self.name = name; self.brand = brand; self.code = code; self.alias = alias
        self.kcal = kcal; self.p = p; self.c = c; self.f = f; self.serving = serving; self.unit = unit; self.src = src
    }
    init(id: String, data d: [String: Any]) {
        self.id = id
        name = d["name"] as? String ?? "?"
        brand = d["brand"] as? String ?? ""
        code = str(d["code"]) ?? ""
        alias = d["alias"] as? String ?? ""
        kcal = dbl(d["kcal"]) ?? 0; p = dbl(d["p"]) ?? 0; c = dbl(d["c"]) ?? 0; f = dbl(d["f"]) ?? 0
        serving = dbl(d["serving"])
        unit = d["unit"] as? String ?? "g"
        src = d["src"] as? String ?? "own"
        lastUsed = dbl(d["lastUsed"])
        uses = dbl(d["uses"]) ?? 0
    }
    var per: Macros { Macros(kcal: kcal, p: p, c: c, f: f) }
    /// Alle Felder für Firestore (ohne lastUsed/uses – die setzt logFood)
    var dict: [String: Any] {
        ["name": name, "brand": brand, "code": code, "kcal": kcal, "p": p, "c": c, "f": f,
         "serving": serving.map { $0 as Any } ?? NSNull(), "unit": unit, "src": src]
    }
}

struct LogEntry: Identifiable, Equatable {
    let id: String
    var date: String
    var meal: String
    var foodId: String
    var name: String
    var brand: String
    var unit: String
    var per: Macros
    var g: Double
    var t: Double
    init(id: String, data d: [String: Any]) {
        self.id = id
        date = d["date"] as? String ?? ""
        meal = d["meal"] as? String ?? "snack"
        foodId = d["foodId"] as? String ?? ""
        name = d["name"] as? String ?? "?"
        brand = d["brand"] as? String ?? ""
        unit = d["unit"] as? String ?? "g"
        per = Macros(d["per"] as? [String: Any])
        g = dbl(d["g"]) ?? 0
        t = dbl(d["t"]) ?? 0
    }
    var total: Macros { per.scaled(g / 100) }
}

struct Weight: Identifiable, Equatable {
    let id: String   // Datum
    var kg: Double
    init(id: String, data d: [String: Any]) { self.id = id; kg = dbl(d["kg"]) ?? 0 }
}

struct Job: Identifiable, Equatable {
    let id: String
    var type: String
    var text: String
    var status: String
    var result: String?
    var error: String?
    var meal: String?
    var date: String?
    var createdAt: Double
    init(id: String, data d: [String: Any]) {
        self.id = id
        type = d["type"] as? String ?? ""
        text = d["text"] as? String ?? ""
        status = d["status"] as? String ?? "queued"
        result = d["result"] as? String
        error = d["error"] as? String
        meal = d["meal"] as? String
        date = d["date"] as? String
        createdAt = dbl(d["createdAt"]) ?? 0
    }
}

struct HelperInfo: Equatable {
    var lastSeen: Double
    var host: String
    var features: [String]
    init(_ d: [String: Any]) {
        lastSeen = dbl(d["lastSeen"]) ?? 0
        host = d["host"] as? String ?? ""
        features = d["features"] as? [String] ?? []
    }
    var online: Bool { Date().timeIntervalSince1970 * 1000 - lastSeen < 3 * 60_000 }
    var canImage: Bool { features.contains("nutrition-image") }
}

/// Aufgabe der Task-App (nur, was der Trainings-Timer braucht)
struct TaskLite: Identifiable, Equatable {
    let id: String
    var title: String
    var status: String
    var gym: Bool
    var projectId: String?
    init(id: String, data d: [String: Any]) {
        self.id = id
        title = d["title"] as? String ?? ""
        status = d["status"] as? String ?? "todo"
        gym = d["gym"] as? Bool ?? false
        projectId = d["projectId"] as? String
    }
}

struct Entry: Identifiable, Equatable {
    let id: String
    var taskId: String?
    var projectId: String?
    var start: Double
    var end: Double?
    init(id: String, data d: [String: Any]) {
        self.id = id
        taskId = d["taskId"] as? String
        projectId = d["projectId"] as? String
        start = dbl(d["start"]) ?? 0
        end = dbl(d["end"])
    }
    func ms(now: Double = Clock.now()) -> Double { (end ?? now) - start }
}

struct ProjectLite: Identifiable, Equatable {
    let id: String
    var name: String
    var archived: Bool
    var createdAt: Double
    init(id: String, data d: [String: Any]) {
        self.id = id
        name = d["name"] as? String ?? ""
        archived = d["archived"] as? Bool ?? false
        createdAt = dbl(d["createdAt"]) ?? 0
    }
}

/// gym_meta/settings
struct GymSettings: Equatable {
    /// nil = nie gewählt (dann automatisch Projekt „Health“), .some(nil) = bewusst „Kein Projekt“
    var projectId: String??
    var nut: Macros
    init(_ d: [String: Any]?) {
        if let d, d.keys.contains("projectId") { projectId = .some(d["projectId"] as? String) } else { projectId = nil }
        let n = d?["nut"] as? [String: Any]
        nut = Macros(kcal: dbl(n?["kcal"]) ?? 2600, p: dbl(n?["p"]) ?? 180, c: dbl(n?["c"]) ?? 280, f: dbl(n?["f"]) ?? 80)
    }
}
