import Foundation

/// Zugriff auf Audiobookshelf und auf den Dienst „Hörbuchwunsch“ (gleiche Adresse + `/wunsch-api`, gleiches Token).
@MainActor
public final class AudiobookshelfClient {
    public let server: URL
    let benutzer: String
    let passwort: String
    private var token: String?

    public init(server: URL, benutzer: String, passwort: String) {
        self.server = server
        self.benutzer = benutzer
        self.passwort = passwort
    }

    // MARK: Anmeldung und Anfragen

    /// Meldet sich an und merkt sich das Token. Prüft dabei auch die Zugangsdaten.
    @discardableResult
    public func anmelden() async throws -> String {
        var anfrage = URLRequest(url: adresse("/login"))
        anfrage.httpMethod = "POST"
        anfrage.setValue("application/json", forHTTPHeaderField: "Content-Type")
        anfrage.httpBody = try JSONSerialization.data(withJSONObject: ["username": benutzer, "password": passwort])
        anfrage.timeoutInterval = Self.warten
        let (daten, antwort) = try await URLSession.shared.data(for: anfrage)
        let code = (antwort as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            // Nur 401 heißt „falsches Passwort“; alles andere ist der Server oder die Adresse.
            throw ServerFehler(code == 401 ? "Audiobookshelf: Benutzername oder Passwort falsch."
                : code == 404 ? "Audiobookshelf wurde unter dieser Adresse nicht gefunden." : "Audiobookshelf meldet Fehler \(code). Bitte später noch einmal versuchen.")
        }
        struct Login: Decodable {
            struct Benutzer: Decodable { let token: String?; let accessToken: String? }
            let user: Benutzer
        }
        let benutzer = try JSONDecoder().decode(Login.self, from: daten).user
        // Das ältere Token läuft nicht ab und eignet sich daher auch für lange Streams.
        guard let neu = benutzer.token ?? benutzer.accessToken else { throw ServerFehler("Audiobookshelf hat kein Token geliefert.") }
        token = neu
        return neu
    }

    func aktuellesToken() async throws -> String {
        if let token { return token }
        return try await anmelden()
    }

    func adresse(_ pfad: String) -> URL { URL(string: server.absoluteString + pfad) ?? server }

    /// Sekunden ohne Antwort, nach denen eine Anfrage aufgibt (iOS wartet sonst eine Minute).
    static let warten: TimeInterval = 30

