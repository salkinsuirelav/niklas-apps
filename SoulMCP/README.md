# Soul MCP – Claude mit Soul verbinden

Kleiner Server (Cloudflare Worker), über den Claude auf Soul zugreift, auch unterwegs und ohne laufenden Mac.

**Kann:** Kalender, Aufgaben und Projekte lesen, neue Aufgaben, Termine und Projekte anlegen.
**Kann nicht:** ändern, abhaken, löschen. Journal, Mail und Finanzen sind nicht angebunden.

## Einrichten (einmalig, am Mac)
1. Kostenloses Konto auf [dash.cloudflare.com](https://dash.cloudflare.com/sign-up) anlegen.
2. Im Terminal:
   ```sh
   cd ~/Documents/GitHub/niklas-apps/SoulMCP && npm ci && npm run setup
   ```
   Der Browser öffnet sich für den Cloudflare-Login. Fragt das Terminal nach einer `workers.dev`-Subdomain, einen freien Namen wählen.
   Der Firebase-Schlüssel kommt dabei aus `Soul/GoogleService-Info.plist` und landet als Secret bei Cloudflare, nicht im Repo.
3. In Claude: [Customize → Connectors](https://claude.ai/customize/connectors) → **Add custom connector** → die Adresse aus dem Terminal plus `/mcp`, z. B. `https://soul-mcp.<name>.workers.dev/mcp`.
4. **Connect** → mit dem Soul-Konto anmelden.

Nach Änderungen am Code: `npm ci && npm run deploy`.

## Tools
| Tool | Aufgabe |
|---|---|
| `get_schedule` | Termine (Serien aufgelöst) und Aufgaben für einen Zeitraum, dazu Überfälliges |
| `list_tasks` | offene Aufgaben, nach Datum, Projekt oder Text |
| `get_item` | ein Eintrag mit vollen Notizen |
| `list_projects` | Projekte mit Ziel und Zahl offener Aufgaben |
| `create_task`, `create_event`, `create_project` | anlegen, im selben Format wie die App |

## Sicherheit
- Der Server arbeitet als dein Soul-Konto, ohne Admin-Schlüssel. Die Firestore-Regeln gelten wie in der App.
- Das Passwort geht nur an Firebase und wird nicht gespeichert. Das Firebase-Token liegt verschlüsselt in Cloudflare KV und ist nur mit Claudes Token lesbar.
- Zugriff bekommt nur `claude.ai` / `claude.com`. Andere Apps weist die Anmeldeseite ab (`ALLOWED_REDIRECTS` in `authorize.ts`).
- Zugang sperren: Connector in Claude entfernen, oder das Soul-Passwort ändern.

## Aufbau
| Datei | Aufgabe |
|---|---|
| `src/index.ts` | Einstieg, OAuth |
| `src/authorize.ts` | Anmeldeseite |
| `src/tools.ts` | die Tools |
| `src/firebase.ts` | Firebase-Login, Firestore über REST |
| `src/model.ts`, `src/dates.ts` | Datenmodell und Regeln wie `Soul/TaskItem.swift` – dort geändert? Hier nachziehen |

„Heute“ richtet sich nach `TIMEZONE` in `wrangler.jsonc` (Asia/Seoul). Test: `npm run check && npm test`.
