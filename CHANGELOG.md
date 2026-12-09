# Änderungen

Was sich an Ohrregal spürbar geändert hat, das Neueste zuerst. Geführt seit dem 09.12.2026; Älteres steht in der Commit-Historie.

So zählen die Versionen:

- **iPhone-App:** Version 1.0, dahinter die Build-Nummer (Laufnummer des Ablaufs „TestFlight“). Sie steht in TestFlight.
- **TV-App:** `0.1.<Laufnummer des Ablaufs „TV-App“>`, zu sehen am Fernseher unter Einstellungen. Jede Fassung liegt als Release `tv-0.1.<Nummer>` vor.
- **Server-Dienst:** eigene Nummer (`VERSION` in `Dienst/hoerbuch_wunsch.py`), abrufbar unter `/wunsch-api/status`.

## 09.12.2026

### iPhone-App

- **Hörposition:** Ein Netzabbruch gilt nicht mehr als „gehört“, es wird an derselben Stelle neu geladen. Fehler beim Melden an Audiobookshelf werden erkannt, die Stelle wird auf dem iPhone gemerkt und nachgetragen, aber nur, wenn sie neuer ist als die des Servers. Die Übergabe an den Fernseher schließt die Sitzung erst, wenn der Fernseher übernommen hat. Zwei schnelle Tipps starten nicht mehr doppelt, und Fehler beim Abspielen erscheinen überall, auch in CarPlay.
- Der Schlaf-Timer bleibt nach einer Pause nicht mehr hängen, die Hörzeit stimmt auch bei anderem Tempo, und nach einem Anruf geht es zuverlässig weiter. Das Bild einer Podcast-Folge wird erst nach Tonbeginn geholt.
- **Neu: Fortschrittsbalken und Restzeit** auf den Karten, der Hörbuch-Seite und im Player.
- **Neu: Nächster Teil der Reihe** wird am Ende eines Hörbuchs angeboten. Er startet nie von selbst; bei automatischem Laden liegt er schon vorab auf dem iPhone. Automatisch geladene Hörbücher werden gelöscht, wenn sie fertig gehört sind.
- **Neu: iPhone als Fernbedienung** für den Fernseher: Play/Pause, vor und zurück, Stelle setzen, zurückholen. Die Lautstärke lässt sich nicht steuern.
- **Neu: Hörstatistik** mit Jahresrückblick (Start → Profil → „Hörstatistik“). Gezählt wird nur auf dem iPhone, ohne Server-Dienst.

### TV-App (0.1.37)

- **Fernbedienung vom iPhone:** Der Fernseher nimmt jetzt auch „Abspielen“, „Pause“, „Stelle setzen“ und „Beenden“ an und nennt Titel, Stelle, Länge und Kapitel. Holt das iPhone die Wiedergabe zurück, meldet der Fernseher erst die Hörbuch-Stelle an Audiobookshelf und schließt dann den Player. Schnittstelle: [TV/LIESMICH.md](TV/LIESMICH.md).
- **Hörposition geht nach einem Neustart von Audiobookshelf nicht mehr verloren:** Kennt Audiobookshelf die Sitzung nicht mehr, speichert der Fernseher die Stelle direkt und holt sich eine neue Sitzung. Bisher lief die Meldung ab da ins Leere. Ist der Server kurz nicht erreichbar, wird die Hörzeit beim nächsten Mal mitgeschickt.
- **Schlaf-Timer läuft in der Pause weiter.** Wer vor Ablauf pausiert hat, wurde beim nächsten Abspielen nach einer halben Sekunde angehalten und bekam eine falsche Schlafmarke. Jetzt ist der Timer dann einfach erledigt.
- **Hörzeit** für die Statistik in Audiobookshelf zählt echte Sekunden, unabhängig vom Tempo.
- **Hörbuch-Cover verkleinert** laden statt in Originalgröße: Listen bauen sich schneller auf, der Stick braucht weniger Speicher.
- Nach einer gestörten Wiedergabe lädt „Abspielen“ an derselben Stelle neu, und die Fehlermeldung verschwindet, sobald es wieder läuft.
- Erste Tests für die Logik (Schlaf-Timer, Hörzeit, Schlafmarken, Zeitleiste der Hörbuch-Dateien). Sie laufen vor jedem Build.

### Server-Dienst

- Unverändert 2.11.3. Neu sind Tests für Dateinamen und Zielordner, die Sperre nach Fehlversuchen, die erlaubten Ohrwurm-Aufrufe, das Bereinigen von Fehlertexten und YouTube-Titeln.
- `beispiel.env` und README nennen jetzt die Einstellungen für Ohrwurm.

### Bauen und Doku

- **TestFlight nur noch bei Änderungen an der App** (`App/`, `Kern/`, `project.yml`) und erst nach grünen Tests. Bisher bekam die Familie auch dann einen Build, wenn sich nur der Server-Dienst geändert hatte.
- „Bauen und testen“ läuft ebenfalls nur noch bei App-Änderungen.
- TV-App: Gradle-Wrapper im Repo, Pull Requests werden gebaut und getestet, jede Fassung bleibt als Release `tv-<Version>` liegen (das Release „tv“ zeigt weiter auf die neueste).
- Dependabot schlägt montags neue Versionen vor (Actions, TV-Bibliotheken, Docker-Grundimage).
- README (deutsch und englisch), EINRICHTUNG (englisch jetzt vollständig) und KONZEPT auf dem heutigen Stand: Podcasts, Fernseher und Gruppe, Schlafmarken, Titel erkennen, Musik wünschen über Ohrwurm (Lidarr optional).