    /// Anfrage mit Token. Bei 401 wird genau einmal neu angemeldet, nie in einer Schleife.
    func sende(_ pfad: String, methode: String = "GET", json: [String: Any]? = nil) async throws -> (Data, Int) {
        for versuch in 0..<2 {
            let aktuell = try await aktuellesToken()
            var anfrage = URLRequest(url: adresse(pfad))
            anfrage.httpMethod = methode
            anfrage.timeoutInterval = Self.warten
            anfrage.setValue("Bearer \(aktuell)", forHTTPHeaderField: "Authorization")
            if let json {
                anfrage.httpBody = try JSONSerialization.data(withJSONObject: json)
                anfrage.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
            let (daten, antwort) = try await URLSession.shared.data(for: anfrage)
            let code = (antwort as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401, versuch == 0 { token = nil; continue }
            return (daten, code)
        }
        throw ServerFehler("Anmeldung bei Audiobookshelf abgelehnt.")
    }

    func hole<T: Decodable>(_ pfad: String, methode: String = "GET", json: [String: Any]? = nil) async throws -> T {
        let (daten, code) = try await sende(pfad, methode: methode, json: json)
        guard (200..<300).contains(code) else { throw Self.fehler(daten, code) }
        return try JSONDecoder().decode(T.self, from: daten)
    }

    static func fehler(_ daten: Data, _ code: Int) -> ServerFehler {
        struct Text: Decodable { let text: String? }
        if let text = try? JSONDecoder().decode(Text.self, from: daten).text { return ServerFehler(text) }
        return ServerFehler("Der Server meldet Fehler \(code).")
    }

    static func kodiert(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+?"))) ?? text
    }

    // MARK: Bibliothek

    /// Bibliotheken eines Typs: „book“ (Hörbücher) oder „podcast“.
    public func bibliotheken(typ: String = "book") async throws -> [Bibliothek] {
        struct Liste: Decodable { let libraries: [Bibliothek] }
        let liste: Liste = try await hole("/api/libraries")
        return liste.libraries.filter { $0.mediaType == typ }
    }

    // MARK: Podcasts

    /// Alle Folgen eines Podcasts, neueste zuerst.
    public func folgen(_ podcast: String) async throws -> [Folge] {
        struct Voll: Decodable { struct Medium: Decodable { let episodes: [Folge]? }; let media: Medium }
        let voll: Voll = try await hole("/api/items/\(podcast)?expanded=1")
        return (voll.media.episodes ?? []).sorted { ($0.datum ?? .distantPast) > ($1.datum ?? .distantPast) }
    }

    /// Neue, noch nicht fertig gehörte Folgen einer Podcast-Bibliothek.
    public func neueFolgen(in bibliothek: String, anzahl: Int = 20) async throws -> [Folge] {
        struct Liste: Decodable { let episodes: [Folge] }
        let liste: Liste = try await hole("/api/libraries/\(bibliothek)/recent-episodes?limit=\(anzahl)&page=0")
        return liste.episodes.sorted { ($0.datum ?? .distantPast) > ($1.datum ?? .distantPast) }
    }

    /// Neue Folgen aus allen Podcast-Bibliotheken.
    public func neueFolgen(anzahl: Int = 20) async throws -> [Folge] {
        var alle: [Folge] = []
        for b in try await bibliotheken(typ: "podcast") { alle += (try? await neueFolgen(in: b.id, anzahl: anzahl)) ?? [] }
        return Array(alle.sorted { ($0.datum ?? .distantPast) > ($1.datum ?? .distantPast) }.prefix(anzahl))
    }

    /// Podcasts im Apple-Verzeichnis suchen (über den eigenen Dienst).
    public func podcastSuche(_ text: String) async throws -> [PodcastTreffer] {
        struct Liste: Decodable { let treffer: [PodcastTreffer] }
        let liste: Liste = try await hole("/wunsch-api/podcast/suche?q=\(Self.kodiert(text))")
        return liste.treffer
    }

    public func podcastFavoriten() async throws -> [String] {
        struct Liste: Decodable { let favoriten: [String] }
        let liste: Liste = try await hole("/wunsch-api/podcast/favoriten")
        return liste.favoriten
    }

    public func podcastFavoritenSpeichern(_ ids: [String]) async throws {
        let (daten, code) = try await sende("/wunsch-api/podcast/favoriten", methode: "PUT", json: ["favoriten": ids])
        guard (200..<300).contains(code) else { throw Self.fehler(daten, code) }
    }

    public func podcastAbos() async throws -> PodcastAbos {
        try await hole("/wunsch-api/podcast")
    }

    /// Abonniert und lädt die neuesten 3 Folgen sofort; liefert die Audiobookshelf-ID.
    public func abonniere(_ feedUrl: String) async throws -> String {
        struct Antwort: Decodable { let absItemId: String }
        let antwort: Antwort = try await hole("/wunsch-api/podcast", methode: "POST", json: ["feedUrl": feedUrl, "ersteFolgen": 3])
        return antwort.absItemId
    }

    /// Beendet nur das automatische Laden; Podcast und Folgen bleiben in Audiobookshelf.
    public func abbestellen(_ absItemId: String) async throws {
        let (daten, code) = try await sende("/wunsch-api/podcast/\(absItemId)", methode: "DELETE")
        guard (200..<300).contains(code) else { throw Self.fehler(daten, code) }
    }

    /// Fortschritt je Folge (0…1, fertig = 1).
    public func folgenFortschritt() async throws -> [String: Double] {
        struct Ich: Decodable {
            struct Fortschritt: Decodable { let episodeId: String?; let progress: Double?; let isFinished: Bool? }
            let mediaProgress: [Fortschritt]?
        }
        let ich: Ich = try await hole("/api/me")
        var werte: [String: Double] = [:]
        for f in ich.mediaProgress ?? [] { if let id = f.episodeId { werte[id] = f.isFinished == true ? 1 : (f.progress ?? 0) } }
        return werte
    }

    /// Fortschritt-ID je Hörbuch, zum Entfernen aus „Weiterhören“.
    private var fortschritt: [String: String] = [:]

    /// Angefangene Hörbücher ohne die, die in Audiobookshelf ausgeblendet oder fertig sind.
    public func angefangen() async throws -> [Hoerbuch] {
        struct Liste: Decodable { let libraryItems: [Hoerbuch] }
        struct Ich: Decodable {
            struct Fortschritt: Decodable {
                let id: String
                let libraryItemId: String
                let hideFromContinueListening: Bool?
                let isFinished: Bool?
            }
            let mediaProgress: [Fortschritt]?
        }
        let liste: Liste = try await hole("/api/me/items-in-progress")
        let ich: Ich? = try? await hole("/api/me")
        var verborgen = Set<String>()
        for f in ich?.mediaProgress ?? [] {
            fortschritt[f.libraryItemId] = f.id
            if f.hideFromContinueListening == true || f.isFinished == true { verborgen.insert(f.libraryItemId) }
        }
        // Podcasts haben eigene „Neue Folgen“.
        return liste.libraryItems.filter { !verborgen.contains($0.id) && $0.mediaType != "podcast" }
    }

    /// IDs aller als fertig gehört markierten Hörbücher.
    public func fertigGehoert() async throws -> Set<String> {
        struct Ich: Decodable {
            struct Fortschritt: Decodable { let libraryItemId: String; let episodeId: String?; let isFinished: Bool? }
            let mediaProgress: [Fortschritt]?
        }
        let ich: Ich = try await hole("/api/me")
        // Gehörte Podcast-Folgen zählen nicht als „ganzer Eintrag gehört“.
        return Set((ich.mediaProgress ?? []).filter { $0.isFinished == true && $0.episodeId == nil }.map(\.libraryItemId))
    }

    /// Als gehört bzw. ungehört markieren (wie in Audiobookshelf).
    // MARK: Lesezeichen (Schlafmarken)

    /// Lesezeichen dieses Hörbuchs, älteste zuerst.
    public func lesezeichen(_ hoerbuch: String) async throws -> [Lesezeichen] {
        struct Ich: Decodable { let bookmarks: [Lesezeichen]? }
        let ich: Ich = try await hole("/api/me")
        return (ich.bookmarks ?? []).filter { $0.libraryItemId == hoerbuch }
    }

    public func lesezeichenSetzen(_ hoerbuch: String, zeit: Double, titel: String) async throws {
        let (daten, code) = try await sende("/api/me/item/\(hoerbuch)/bookmark", methode: "POST", json: ["time": Int(zeit), "title": titel])
        guard (200..<300).contains(code) else { throw Self.fehler(daten, code) }
    }

    public func lesezeichenLoeschen(_ hoerbuch: String, zeit: Double) async throws {
        _ = try await sende("/api/me/item/\(hoerbuch)/bookmark/\(Int(zeit))", methode: "DELETE")
    }

    public func markiere(_ hoerbuch: String, folge: String? = nil, gehoert: Bool) async throws {
        let json: [String: Any] = gehoert ? ["isFinished": true] : ["isFinished": false, "progress": 0, "currentTime": 0]
        let (daten, code) = try await sende("/api/me/progress/\(hoerbuch)" + (folge.map { "/\($0)" } ?? ""), methode: "PATCH", json: json)
        guard (200..<300).contains(code) else { throw Self.fehler(daten, code) }
    }

    /// Wie „Nicht in Weiterhören anzeigen“ in Audiobookshelf.
    public func ausWeiterhoerenEntfernen(_ hoerbuch: String) async throws {
        guard let id = fortschritt[hoerbuch] else { throw ServerFehler("Kein Fortschritt zu diesem Hörbuch gefunden.") }
        let (daten, code) = try await sende("/api/me/progress/\(id)/remove-from-continue-listening")
        guard (200..<300).contains(code) else { throw Self.fehler(daten, code) }
    }

    /// Vorschläge von Audible passend zum Hörverlauf (Dienst „Hörbuchwunsch“). Leer, solange der Dienst sie nicht anbietet.
    public func kategorien() async throws -> [Kategorie] {
        struct Liste: Decodable { let kategorien: [Kategorie] }
        let liste: Liste = try await hole("/wunsch-api/kategorien")
        return liste.kategorien
    }

    /// Beliebte oder neue Hörbücher einer Kategorie.
    public func stoebern(_ kategorie: String, neueste: Bool, neu: Bool = false) async throws -> [BuchTreffer] {
        struct Liste: Decodable { let treffer: [BuchTreffer] }
        let pfad = "/wunsch-api/stoebern?kategorie=\(Self.kodiert(kategorie))&sortierung=\(neueste ? "neu" : "beliebt")" + (neu ? "&neu=1" : "")
        let liste: Liste = try await hole(pfad)
        return liste.treffer
    }

    public func entdecken(neu: Bool = false) async throws -> [BuchTreffer] {
        struct Liste: Decodable { let treffer: [BuchTreffer] }
        let liste: Liste = try await hole("/wunsch-api/entdecken" + (neu ? "?neu=1" : ""))
        return liste.treffer
    }

    /// Seitenweise; optional neueste zuerst und nach Genre gefiltert.
    public func hoerbuecher(in bibliothek: String, seite: Int, anzahl: Int = 60, neuesteZuerst: Bool = false, genre: String? = nil) async throws -> [Hoerbuch] {
        struct Liste: Decodable { let results: [Hoerbuch] }
        var pfad = "/api/libraries/\(bibliothek)/items?limit=\(anzahl)&page=\(seite)&minified=1"
        pfad += neuesteZuerst ? "&sort=addedAt&desc=1" : "&sort=media.metadata.title"
        if let genre {
            // Audiobookshelf erwartet den Filterwert Base64-kodiert.
            let wert = Data(genre.utf8).base64EncodedString().addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            pfad += "&filter=genres.\(wert)"
        }
        let liste: Liste = try await hole(pfad)
        return liste.results
    }

    /// Alle Hörbücher eines Autors („authors“, ID), Sprechers („narrators“, Name) oder einer Reihe („series“, ID).
    /// Reihen nach Teil sortiert, sonst nach Titel.
    public func hoerbuecher(in bibliothek: String, filter art: String, wert: String) async throws -> [Hoerbuch] {
        struct Liste: Decodable { let results: [Hoerbuch] }
        let w = Data(wert.utf8).base64EncodedString().addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let liste: Liste = try await hole("/api/libraries/\(bibliothek)/items?limit=500&minified=1&sort=media.metadata.title&filter=\(art).\(w)")
        guard art == "series" else { return liste.results }
        func teil(_ h: Hoerbuch) -> Double { Double(h.media.metadata.seriesName?.split(separator: "#").last.map { String($0).trimmingCharacters(in: .whitespaces) } ?? "") ?? .infinity }
        return liste.results.sorted { teil($0) < teil($1) }
    }

    public func genres(in bibliothek: String) async throws -> [String] {
        struct Filter: Decodable { let genres: [String]? }
        let filter: Filter = try await hole("/api/libraries/\(bibliothek)/filterdata")
        return (filter.genres ?? []).sorted { $0.localizedCompare($1) == .orderedAscending }
    }

    public func suche(in bibliothek: String, nach text: String) async throws -> [Hoerbuch] {
        struct Ergebnis: Decodable {
            struct Treffer: Decodable { let libraryItem: Hoerbuch }
            let book: [Treffer]?
            let podcast: [Treffer]?   // Podcast-Bibliotheken liefern ihre Treffer hier
        }
        let ergebnis: Ergebnis = try await hole("/api/libraries/\(bibliothek)/search?q=\(Self.kodiert(text))")
        return ((ergebnis.book ?? []) + (ergebnis.podcast ?? [])).map(\.libraryItem)
    }

    /// Dateien, Kapitel und Länge eines Hörbuchs zum Herunterladen.
    public struct Dateiliste: Sendable {
        public let dateien: [(ino: String, endung: String, dauer: Double)]
        public let kapitel: [Kapitel]
        public let dauer: Double?
    }

    public func dateien(_ id: String) async throws -> Dateiliste {
        struct Voll: Decodable {
            struct Medium: Decodable {
                struct Audio: Decodable {
                    struct Meta: Decodable { let ext: String? }
                    let ino: String
                    let index: Int?
                    let duration: Double?
                    let exclude: Bool?
                    let invalid: Bool?
                    let metadata: Meta?
                }
                let audioFiles: [Audio]?
                let chapters: [Kapitel]?
                let duration: Double?
            }
            let media: Medium
        }
        let voll: Voll = try await hole("/api/items/\(id)?expanded=1")
        let dateien = (voll.media.audioFiles ?? [])
            .filter { $0.exclude != true && $0.invalid != true }
            .sorted { ($0.index ?? 0) < ($1.index ?? 0) }
            .map { (ino: $0.ino, endung: ($0.metadata?.ext ?? ".mp3").trimmingCharacters(in: CharacterSet(charactersIn: ".")), dauer: $0.duration ?? 0) }
        return Dateiliste(dateien: dateien, kapitel: voll.media.chapters ?? [], dauer: voll.media.duration)
    }

    /// Meldet eine (offline gehörte) Stelle an Audiobookshelf.
    public func fortschrittMelden(_ id: String, folge: String? = nil, zeit: Double, dauer: Double) async throws {
        let (daten, code) = try await sende("/api/me/progress/\(id)" + (folge.map { "/\($0)" } ?? ""), methode: "PATCH",
                                            json: ["currentTime": zeit, "duration": dauer, "progress": dauer > 0 ? min(zeit / dauer, 1) : 0])
        if code == 404 { throw EintragFehlt() }
        guard (200..<300).contains(code) else { throw Self.fehler(daten, code) }
    }

    /// Hörstände aller angefangenen und gehörten Einträge; Schlüssel ist die Folge, sonst das Hörbuch.
    public func hoerstaende() async throws -> [String: Hoerstand] {
        struct Ich: Decodable { let mediaProgress: [Hoerstand]? }
        let ich: Ich = try await hole("/api/me")
        var werte: [String: Hoerstand] = [:]
        for s in ich.mediaProgress ?? [] { werte[s.episodeId ?? s.libraryItemId] = s }
        return werte
    }

    /// Hörbuch oder Folge gibt es in Audiobookshelf nicht mehr (z. B. gelöscht oder nach neuem Einlesen mit neuer ID).
    public struct EintragFehlt: Error {}

    /// Hörstand eines Eintrags; nil, wenn Audiobookshelf noch keinen kennt.
    public func hoerstand(_ id: String, folge: String? = nil) async throws -> Hoerstand? {
        let (daten, code) = try await sende("/api/me/progress/\(id)" + (folge.map { "/\($0)" } ?? ""))
        if code == 404 { return nil }
        guard (200..<300).contains(code) else { throw Self.fehler(daten, code) }
        return try JSONDecoder().decode(Hoerstand.self, from: daten)
    }

    /// `stand` (updatedAt) macht die Adresse neu, wenn sich das Cover ändert; sonst zeigt iOS das alte aus dem Zwischenspeicher.
    /// `breite` in Pixeln: Audiobookshelf verkleinert selbst; das Original hat oft mehrere Megabyte.
    public func coverURL(_ id: String, stand: Double? = nil, breite: Int = 600) -> URL? {
        token.map { adresse("/api/items/\(id)/cover?token=\($0)&width=\(breite)" + (stand.map { "&ts=\(Int($0))" } ?? "")) }
    }

    // MARK: Wiedergabe

    public func starte(_ id: String, folge: String? = nil) async throws -> HoerbuchSitzung {
        try await hole("/api/items/\(id)/play" + (folge.map { "/\($0)" } ?? ""), methode: "POST", json: [
            "deviceInfo": ["clientName": "Ohrregal", "deviceId": geraeteId],
            "forceDirectPlay": true,
            "mediaPlayer": "AVPlayer",
            "supportedMimeTypes": ["audio/mpeg", "audio/mp4", "audio/x-m4a", "audio/aac", "audio/flac", "audio/x-m4b"],
        ])
    }

    /// Meldet die Hörposition; mit `schliessen` endet die Sitzung.
    /// Wirft `SitzungUnbekannt`, wenn Audiobookshelf die Sitzung nicht mehr kennt (404), und bei jedem anderen Fehlerstatus.
    public func synchronisiere(_ sitzung: String, zeit: Double, gehoert: Double, dauer: Double, schliessen: Bool) async throws {
        let (daten, code) = try await sende("/api/session/\(sitzung)/\(schliessen ? "close" : "sync")", methode: "POST",
                                            json: ["currentTime": zeit, "timeListened": gehoert, "duration": dauer])
        if code == 404 { throw SitzungUnbekannt() }
        guard (200..<300).contains(code) else { throw Self.fehler(daten, code) }
    }

    public func dateiURL(_ pfad: String) async throws -> URL {
        let aktuell = try await aktuellesToken()
        return adresse(pfad + (pfad.contains("?") ? "&" : "?") + "token=\(aktuell)")
    }

    private var geraeteId: String {
        if let id = UserDefaults.standard.string(forKey: "geraeteId") { return id }
        let neu = UUID().uuidString
        UserDefaults.standard.set(neu, forKey: "geraeteId")
        return neu
    }

    // MARK: Hörbücher suchen und wünschen

    /// Sucht direkt im Audible-Katalog (Deutschland) per Stichwort: Titel, Autor und Reihe zugleich.
    /// Bei keinem Treffer wird ein Tippfehler über Audibles Vorschläge korrigiert.
    public func sucheBuecher(_ text: String, korrigieren: Bool = true) async throws -> [BuchTreffer] {
        var gesehen = Set<String>()
        let liste = try await AudibleKatalog.suche(text).filter { gesehen.insert($0.id).inserted }
        // Enthält kein Treffer alle Suchwörter („michael peinkover“ findet nur andere Michaels), ist wohl ein Tippfehler drin:
        // mit Audibles Vorschlag noch einmal suchen.
        let einfach = { (s: String) in s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let woerter = einfach(text).split(separator: " ")
        let passt = liste.contains { t in
            let alles = einfach([t.title, t.author, t.narrator, t.series?.first?.series].compactMap { $0 }.joined(separator: " "))
            return woerter.allSatisfy { alles.contains($0) }
        }
        if !passt, korrigieren, let neu = await AudibleKatalog.vorschlag(text), einfach(neu) != einfach(text) {
            let besser = try await sucheBuecher(neu, korrigieren: false)
            if !besser.isEmpty { return besser }
        }
        // Audible sortiert nach Beliebtheit; nah am Suchtext (Titel oder Autor) kommt trotzdem nach oben.
        var wert: [String: Double] = [:]
        for t in liste { wert[t.id] = max(Unscharf.aehnlichkeit(text, t.title ?? ""), Unscharf.aehnlichkeit(text, t.author ?? "")) }
        let stelle = Dictionary(uniqueKeysWithValues: liste.enumerated().map { ($1.id, $0) })
        return liste.sorted { a, b in
            let wa = wert[a.id] ?? 0, wb = wert[b.id] ?? 0
            return wa != wb ? wa > wb : (stelle[a.id] ?? 0) < (stelle[b.id] ?? 0)
        }
    }

    public func wuensche() async throws -> [Wunsch] {
        struct Liste: Decodable { let wuensche: [Wunsch] }
        let liste: Liste = try await hole("/wunsch-api/wunsch")
        return liste.wuensche
    }

    public enum WunschErgebnis: Sendable {
        case angenommen(Wunsch)
        /// titel: was in der Bibliothek gefunden wurde (kann eine andere Fassung sein, z. B. Lesung statt Hörspiel)
        case schonVorhanden(absItemId: String?, titel: String?)
    }

    public func wuensche(_ treffer: BuchTreffer) async throws -> WunschErgebnis {
        // Gesucht wird bei Audible Deutschland, daher Sprache Deutsch.
        var json: [String: Any] = ["titel": treffer.title ?? "", "autor": treffer.author ?? "", "sprache": "de"]
        json["asin"] = treffer.asin
        json["sprecher"] = treffer.narrator
        json["reihe"] = treffer.series?.first?.series
        json["teil"] = treffer.series?.first?.sequence
        json["laufzeitMin"] = treffer.duration.map { Int($0) }
        json["coverUrl"] = treffer.cover
        let (daten, code) = try await sende("/wunsch-api/wunsch", methode: "POST", json: json)
        switch code {
        case 200, 201: return .angenommen(try JSONDecoder().decode(Wunsch.self, from: daten))
        case 409:
            struct Vorhanden: Decodable { let absItemId: String?; let titel: String? }
            let v = try? JSONDecoder().decode(Vorhanden.self, from: daten)
            return .schonVorhanden(absItemId: v?.absItemId, titel: v?.titel)
        default: throw Self.fehler(daten, code)
        }
    }

    /// Ein einzelnes Hörbuch, z. B. nach dem Antippen einer Push-Nachricht.
    public func hoerbuch(_ id: String) async throws -> Hoerbuch {
        try await hole("/api/items/\(id)?expanded=1")
    }

    /// Gerät für Push-Nachrichten anmelden (`umgebung`: „produktion“ oder „sandbox“).
    public func meldeGeraet(_ token: String, umgebung: String) async throws {
        let (daten, code) = try await sende("/wunsch-api/geraet", methode: "POST", json: ["apnsToken": token, "umgebung": umgebung])
        guard (200..<300).contains(code) else { throw Self.fehler(daten, code) }
    }

    public func geraetAbmelden(_ token: String) async throws {
        let (daten, code) = try await sende("/wunsch-api/geraet/\(token)", methode: "DELETE")
        guard (200..<300).contains(code) else { throw Self.fehler(daten, code) }
    }

    /// Reihe folgen: fehlende und künftige Teile werden automatisch gewünscht.
    public func folgeReihe(_ treffer: BuchTreffer) async throws {
        guard let reihe = treffer.series?.first?.series else { throw ServerFehler("Dieses Hörbuch gehört zu keiner Reihe.") }
        var json: [String: Any] = ["reihe": reihe, "autor": treffer.author ?? "", "sprache": "de"]
        json["asin"] = treffer.asin
        let (daten, code) = try await sende("/wunsch-api/reihe", methode: "POST", json: json)
        guard (200..<300).contains(code) else { throw Self.fehler(daten, code) }
    }

    public func reihen() async throws -> [GefolgteReihe] {
        struct Liste: Decodable { let reihen: [GefolgteReihe] }
        let liste: Liste = try await hole("/wunsch-api/reihe")
        return liste.reihen
    }

    public func reiheEntfolgen(_ id: String) async throws {
        let (daten, code) = try await sende("/wunsch-api/reihe/\(id)", methode: "DELETE")
        guard (200..<300).contains(code) else { throw Self.fehler(daten, code) }
    }

    public func zurueckziehen(_ id: String) async throws {
        let (daten, code) = try await sende("/wunsch-api/wunsch/\(id)", methode: "DELETE")
        guard (200..<300).contains(code) else { throw Self.fehler(daten, code) }
    }

    public func erneutSuchen(_ id: String) async throws {
        let (daten, code) = try await sende("/wunsch-api/wunsch/\(id)/erneut", methode: "POST")
        guard (200..<300).contains(code) else { throw Self.fehler(daten, code) }
    }
}
