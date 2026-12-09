# Änderungen

Was sich an Ohrregal spürbar geändert hat, das Neueste zuerst. Geführt seit dem 09.12.2026; Älteres steht in der Commit-Historie.

So zählen die Versionen:

- **iPhone-App:** Version 1.0, dahinter die Build-Nummer (Laufnummer des Ablaufs „TestFlight“). Sie steht in TestFlight.
- **TV-App:** `0.1.<Laufnummer des Ablaufs „TV-App“>`, zu sehen am Fernseher unter Einstellungen. Jede Fassung liegt als Release `tv-0.1.<Nummer>` vor.
- **Server-Dienst:** eigene Nummer (`VERSION` in `Dienst/hoerbuch_wunsch.py`), abrufbar unter `/wunsch-api/status`.

## 09.12.2026

### TV-App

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
