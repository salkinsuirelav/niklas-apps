// FoodSheets.swift – die Blätter der Ernährung: Suchen, Menge, Eigenes, Scannen, Claude, Gewicht, Prüfen
// (addSheet, amountSheet, ownSheet, scanSheet, aiSheet, weightSheet, reviewSheet aus gym/nutrition.js)
//
// Alle Blätter laufen in EINEM Sheet (FoodSheetHost). Wechselt route, tauscht der Inhalt – wie sheet() in der PWA.

import SwiftUI
import PhotosUI
import UIKit
import Charts

struct FoodSheetHost: View {
    @Binding var route: FoodRoute?
    let date: String

    var body: some View {
        Group {
            switch route {
            case .add(let meal): AddFoodSheet(meal: meal, route: $route)
            case .amount(let food, let meal, let entry): AmountSheet(food: food, meal: meal, entry: entry, date: date, route: $route)
            case .own(let meal, let name, let code): OwnFoodSheet(meal: meal, name: name, code: code, route: $route)
            case .scan(let meal): ScanSheet(meal: meal, route: $route)
            case .ai(let meal, let text): AiSheet(meal: meal, text: text, date: date, route: $route)
            case .weight: WeightSheet(date: date)
            case .review(let id): ReviewSheet(jobId: id, date: date, route: $route)
            case nil: EmptyView()
            }
        }
        .id(routeKey)
        .transition(.opacity)
        .animation(.snappy, value: routeKey)
    }
    private var routeKey: String {
        switch route {
        case .add: return "add"; case .amount: return "amount"; case .own: return "own"; case .scan: return "scan"
        case .ai: return "ai"; case .weight: return "weight"; case .review(let id): return "review-" + id; case nil: return ""
        }
    }
}

private func foodInfo(_ f: Food) -> String {
    (f.brand.isEmpty ? "" : f.brand + " · ") + "\(Num.r0(f.kcal)) kcal · \(Num.r0(f.p)) g P / 100 \(f.unit)"
}

private struct FoodRow: View {
    let food: Food
    let action: () -> Void
    var body: some View {
        RowButton(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(food.name).bold().multilineTextAlignment(.leading)
                Text(foodInfo(food)).font(.system(size: 14)).foregroundStyle(Theme.muted)
            }
            Spacer()
            if food.src == "ai" { Text("✨") }
        }
    }
}

// MARK: - Suchen (eigene, Grundnahrungsmittel, Open Food Facts)

struct AddFoodSheet: View {
    @Environment(PulseStore.self) private var store
    let meal: String
    @Binding var route: FoodRoute?
    @State private var q = ""
    @State private var offState: OffState = .idle
    @State private var offQuery = ""

    enum OffState: Equatable { case idle, loading(String), results([Food], note: String?), failed(String), empty }

    var body: some View {
        let ql = q.trimmingCharacters(in: .whitespaces)
        SheetBody {
            SheetHead(title: mealName(meal))
            HStack(spacing: 8) {
                Button { route = .scan(meal: meal) } label: { Label("Scannen", systemImage: "barcode.viewfinder") }
                Button { route = .ai(meal: meal, text: "") } label: { Text("✨ Claude") }
                Button { route = .own(meal: meal, name: "", code: "") } label: { Label("Eigenes", systemImage: "plus") }
            }
            .buttonStyle(.pill).lineLimit(1)
            GlassField(placeholder: "Lebensmittel suchen…", text: $q)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { if ql.count > 1 { search(ql) } }
                .onChange(of: q) { offState = .idle }
            VStack(spacing: 0) {
                if ql.isEmpty {
                    let rec = Array(store.recentFoods.prefix(20))
                    if rec.isEmpty {
                        Text("Noch nichts gegessen. Such oben (z. B. „Toast“, „Reis“, „Kimbap“), scanne einen Barcode oder lass Claude schätzen.")
                            .font(.system(size: 14)).foregroundStyle(Theme.muted)
                    } else {
                        SectionLabel("Zuletzt")
                        ForEach(rec) { f in FoodRow(food: f) { route = .amount(food: f, meal: meal, entry: nil) } }
                    }
                } else {
                    let mine = store.foods.values.filter { Search.matches(ql, $0.name, $0.brand) }
                        .sorted { ($0.lastUsed ?? 0) > ($1.lastUsed ?? 0) }.prefix(30)
                    let have = Set(mine.map(\.id))
                    let basic = FoodsBasic.all.filter { !have.contains($0.id) && Search.matches(ql, $0.name, $0.alias) }.prefix(15)
                    if !mine.isEmpty {
                        SectionLabel("Deine Lebensmittel")
                        ForEach(Array(mine)) { f in FoodRow(food: f) { route = .amount(food: f, meal: meal, entry: nil) } }
                    }
                    if !basic.isEmpty {
                        SectionLabel("Grundnahrungsmittel")
                        ForEach(Array(basic)) { f in FoodRow(food: f) { route = .amount(food: store.foods[f.id] ?? f, meal: meal, entry: nil) } }
                    }
                    if ql.count > 1 { offSection(ql) }
                }
            }
        }
        .presentationDetents([.large])
    }

