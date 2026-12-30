# Änderungen

Was sich an Ohrregal spürbar geändert hat, das Neueste zuerst. Geführt seit dem 09.12.2026; Älteres steht in der Commit-Historie.

So zählen die Versionen:

- **iPhone-App:** Version 1.0, dahinter die Build-Nummer (Laufnummer des Ablaufs „TestFlight“). Sie steht in TestFlight.
- **TV-App:** `0.1.<Laufnummer des Ablaufs „TV-App“>`, zu sehen am Fernseher unter Einstellungen. Jede Fassung liegt als Release `tv-0.1.<Nummer>` vor.
- **Server-Dienst:** eigene Nummer (`VERSION` in `Dienst/hoerbuch_wunsch.py`), abrufbar unter `/wunsch-api/status`.

## 30.12.2026

### TV-App

- **Hörbücher und Podcasts brechen nicht mehr nach etwa einer Stunde ab:** Der Zugang zu Audiobookshelf gilt nur eine Stunde. Beim Nachladen holt sich der Fernseher jetzt rechtzeitig einen neuen.

## 29.12.2026

### TV-App

- **HomePods und andere Lautsprecher:** Mit „Ton auf: …“ wählst du, wo Musik, Radio, Hörbücher und Podcasts laufen. Im neuen Reiter „Lautsprecher“ steuerst du jeden einzeln, und sie spielen weiter, wenn der Fernseher aus ist. Braucht Server-Dienst 2.12.0 und Music Assistant.
- **Einrichten per QR-Code** lässt sich nicht mehr durch fünf falsche Versuche für zehn Minuten blockieren. Der Code ist lang genug, Raten bringt nichts.

### Server-Dienst 2.12.0

- **Lautsprecher über Music Assistant** abspielen und steuern, nur für freigegebene Benutzer.

## 25.12.2026

### Server-Dienst 2.11.9

- **Viel mehr deutsche Hörbücher gefunden:** `PROWLARR_KATEGORIEN` sollte jetzt auch `103130` enthalten (eigene deutsche Hörbuch-Kategorie bei SceneNZBs).
- **Jeder Wunsch kommt dran:** Nachts wird zuerst gesucht, was am längsten wartet. Vorher kamen bei vielen offenen Wünschen die hinteren nie an die Reihe.
- **„Name Buch 8“** passt jetzt auch auf Fassungen, die nur „Name 08“ heißen.

## 24.12.2026

### iPhone-App

- **Eigene Radios:** Wiedergabelisten, deren Name auf „Radio“ endet, stehen jetzt unter Radio (auch in CarPlay). Sie laufen endlos und jede Runde neu gemischt.
- **Fehlende Apple-Lieder nach und nach laden:** neuer Schalter unter „Apple-Music-Mediathek“. Ohrwurm wünscht dann jede Nacht bis zu 20 fehlende Lieder, zuerst die aus Wiedergabelisten. Braucht das aktuelle Ohrwurm.
- **Fernseher einrichten nur noch per QR-Code.** Der alte Weg schickte die Zugänge unverschlüsselt durchs Heimnetz.

### TV-App

- **Eigene Radios** wie auf dem iPhone unter Radio.
- **Sicherheit:** Der Fernseher nimmt Zugänge vom iPhone nur noch verschlüsselt über den QR-Code an. Eintragen mit der Fernbedienung geht weiter.

### Server-Dienst 2.11.8

- **Hörbuch-Wünsche, richtiger Teil:** Heißt ein Buch wie seine Reihe (nur Nummer oder Name nach dem Strich unterscheiden die Teile), wird kein anderer Teil mehr geladen oder für „schon da“ gehalten.
- **Verständlicher Hinweis:** statt „52 Treffer, keiner passt (…)“ steht in der App „Nur andere Bücher gefunden, sucht nachts weiter“. Die Zahlen stehen im Protokoll.

## 23.12.2026

### iPhone-App

- **Apple-Mediathek nur für dich:** Jedes Konto hat jetzt seine eigene übertragene Mediathek. Vorher sahen alle Konten des Wunsch-Dienstes dieselbe. Neu ist ein Knopf, der sie vom Server löscht. Braucht Wunsch-Dienst 2.11.7 und das aktuelle Ohrwurm.
- Während des Abgleichs lädt die App nur noch die Zahlen, die Lieder einmal am Ende.
- **Sicherheit beim Fernseher:** Adressen mit führender Null (`010.…`) gelten nicht mehr als Heimnetz. Was ein Fernseher beim Zurückholen meldet, wird geprüft, bevor die App damit den eigenen Server anspricht.

