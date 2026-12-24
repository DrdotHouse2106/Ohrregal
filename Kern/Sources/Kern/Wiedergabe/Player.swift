import AVFoundation
import MediaPlayer
import Observation
#if canImport(UIKit)
import UIKit
#endif

/// Was gerade läuft, unabhängig davon, ob Musik oder Hörbuch.
public struct Anzeige: Equatable, Sendable {
    public let titel: String
    public let untertitel: String
    public let cover: URL?
    public let dauer: Double
}

/// Spielt Musik von Navidrome und Hörbücher von Audiobookshelf.
/// Meldet sich bei Sperrbildschirm, Kopfhörern, CarPlay und Watch.
@MainActor @Observable
public final class Player {
    public private(set) var warteschlange: [Titel] = []
    public private(set) var index = 0
    public private(set) var spielt = false
    /// Bei Hörbüchern die Zeit im ganzen Buch.
    public private(set) var zeit: Double = 0
    public private(set) var anzeige: Anzeige?
    public private(set) var istHoerbuch = false
    public private(set) var istRadio = false
    public private(set) var kapitel: [Kapitel] = []
    public private(set) var schlafenUm: Date?
    public private(set) var schlafenAmKapitelende = false
    public var fehler: String?

    /// Autoplay wie bei Apple Music: Läuft die Warteschlange aus, geht es mit ähnlichen Titeln weiter.
    public var autoplay: Bool = UserDefaults.standard.object(forKey: "autoplay") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoplay, forKey: "autoplay") }
    }
    @ObservationIgnored private var autoplayLaeuft = false
    /// Eigenes Radio: Am Ende der Liste geht es mit denselben Titeln neu gemischt weiter.
    @ObservationIgnored private var radioTitel: [Titel] = []

    /// Geschwindigkeit für Hörbücher.
    public var tempo: Float = UserDefaults.standard.object(forKey: "tempo") as? Float ?? 1 {
        didSet {
            UserDefaults.standard.set(tempo, forKey: "tempo")
            guard istHoerbuch else { return }
            Protokoll.geteilt.merke("tempo", art: protokollArt, position: zeit, wert: String(tempo), id: hoerbuchId, name: anzeige?.titel)
            player.defaultRate = tempo
            if spielt { player.rate = tempo }
            zeitInfo()
        }
    }

    public var aktuell: Titel? { !istHoerbuch && warteschlange.indices.contains(index) ? warteschlange[index] : nil }
    public var dauer: Double { anzeige?.dauer ?? 0 }
    public var aktuellesKapitel: Kapitel? { kapitel.last { $0.start <= zeit + 0.5 } }

    @ObservationIgnored public var client: NavidromeClient?
    @ObservationIgnored public var hoerbuchClient: AudiobookshelfClient?
    @ObservationIgnored private let player = AVQueuePlayer()
    /// Abspielbare Dateien mit ihrem Beginn im Gesamtverlauf (Musik: immer 0).
    @ObservationIgnored private var spuren: [(url: URL, start: Double)] = []
    @ObservationIgnored private var stellen: [ObjectIdentifier: Int] = [:]
    @ObservationIgnored private var spur = 0
    @ObservationIgnored private var sitzung: String?
    /// Woher die laufende Musik kommt (für das Hörprotokoll), z. B. „Mix: Dein Mix“.
    @ObservationIgnored private var quelle: String?
    @ObservationIgnored private var letzterStart: String?
    @ObservationIgnored private var hoerbuchId: String?
    @ObservationIgnored private var folgeId: String?
    @ObservationIgnored private var sender: Sender?
    @ObservationIgnored private var podcastName: String?

    /// „7. Nov.“, mit Jahr, wenn es nicht dieses ist.
    nonisolated static func datumText(_ d: Date) -> String {
        let diesesJahr = Calendar.current.isDate(d, equalTo: .now, toGranularity: .year)
        return d.formatted(diesesJahr ? .dateTime.day().month(.abbreviated) : .dateTime.day().month(.abbreviated).year())
    }
    @ObservationIgnored private var gehoertSeitSync: Double = 0
    @ObservationIgnored private var beobachter: [Any] = []

    public init() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        #endif
        beobachter.append(player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] zeit in
            MainActor.assumeIsolated { self?.tick(zeit.seconds.isFinite ? zeit.seconds : 0) }
        })
        beobachter.append(player.observe(\.currentItem) { [weak self] _, _ in
            Task { @MainActor in self?.eintragGewechselt() }
        })
        beobachter.append(player.observe(\.timeControlStatus) { [weak self] p, _ in
            let status = p.timeControlStatus
            Task { @MainActor in
                self?.laeuftGeaendert(status != .paused)
                if status == .playing { self?.tonKommt() }
            }
        })
        beobachter.append(NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] meldung in
            guard let eintrag = meldung.object as? AVPlayerItem else { return }
            let schluessel = ObjectIdentifier(eintrag)
            Task { @MainActor in self?.gehoert(schluessel) }
        })
        // „Konnte nicht zu Ende spielen“ zählt nur nahe am Schluss als Ende: Bei manchen Dateien (z. B. Pinchflat-m4a) ist die
        // angegebene Länge minimal größer als der Ton. Mitten in der Datei ist es ein Netzabbruch, dann wird neu geladen.
        beobachter.append(NotificationCenter.default.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] meldung in
            guard let eintrag = meldung.object as? AVPlayerItem else { return }
            let schluessel = ObjectIdentifier(eintrag)
            let sekunden = eintrag.currentTime().seconds
            Task { @MainActor in self?.abgebrochen(schluessel, bei: sekunden.isFinite ? sekunden : 0) }
        })
        #if os(iOS)
        // Anruf, Siri oder Navigationsansage: danach weiterspielen wie Apple Music.
        beobachter.append(NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] meldung in
            let info = meldung.userInfo
            let beginn = (info?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            let weiter = AVAudioSession.InterruptionOptions(rawValue: info?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0).contains(.shouldResume)
            let grund = info?[AVAudioSessionInterruptionReasonKey] as? UInt
            MainActor.assumeIsolated {
                if beginn { self?.pauseGrund = "unterbrechung" + (grund.map { ":\($0)" } ?? "") }
                // Ende der Unterbrechung ins Hörprotokoll: Ohne „weiter“ bleibt die Wiedergabe angehalten.
                if !beginn, let self { Protokoll.geteilt.merke("unterbrechung_ende", art: self.protokollArt, position: self.zeit,
                                                              wert: weiter ? "weiter" : "ohne", id: self.hoerbuchId) }
                self?.unterbrochen(beginn: beginn, weiter: weiter)
            }
        })
        // Ausgabe gewechselt (z. B. Auto getrennt): iOS hält dann selbst an. Grund fürs Hörprotokoll merken.
        beobachter.append(NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] meldung in
            let grund = meldung.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
            MainActor.assumeIsolated { self?.pauseGrund = "ausgabe:\(grund)" }
        })
        #endif
        fernsteuerung()
    }

    @ObservationIgnored private var liefVorUnterbrechung = false

    private func unterbrochen(beginn: Bool, weiter: Bool) {
        if beginn {
            liefVorUnterbrechung = spielt || player.rate > 0
            if liefVorUnterbrechung { endeAbwarten() }
        } else {
            let lief = liefVorUnterbrechung
            liefVorUnterbrechung = false
            if lief && weiter { fortsetzen() }
        }
    }

    /// Manchmal meldet iOS das Ende einer Unterbrechung nie (beobachtet mit AirPods und CarPlay, kurze Ansagen).
    /// Dann selbst fortsetzen, sobald niemand anderes mehr Ton ausgibt, höchstens 2 Minuten lang alle 5 Sekunden.
    /// Ein Anruf hält die Tonausgabe belegt, dann scheitert das Aktivieren und es wird weiter gewartet.
    private func endeAbwarten() {
        #if os(iOS)
        Task { @MainActor [weak self] in
            for _ in 0..<24 {
                try? await Task.sleep(for: .seconds(5))
                guard let self, self.liefVorUnterbrechung, !self.spielt else { return }
                let ton = AVAudioSession.sharedInstance()
                guard !ton.secondaryAudioShouldBeSilencedHint, (try? ton.setActive(true)) != nil else { continue }
                self.liefVorUnterbrechung = false
                Protokoll.geteilt.merke("unterbrechung_ende", art: self.protokollArt, position: self.zeit, wert: "selbst", id: self.hoerbuchId)
                self.fortsetzen()
                return
            }
        }
        #endif
    }

    // MARK: Starten

    /// Laufnummer der Starts: Jeder Start zählt hoch; ein älterer, der noch auf den Server wartet, gibt dann auf.
    /// Sonst öffnen zwei schnelle Tipps zwei Sitzungen.
    @ObservationIgnored private var lauf = 0

    /// Eigenes Radio aus einer Wiedergabeliste: endlos und immer neu gemischt.
    public func spieleRadio(_ liste: Playlist, quelle: String = "Radio") async {
        guard let client, let titel = try? await client.playlist(liste.id)?.entry else { return }
        let gut = Mixe.bereinigt(titel)
        let auswahl = gut.isEmpty ? titel : gut
        spiele(auswahl.shuffled(), quelle: "\(quelle): \(liste.name)")
        radioTitel = auswahl
    }

    public func spiele(_ titel: [Titel], ab start: Int = 0, quelle: String? = nil, zeit: Double = 0) {
        autoplayAb = nil
        radioTitel = []
        guard let client, !titel.isEmpty else { return }
        statistikBuchen()
        lauf += 1
        naechsterTeil = nil
        folgenListe = []
        naechsteFolge = nil   // sonst stand bei Musik noch „Als Nächstes: <Podcast-Folge>“
        self.quelle = quelle
        beendeHoerbuch()
        istHoerbuch = false
        istRadio = false
        kapitel = []
        warteschlange = titel
        wartetSeit = Date()
        spuren = titel.map { (Offline.geteilt.datei(fuerTitel: $0.id) ?? client.streamURL($0.id), 0) }
        player.defaultRate = 1
        lade(ab: start, zeit: zeit)
        player.play()
        knoepfe()
    }

    /// Internetradio: ein endloser Stream ohne Warteschlange.
    public func spiele(sender: Sender) {
        guard let url = URL(string: sender.streamUrl) else { return }
        statistikBuchen()
        lauf += 1
        naechsterTeil = nil
        beendeHoerbuch()
        istHoerbuch = false
        istRadio = true
        self.sender = sender
        folgenListe = []
        kapitel = []
        warteschlange = []
        spuren = [(url, 0)]
        anzeige = Anzeige(titel: sender.name, untertitel: "Internetradio", cover: sender.bild.flatMap(URL.init(string:)), dauer: 0)
        player.defaultRate = 1
        Protokoll.geteilt.merke("start", art: "musik", quelle: "Internetradio", id: sender.id, name: sender.name)
        lade(ab: 0, zeit: 0)
        player.play()
        knoepfe()
        nowPlaying()
    }

    /// Startet ein Hörbuch an der zuletzt gehörten Stelle.
    /// Ist es geladen, spielt es von der Datei auf dem iPhone, auch ohne Verbindung zum Server.
    public func spiele(hoerbuch: Hoerbuch) async {
        await starte(id: hoerbuch.id, titel: hoerbuch.titel, autor: hoerbuch.autor, hoerbuch: hoerbuch)
    }

    /// Podcast-Folge an der zuletzt gehörten Stelle (nur vom Server, Fortschritt je Folge).
    public func spiele(folge: Folge, podcast: String, podcastTitel: String) async {
        await starte(id: podcast, titel: folge.titel, autor: podcastTitel, folge: folge.id, datum: folge.datum)
    }

    /// Geladene Podcast-Folge (aus „Geladen“).
    public func spiele(geladeneFolge h: OfflineHoerbuch) async {
        guard let podcast = h.podcast else { return }
        await starte(id: podcast, titel: h.titel, autor: h.autor, folge: h.id)
    }

    /// Geladenes Hörbuch oder geladene Folge (aus „Geladen“, auch ohne Verbindung zum Server).
    public func spiele(geladenes h: OfflineHoerbuch) async {
        if h.podcast != nil { await spiele(geladeneFolge: h) } else { await starte(id: h.id, titel: h.titel, autor: h.autor) }
    }

    /// `ab`: feste Stelle statt der von Audiobookshelf (z. B. beim Zurückholen vom Fernseher).
    private func starte(id: String, titel: String, autor: String, hoerbuch: Hoerbuch? = nil, folge: String? = nil, datum: Date? = nil,
                        ab stelle: Double? = nil) async {
        guard let abs = hoerbuchClient else { return }
        statistikBuchen()
        lauf += 1
        let nummer = lauf
        fehler = nil
        naechsterTeil = nil
        wartetSeit = Date()
        beendeHoerbuch()
        pauseGrund = "wechsel"
        player.pause()
        bildOffen = nil
        // Geladene Podcast-Folgen liegen unter der ID der Folge.
        let offline = Offline.geteilt.hoerbuch(folge ?? id)
        // Offen gebliebene Stelle dieses Hörbuchs zuerst melden, damit die Sitzung an der richtigen Stelle beginnt.
        await Offline.geteilt.nachtragen(abs, nur: folge ?? id)
        guard nummer == lauf else { return }
        do {
            // Sitzung beim Server: für Fortschritt und Statistik. Ohne Verbindung geht es mit der Datei weiter.
            var neu: HoerbuchSitzung?
            do { neu = try await abs.starte(id, folge: folge) } catch { if offline == nil { throw error } }
            var dateien: [(url: URL, start: Double)] = []
            if let offline {
                dateien = offline.dateien.map { (Offline.pfad(offline, $0), $0.start) }
            } else if let neu {
                for s in neu.audioTracks.sorted(by: { $0.startOffset < $1.startOffset }) {
                    dateien.append((try await abs.dateiURL(s.contentUrl), s.startOffset))
                }
            }
            // Inzwischen wurde etwas anderes gestartet: die eben geöffnete Sitzung wieder schließen.
            guard nummer == lauf else {
                if let neu { verwirf(neu, abs) }
                return
            }
            guard !dateien.isEmpty else { throw ServerFehler("Das Hörbuch hat keine abspielbaren Dateien.") }
            sitzung = neu?.id
            hoerbuchId = id
            folgeId = folge
            naechsteFolge = nil
            if folge == nil { folgenListe = [] }
            endeGemeldet = false
            schlafFrage = folge == nil ? Schlafmarken.offeneFrage(id) : nil
            if let folge { Task { await naechsteBestimmen(podcast: id, folge: folge) } }
            istHoerbuch = true
            istRadio = false
            warteschlange = []
            kapitel = neu?.chapters ?? offline?.kapitel ?? []
            spuren = dateien
            podcastName = folge != nil ? autor : nil
            // Reihe für die Hörstatistik (steht nur in der vollen Form des Hörbuchs).
            reihe = nil
            if folge == nil {
                Task {
                    let name = (try? await abs.hoerbuch(id))?.media.metadata.reihen.first?.name
                    if nummer == lauf { reihe = name }
                }
            }
            // Bei Folgen das Datum dazu („Lee · 7. Nov.“), auch auf Sperrbildschirm und CarPlay.
            let mitDatum = ([autor] + [datum.map(Self.datumText)].compactMap { $0 }).filter { !$0.isEmpty }.joined(separator: " · ")
            anzeige = Anzeige(titel: folge != nil ? titel : neu?.displayTitle ?? titel, untertitel: folge != nil ? mitDatum : neu?.displayAuthor ?? autor,
                              cover: folge.flatMap { FolgenBild.vorhanden($0) } ?? abs.coverURL(id, breite: 1000), dauer: neu?.duration ?? offline?.dauer ?? 0)
            // Eigenes Bild der Folge (steckt in der Datei) erst holen, wenn der Ton läuft: Der zweite Abruf derselben
            // Datei bremst sonst den Start.
            if let folge, FolgenBild.vorhanden(folge) == nil, let quelle = dateien.first?.url { bildOffen = (folge, quelle) }
            let start = stelle ?? neu?.currentTime ?? offline?.position ?? 0
            player.defaultRate = tempo
            Protokoll.geteilt.merke("start", art: folge != nil ? "podcast" : "hoerbuch", position: start, dauer: anzeige?.dauer,
                                    quelle: offline != nil ? "Geladen" : nil, id: folge ?? id, name: titel, urheber: autor)
            lade(ab: spuren.lastIndex { $0.start <= start } ?? 0, zeit: start)
            player.play()
            knoepfe()
            nowPlaying()
            // Was man hört, kommt automatisch aufs iPhone.
            if offline == nil, let hoerbuch, Offline.geteilt.hoerbuecherAutomatisch {
                Task { try? await Offline.geteilt.lade(hoerbuch: hoerbuch, abs, automatisch: true) }
            }
            // Was sonst noch offen ist (andere Hörbücher), nebenbei nachtragen.
            Task { await Offline.geteilt.nachtragen(abs) }
        } catch {
            if nummer == lauf { fehler = error.deutsch }
        }
    }

    /// Schließt eine Sitzung, die nicht gebraucht wird (ein neuerer Start war schneller).
    private func verwirf(_ s: HoerbuchSitzung, _ abs: AudiobookshelfClient) {
        Task { try? await abs.synchronisiere(s.id, zeit: s.currentTime ?? 0, gehoert: 0, dauer: s.duration, schliessen: true) }
    }

    /// Vom Fernseher zurückholen: am iPhone an derselben Stelle weiterspielen.
    public func uebernimm(_ s: Fernseher.Stand) async {
        switch s.art {
        case "musik":
            guard !s.liste.isEmpty else { return }
            spiele(s.liste, ab: min(max(s.index, 0), s.liste.count - 1), quelle: "Fernseher", zeit: s.position)
        case "hoerbuch":
            guard let id = s.id else { return }
            await starte(id: id, titel: s.titel, autor: s.untertitel, folge: s.folge, ab: s.position)
        case "radio":
            if let url = s.url { spiele(sender: Sender(id: s.id ?? url, name: s.titel, streamUrl: url)) }
        default:
            break
        }
    }

    /// Bild der laufenden Folge, das nach dem Tonbeginn geholt wird.
    @ObservationIgnored private var bildOffen: (folge: String, quelle: URL)?

    // MARK: Fernseher

    /// Was gerade läuft, zum Übergeben an die TV-App (nur IDs und Stellen; die Zugänge hat der Fernseher selbst).
    public var uebergabe: [String: Any]? {
        if istRadio, let s = sender { return ["art": "radio", "id": s.id, "name": s.name, "url": s.streamUrl] }
        if istHoerbuch, let id = hoerbuchId {
            var j: [String: Any] = ["art": "hoerbuch", "id": id]
            j["folge"] = folgeId
            return j
        }
        guard !warteschlange.isEmpty else { return nil }
        return ["art": "musik", "ab": index, "zeit": zeit, "titel": warteschlange.map { t -> [String: Any] in
            ["id": t.id, "titel": t.title, "kuenstler": t.artist ?? "", "album": t.album ?? "", "cover": t.coverArt ?? NSNull(), "dauer": t.duration ?? 0]
        }]
    }

    /// Hält an und meldet die Hörstelle sofort an Audiobookshelf, damit der Fernseher genau dort weitermacht.
    /// Die Sitzung bleibt offen, bis der Fernseher übernommen hat (`abgegeben`): Scheitert die Übergabe, geht es am iPhone weiter.
    /// Wirft, wenn die Stelle nicht gemeldet werden konnte; der Fernseher würde sonst an einer alten Stelle beginnen.
    public func abgeben() async throws {
        pauseGrund = "fernseher"
        player.pause()
        guard istHoerbuch, let abs = hoerbuchClient, let id = hoerbuchId else { return }
        let stelle = zeit, laenge = dauer, gehoert = gehoertSeitSync
        gehoertSeitSync = 0
        if let s = sitzung {
            do {
                try await abs.synchronisiere(s, zeit: stelle, gehoert: gehoert, dauer: laenge, schliessen: false)
                return
            } catch is SitzungUnbekannt {
                if sitzung == s { sitzung = nil }
            }
        }
        try await abs.fortschrittMelden(id, folge: folgeId, zeit: stelle, dauer: laenge)
    }

    /// Der Fernseher hat übernommen: Sitzung schließen.
    public func abgegeben() {
        guard istHoerbuch else { return }
        synchronisiere(schliessen: true)
        sitzung = nil
    }

    // MARK: Steuerung

    public func umschalten() {
        liefVorUnterbrechung = false   // Der Nutzer entscheidet selbst
        if spielt { pauseGrund = "app"; player.pause(); return }
        fortsetzen()
    }

    /// Art fürs Hörprotokoll.
    var protokollArt: String { istHoerbuch ? (folgeId != nil ? "podcast" : "hoerbuch") : "musik" }

    /// Seit wann auf Ton gewartet wird (Start oder Fortsetzen); dauert es länger als 2 s, steht es im Hörprotokoll.
    @ObservationIgnored private var wartetSeit: Date?

    private func tonKommt() {
        if let b = bildOffen {
            bildOffen = nil
            Task {
                guard let bild = await FolgenBild.bild(b.folge, quelle: b.quelle), folgeId == b.folge, let a = anzeige else { return }
                anzeige = Anzeige(titel: a.titel, untertitel: a.untertitel, cover: bild, dauer: a.dauer)
                nowPlaying()
            }
        }
        // Es läuft wieder: Eine alte Fehlermeldung gilt nicht mehr.
        if fehler != nil { fehler = nil }
        guard let seit = wartetSeit else { return }
        wartetSeit = nil
        let sekunden = Date().timeIntervalSince(seit)
        if sekunden >= 2 {
            Protokoll.geteilt.merke("laden", art: protokollArt, position: zeit, wert: String(format: "%.0f s", sekunden),
                                    id: istHoerbuch ? (folgeId ?? hoerbuchId) : aktuell?.id, name: anzeige?.titel)
        }
    }

    private func fortsetzen() {
        // Hörbuch oder Folge ist zu Ende: nicht noch einmal „Ende“ melden.
        if istHoerbuch, endeGemeldet { return }
        wartetSeit = Date()
        // Nach langer Pause oder Netzwechsel (WLAN → Mobilfunk) kann der Stream abgebrochen sein; dann wartet AVPlayer
        // ewig. Deshalb an derselben Stelle neu laden.
        if spuren.indices.contains(spur),
           player.currentItem == nil || player.currentItem?.status == .failed || player.currentItem?.error != nil {
            // Musik: Ist die Warteschlange durchgelaufen, beginnt der letzte Titel von vorn; an seinem Ende geladen
            // gäbe es sofort wieder „Ende“ und einen zweiten Scrobble. Radio hat keine Stelle.
            let durch = !istHoerbuch && player.currentItem == nil && dauer > 0 && zeit >= dauer - 2
            lade(ab: spur, zeit: istRadio || durch ? 0 : zeit)
        }
        // Ohne Sitzung (nach der Übergabe an den Fernseher oder ohne Netz gestartet): beim Weiterhören eine neue versuchen.
        if istHoerbuch, sitzung == nil, let abs = hoerbuchClient { Task { await sitzungNeu(abs) } }
        player.play()
    }

    public func pause() { pauseGrund = "app"; liefVorUnterbrechung = false; player.pause() }

    /// Beendet die Wiedergabe ganz (beim Abmelden): Stelle melden, Sitzung schließen, Player leeren.
    public func stoppen() {
        statistikBuchen()
        lauf += 1
        pauseGrund = "abmelden"
        player.pause()
        beendeHoerbuch()
        player.removeAllItems()
        stellen = [:]
        istHoerbuch = false
        istRadio = false
        warteschlange = []
        folgenListe = []
        spuren = []
        kapitel = []
        naechsterTeil = nil
        anzeige = nil
        nowPlaying()
    }

    /// Warum zuletzt angehalten wurde (steht im Hörprotokoll beim Ereignis „pause“).
    @ObservationIgnored var pauseGrund: String?
    @ObservationIgnored private var gestartetUm = Date.distantPast

    /// Pause vom Auto, Kopfhörer oder Sperrbildschirm. Manche Autos schicken kurz nach dem Start ein Pause,
    /// obwohl niemand gedrückt hat; das wird in den ersten 2 Sekunden übergangen.
    private func fernPause(_ art: String) {
        guard Date().timeIntervalSince(gestartetUm) > 2 else {
            Protokoll.geteilt.merke("pause_uebergangen", art: protokollArt, position: zeit, wert: art); return
        }
        pauseGrund = "fern:" + art
        player.pause()
    }

    /// Musik: nächster Titel. Hörbuch: 30 Sekunden vor.
    public func weiter() {
        if istHoerbuch { springe(zu: min(zeit + 30, dauer)); return }
        guard index + 1 < warteschlange.count else { return }
        // Früh weitergeschaltet zählt als „übersprungen“ und wirkt auf die Mixe.
        if let titel = aktuell {
            if zeit < 30 { Hoerverlauf.geteilt.merke(titel, uebersprungen: true) }
            Protokoll.geteilt.merke("uebersprungen", titel: titel, position: zeit)
        }
        player.advanceToNextItem()
    }

    /// Musik: Anfang oder vorheriger Titel. Hörbuch: 15 Sekunden zurück.
    public func zurueck() {
        if istHoerbuch { springe(zu: max(zeit - 15, 0)); return }
        if zeit > 3 || index == 0 { springe(zu: 0) } else { lade(ab: index - 1, zeit: 0); player.play() }
    }

    public func springe(zu ziel: Double) {
        guard !spuren.isEmpty else { return }
        Protokoll.geteilt.merke("gespult", titel: aktuell, art: istHoerbuch ? "hoerbuch" : "musik", position: zeit,
                                wert: String(Int(ziel)), id: hoerbuchId, name: istHoerbuch ? anzeige?.titel : nil)
        // Hörbuch: Datei zur Stelle suchen. Musik: immer im laufenden Titel (alle beginnen bei 0).
        let neu = istHoerbuch ? (spuren.lastIndex { $0.start <= ziel } ?? 0) : spur
        if neu == spur, player.currentItem != nil {
            player.seek(to: CMTime(seconds: ziel - spuren[neu].start, preferredTimescale: 600))
            zeit = ziel
        } else {
            let lief = spielt
            lade(ab: neu, zeit: ziel)
            if lief { player.play() }
        }
        zeitInfo()
    }

    // MARK: Warteschlange (Musik)

    /// Spielt den Titel direkt nach dem aktuellen.
    /// Ab hier stehen von Autoplay angehängte Titel; Eingereihtes kommt davor (wie bei Apple Music).
    @ObservationIgnored private var autoplayAb: Int?

    public func alsNaechstes(_ titel: [Titel]) {
        einreihen(titel, an: index + 1)
    }

    public func anhaengen(_ titel: [Titel]) {
        einreihen(titel, an: max(autoplayAb ?? warteschlange.count, index + 1))
    }

    private func einreihen(_ titel: [Titel], an stelle: Int) {
        guard !istHoerbuch, !istRadio, !warteschlange.isEmpty else { spiele(titel); return }
        let stelle = min(stelle, warteschlange.count)
        warteschlange.insert(contentsOf: titel, at: stelle)
        if let ab = autoplayAb, stelle <= ab { autoplayAb = ab + titel.count }
        neuAufbauen()
    }

    public func springeZu(_ stelle: Int) {
        guard !istHoerbuch, warteschlange.indices.contains(stelle) else { return }
        lade(ab: stelle, zeit: 0)
        player.play()
    }

    public func verschiebe(von: IndexSet, nach: Int) {
        autoplayAb = nil
        guard !istHoerbuch else { return }
        // Der laufende Titel wird markiert, damit er nach dem Verschieben wiedergefunden wird.
        var markiert = warteschlange.enumerated().map { ($0.element, $0.offset == index) }
        let bewegt = von.map { markiert[$0] }
        for i in von.sorted(by: >) { markiert.remove(at: i) }
        markiert.insert(contentsOf: bewegt, at: nach - von.filter { $0 < nach }.count)
        warteschlange = markiert.map(\.0)
        index = markiert.firstIndex { $0.1 } ?? 0
        neuAufbauen()
    }

    /// Entfernt Titel; der laufende bleibt.
    public func entferne(_ stellen: IndexSet) {
        autoplayAb = nil
        guard !istHoerbuch else { return }
        var markiert = warteschlange.enumerated().map { ($0.element, $0.offset == index) }
        for i in stellen.sorted(by: >) where !markiert[i].1 { markiert.remove(at: i) }
        warteschlange = markiert.map(\.0)
        index = markiert.firstIndex { $0.1 } ?? 0
        neuAufbauen()
    }

    /// Lässt den laufenden Titel weiterspielen und stellt alles danach neu ein.
    private func neuAufbauen() {
        guard let client else { return }
        spuren = warteschlange.map { (Offline.geteilt.datei(fuerTitel: $0.id) ?? client.streamURL($0.id), 0) }
        guard let laufend = player.currentItem else { return }
        for eintrag in player.items() where eintrag !== laufend { player.remove(eintrag) }
        stellen = [ObjectIdentifier(laufend): index]
        spur = index
        haengeAn(ab: index + 1)
    }

    /// Schlaf-Timer: nach Minuten (nil = aus).
    public func schlafen(in minuten: Int?) {
        Protokoll.geteilt.merke("schlaftimer", art: istHoerbuch ? "hoerbuch" : "musik", position: zeit,
                                wert: minuten.map(String.init) ?? "aus", id: hoerbuchId, name: anzeige?.titel)
        schlafenAmKapitelende = false
        schlafenUm = minuten.map { Date().addingTimeInterval(Double($0) * 60) }
        player.volume = 1
        // Schlafmarke: wo der Timer gestellt wurde (nur Hörbücher, nur Minuten-Timer).
        if minuten != nil, istHoerbuch, folgeId == nil, let id = hoerbuchId, let abs = hoerbuchClient {
            Schlafmarken.gestellt(id, zeit: zeit, abs)
        }
    }

    /// Audiobookshelf-ID des laufenden Hörbuchs (nicht bei Podcast-Folgen).
    public var hoerbuchItemId: String? { istHoerbuch && folgeId == nil ? hoerbuchId : nil }

    /// Nach einer Timer-Nacht: Frage beim nächsten Start dieses Hörbuchs („Wo weiterhören?“).
    public private(set) var schlafFrage: SchlafNacht?

    public func schlafFrageBeantworten(_ ziel: Double?) {
        guard let n = schlafFrage else { return }
        schlafFrage = nil
        Schlafmarken.beantwortet(n.hoerbuch)
        if let ziel { springe(zu: ziel) }
    }

    /// Wofür „Ende“ beim Schlaf-Timer steht; nil beim Radio (kein Ende).
    public var schlafEnde: String? {
        if !kapitel.isEmpty { return "Ende des Kapitels" }
        if istRadio || dauer <= 0 { return nil }
        return istHoerbuch ? "Ende der Folge" : "Ende des Titels"
    }

    public func schlafenAmEndeDesKapitels() {
        Protokoll.geteilt.merke("schlaftimer", art: "hoerbuch", position: zeit, wert: "kapitel", id: hoerbuchId, name: anzeige?.titel)
        schlafenUm = nil
        schlafenAmKapitelende = true
        player.volume = 1
    }

    // MARK: Intern

    private func lade(ab start: Int, zeit ziel: Double) {
        player.removeAllItems()
        stellen = [:]
        spur = start
        haengeAn(ab: start)
        let versatz = ziel - spuren[start].start
        if versatz > 0.5 { player.seek(to: CMTime(seconds: versatz, preferredTimescale: 600)) }
        eintragGewechselt()
        zeit = ziel
        zeitInfo()
    }

    /// Hängt die nächsten Dateien an; immer nur ein Stück, damit lange Mixe schnell starten.
    private func haengeAn(ab start: Int) {
        for i in start..<min(spuren.count, start + 20) {
            let eintrag = AVPlayerItem(url: spuren[i].url)
            stellen[ObjectIdentifier(eintrag)] = i
            player.insert(eintrag, after: nil)
        }
    }

    private func eintragGewechselt() {
        guard let eintrag = player.currentItem, let i = stellen[ObjectIdentifier(eintrag)] else { return }
        spur = i
        // Neue Datei beginnt vorn; sonst zeigt der Sperrbildschirm noch die Zeit der vorherigen.
        let sekunden = player.currentTime().seconds
        zeit = spuren[i].start + (sekunden.isFinite ? sekunden : 0)
        if let letzte = stellen.values.max(), letzte < i + 3, letzte + 1 < spuren.count { haengeAn(ab: letzte + 1) }
        guard !istHoerbuch else { zeitInfo(); return }
        // Die Hörzeit bis hierher gehört noch zum vorherigen Titel.
        if index != i { statistikBuchen() }
        index = i
        if let titel = aktuell {
            if letzterStart != "\(i)|\(titel.id)" {
                letzterStart = "\(i)|\(titel.id)"
                Protokoll.geteilt.merke("start", titel: titel, position: 0, quelle: quelle)
            }
            anzeige = Anzeige(titel: titel.title, untertitel: titel.artist ?? "",
                              cover: client?.coverURL(titel.coverArt, groesse: 600), dauer: Double(titel.duration ?? 0))
            if let client { Task { try? await client.scrobble(titel.id, fertig: false) } }
            if autoplay || !radioTitel.isEmpty, index >= warteschlange.count - 2 { autoplayNachladen(ab: titel) }
        }
        nowPlaying()
    }

    /// Hängt ähnliche Titel an (über Last.fm), damit die Musik nicht aufhört; sonst Zufallstitel.
    private func autoplayNachladen(ab titel: Titel) {
        guard !autoplayLaeuft, let client else { return }
        if !radioTitel.isEmpty {
            // Der laufende und der nächste Titel kommen ans Ende der neuen Runde, sonst liefen sie gleich noch einmal.
            let gerade = Set(warteschlange.suffix(2).map(\.id)), runde = radioTitel.shuffled()
            haengeTitelAn(runde.filter { !gerade.contains($0.id) } + runde.filter { gerade.contains($0.id) })
            return
        }
        autoplayLaeuft = true
        Task {
            defer { autoplayLaeuft = false }
            let schon = Set(warteschlange.map(\.id))
            let endeVorher = warteschlange.last?.id
            var neu = Mixe.bereinigt((try? await client.aehnlicheTitel(titel.id, anzahl: 40)) ?? []).filter { !schon.contains($0.id) }
            if neu.count < 5 { neu += ((try? await client.zufaelligeTitel(anzahl: 20)) ?? []).filter { !schon.contains($0.id) } }
            // Inzwischen etwas anderes gestartet? Dann nichts anhängen.
            guard !neu.isEmpty, !istHoerbuch, !istRadio, warteschlange.last?.id == endeVorher else { return }
            quelle = "Autoplay"
            haengeTitelAn(Array(neu.shuffled().prefix(20)))
        }
    }

    private func haengeTitelAn(_ dazu: [Titel]) {
        guard let client else { return }
        let anfang = warteschlange.count
        if autoplayAb == nil { autoplayAb = anfang }
        warteschlange += dazu
        spuren += dazu.map { (Offline.geteilt.datei(fuerTitel: $0.id) ?? client.streamURL($0.id), 0) }
        // Nur anhängen, wenn der Player die bisherigen schon alle geladen hat; sonst holt sie eintragGewechselt.
        if let letzte = stellen.values.max(), letzte == anfang - 1 { haengeAn(ab: anfang) }
        if player.currentItem == nil { lade(ab: anfang, zeit: 0); player.play() }
    }

    private func tick(_ sekunden: Double) {
        guard spuren.indices.contains(spur) else { return }
        zeit = spuren[spur].start + sekunden
        guard spielt else { return }
        // Schlaf-Timer: die letzten 10 Sekunden leiser werden, dann anhalten.
        if let um = schlafenUm {
            let rest = um.timeIntervalSinceNow
            player.volume = Float(min(max(rest / 10, 0), 1))
            if rest <= 0 {
                schlafPause = true; player.pause(); schlafenUm = nil; player.volume = 1
                if istHoerbuch, folgeId == nil, let id = hoerbuchId, let abs = hoerbuchClient { Schlafmarken.abgeschaltet(id, zeit: zeit, abs) }
            }
        }
        // „Ende“: Kapitel, sonst Folge bzw. Titel (bei Musik ist `zeit` die Stelle im Titel).
        if schlafenAmKapitelende {
            let ende = aktuellesKapitel?.end ?? dauer
            if ende > 0, zeit >= ende - 1 { schlafPause = true; player.pause(); schlafenAmKapitelende = false }
        }
        // Hörzeit ist echte Zeit (Wanduhr), unabhängig vom Tempo – so zählt auch Audiobookshelf.
        // Lücken (Puffern, Spulen) zählen nicht.
        let jetzt = Date()
        let seit = letzterTick.map { jetzt.timeIntervalSince($0) } ?? 0
        letzterTick = jetzt
        guard seit > 0, seit < 2 else { return }
        gezaehlt += seit
        if gezaehlt >= 60 { statistikBuchen() }
        if istHoerbuch {
            gehoertSeitSync += seit
            if gehoertSeitSync >= 15 { synchronisiere() }
        }
    }

    @ObservationIgnored private var letzterTick: Date?

    // MARK: Hörstatistik

    /// Hörzeit, die noch nicht in der Statistik steht.
    @ObservationIgnored private var gezaehlt = 0.0
    /// Reihe des laufenden Hörbuchs.
    @ObservationIgnored private var reihe: String?

    /// Bucht die angesammelte Hörzeit auf das, was gerade läuft: jede Minute, beim Anhalten und vor jedem Wechsel.
    private func statistikBuchen() {
        guard gezaehlt > 0 else { return }
        let buch = istHoerbuch && folgeId == nil
        Statistik.geteilt.zaehle(gezaehlt, art: istRadio ? "radio" : protokollArt, kuenstler: aktuell?.artist,
                                 hoerbuch: buch ? anzeige?.titel : nil, reihe: buch ? reihe : nil,
                                 podcast: istHoerbuch && !buch ? podcastName : nil)
        gezaehlt = 0
    }

    private func laeuftGeaendert(_ laeuft: Bool) {
        let amEnde = istHoerbuch && spur == spuren.count - 1 && dauer > 0 && zeit >= dauer - 2
        if spielt && !laeuft && !amEnde {
            var grund = schlafPause ? "schlaf" : (pauseGrund ?? "unbekannt")
            #if os(iOS)
            grund += " · " + (AVAudioSession.sharedInstance().currentRoute.outputs.first?.portName ?? "")
            #endif
            Protokoll.geteilt.merke("pause", titel: aktuell, art: protokollArt, position: zeit,
                                    wert: grund, id: hoerbuchId, name: istHoerbuch ? anzeige?.titel : nil)
        }
        if laeuft && !spielt {
            gestartetUm = Date()
            pauseGrund = nil
            // Schlaf-Timer in der Pause abgelaufen: nur löschen, nicht gleich wieder anhalten (und keine Schlafmarke).
            if let um = schlafenUm, um <= Date() { schlafenUm = nil; player.volume = 1 }
        }
        if !laeuft { letzterTick = nil; statistikBuchen() }
        spielt = laeuft
        // Hält der Player in der letzten Datei knapp vor Schluss an, ist das das Ende (falls keine Meldung kam).
        if !laeuft, amEnde, !schlafPause {
            hoerbuchZuEnde()
            return
        }
        schlafPause = false
        if !laeuft { synchronisiere() }
        zeitInfo()
    }

    private func gehoert(_ schluessel: ObjectIdentifier) {
        guard let i = stellen.removeValue(forKey: schluessel) else { return }
        // Hörbuch bzw. Folge: Ende ist die letzte Datei.
        if istHoerbuch { if i == spuren.count - 1 { hoerbuchZuEnde() }; return }
        guard let client, warteschlange.indices.contains(i) else { return }
        let titel = warteschlange[i]
        Hoerverlauf.geteilt.merke(titel, uebersprungen: false)
        Statistik.geteilt.titelGehoert()
        Protokoll.geteilt.merke("ende", titel: titel, position: Double(titel.duration ?? 0))
        Task { try? await client.scrobble(titel.id, fertig: true) }
    }

    @ObservationIgnored private var abbrueche = 0
    @ObservationIgnored private var letzterAbbruch = Date.distantPast

    /// Eine Datei konnte nicht zu Ende spielen. Nahe am Schluss ist das das Ende, sonst ein Netzabbruch:
    /// nicht als gehört werten, sondern an derselben Stelle neu laden (höchstens dreimal je Minute).
    private func abgebrochen(_ schluessel: ObjectIdentifier, bei sekunden: Double) {
        guard let i = stellen[schluessel], spuren.indices.contains(i) else { return }
        let stelle = istRadio ? 0 : spuren[i].start + sekunden
        let ende = istHoerbuch ? (i + 1 < spuren.count ? spuren[i + 1].start : dauer)
            : Double(warteschlange.indices.contains(i) ? warteschlange[i].duration ?? 0 : 0)
        if Restzeit.amEnde(stelle, ende: ende) { gehoert(schluessel); return }
        if Date().timeIntervalSince(letzterAbbruch) > 60 { abbrueche = 0 }
        letzterAbbruch = Date()
        abbrueche += 1
        Protokoll.geteilt.merke("abbruch", titel: aktuell, art: protokollArt, position: stelle, wert: String(abbrueche),
                                id: hoerbuchId, name: istHoerbuch ? anzeige?.titel : nil)
        lade(ab: i, zeit: stelle)
        if abbrueche <= 3 {
            wartetSeit = Date()
            player.play()
        } else {
            pauseGrund = "abbruch"
            player.pause()
            fehler = "Die Verbindung ist abgebrochen. Mit Play geht es an derselben Stelle weiter."
        }
    }

    /// Nach einer Podcast-Folge: welche als Nächstes kommt (für „Als Nächstes“ im Player).
    public private(set) var naechsteFolge: Folge?
    @ObservationIgnored private var endeGemeldet = false
    /// Der Schlaf-Timer hat angehalten: kein „Ende“, keine nächste Folge.
    @ObservationIgnored private var schlafPause = false

    /// Ende eines Hörbuchs oder einer Folge: „ende“ ins Protokoll, als gehört markieren, bei Podcasts die nächste Folge.
    private func hoerbuchZuEnde() {
        guard !endeGemeldet, let abs = hoerbuchClient, let id = hoerbuchId else { return }
        endeGemeldet = true
        let folge = folgeId, naechste = naechsteFolge, podcastTitel = podcastName ?? anzeige?.untertitel ?? ""
        statistikBuchen()
        if folge == nil, let name = anzeige?.titel { Statistik.geteilt.fertig(hoerbuch: name) }
        Protokoll.geteilt.merke("ende", art: folge != nil ? "podcast" : "hoerbuch", position: dauer, dauer: dauer,
                                id: folge ?? id, name: anzeige?.titel, urheber: podcastTitel)
        synchronisiere(schliessen: true)
        sitzung = nil
        let nummer = lauf
        Task {
            try? await abs.markiere(id, folge: folge, gehoert: true)
            // Inzwischen wurde etwas anderes gestartet.
            guard nummer == lauf else { return }
            if folge == nil { await naechstenTeilSuchen(nach: id, abs, nummer) }
            // In „Alle neuen Folgen“ kann die nächste Folge zu einem anderen Podcast gehören.
            if folge != nil, let naechste {
                await spiele(folge: naechste, podcast: naechste.libraryItemId ?? id, podcastTitel: naechste.podcastTitel ?? podcastTitel)
            }
        }
    }

    /// Nach dem Ende eines Hörbuchs: der nächste Teil der Reihe. Wird nur angeboten, nie von selbst gestartet.
    public private(set) var naechsterTeil: Hoerbuch?

    public func naechstenTeilVerwerfen() { naechsterTeil = nil }

    private func naechstenTeilSuchen(nach id: String, _ abs: AudiobookshelfClient, _ nummer: Int) async {
        guard let voll = try? await abs.hoerbuch(id), let reihe = voll.media.metadata.reihen.first, let bibliothek = voll.libraryId,
              let teile = try? await abs.hoerbuecher(in: bibliothek, filter: "series", wert: reihe.id) else { return }
        let gehoert = (try? await abs.fertigGehoert()) ?? []
        guard nummer == lauf, let naechster = Hoerbuch.naechsterTeil(nach: id, in: teile, gehoert: gehoert) else { return }
        naechsterTeil = naechster
        // Ist automatisches Laden an, liegt der nächste Teil schon auf dem iPhone, wenn man weiterhört.
        if Offline.geteilt.hoerbuecherAutomatisch { try? await Offline.geteilt.lade(hoerbuch: naechster, abs, automatisch: true) }
    }

    /// „Alle neuen Folgen“: Warteschlange quer über die Lieblings-Podcasts (neueste zuerst).
    public private(set) var folgenListe: [Folge] = []

    /// Spielt die Folgen nacheinander, über Podcast-Grenzen hinweg; jede andere Wiedergabe beendet die Liste.
    public func spieleFolgen(_ folgen: [Folge]) async {
        guard let erste = folgen.first, let podcast = erste.libraryItemId else { return }
        folgenListe = folgen
        await spiele(folge: erste, podcast: podcast, podcastTitel: erste.podcastTitel ?? "")
    }

    private func naechsteBestimmen(podcast: String, folge: String) async {
        if let i = folgenListe.firstIndex(where: { $0.id == folge }) {
            naechsteFolge = folgenListe.indices.contains(i + 1) ? folgenListe[i + 1] : nil
            return
        }
        folgenListe = []
        guard let abs = hoerbuchClient, let alle = try? await abs.folgen(podcast), let stand = try? await abs.folgenFortschritt() else { return }
        let kandidat = FolgenRichtung.naechste(nach: folge, in: alle, stand: stand, richtung: FolgenRichtung.fuer(podcast))
        if folgeId == folge { naechsteFolge = kandidat }
    }

    /// Meldet die Hörposition an Audiobookshelf (alle 15 s, beim Pausieren und am Ende).
    /// Scheitert das, bleibt die Stelle auf dem iPhone als offen gemerkt und wird später nachgetragen.
    private func synchronisiere(schliessen: Bool = false) {
        guard istHoerbuch, let abs = hoerbuchClient, let id = folgeId ?? hoerbuchId else { return }
        let zeit = zeit, dauer = dauer, gehoert = gehoertSeitSync
        // Podcast-Folgen liegen unter der ID der Folge; der Podcast dazu wird fürs Nachtragen gebraucht.
        let podcast = folgeId != nil ? hoerbuchId : nil
        gehoertSeitSync = 0
        Offline.geteilt.merke(position: zeit, hoerbuch: id, offen: sitzung == nil, podcast: podcast, dauer: dauer)
        guard let sitzung else { return }
        let nummer = lauf
        Task {
            do {
                try await abs.synchronisiere(sitzung, zeit: zeit, gehoert: gehoert, dauer: dauer, schliessen: schliessen)
                Offline.geteilt.gemeldet(position: zeit, hoerbuch: id)
            } catch {
                Offline.geteilt.merke(position: zeit, hoerbuch: id, offen: true, podcast: podcast, dauer: dauer)
                // Die Hörzeit geht beim nächsten Versuch mit.
                if nummer == lauf { gehoertSeitSync += gehoert }
                // Audiobookshelf kennt die Sitzung nicht mehr (z. B. nach einem Neustart): eine neue öffnen.
                if error is SitzungUnbekannt, !schliessen, nummer == lauf, self.sitzung == sitzung { await sitzungNeu(abs) }
            }
        }
    }

    @ObservationIgnored private var sitzungNeuUm = Date.distantPast

    /// Öffnet für das laufende Hörbuch eine neue Sitzung und meldet die Stelle dorthin. Höchstens einmal je Minute;
    /// bis dahin (und wenn es scheitert) wird die Stelle auf dem iPhone gemerkt.
    private func sitzungNeu(_ abs: AudiobookshelfClient) async {
        sitzung = nil
        guard let id = hoerbuchId, Date().timeIntervalSince(sitzungNeuUm) > 60 else { return }
        sitzungNeuUm = Date()
        let nummer = lauf
        guard let neu = try? await abs.starte(id, folge: folgeId) else { return }
        guard nummer == lauf, istHoerbuch, sitzung == nil else { verwirf(neu, abs); return }
        sitzung = neu.id
        synchronisiere()
    }

    private func beendeHoerbuch() {
        guard istHoerbuch else { return }
        synchronisiere(schliessen: true)
        sitzung = nil
        hoerbuchId = nil
        folgeId = nil
    }

    private func fernsteuerung() {
        let c = MPRemoteCommandCenter.shared()
        _ = c.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.fortsetzen() }; return .success }
        _ = c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.fernPause("pause") }; return .success }
        _ = c.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in guard let self else { return }; self.spielt ? self.fernPause("umschalten") : self.fortsetzen() }; return .success }
        _ = c.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.weiter() }; return .success }
        _ = c.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.zurueck() }; return .success }
        // Tempo: CarPlay schaltet mit seinem Tempo-Knopf durch diese Stufen und meldet die gewählte.
        c.changePlaybackRateCommand.supportedPlaybackRates = [0.75, 1, 1.25, 1.5, 2]
        _ = c.changePlaybackRateCommand.addTarget { [weak self] ereignis in
            guard let rate = (ereignis as? MPChangePlaybackRateCommandEvent)?.playbackRate else { return .commandFailed }
            Task { @MainActor in self?.tempo = rate }
            return .success
        }
        c.skipForwardCommand.preferredIntervals = [30]
        c.skipBackwardCommand.preferredIntervals = [15]
        _ = c.skipForwardCommand.addTarget { [weak self] _ in Task { @MainActor in self?.weiter() }; return .success }
        _ = c.skipBackwardCommand.addTarget { [weak self] _ in Task { @MainActor in self?.zurueck() }; return .success }
        _ = c.changePlaybackPositionCommand.addTarget { [weak self] ereignis in
            guard let ziel = (ereignis as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in self?.springe(zu: ziel) }
            return .success
        }
        knoepfe()
    }

    /// Hörbuch: Sprungtasten statt Titel vor/zurück.
    private func knoepfe() {
        let c = MPRemoteCommandCenter.shared()
        c.nextTrackCommand.isEnabled = !istHoerbuch
        c.previousTrackCommand.isEnabled = !istHoerbuch
        c.skipForwardCommand.isEnabled = istHoerbuch
        c.skipBackwardCommand.isEnabled = istHoerbuch
        c.changePlaybackRateCommand.isEnabled = istHoerbuch   // Tempo-Knopf in CarPlay (Hörbuch und Podcast)
    }

    private func nowPlaying() {
        guard let a = anzeige else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: a.titel,
            MPMediaItemPropertyArtist: a.untertitel,
            MPMediaItemPropertyAlbumTitle: aktuell?.album ?? "",
            MPMediaItemPropertyPlaybackDuration: a.dauer,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: zeit,
            MPNowPlayingInfoPropertyPlaybackRate: spielt ? anzeigeTempo : 0.0,
            // Zeigt der Tempo-Knopf in CarPlay an („1,5×“); ohne ihn stand dort „0×“.
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(istHoerbuch ? tempo : 1),
            MPNowPlayingInfoPropertyIsLiveStream: istRadio,
        ]
        #if canImport(UIKit)
        guard let url = a.cover else { return }
        Task {
            guard let (daten, _) = try? await URLSession.shared.data(from: url), let bild = UIImage(data: daten),
                  anzeige == a else { return }
            var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: bild.size) { _ in bild }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        }
        #endif
    }

    /// Tempo für Sperrbildschirm und CarPlay: das gewählte (player.rate ist beim Puffern kurz 0, dann stand dort „0×“).
    private var anzeigeTempo: Double { Double(istHoerbuch ? tempo : 1) }

    private func zeitInfo() {
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = zeit
        info[MPNowPlayingInfoPropertyPlaybackRate] = spielt ? anzeigeTempo : 0.0
        info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = Double(istHoerbuch ? tempo : 1)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
