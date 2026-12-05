# Soul – native App (iPhone + Mac, SwiftUI)

Native Version der Tasks-PWA. Liest dieselben Firebase-Daten (`users/{uid}/tasks`) und plant lokale Erinnerungen auf dem iPhone.

## Öffnen
1. Repo auf dem Mac aktuell halten (GitHub Desktop → **Fetch origin** / **Pull**)
2. `ios/Soul.xcodeproj` in Xcode öffnen
3. **Einmalig:** `GoogleService-Info.plist` (aus der Firebase-Konsole, iOS-App `com.niklasvalerius.soul`) nach `ios/Soul/` legen. Die Datei ist absichtlich nicht im Repo (`.gitignore`).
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
