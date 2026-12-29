# Ohrregal TV

Ohrregal für **Fire TV** und **Android TV** (z. B. waipu.tv-Stick): Musik aus Navidrome, Hörbücher und Podcasts aus Audiobookshelf, Radio. Bedienung mit der Fernbedienung, Wiedergabe läuft auch beim Bildschirmschoner weiter.

## Installieren

1. Auf dem Stick die App **„Downloader“** installieren (Amazon Appstore bzw. Google Play).
2. Einstellungen → Mein Fire TV (bzw. Geräteeinstellungen) → Entwickleroptionen → **Apps unbekannter Herkunft** für „Downloader“ erlauben.
   Fehlen die Entwickleroptionen: Einstellungen → Mein Fire TV → Info → 7× auf den Gerätenamen drücken.
3. In Downloader diese Adresse eingeben:
   `https://github.com/DrdotHouse2106/Ohrregal/releases/download/tv/ohrregal-tv.apk`
4. Installieren, öffnen, Navidrome und (optional) Audiobookshelf eintragen.

**Updates:** Die direkt installierte App schaut beim Start nach einer neuen Version, lädt sie im Hintergrund und zeigt oben „Neue Version installieren“. Beim ersten Mal fragt Android, ob Ohrregal Apps installieren darf. Die Zugänge bleiben erhalten.
Die Fassungen aus dem Amazon Appstore und von Google Play haben keinen eigenen Updater, dort aktualisiert der Store.

## Vom iPhone auf den Fernseher

Ohrregal auf dem Fernseher öffnen. Auf dem iPhone im großen Player auf das **Fernseher-Symbol** tippen:
- **QR-Code:** Die Anmeldeseite auf dem Fernseher zeigt einen QR-Code. Mit der iPhone-Kamera scannen, „In Ohrregal öffnen“ – fertig, ohne Bestätigung am Fernseher.
- **Fernseher einrichten:** QR-Code auf dem Fernseher mit der iPhone-Kamera scannen und in Ohrregal „Senden“ antippen. Die Zugänge gehen mit dem Code verschlüsselt durchs Heimnetz; anders nimmt der Fernseher sie nicht an.
- **Auf dem Fernseher abspielen:** Der Fernseher spielt weiter, was auf dem iPhone lief (Musik ab derselben Stelle, Hörbuch und Podcast an der gespeicherten Stelle, Radio). Das iPhone hält an.
- **Fernbedienung:** Solange der Fernseher spielt, zeigt das iPhone Titel und Stelle und steuert Play/Pause, Springen und die Stelle. „Zurückholen“ beendet die Wiedergabe am Fernseher und spielt auf dem iPhone an derselben Stelle weiter.

Technik: Die TV-App meldet sich im Heimnetz als `_ohrregal._tcp` und nimmt kleine HTTP-Anfragen an (`/status`, `/spielen`, `/steuern`, `/gruppe/stand`, `/einrichten` mit Code). Gestreamt wird direkt vom eigenen Server.

### Schnittstelle der Fernbedienung

HTTP im Heimnetz, Port 47811 (bzw. der Port aus `_ohrregal._tcp`), JSON. Umsetzung: `Empfaenger.kt`.

| Aufruf | Inhalt | Antwort |
|---|---|---|
| `GET /status` | – | `eingerichtet`, `hoerbuecher`, `spielt`, `titel`, `steuern` (Liste der Aktionen, die dieser Fernseher kennt) |
| `GET /gruppe/stand` | – | `jetzt` (Uhr des Fernsehers, ms) und `stand` (oder `null`, wenn nichts geladen ist) |
| `POST /steuern` | `{"aktion": …}` | `{"status": "ok", "stand": …}`, bei Fehlern 400 mit `text` |

Aktionen von `/steuern`:

| `aktion` | Wirkung |
|---|---|
| `umschalten`, `abspielen`, `pause` | Play/Pause wechseln bzw. gezielt setzen |
| `weiter`, `zurueck` | Musik: nächster Titel bzw. Titelanfang/vorheriger. Hörbuch und Podcast: 30 s vor bzw. 15 s zurück |
| `springen` | Stelle setzen: `position` (Sekunden, absolut) oder `um` (Sekunden vor/zurück). Hörbuch: Stelle im ganzen Buch, Musik: im laufenden Titel. Nicht bei Radio |
| `stopp` | Wiedergabe am Fernseher beenden. Bei Hörbuch und Podcast meldet der Fernseher erst die Stelle an Audiobookshelf (wartet höchstens 5 s). `stand` in der Antwort ist der letzte Stand vor dem Beenden |

