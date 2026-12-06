// OpenFoodFacts.swift – Markenprodukte suchen und Barcodes nachschlagen (wie offSearch/lookup in nutrition.js)
//
// Zwei Wege: neue Suche (search.openfoodfacts.org), sonst die alte (cgi/search.pl), dann ein zweiter Versuch.
// Ergebnisse merkt sich die App 7 Tage (gleiche Suche = sofort da, auch wenn OFF gerade hängt).
// Native Apps haben kein CORS-Problem – das macht es hier zuverlässiger als in der PWA.

import Foundation

enum OFF {
    static let fields = "code,product_name,product_name_de,product_name_en,generic_name,brands,nutriments,serving_quantity"

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func fetchJSON(_ url: URL, timeout: Double = 9) async throws -> [String: Any] {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.setValue("Pulse-iOS/1.0 (privat)", forHTTPHeaderField: "User-Agent")
        let (data, resp): (Data, URLResponse)
        do { (data, resp) = try await URLSession.shared.data(for: req) }
        catch { throw Failure(message: (error as? URLError)?.code == .timedOut ? "Server antwortet nicht" : "keine Antwort vom Server") }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
        if code == 429 { throw Failure(message: "zu viele Anfragen, kurz warten") }
        if code >= 500 { throw Failure(message: "Server überlastet (\(code))") }
        if code >= 400 { throw Failure(message: "HTTP \(code)") }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    /// Text aus OFF-Feld (kann Text, Liste oder {de, en} sein)
    private static func txt(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let a = v as? [Any] { return txt(a.first) }
        if let d = v as? [String: Any] { return txt(d["de"] ?? d["en"] ?? d.values.first) }
        return ""
    }

    /// OFF-Produkt → Food (nil, wenn Nährwerte oder Name fehlen)
    static func food(_ p: [String: Any], code fallback: String? = nil) -> Food? {
        let n = p["nutriments"] as? [String: Any] ?? [:]
        let code = str(p["code"]) ?? fallback ?? ""
        let kcal = dbl(n["energy-kcal_100g"]) ?? dbl(n["energy_100g"]).map { $0 / 4.184 }
        guard let kcal, !code.isEmpty else { return nil }
        let name = [txt(p["product_name_de"]), txt(p["product_name"]), txt(p["product_name_en"]), txt(p["generic_name"])].first { !$0.isEmpty } ?? ""
        guard !name.isEmpty else { return nil }
        let brand: String = (p["brands"] as? [String])?.first ?? String(txt(p["brands"]).split(separator: ",").first ?? "")
        return Food(id: "off-" + code, name: name.trimmingCharacters(in: .whitespaces), brand: brand.trimmingCharacters(in: .whitespaces), code: code,
                    kcal: kcal, p: dbl(n["proteins_100g"]) ?? 0, c: dbl(n["carbohydrates_100g"]) ?? 0, f: dbl(n["fat_100g"]) ?? 0,
                    serving: dbl(p["serving_quantity"]), src: "off")
    }

    private static func searchURL(_ q: String, source: Int) -> URL? {
        let e = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q
        return source == 0
            ? URL(string: "https://search.openfoodfacts.org/search?q=\(e)&page_size=30&langs=de,en&fields=\(fields)")
            : URL(string: "https://world.openfoodfacts.org/cgi/search.pl?search_terms=\(e)&search_simple=1&action=process&json=1&page_size=30&fields=\(fields)")
    }

    /// Suche mit Fallback. status() meldet Zwischenschritte.
    static func search(_ q: String, status: @escaping (String) -> Void) async throws -> [Food] {
        var lastErr: Error? = nil
        let tries: [(Int, Double)] = [(0, 0), (1, 0), (1, 1.5)]
        for (i, (src, wait)) in tries.enumerated() {
            if wait > 0 { status("Zweiter Versuch …"); try? await Task.sleep(for: .seconds(wait)) }
            do {
                guard let url = searchURL(q, source: src) else { continue }
                let data = try await fetchJSON(url)
                let list = (data["hits"] as? [[String: Any]]) ?? (data["products"] as? [[String: Any]]) ?? []
                let foods = list.compactMap { food($0) }
                if !foods.isEmpty || src == 1 { return foods }
            } catch {
                lastErr = error
                if i == 0 { status("Versuche zweiten Server …") }
            }
        }
        throw lastErr ?? Failure(message: "keine Antwort")
    }

    /// Barcode nachschlagen. nil = Produkt unbekannt.
    static func lookup(_ code: String) async throws -> Food? {
        guard let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json?fields=\(fields)") else { return nil }
        let data: [String: Any]
        do { data = try await fetchJSON(url) } catch {
            try? await Task.sleep(for: .seconds(1.2))
            data = try await fetchJSON(url)
        }
        guard dbl(data["status"]) == 1, let p = data["product"] as? [String: Any] else { return nil }
        return food(p, code: code)
    }
}

/// Such-Cache (7 Tage, max. 40 Suchen) in UserDefaults
enum OFFCache {
    private static let key = "nut-search-cache"
    private static func read() -> [String: [String: Any]] { UserDefaults.standard.dictionary(forKey: key) as? [String: [String: Any]] ?? [:] }

    static func get(_ q: String) -> (foods: [Food], fresh: Bool)? {
        guard let e = read()[q.lowercased()], let t = dbl(e["t"]), let list = e["foods"] as? [[String: Any]] else { return nil }
        let foods = list.compactMap { d -> Food? in
            guard let id = d["id"] as? String else { return nil }
            return Food(id: id, data: d)
        }
        return (foods, Clock.now() - t < 7 * 864e5)
    }
    static func put(_ q: String, _ foods: [Food]) {
        var c = read()
        c[q.lowercased()] = ["t": Clock.now(), "foods": foods.map { f -> [String: Any] in var d = f.dict; d["id"] = f.id; return d.filter { !($0.value is NSNull) } }]
        let keys = c.keys.sorted { (dbl(c[$0]?["t"]) ?? 0) > (dbl(c[$1]?["t"]) ?? 0) }
        keys.dropFirst(40).forEach { c.removeValue(forKey: $0) }
        UserDefaults.standard.set(c, forKey: key)
    }
}