    @ViewBuilder private func offSection(_ ql: String) -> some View {
        switch offState {
        case .idle:
            RowButton(action: { search(ql) }) {
                Text("🔎 „\(ql)“ in Open Food Facts suchen (Markenprodukte)").foregroundStyle(Theme.accent)
            }
        case .loading(let t):
            Text(t).font(.system(size: 14)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity).padding(.vertical, 14)
        case .results(let foods, let note):
            if let note { Text(note).font(.system(size: 14)).foregroundStyle(Theme.muted).padding(.top, 8) }
            SectionLabel("Open Food Facts")
            ForEach(foods) { f in FoodRow(food: f) { route = .amount(food: store.foods[f.id] ?? f, meal: meal, entry: nil) } }
        case .empty:
            Text("Nichts gefunden. Probier es kürzer oder mit Marke – oder:").font(.system(size: 14)).foregroundStyle(Theme.muted).padding(.top, 8)
            fallback(ql)
        case .failed(let msg):
            Text("Open Food Facts antwortet gerade nicht (\(msg)). Das liegt an deren Server, nicht an dir. Grundnahrungsmittel oben gehen trotzdem.")
                .font(.system(size: 14)).foregroundStyle(Theme.muted).padding(.top, 8)
            fallback(ql)
        }
    }

    private func fallback(_ ql: String) -> some View {
        HStack(spacing: 8) {
            Button("↻ Nochmal") { search(ql, force: true) }
            Button("✨ Claude fragen") { route = .ai(meal: meal, text: ql) }
            Button { route = .own(meal: meal, name: ql, code: "") } label: { Label("Selbst anlegen", systemImage: "plus") }
        }
        .buttonStyle(.pill).lineLimit(1).minimumScaleFactor(0.8).padding(.top, 6)
    }

    private func search(_ q: String, force: Bool = false) {
        let cached = OFFCache.get(q)
        if !force, let cached, cached.fresh, !cached.foods.isEmpty { offState = .results(cached.foods, note: nil); return }
        offQuery = q
        offState = .loading("Suche in Open Food Facts …")
        Task {
            do {
                let foods = try await OFF.search(q) { t in if offQuery == q { offState = .loading(t) } }
                guard offQuery == q else { return }
                if !foods.isEmpty { OFFCache.put(q, foods) }
                offState = foods.isEmpty ? .empty : .results(foods, note: nil)
            } catch {
                guard offQuery == q else { return }
                if let cached, !cached.foods.isEmpty {
                    offState = .results(cached.foods, note: "Open Food Facts antwortet gerade nicht, das sind deine gespeicherten Ergebnisse.")
                } else {
                    offState = .failed(error.localizedDescription)
                }
            }
        }
    }
}

// MARK: - Menge wählen

