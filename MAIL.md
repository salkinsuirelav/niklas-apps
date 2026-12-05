# Gmail in Soul einrichten (einmalig, ca. 3 Min)

Soul spricht direkt mit Gmail. Dafür braucht Google einen eigenen Schlüssel für die App, einen **OAuth-Client vom Typ „iOS“**.
Der hat kein Geheimnis (Secret), darum braucht Soul keinen Server. Die Anmeldung bleibt nur im Schlüsselbund deines Geräts.

1. [console.cloud.google.com](https://console.cloud.google.com) öffnen und oben **dasselbe Projekt** wählen wie für die Web-App.
2. Links **Google Auth Platform → Clients** (oder **APIs & Dienste → Anmeldedaten**) → **Client erstellen**.
3. **Anwendungstyp: iOS**
   - Name: `Soul`
   - Bundle-ID: `com.niklasvalerius.soul`
   - Rest leer lassen → **Erstellen**.
4. Die **Client-ID** kopieren (endet auf `.apps.googleusercontent.com`).
5. In Soul: **Mehr → Mail** → Client-ID einfügen → **Mit Google anmelden**.
6. Bei „Google hat diese App nicht überprüft“: **Erweitert → Weiter zu … (unsicher)**. Das ist deine eigene App.

Die Gmail-API ist im Projekt schon aktiv (die Web-App nutzt sie). Auf dem Mac gilt dieselbe Client-ID.
