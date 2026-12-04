# Native iOS-App (SwiftUI)

Native Version der Tasks-PWA. Liest dieselben Firebase-Daten (`users/{uid}/tasks`) und plant lokale Erinnerungen auf dem iPhone.

## Öffnen
1. Repo auf dem Mac aktuell halten (GitHub Desktop → **Fetch origin** / **Pull**)
2. `ios/TestApp.xcodeproj` in Xcode öffnen
3. **Einmalig:** `GoogleService-Info.plist` (aus der Firebase-Konsole, iOS-App `com.niklasvalerius.testapp`) nach `ios/Test App/` legen. Die Datei ist absichtlich nicht im Repo (`.gitignore`).
4. iPhone wählen → ▶

## Aufbau
| Datei | Aufgabe |
|---|---|
| `Test App/MyApp.swift` | Startpunkt, Firebase-Start, Hintergrund-Aktualisierung |
| `Test App/ContentView.swift` | Bildschirm: Login + Task-Liste |
| `Test App/TaskStore.swift` | Login, Tasks + Einstellungen aus Firestore laden |
| `Test App/Reminders.swift` | Lokale Erinnerungen planen (Uhrzeit minus Vorlauf, max. 60) |
| `Test-App-Info.plist` | Hintergrund-Job (`com.niklasvalerius.testapp.refresh`) |

Alle Dateien im Ordner `Test App/` gehören automatisch zur App (Xcode „synchronized folder“).
