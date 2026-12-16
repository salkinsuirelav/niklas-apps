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

## iCloud-Mail
Soul holt iCloud-Mail direkt (IMAP), auf iPhone und Mac, ohne Mac-Helfer. In **Mehr → Mail → Konten** deine iCloud-Adresse und ein App-spezifisches Passwort eintragen ([account.apple.com](https://account.apple.com) → Anmelden und Sicherheit → App-spezifische Passwörter). Lesen, archivieren, löschen, antworten und neue Mails gehen (Senden über smtp.mail.me.com, Kopie landet in „Gesendet“).

## Google Kalender (Soul → Google)
Soul spiegelt alle Termine mit Uhrzeit in einen eigenen Kalender „Soul“, damit KI-Assistenten ihn lesen können.
1. In der Google Cloud Console (dasselbe Projekt): **APIs & Dienste → Bibliothek → „Google Calendar API“ → Aktivieren**.
2. In Soul: **Einstellungen → Google Kalender → Mit Google Kalender verbinden** (nutzt dieselbe Client-ID wie Mail).
3. Soul legt den Kalender „Soul“ an. Er erscheint automatisch in deinem Google Calendar. Assistenten (ChatGPT, Claude) mit Google-Calendar-Connector sehen ihn dann.
Recht: nur `calendar.app.created` – Soul sieht und ändert nur diesen einen Kalender, nicht deine anderen.