Felder in `stand`: `art` (`musik`, `hoerbuch`, `radio`), `position` und `dauer` (Sekunden), `spielt`, `tempo`, `zeit` (Uhr des Fernsehers beim Messen), `anzeige` (`titel`, `untertitel`, bei Hörbüchern mit Kapiteln `kapitel`), `schlafenIn` (Sekunden, nur mit Schlaf-Timer). Dazu je Art: `titel` (Warteschlange) und `index` bei Musik, `id` und `folge` bei Hörbuch und Podcast, `name` und `url` bei Radio. Cover-Adressen stehen nicht drin, weil sie Zugangsschlüssel enthalten.

Ältere Fassungen der TV-App (bis 0.1.36) kennen nur `umschalten`, `weiter` und `zurueck`, beantworten aber jede Aktion mit „ok“. Das iPhone erkennt sie daran, dass `steuern` in `/status` fehlt. Spielt ein Fernseher in einer Gruppe nur mit, gibt der Leiter den Stand vor; fernbedienen sollte man deshalb den Leiter.

## Mehrere Personen

Beim Start fragt Ohrregal „Wer hört?“, sobald mehr als eine Person eingerichtet ist. Weitere Personen kommen unter Einstellungen → „Person hinzufügen“ dazu, am einfachsten per QR-Code vom jeweiligen iPhone.

## Mehrere Fernseher gleichzeitig

Für Räume mit mehreren Fernsehern (z. B. Werkstatt): Auf dem Fernseher, der den Ton vorgibt, unter **Einstellungen → Mehrere Fernseher gleichzeitig** die anderen dazuholen. Auf ihnen muss Ohrregal geöffnet und eine Person gewählt sein. Sie spielen dann dasselbe an derselben Stelle. Kleine Abweichungen gleichen sie über ein minimal geändertes Tempo aus, also ohne Sprünge. Hat ein Fernseher eine eigene Tonverzögerung, lässt sich das dort in 20-ms-Schritten ausgleichen. Radio läuft auf allen, aber nicht genau gleich (Live-Stream).

## Ton auf Lautsprechern (z. B. HomePods)

Mit dem eigenen Dienst und [Music Assistant](https://www.music-assistant.io) spielen Musik, Radio, Hörbücher und Podcasts direkt auf Lautsprechern im Haus, der Fernseher ist dann nur die Fernbedienung. **„Ton auf: …“** wählt das Ziel (auf „Start“, bei Alben, Wiedergabelisten, Hörbüchern, Podcasts, Radio und im Reiter **Lautsprecher**). Jeder Lautsprecher hat seine eigene Wiedergabe, Pause und Lautstärke und spielt weiter, wenn der Fernseher aus ist. Bei Hörbüchern und Podcasts bleibt die Hörstelle jeder Person erhalten; dafür braucht Music Assistant je Person einen eigenen Audiobookshelf-Zugang. Eingerichtet wird das am Dienst (`LAUTSPRECHER_…` in `Dienst/beispiel.env`); ohne ihn erscheint in der App nichts davon.

## Bauen

GitHub testet und baut bei jedem Push in `TV/` (Reiter **Actions → TV-App**) und legt die APK im Release „tv“ ab.
Dafür braucht das Repo zwei Secrets (einmalig): `TV_KEYSTORE_B64` (Signierschlüssel, Base64) und `TV_KEYSTORE_PASSWORT`.
Der Schlüssel muss immer derselbe bleiben, sonst lässt sich ein Update nicht über die alte Version installieren.

**Jeder Push in `TV/` erreicht die Fernseher:** Die direkt installierte App holt sich die neue Fassung beim nächsten Start. Änderungen deshalb gebündelt pushen.

Lokal: `cd TV && ./gradlew assembleDebug` (Android-SDK nötig, Pfad in `local.properties` oder `ANDROID_HOME`).
Tests: `./gradlew testDirektDebugUnitTest`. Sie prüfen die reine Logik in `Logik.kt` (Schlaf-Timer, Hörzeit, Schlafmarken, Zeitleiste der Hörbuch-Dateien). Schlägt ein Test fehl, wird nichts veröffentlicht.

### Versionen und zurück auf eine frühere Fassung

Die Version heißt `0.1.<Laufnummer des Builds>`. Das Release „tv“ zeigt immer auf die neueste Fassung (feste Adresse für Downloader und Updater). Zusätzlich bleibt jede Fassung als eigenes Release `tv-0.1.<Nummer>` liegen, mit Marke am zugehörigen Commit. Was sich geändert hat, steht in [CHANGELOG.md](../CHANGELOG.md).

Zurück auf einen früheren Stand: **Actions → TV-App → Run workflow** und dort unter „Use workflow from“ die Marke `tv-0.1.<Nummer>` wählen. Das baut den alten Stand mit neuer, höherer Nummer; die Fernseher bekommen ihn als gewöhnliches Update. Die alte APK direkt zu installieren geht nur nach dem Deinstallieren (Android nimmt keine niedrigere Version an), dabei gehen die Zugänge verloren.

Technik: Kotlin, Jetpack Compose for TV, Media3 (ExoPlayer) mit MediaSessionService, ab Android 5.1 (auch Fire TV Stick 2. Generation).