struct AmountSheet: View {
    @Environment(PulseStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let food: Food
    let meal: String
    let entry: LogEntry?
    let date: String
    @Binding var route: FoodRoute?
    @State private var g = ""
    @State private var mealSel = "snack"
    @FocusState private var focused: Bool

    var body: some View {
        let per = entry?.per ?? food.per
        let grams = Num.parse(g) ?? 0
        let t = per.scaled(grams / 100)
        let chips = chipValues()
        SheetBody {
            SheetHead(title: food.name)
            Text((food.brand.isEmpty ? "" : food.brand + " · ") + "pro 100 \(food.unit): \(Num.r0(per.kcal)) kcal · P \(Num.r1(per.p)) · KH \(Num.r1(per.c)) · F \(Num.r1(per.f))")
                .font(.system(size: 14)).foregroundStyle(Theme.muted)
            HStack(spacing: 8) {
                UnitField(placeholder: "100", text: $g, unit: food.unit).focused($focused)
                MealPicker(selection: $mealSel)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(chips, id: \.self) { c in
                        Button(c == Int((food.serving ?? 0).rounded()) ? "1 Portion (\(c) \(food.unit))" : "\(c) \(food.unit)") { g = "\(c)" }
                            .font(.system(size: 14, weight: .medium))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(Theme.glassCard, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.glassLine))
                            .buttonStyle(PressScale())
                    }
                }
            }
            (Text("\(Num.r0(t.kcal)) kcal").bold() + Text(" · P \(Num.r1(t.p)) g · KH \(Num.r1(t.c)) g · F \(Num.r1(t.f)) g"))
                .font(.system(size: 15))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentTransition(.numericText())
                .animation(.snappy, value: grams)
            Button(entry == nil ? "Eintragen" : "Speichern") { save() }
                .buttonStyle(.pill(primary: true, wide: true))
            if let entry {
                Button("Löschen") { store.deleteLog(entry); dismiss() }
                    .buttonStyle(.pill(wide: true, danger: true))
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            g = Num.r1(entry?.g ?? food.serving ?? 100)
            mealSel = entry?.meal ?? meal
            if entry == nil { focused = true }
        }
    }

    /// Schnellwahl: Portion, 50, 100, 150, 200, 250 (ohne doppelte, max. 5)
    private func chipValues() -> [Int] {
        var out: [Int] = []
        var all: [Double] = [50, 100, 150, 200, 250]
        if let s = food.serving { all.insert(s, at: 0) }
        for v in all { let i = Int(v.rounded()); if i > 0 && !out.contains(i) { out.append(i) } }
        return Array(out.prefix(5))
    }

    private func save() {
        guard let grams = Num.parse(g), grams > 0 else { store.showToast("Menge eintragen"); return }
        if let entry { store.updateLog(entry, g: grams, meal: mealSel) }
        else { store.logFood(food, g: grams, meal: mealSel, date: date); store.showToast("\(food.name) eingetragen") }
        dismiss()
    }
}

struct MealPicker: View {
    @Binding var selection: String
    var body: some View {
        Picker("Mahlzeit", selection: $selection) {
            ForEach(meals) { m in Text(m.name).tag(m.id) }
        }
        .pickerStyle(.menu)
        .tint(Theme.text)
        .padding(.horizontal, 4).padding(.vertical, 4)
        .background(Theme.glassCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.glassLine))
    }
}

// MARK: - Eigenes Lebensmittel

struct OwnFoodSheet: View {
    @Environment(PulseStore.self) private var store
    let meal: String
    let name: String
    let code: String
    @Binding var route: FoodRoute?
    @State private var n = ""
    @State private var brand = ""
    @State private var kcal = ""
    @State private var p = ""
    @State private var c = ""
    @State private var f = ""
    @State private var serving = ""

