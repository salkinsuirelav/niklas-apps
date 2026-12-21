# niklas-apps

Native Apps (SwiftUI) in **einem** Xcode-Projekt `Soul.xcodeproj`, jede App in ihrem eigenen Ordner:

| Ordner | App |
|---|---|
| `Soul/`, `SoulWidget/` | Soul (iPhone + Mac) + Widget |
| `Pulse/`, `PulseWidget/` | Pulse (Health) + Widget |
| `Mood/` | Mood (ES/NQ-Makro) |

Bis 21.12.2026 lag alles unter `ios/` im Repo `tasks` (Verlauf ist mitgezogen). Die PWAs bleiben in `tasks`.
Compile-Check: `.github/workflows/ios-app.yml` (läuft bei jedem PR).

---

# Soul – native App (iPhone + Mac, SwiftUI)

Native Version der Tasks-PWA. Liest dieselben Firebase-Daten (`users/{uid}/tasks`) und plant lokale Erinnerungen auf dem iPhone.

## Öffnen
1. Repo auf dem Mac aktuell halten (`~/Documents/GitHub/niklas-apps`, GitHub Desktop → **Fetch origin** / **Pull**)
2. `Soul.xcodeproj` in Xcode öffnen
3. **Einmalig:** `GoogleService-Info.plist` (aus der Firebase-Konsole, iOS-App `com.niklasvalerius.soul`) nach `Soul/` legen. Die Datei ist absichtlich nicht im Repo (`.gitignore`).
4. iPhone wählen → ▶

## Aufbau
| Datei | Aufgabe |
|---|---|
| `Soul/SoulApp.swift` | Startpunkt, Firebase-Start, Hintergrund-Aktualisierung |
| `Soul/ContentView.swift` | Bildschirm: Login + Task-Liste |
| `Soul/TaskStore.swift` | Login, Tasks + Einstellungen aus Firestore laden |
| `Soul/Reminders.swift` | Lokale Erinnerungen planen (Uhrzeit minus Vorlauf, max. 60) |
| `Soul-Info.plist` | Hintergrund-Job (`com.niklasvalerius.soul.refresh`) |

Alle Dateien im Ordner `Soul/` gehören automatisch zur App (Xcode „synchronized folder“).

---

# Pulse – native Health-App (iPhone, SwiftUI)

Native Version der Health-PWA (`gym/` im Repo `tasks`). Zweites Target **Pulse** im selben Projekt `Soul.xcodeproj`, Quellordner `Pulse/` (synchronized folder), Bundle `com.niklasvalerius.pulse`.
Liest und schreibt dieselben Firestore-Daten wie die PWA (`users/{uid}/gym_*`, `nut_*`, `jobs`, für den Trainings-Timer `tasks`/`entries`/`projects`).

**Einmalig:** `GoogleService-Info.plist` der Firebase-iOS-App `com.niklasvalerius.pulse` nach `Pulse/` legen (gitignored). In Xcode oben das Scheme **Pulse** wählen → iPhone → ▶.

| Datei | Aufgabe |
|---|---|
| `PulseApp.swift`, `ContentView.swift` | Start, Login, Tabs Training · Ernährung · Verlauf · Mehr |
| `PulseStore.swift` | Login, Live-Listener, Schreiben im PWA-Format |
| `Models.swift`, `Fmt.swift` | Datenmodelle, Datum/Zahlen/Suche |
| `Gym.swift` | Training, Pläne, Timer, Sport-Kalender (Logik aus `gym/app.js`) |
| `Nutrition.swift`, `OpenFoodFacts.swift` | Ernährung, Claude-Aufträge, Open Food Facts |
| `TrainingView.swift`, `PlansView.swift`, `ExercisePicker.swift` | Training + Pläne |
| `HistoryView.swift` | Kalender, Übungen mit Diagramm, Trainingstage |
| `FoodView.swift`, `FoodSheets.swift`, `BarcodeScanner.swift` | Ernährung |
| `MoreView.swift`, `Theme.swift` | Einstellungen, Glass-Design |
| `ExerciseLibrary.swift`, `FoodsBasic.swift` | aus `gym/exercises.js` und `gym/foods-basic.js` erzeugt |