### TV-App

- **Sicherheit:** Der Code im QR-Code ist nicht mehr zu erraten (gut 256 Bit statt rund 50), zu große Anfragen aus dem Netz werden abgewiesen, und unverschlüsselte Zugänge aus ganz alten Fassungen werden gelöscht.

### Server-Dienst 2.11.7

- Reicht an Ohrwurm weiter, welches Konto angemeldet ist, damit Mediatheken getrennt bleiben.

## 20.12.2026

### iPhone-App

- **Apple-Mediathek abgleichen:** Bei großen Mediatheken brach das Übertragen mit 504 ab, weil Ohrwurm während des Abgleichs keine Anfragen annahm (in Ohrwurm behoben). Die App überträgt jetzt auch kurz weiter, wenn man sie verlässt, sagt nach dem Übertragen, dass man sie schließen kann, und lädt den Stand beim Zurückkehren neu.
- **Neu: Apple-Music-Mediathek abgleichen** (Profil-Menü auf der Startseite, nur mit Ohrwurm): liest die Mediathek und Wiedergabelisten auf dem iPhone und zeigt, was in der eigenen Sammlung schon da ist, was fehlt und was sich nicht zuordnen lässt. Es wird noch nichts gewünscht. Wunsch-Dienst 2.11.6 leitet den Abgleich an Ohrwurm weiter.
- **Mediathek ohne Doppelte:** Ein Titel kam doppelt in die Mediathek, wenn man vor dem Laden der Mediathek oder zweimal schnell hintereinander tippte. Behoben; schon vorhandene Doppelte werden beim nächsten Laden entfernt.
- **Zum Künstler und Album:** Im Titel-Menü (auch „…“ im Player) gibt es „Zu <Künstler>“ für jeden beteiligten Künstler (bei „Angerfist & Anime“ beide) und „Zum Album“. Der Player schließt sich, die Seite öffnet sich im Reiter Musik; dort geht es weiter zu Mediathek und „Was fehlt noch?“.
- Bei Musik stand im Player noch „Als Nächstes: <Podcast-Folge>“ vom vorher gehörten Podcast; behoben.
- **Einreihen sichtbar:** Jeder Titel hat rechts „…“ (Als Nächstes, Zur Warteschlange, Mediathek, Gefällt mir), Alben und Playlists ein „…“ neben „Laden“, um alles einzureihen. „Zur Warteschlange“ kommt vor die von Autoplay angehängten Titel.
- **Neu: Siri** – „Hey Siri, spiel … in Ohrregal“, auch im Auto mit CarPlay. Gesucht wird in Musik (Titel, Album, Künstler-Radio), Hörbüchern und Podcasts (neueste Folge); ohne Namen startet ein Mix. Beim ersten Start fragt iOS einmal nach der Erlaubnis. Ein Suchfeld erlaubt Apple in CarPlay für Audio-Apps nicht, Siri ist der vorgesehene Weg.

## 12.12.2026

### iPhone-App

- **CarPlay-Tempo bei Hörbüchern und Podcasts:** Der Tempo-Knopf zeigt beim Abspielen das gewählte Tempo (statt „0×“) und schaltet durch 0,75× bis 2×.
- **Neue Folgen:** Die Reihe zeigt die neuesten Folgen zuerst, egal aus welchem Podcast. Bisher standen Folgen der Lieblings-Podcasts vorn, auch wenn sie Tage älter waren. Kommt man in die App zurück, wird die Reihe gleich neu geladen.

## 11.12.2026

### iPhone-App

- **Wiedergabe hängt nach Unterbrechung:** Meldet iOS nach einer kurzen Unterbrechung (Ansage über AirPods oder CarPlay) kein Ende, setzt Ohrregal nach einigen Sekunden selbst fort, sobald niemand anderes mehr Ton ausgibt. Nicht, wenn man selbst pausiert hat. Im Hörprotokoll steht dann `unterbrechung_ende` mit „selbst“.
- **Gelöschte Podcast-Folgen:** Gemerkte Stellen von Folgen, die es in Audiobookshelf nicht mehr gibt, werden verworfen statt bei jedem Start erneut gemeldet.