    var body: some View {
        SheetBody {
            SheetHead(title: "Eigenes Lebensmittel")
            if !code.isEmpty {
                Text("Barcode \(code) ist in Open Food Facts nicht drin. Trag die Werte von der Packung ein (pro 100 g) – oder fotografier die Nährwerttabelle für Claude.")
                    .font(.system(size: 14)).foregroundStyle(Theme.muted)
                Button("✨ Nährwerttabelle mit Claude auslesen") { route = .ai(meal: meal, text: "") }.buttonStyle(.pill(wide: true))
            }
            GlassField(placeholder: "Name, z. B. Skyr Natur", text: $n)
            GlassField(placeholder: "Marke (optional)", text: $brand)
            SectionLabel("Pro 100 g")
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    UnitField(placeholder: "Kalorien", text: $kcal, unit: "kcal")
                    UnitField(placeholder: "Protein", text: $p, unit: "g")
                }
                GridRow {
                    UnitField(placeholder: "Kohlenh.", text: $c, unit: "g")
                    UnitField(placeholder: "Fett", text: $f, unit: "g")
                }
            }
            UnitField(placeholder: "Portion (optional)", text: $serving, unit: "g")
            Button("Weiter") { save() }.buttonStyle(.pill(primary: true, wide: true))
        }
        .presentationDetents([.large])
        .onAppear { n = name }
    }

    private func save() {
        let nm = n.trimmingCharacters(in: .whitespaces)
        guard !nm.isEmpty else { store.showToast("Name eintragen"); return }
        guard let k = Num.parse(kcal) else { store.showToast("Kalorien pro 100 g eintragen"); return }
        let food = store.saveOwnFood(name: nm, brand: brand.trimmingCharacters(in: .whitespaces), code: code, kcal: k,
                                     p: Num.parse(p) ?? 0, c: Num.parse(c) ?? 0, f: Num.parse(f) ?? 0, serving: Num.parse(serving))
        route = .amount(food: food, meal: meal, entry: nil)
    }
}

// MARK: - Barcode scannen

struct ScanSheet: View {
    @Environment(PulseStore.self) private var store
    let meal: String
    @Binding var route: FoodRoute?
    @State private var status = "Barcode in den Rahmen halten"
    @State private var code = ""
    @State private var busy = false

    var body: some View {
        SheetBody {
            SheetHead(title: "Barcode scannen")
            ZStack {
                if !busy {
                    BarcodeScanner(onCode: lookup, onError: { status = $0 })
                }
                RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.accent, lineWidth: 3)
                    .frame(width: 240, height: 120)
            }
            .frame(height: 280)
            .frame(maxWidth: .infinity)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            Text(status).font(.system(size: 14)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity)
            HStack(spacing: 8) {
                GlassField(placeholder: "Oder Nummer eintippen", text: $code).keyboardType(.numberPad)
                Button("Suchen") { lookup(code) }.buttonStyle(.pill)
            }
        }
        .presentationDetents([.large])
    }

    private func lookup(_ raw: String) {
        let c = raw.filter(\.isNumber)
        guard !c.isEmpty, !busy else { return }
        busy = true
        if let local = store.foods.values.first(where: { $0.code == c }) {
            route = .amount(food: local, meal: meal, entry: nil); return
        }
        status = "Suche \(c) …"
        Task {
            do {
                if let food = try await OFF.lookup(c) { route = .amount(food: food, meal: meal, entry: nil) }
                else { route = .own(meal: meal, name: "", code: c) }
            } catch {
                store.showToast("Open Food Facts nicht erreichbar")
                route = .own(meal: meal, name: "", code: c)
            }
        }
    }
}

// MARK: - Claude (Foto/Text → Nährwerte)

struct AiSheet: View {
    @Environment(PulseStore.self) private var store
    let meal: String
    let text: String
    let date: String
    @Binding var route: FoodRoute?
    @State private var t = ""
    @State private var mealSel = "snack"
    @State private var photo: PhotosPickerItem? = nil
    @State private var image: UIImage? = nil
    @State private var showCamera = false

