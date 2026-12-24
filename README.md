# Ohrregal

[![Spendier mir einen Kaffee](https://img.shields.io/badge/☕_Spendier_mir_einen_Kaffee-PayPal-0070ba?style=for-the-badge&logo=paypal&logoColor=white)](https://paypal.me/DrdotHouse)

> [!TIP]
> **Tester gesucht!** Du möchtest meine Apps vor allen anderen ausprobieren – auf iPhone, Android, Fire TV, Android TV oder LG webOS? Schreib eine kurze E-Mail an **tester.entwickler@zockerdb.de** mit deinem Namen, deinen Geräten und der E-Mail-Adresse deiner Apple-ID bzw. deines Google-Kontos. Ich trage dich ein, und du bekommst Bescheid, sobald es eine neue App oder Version zum Testen gibt. Deine Angaben bleiben privat und werden nur dafür verwendet.

Musik, Hörbücher und Podcasts von den eigenen Servern in einer iPhone-App, die sich anfühlt wie Apple Music. Dazu eine App für den Fernseher.

- **Musik** und Internetradio aus [Navidrome](https://www.navidrome.org/) (Subsonic- bzw. OpenSubsonic-API)
- **Hörbücher, Hörspiele und Podcasts** aus [Audiobookshelf](https://www.audiobookshelf.org/)
- **CarPlay**, offline hören und Vorschläge aus deinem Hörverhalten
- **Fernseher:** eigene App für Fire TV und Android TV, vom iPhone aus bedienbar ([TV/LIESMICH.md](TV/LIESMICH.md))
- Optik und Wortwahl passend zu Quallenkino

Stand: iPhone-App 1.0 über TestFlight (App Store in Vorbereitung), TV-App 0.1.x, Server-Dienst 2.11. Welcher Build läuft, steht beim iPhone in TestFlight, am Fernseher unter Einstellungen und beim Dienst unter `/wunsch-api/status`. Was sich geändert hat, steht in [CHANGELOG.md](CHANGELOG.md), Plan und Fahrplan in [KONZEPT.md](KONZEPT.md).

English version: [README.en.md](README.en.md)

## Funktionen

**Musik**
- Startseite mit Tagesgruß und „Für dich“: „Dein Mix“ und ein Mix pro Lieblingskünstler mit Cover-Collage. Dazu Schnellauswahl, Zuletzt gespielt, Am häufigsten gespielt, Lange nicht gehört, Kürzlich hinzugefügt, Alben mit „Gefällt mir“.
- Mediathek: Künstler, Alben, Playlists, „Gefällt mir“, Geladen. Suche über alles.
- Player: lückenlose Wiedergabe, Warteschlange (umsortieren, entfernen), Songtexte (synchron, antippbar), Herz für „Gefällt mir“, AirPlay, Sperrbildschirm.
- Titelmenü: Als Nächstes, Zur Warteschlange, Zur Playlist, Radio ab diesem Song.
- Playlists auf dem iPhone anlegen, bearbeiten und löschen. Alles landet in Navidrome.
- **Internetradio** mit den Sendern aus Navidrome.
- **Eigene Radios:** Wiedergabelisten, deren Name auf „Radio“ endet, laufen unter Radio endlos gemischt.
- **Titel erkennen:** Das iPhone hört kurz zu und nennt das Lied. Liegt es auf dem Server, kannst du es abspielen oder in die Mediathek legen, sonst gleich wünschen.
- **Musik wünschen** über Ohrwurm, die eigene Musiksammlung auf dem Server: Künstler suchen, sehen, was schon da ist und was fehlt, einzelne Lieder, ganze Alben oder alles Fehlende wünschen, Künstlern folgen, Neuerscheinungen, Wunschliste. Wer stattdessen Lidarr betreibt, wünscht darüber einzelne Alben. Ohne eines von beiden zeigt die App nichts davon.

**Hörbücher**
- Weiterhören, Kürzlich hinzugefügt, Genres (deutsch), Bibliotheken mit Suche. **Fortschrittsbalken und Restzeit** auf den Karten, der Hörbuch-Seite und im Player („noch … im Kapitel · … im Buch“).
- Player mit Kapiteln, 15 s zurück und 30 s vor, Tempo 0,75× bis 2×, Schlaf-Timer (auch bis Kapitelende). Die Position wird mit Audiobookshelf abgeglichen.
- **Schlafmarken:** Beim Stellen des Schlaf-Timers und beim Abschalten setzt Ohrregal je ein Lesezeichen. Am nächsten Tag fragt die App, wo du weiterhören willst: ab „Timer gestellt“, 5 Minuten vor dem Abschalten oder wie zuletzt.
- **Nächster Teil der Reihe:** Am Ende eines Hörbuchs bietet Ohrregal den nächsten Teil an (auch in CarPlay). Er startet nie von selbst; mit „Hörbücher automatisch laden“ liegt er schon vorab auf dem iPhone.
- **Hörbuch wünschen:** Suche bei Audible, Detailseite mit Beschreibung und Hörprobe, Wünschen oder **ganze Reihe folgen**.
- **Entdecken** (passend zu deinem Hörverlauf) und **Stöbern** in Audible-Kategorien, auch Hörspiele.

**Podcasts**
- Abonnierte Podcasts aus Audiobookshelf, neue Folgen mit Stand (neu, angefangen, gehört).
- Podcasts als Favoriten merken; „Alle abspielen“ spielt die neuen Folgen der Favoriten nacheinander.
- Mit dem Server-Dienst: Podcasts suchen und abonnieren.

**Fernseher**
- Eigene App für **Fire TV und Android TV** mit Musik, Hörbüchern, Podcasts und Radio, für mehrere Personen („Wer hört?“).
- **Vom iPhone auf den Fernseher:** Der Fernseher spielt an derselben Stelle weiter. Eingerichtet wird er per QR-Code vom iPhone, ohne Tippen mit der Fernbedienung.
- **Fernbedienung:** Das iPhone zeigt, was am Fernseher läuft, steuert Play/Pause, vor und zurück und die Stelle und holt die Wiedergabe mit „Aufs iPhone zurückholen“ wieder zurück.
- **Mehrere Fernseher gleichzeitig** (Gruppe): In Räumen mit mehreren Fernsehern spielen alle dasselbe an derselben Stelle.
- Installation und Einzelheiten: [TV/LIESMICH.md](TV/LIESMICH.md).

**Überall**
- **CarPlay** mit Start, Musik und Hörbüchern.
- **Offline:** Gehörte Hörbücher werden automatisch geladen (auf Wunsch nur im WLAN). Alben und Playlists per Knopf. Hörpositionen werden offline gemerkt und später nachgetragen.
- **Vorrat:** Die Startseite erscheint sofort aus dem Speicher und wird nachts im Hintergrund erneuert.
- **Mitteilungen** „Hörbuch ist da“ und „Album ist da“.
- **Hörstatistik** (Start → Profil → „Hörstatistik“): Stunden je Woche und Monat, meistgehörte Künstler, Hörbücher und Reihen, Tage in Folge, Jahresrückblick. Gezählt wird nur auf dem iPhone, ohne Server.
- **Was Ohrregal über mich weiß:** das Hörprotokoll einsehen und löschen.

## Server-Dienst (optional)

Wünschen, Entdecken, Stöbern, Reihen, Podcasts abonnieren, Mitteilungen und das Hörprotokoll laufen über einen kleinen eigenen Dienst neben Audiobookshelf und Navidrome. Hörbücher holt er über Prowlarr und SABnzbd, Musikwünsche reicht er an Ohrwurm weiter (oder an Lidarr). Beschreibung und Einrichtung: [Dienst/README.md](Dienst/README.md), Schnittstelle: [Dienst/API.md](Dienst/API.md).

Ohne den Dienst funktioniert alles andere: Musik, Hörbücher, Podcasts, Radio, CarPlay, Fernseher, Offline und die Mixe auf dem iPhone.

## Datenschutz

- Zugangsdaten bleiben auf dem iPhone, Passwörter im Schlüsselbund.
- Das Hörprotokoll (was du hörst, überspringst, markierst, suchst und wünschst, mit Uhrzeit, Gerät und Ausgabe) geht nur an deinen eigenen Server. Es dient allein den Vorschlägen und lässt sich in der App einsehen und löschen.
- Nach außen gehen nur die gehörten Titel über Navidrome an Last.fm (falls dort eingerichtet). Der Server-Dienst fragt außerdem den öffentlichen Audible-Katalog ab.

Vollständige Datenschutzerklärung: [DATENSCHUTZ.md](DATENSCHUTZ.md)

## Einrichten

Die ausführliche Anleitung steht in **[EINRICHTUNG.md](EINRICHTUNG.md)**: App benutzen, Server vorbereiten, eigene App bauen. Kurz:

1. App über TestFlight installieren (Einladung durch die Person, die Ohrregal betreibt).
2. Beim ersten Start Navidrome (Pflicht) und Audiobookshelf (optional) eintragen. Später geht das über **Start → Profil → Zugänge**.
3. **Profil → Mitteilungen** einmal antippen und erlauben.

## Probleme und Lösungen

- **„Benutzername oder Passwort falsch“, obwohl es stimmt:** Als Adresse nur die Domain angeben, ohne `/app`. Ein Leerzeichen hinter dem Benutzernamen (die Tastatur fügt gern eins an) entfernt die App selbst.
- **Keine Mitteilung „Hörbuch/Album ist da“:** Einmal **Profil → Mitteilungen** antippen. Die Meldung danach nennt den Grund, falls es nicht klappt. In den iPhone-Einstellungen müssen Mitteilungen für Ohrregal erlaubt sein.
- **„Entdecken“ fehlt oder zeigt einen Hinweis:** Der Server war kurz nicht erreichbar oder rechnet gerade. Herunterziehen lädt neu. Hilft das nicht, den Hinweistext mit Uhrzeit melden.
- **Etwas verhält sich anders als hier beschrieben:** In TestFlight prüfen, ob der neueste Build installiert ist („Automatische Updates“ einschalten). Am Fernseher bietet die App oben „Neue Version installieren“ an.
- **Der Fernseher taucht auf dem iPhone nicht auf:** Ohrregal muss auf dem Fernseher geöffnet sein, beide im selben Heimnetz. Notfalls die Adresse eintippen, die der Fernseher unter Einstellungen zeigt.
- **Fehlende Teile einer Reihe kommen nicht sofort:** Gewollt. Der Server lädt sie nachts in Ruhezeiten.
- **Gewünschtes Album öffnet „Noch nicht in Navidrome“:** Navidrome hat es noch nicht eingelesen. Etwas später noch einmal versuchen.

## Bauen

GitHub baut und testet automatisch (Reiter **Actions**), je nachdem, was sich geändert hat:

| Geändert | Ablauf | Ergebnis |
|---|---|---|
| `App/`, `Kern/`, `project.yml` | „Bauen und testen“ und „TestFlight“ | Tests, danach Upload zu TestFlight (nur wenn die Tests grün sind) |
| `TV/` | „TV-App“ | Tests, APK im Release „tv“, Entwurf im Amazon Appstore |
| `Dienst/` | „Dienst-Image“ | Tests, Docker-Image in der GitHub Container Registry |
| nur Doku | – | nichts |

Dependabot schlägt montags neue Versionen der Actions, der TV-Bibliotheken und des Docker-Grundimages vor. Die iPhone-App lokal auf dem Mac:

```sh
brew install xcodegen
xcodegen          # erzeugt Ohrregal.xcodeproj
open Ohrregal.xcodeproj
```

## Lizenz

[MIT](LICENSE) – frei nutzbar, auch kommerziell, ohne Gewähr.
