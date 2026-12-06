// Nutrition.swift – Ernährung: Tageslog, Ziele, Gewicht, Claude-Aufträge (die Logik aus gym/nutrition.js)

import Foundation

struct Meal: Identifiable, Hashable { let id: String; let name: String; let icon: String }
let meals: [Meal] = [Meal(id: "breakfast", name: "Frühstück", icon: "🌅"), Meal(id: "lunch", name: "Mittagessen", icon: "☀️"),
                     Meal(id: "dinner", name: "Abendessen", icon: "🌙"), Meal(id: "snack", name: "Snacks", icon: "🍎")]
func mealName(_ id: String) -> String { meals.first { $0.id == id }?.name ?? "Snacks" }
func defaultMeal() -> String {
    let h = Day.cal.component(.hour, from: Date())
    return h < 11 ? "breakfast" : h < 15 ? "lunch" : h < 17 ? "snack" : h < 22 ? "dinner" : "snack"
}

/// Ein Vorschlag von Claude (Mengen + Nährwerte für genau diese Menge)
struct AiItem: Identifiable, Hashable {
    let id = UUID()
    var name: String
    var g: Double
    var kcal: Double, p: Double, c: Double, f: Double
    func scaled(_ grams: Double) -> Macros { let k = g > 0 ? grams / g : 1; return Macros(kcal: kcal * k, p: p * k, c: c * k, f: f * k) }
}

extension PulseStore {
    var goals: Macros { settings.nut }
    func saveGoal(_ key: String, _ v: Double) {
        var n = goals.dict
        n[key] = v
        put("gym_meta", "settings", ["nut": n])
    }

    func logOf(_ date: String) -> [LogEntry] { logByDate[date] ?? [] }
    func sum(_ list: [LogEntry]) -> Macros { list.reduce(Macros()) { $0 + $1.total } }
    var recentFoods: [Food] { foods.values.filter { $0.lastUsed != nil }.sorted { ($0.lastUsed ?? 0) > ($1.lastUsed ?? 0) } }

    func latestWeight(onOrBefore date: String) -> Weight? { weights.last { $0.id <= date } }

    /// Lebensmittel eintragen (merkt es sich auch in nut_foods für „Zuletzt“)
    func logFood(_ food: Food, g: Double, meal: String, date: String) {
        let old = foods[food.id]
        var f = food.dict
        f["lastUsed"] = Clock.now()
        f["uses"] = (old?.uses ?? 0) + 1
        if old == nil { create("nut_foods", food.id, f) } else { put("nut_foods", food.id, f) }
        let id = newId()
        flash(id)
        create("nut_log", id, ["date": date, "meal": meal, "foodId": food.id, "name": food.name, "brand": food.brand, "unit": food.unit,
                               "per": food.per.dict, "g": g, "t": Clock.now()])
    }
    func updateLog(_ e: LogEntry, g: Double, meal: String) { put("nut_log", e.id, ["g": g, "meal": meal]) }
    func deleteLog(_ e: LogEntry) { remove("nut_log", e.id); showToast("Gelöscht") }

    func saveOwnFood(name: String, brand: String, code: String, kcal: Double, p: Double, c: Double, f: Double, serving: Double?) -> Food {
        let id = newId()
        let food = Food(id: id, name: name, brand: brand, code: code, kcal: kcal, p: p, c: c, f: f, serving: serving, src: "own")
        create("nut_foods", id, food.dict)
        return food
    }

    func saveWeight(_ date: String, _ kg: Double) {
        if weights.contains(where: { $0.id == date }) { put("nut_weight", date, ["kg": kg]) } else { create("nut_weight", date, ["kg": kg]) }
        showToast("Gewicht gespeichert")
    }

    // MARK: Claude (über den Mac-Helfer der Task-App = dein Abo)

    func sendAi(text: String, imageDataURL: String?, meal: String, date: String) {
        create("jobs", nil, ["type": "nutrition", "prompt": Self.aiPrompt(text, hasImage: imageDataURL != nil), "image": imageDataURL ?? NSNull(),
                             "text": text, "status": "queued", "result": NSNull(), "error": NSNull(), "applied": false, "meal": meal, "date": date])
        showToast("An Claude geschickt ✨")
    }
    func deleteJob(_ id: String) { remove("jobs", id) }
    func jobsFor(_ date: String) -> [Job] { jobs.filter { $0.date == date || $0.status != "done" } }

    static func aiPrompt(_ text: String, hasImage: Bool) -> String {
        [
            "Du bist ein Ernährungs-Assistent in einer Kalorien-Tracking-App. Schätze die Nährwerte so genau wie möglich.",
            hasImage ? "Sieh dir zuerst das Foto an (mit dem Read-Tool): {{IMAGE}}" : "",
            text.isEmpty ? "" : "Beschreibung vom Nutzer: \"\"\"\(text)\"\"\"",
            "",
            "Regeln:",
            "- Teile die Mahlzeit in einzelne Lebensmittel auf.",
            "- \"g\" = geschätzte Menge in Gramm (Getränke in ml). Nutze Angaben aus der Beschreibung, wenn vorhanden.",
            "- \"kcal\", \"p\" (Eiweiß), \"c\" (Kohlenhydrate), \"f\" (Fett) gelten für genau diese Menge, nicht pro 100 g.",
            "- Ist eine Nährwerttabelle oder Verpackung zu sehen: Werte von dort übernehmen. Menge = Portions- oder Packungsangabe, sonst 100.",
            "- Namen auf Deutsch, kurz (z. B. \"Reis, gekocht\").",
            "",
            "Antworte NUR mit JSON, ohne Text davor oder danach, genau in diesem Format:",
            "{\"items\":[{\"name\":\"Hähnchenbrust, gebraten\",\"g\":200,\"kcal\":330,\"p\":62,\"c\":0,\"f\":7}],\"note\":\"kurzer Hinweis, was unsicher ist\"}",
        ].joined(separator: "\n")
    }

    static func parseAi(_ result: String?) -> (items: [AiItem], note: String)? {
        guard let s = result, let a = s.firstIndex(of: "{"), let b = s.lastIndex(of: "}"), a < b,
              let data = String(s[a...b]).data(using: .utf8),
              let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let items = (j["items"] as? [[String: Any]] ?? []).map { x in
            AiItem(name: (x["name"] as? String) ?? "Unbekannt", g: dbl(x["g"]) ?? 0, kcal: dbl(x["kcal"]) ?? 0,
                   p: dbl(x["p"]) ?? 0, c: dbl(x["c"]) ?? 0, f: dbl(x["f"]) ?? 0)
        }.filter { $0.kcal != 0 || $0.g != 0 }
        return (items, (j["note"] as? String) ?? "")
    }

    /// Geprüfte Claude-Vorschläge eintragen. items = (Vorschlag, Gramm jetzt)
    func saveReview(jobId: String, items: [(AiItem, Double)], meal: String, date: String) {
        var n = 0
        for (x, gNow) in items where gNow > 0 {
            let g = x.g > 0 ? x.g : 100, k = 100 / g
            let slug = x.name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
                .map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
            let id = "ai-" + String(slug.prefix(40))
            logFood(Food(id: id, name: x.name, kcal: x.kcal * k, p: x.p * k, c: x.c * k, f: x.f * k, serving: gNow.rounded(), src: "ai"),
                    g: gNow, meal: meal, date: date)
            n += 1
        }
        remove("jobs", jobId)
        showToast("\(n) \(n == 1 ? "Eintrag" : "Einträge") gespeichert")
    }
}