    var body: some View {
        let h = store.helper
        let on = h?.online ?? false
        SheetBody {
            SheetHead(title: "✨ Claude schätzen lassen")
            Text((on ? "🟢 Mac-Helfer online" : "⚪️ Mac-Helfer gerade offline: der Auftrag wartet, bis dein Mac wach ist.")
                 + (on && !(h?.canImage ?? false) ? " · Für Fotos den Helfer einmal updaten (Mehr → Ernährung)." : ""))
                .font(.system(size: 14)).foregroundStyle(Theme.muted)
            TextField("z. B. 200 g Hähnchen, eine Schüssel Reis, Kimchi – oder leer lassen und nur ein Foto schicken", text: $t, axis: .vertical)
                .lineLimit(3...6)
                .padding(12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.glassLine))
            HStack(spacing: 8) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { showCamera = true } label: { Label("Foto", systemImage: "camera") }
                }
                PhotosPicker(selection: $photo, matching: .images) { Label(image == nil ? "Auswählen" : "Anderes Foto", systemImage: "photo") }
            }
            .buttonStyle(.pill(wide: true))
            if let image {
                Image(uiImage: image).resizable().scaledToFill().frame(height: 160).frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            MealPicker(selection: $mealSel)
            Button("An Claude schicken") { send() }.buttonStyle(.pill(primary: true, wide: true))
            Text("Geht über deinen Mac-Helfer und dein Claude-Abo, keine Extrakosten. Dauert meist 20–60 Sekunden, du kannst die App solange normal nutzen.")
                .font(.system(size: 13)).foregroundStyle(Theme.muted)
        }
        .presentationDetents([.large])
        .onAppear { t = text; mealSel = meal }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) { image = img }
                else { store.showToast("Foto konnte nicht gelesen werden") }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { img in image = img }.ignoresSafeArea()
        }
    }

    private func send() {
        let text = t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || image != nil else { store.showToast("Text oder Foto hinzufügen"); return }
        if image != nil, let h = store.helper, h.online, !h.canImage { store.showToast("Mac-Helfer erst updaten (Mehr → Ernährung)"); return }
        store.sendAi(text: text, imageDataURL: image.flatMap(compress), meal: mealSel, date: date)
        route = nil
    }

    /// Wie compress() in der PWA: max. 1280 px, JPEG 0.72 – bei > 700 KB kleiner. Ergebnis als data:-URL.
    private func compress(_ img: UIImage) -> String? {
        func enc(_ maxSide: CGFloat, _ q: CGFloat) -> String? {
            let s = min(1, maxSide / max(img.size.width, img.size.height))
            let size = CGSize(width: (img.size.width * s).rounded(), height: (img.size.height * s).rounded())
            let format = UIGraphicsImageRendererFormat(); format.scale = 1
            let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
            return small.jpegData(compressionQuality: q).map { "data:image/jpeg;base64," + $0.base64EncodedString() }
        }
        guard let d = enc(1280, 0.72) else { return nil }
        return d.count > 700_000 ? enc(960, 0.6) : d
    }
}

/// Kamera (UIImagePickerController) für Claude-Fotos
struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

// MARK: - Claude-Ergebnis prüfen