## 10.12.2026

### Server-Dienst 2.11.5

- **Reihe folgen wünscht beide Fassungen:** je Teil die beste Lesung und, falls es eines gibt, das beste Hörspiel. Ein später erscheinendes Hörspiel kommt bei der nächsten täglichen Prüfung dazu. Was schon in Audiobookshelf liegt, zählt je Fassung.

### Server-Dienst 2.11.4

- **Hörspiel und Lesung getrennt:** Ein Hörspiel lässt sich wünschen, auch wenn die Lesung gleichen Titels schon in Audiobookshelf liegt, und umgekehrt. Über die ASIN zählt weiterhin jede Fassung.
- „Schon vorhanden“ nennt jetzt den Titel, der in der Bibliothek gefunden wurde.

### iPhone-App

- **Suchen:** Unter den Ergebnissen gibt es jetzt beide Wege, „Hörbuch wünschen“ (Audible, mit dem Suchbegriff) und „Musik wünschen“. Sind die Treffer Hörbücher, steht Hörbuch vorn.
- Beim Hörbuch-Wünschen steht bei „schon vorhanden“, was gefunden wurde, z. B. „In deiner Bibliothek ist schon „Todesurteil (ungekürzt)““.

## 09.12.2026

### iPhone-App

- **Hörposition:** Ein Netzabbruch gilt nicht mehr als „gehört“, es wird an derselben Stelle neu geladen. Fehler beim Melden an Audiobookshelf werden erkannt, die Stelle wird auf dem iPhone gemerkt und nachgetragen, aber nur, wenn sie neuer ist als die des Servers. Die Übergabe an den Fernseher schließt die Sitzung erst, wenn der Fernseher übernommen hat. Zwei schnelle Tipps starten nicht mehr doppelt, und Fehler beim Abspielen erscheinen überall, auch in CarPlay.
- Der Schlaf-Timer bleibt nach einer Pause nicht mehr hängen, die Hörzeit stimmt auch bei anderem Tempo, und nach einem Anruf geht es zuverlässig weiter. Das Bild einer Podcast-Folge wird erst nach Tonbeginn geholt.
- **Neu: Fortschrittsbalken und Restzeit** auf den Karten, der Hörbuch-Seite und im Player.
- **Neu: Nächster Teil der Reihe** wird am Ende eines Hörbuchs angeboten. Er startet nie von selbst; bei automatischem Laden liegt er schon vorab auf dem iPhone. Automatisch geladene Hörbücher werden gelöscht, wenn sie fertig gehört sind.
- **Neu: iPhone als Fernbedienung** für den Fernseher: Play/Pause, vor und zurück, Stelle setzen, zurückholen. Die Lautstärke lässt sich nicht steuern.
- **Neu: Hörstatistik** mit Jahresrückblick (Start → Profil → „Hörstatistik“). Gezählt wird nur auf dem iPhone, ohne Server-Dienst.
- **CarPlay ohne Netz:** „Geladen“ für Hörbücher und Musik, mehr als 60 Hörbücher je Bibliothek, „Keine Verbindung – Antippen zum Neuladen“ statt leerer Listen.
- **Downloads:** Hängen gebliebene Hörbücher werden beim Start fortgesetzt; eine gescheiterte Datei löscht nicht mehr das ganze Hörbuch.
- **Netzfehler** mit verständlichen Meldungen (Fehlerseite des Proxys, Anmeldung bei Audiobookshelf), Zeitgrenze 30 s, die Hörbuch-Seite lädt schneller. Hörbuch-Cover werden verkleinert abgerufen, der Bildspeicher ist begrenzt.
- **Suchen** findet auch Hörbücher.
- **Abmelden** fragt nach, stoppt die Wiedergabe und löscht beide Zugänge, auf Wunsch auch Downloads, Verlauf und Statistik.
- **Eigene Lesezeichen** setzen, anspringen und löschen (in der Kapitelliste). „Ist schon in deiner Bibliothek“ führt zum Hörbuch.
- Version und Build stehen im Profil-Menü. Symbol-Knöpfe haben Bezeichnungen für VoiceOver.
- Mediathek: Entfernen trifft immer den richtigen Titel, auch wenn die Playlist anderswo geändert wurde.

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