struct ReviewSheet: View {
    @Environment(PulseStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let jobId: String
    let date: String
    @Binding var route: FoodRoute?
    @State private var rows: [ReviewRow] = []
    @State private var mealSel = "snack"
    @State private var note = ""
    @State private var raw = ""
    @State private var loaded = false

    struct ReviewRow: Identifiable { let id = UUID(); var item: AiItem; var on = true; var name: String; var g: String }

    var body: some View {
        SheetBody {
            if loaded && rows.isEmpty {
                SheetHead(title: "Claude")
                Text("Daraus konnte ich keine Nährwerte lesen:")
                Text(String(raw.prefix(600))).font(.system(size: 14)).foregroundStyle(Theme.muted)
                Button("Verwerfen") { store.deleteJob(jobId); dismiss() }.buttonStyle(.pill(wide: true))
            } else {
                SheetHead(title: "✨ Prüfen & eintragen")
                if !note.isEmpty { Text(note).font(.system(size: 14)).foregroundStyle(Theme.muted) }
                ForEach($rows) { $r in
                    let grams = Num.parse(r.g) ?? 0
                    let t = r.item.scaled(grams)
                    HStack(spacing: 10) {
                        Button { r.on.toggle() } label: {
                            Image(systemName: r.on ? "checkmark.circle.fill" : "circle").font(.system(size: 22))
                                .foregroundStyle(r.on ? Theme.accent : Theme.faint)
                        }
                        .buttonStyle(.plain)
                        VStack(alignment: .leading, spacing: 2) {
                            TextField("Name", text: $r.name).font(.system(size: 15, weight: .semibold))
                            Text("\(Num.r0(t.kcal)) kcal · P \(Num.r0(t.p)) · KH \(Num.r0(t.c)) · F \(Num.r0(t.f))")
                                .font(.system(size: 13)).foregroundStyle(Theme.muted)
                        }
                        UnitField(placeholder: "100", text: $r.g, unit: "g").frame(width: 100)
                    }
                    .padding(10)
                    .background(Theme.glassCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .opacity(r.on ? 1 : 0.5)
                }
                let sum = rows.filter(\.on).map { $0.item.scaled(Num.parse($0.g) ?? 0) }.reduce(Macros(), +)
                (Text("Zusammen: ") + Text("\(Num.r0(sum.kcal)) kcal").bold() + Text(" · \(Num.r0(sum.p)) g Protein"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                MealPicker(selection: $mealSel)
                Button("Eintragen") {
                    let items = rows.filter(\.on).map { r -> (AiItem, Double) in
                        var it = r.item
                        it.name = r.name.trimmingCharacters(in: .whitespaces).isEmpty ? it.name : r.name
                        return (it, Num.parse(r.g) ?? 0)
                    }
                    store.saveReview(jobId: jobId, items: items, meal: mealSel, date: store.jobs.first { $0.id == jobId }?.date ?? date)
                    dismiss()
                }
                .buttonStyle(.pill(primary: true, wide: true))
                Button("Verwerfen") { store.deleteJob(jobId); dismiss() }.buttonStyle(.pill(wide: true))
            }
        }
        .presentationDetents([.large])
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded, let job = store.jobs.first(where: { $0.id == jobId }) else { return }
        raw = job.result ?? ""
        if let parsed = PulseStore.parseAi(job.result) {
            rows = parsed.items.map { ReviewRow(item: $0, name: $0.name, g: Num.r0($0.g > 0 ? $0.g : 100)) }
            note = parsed.note
        }
        mealSel = job.meal ?? defaultMeal()
        loaded = true
    }
}

// MARK: - Körpergewicht

struct WeightSheet: View {
    @Environment(PulseStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let date: String
    @State private var kg = ""
    @FocusState private var focused: Bool

    var body: some View {
        let ws = store.weights
        let cur = ws.first { $0.id == date }
        let last7 = ws.filter { $0.id > Day.add(date, -7) && $0.id <= date }
        let prev = ws.filter { $0.id > Day.add(date, -14) && $0.id <= Day.add(date, -7) }
        let avg = last7.isEmpty ? nil : last7.reduce(0) { $0 + $1.kg } / Double(last7.count)
        let avgPrev = prev.isEmpty ? nil : prev.reduce(0) { $0 + $1.kg } / Double(prev.count)
        SheetBody {
            SheetHead(title: "Gewicht · \(Day.label(date))")
            HStack(spacing: 8) {
                UnitField(placeholder: cur.map { Num.r1($0.kg) } ?? "z. B. 92,0", text: $kg, unit: "kg").focused($focused)
                Button("Speichern") {
                    guard let v = Num.parse(kg), v >= 20, v <= 400 else { store.showToast("Gewicht in kg eintragen"); return }
                    store.saveWeight(date, v)
                    dismiss()
                }
                .buttonStyle(.pill(primary: true))
            }
            Text("Am besten morgens nach dem Aufstehen. Aussagekräftig ist der Wochenschnitt, nicht der einzelne Tag.")
                .font(.system(size: 14)).foregroundStyle(Theme.muted)
            if let avg {
                HStack(spacing: 10) {
                    stat("Ø 7 Tage", "\(Num.r1(avg)) kg")
                    stat("Vorwoche", avgPrev.map { "\(Num.r1($0)) kg" } ?? "–")
                    stat("Trend", avgPrev.map { (avg - $0 > 0 ? "+" : "") + Num.r1(avg - $0) } ?? "–")
                }
            }
            if ws.count > 1 {
                let pts = Array(ws.suffix(60))
                Chart(Array(pts.enumerated()), id: \.offset) { i, w in
                    AreaMark(x: .value("Tag", i), y: .value("kg", w.kg)).interpolationMethod(.monotone).foregroundStyle(Theme.accent.opacity(0.1))
                    LineMark(x: .value("Tag", i), y: .value("kg", w.kg)).interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round)).foregroundStyle(Theme.accent)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks(values: [0, pts.count - 1]) { v in
                        AxisValueLabel { if let i = v.as(Int.self), pts.indices.contains(i) { Text(Day.short(pts[i].id)) } }
                    }
                }
                .frame(height: 170)
                .card()
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { kg = cur.map { Num.r1($0.kg) } ?? ""; focused = true }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.muted)
            Text(value).font(.system(size: 17, weight: .bold))
        }
        .card(radius: 18, padding: 12)
    }
}
