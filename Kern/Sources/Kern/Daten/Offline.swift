import Foundation
import Observation

/// Ein vollständig oder teilweise geladenes Hörbuch.
public struct OfflineHoerbuch: Codable, Identifiable, Sendable {
    public let id: String
    public let titel: String
    public let autor: String
    public let dauer: Double
    public let kapitel: [Kapitel]
    public let dateien: [Datei]
    /// Zuletzt gehörte Stelle; wird offline gemerkt und später an Audiobookshelf gemeldet.
    public var position: Double = 0
    public var positionOffen = false
    /// Bei Podcast-Folgen die ID des Podcasts; `id` ist dann die Folge.
    public var podcast: String?
    /// Wann die Stelle zuletzt gemerkt wurde (für den Vergleich mit dem Stand des Servers beim Nachtragen).
    public var positionUm: Date?
    /// Automatisch geladen (beim Hören oder als nächster Teil der Reihe); wird wieder gelöscht, wenn es fertig gehört ist.
    public var automatisch: Bool?

    public struct Datei: Codable, Sendable {
        public let name: String
        public let start: Double
    }
}

/// Hörstelle eines nur gestreamten Hörbuchs, die Audiobookshelf noch nicht kennt (Meldung gescheitert).
public struct OffeneStelle: Codable, Sendable {
    /// Hörbuch bzw. Folge.
    public let id: String
    /// Bei Podcast-Folgen die ID des Podcasts.
    public let podcast: String?
    public var position: Double
    public let dauer: Double
    public var um: Date
}

/// Downloads aufs iPhone: Musiktitel und Hörbücher. Läuft im Hintergrund weiter, auf Wunsch nur im WLAN.
@MainActor @Observable
public final class Offline {
    public static let geteilt = Offline()

    public private(set) var hoerbuecher: [OfflineHoerbuch] = []
    public private(set) var titel: [Titel] = []
    /// Fortschritt laufender Downloads (0…1), Schlüssel „h:<id>“ oder „t:<id>“.
    public private(set) var fortschritt: [String: Double] = [:]

    public var nurWLAN: Bool {
        didSet { UserDefaults.standard.set(nurWLAN, forKey: "offlineNurWLAN") }
    }
    public var hoerbuecherAutomatisch: Bool {
        didSet { UserDefaults.standard.set(hoerbuecherAutomatisch, forKey: "offlineHoerbuecherAuto") }
    }

    /// Wird vom App-Delegate gesetzt, wenn iOS die App für fertige Hintergrund-Downloads weckt.
    public var hintergrundFertig: (() -> Void)?

    nonisolated static let ordner: URL = {
        let o = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "Offline")
        try? FileManager.default.createDirectory(at: o, withIntermediateDirectories: true)
        return o
    }()

    private var wartendeTitel: [String: Titel] = [:]
    /// Noch nicht gemeldete Stellen gestreamter Hörbücher (Schlüssel: Hörbuch bzw. Folge).
    private var stellen: [String: OffeneStelle] = [:]
    @ObservationIgnored private var sitzung: URLSession!
    @ObservationIgnored private let helfer = Helfer()

    init() {
        let d = UserDefaults.standard
        nurWLAN = d.object(forKey: "offlineNurWLAN") as? Bool ?? true
        hoerbuecherAutomatisch = d.object(forKey: "offlineHoerbuecherAuto") as? Bool ?? true
        if let daten = try? Data(contentsOf: Self.ordner.appending(path: "index.json")),
           let index = try? JSONDecoder().decode(Index.self, from: daten) {
            hoerbuecher = index.hoerbuecher
            titel = index.titel
            wartendeTitel = Dictionary(index.wartend.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            stellen = Dictionary((index.stellen ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        }
        let konfiguration = URLSessionConfiguration.background(withIdentifier: (Bundle.main.bundleIdentifier ?? "Ohrregal") + ".offline")
        konfiguration.sessionSendsLaunchEvents = true
        konfiguration.isDiscretionary = false
        helfer.offline = self
        sitzung = URLSession(configuration: konfiguration, delegate: helfer, delegateQueue: nil)
    }

    private struct Index: Codable {
        var hoerbuecher: [OfflineHoerbuch]
        var titel: [Titel]
        var wartend: [Titel]
        var stellen: [OffeneStelle]?
    }

    private static let schreiber = DispatchQueue(label: "offline-index")

    /// Geschrieben wird nebenbei und der Reihe nach: Die Hörstelle wird alle 15 Sekunden gemerkt.
    private func speichern() {
        let index = Index(hoerbuecher: hoerbuecher, titel: titel, wartend: Array(wartendeTitel.values), stellen: Array(stellen.values))
        guard let daten = try? JSONEncoder().encode(index) else { return }
        Self.schreiber.async { try? daten.write(to: Self.ordner.appending(path: "index.json"), options: .atomic) }
    }

    // MARK: Abfragen

    public func datei(fuerTitel id: String) -> URL? {
        guard titel.contains(where: { $0.id == id }) else { return nil }
        return Self.dateien(in: "t").first { $0.deletingPathExtension().lastPathComponent == id }
    }

    /// Nur vollständig geladene Hörbücher.
    public func hoerbuch(_ id: String) -> OfflineHoerbuch? {
        guard let h = hoerbuecher.first(where: { $0.id == id }), fortschritt["h:\(id)"] == nil,
              h.dateien.allSatisfy({ FileManager.default.fileExists(atPath: Self.pfad(h, $0).path) }) else { return nil }
        return h
    }

    public func istGeladen(_ titelIds: [String]) -> Bool {
        !titelIds.isEmpty && titelIds.allSatisfy { id in titel.contains { $0.id == id } }
    }

    public func laedt(_ schluessel: String) -> Double? { fortschritt[schluessel] }

    /// Belegter Speicher in Bytes.
    public var belegt: Int64 {
        let alle = FileManager.default.enumerator(at: Self.ordner, includingPropertiesForKeys: [.fileSizeKey])?.allObjects as? [URL] ?? []
        return alle.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    nonisolated static func pfad(_ h: OfflineHoerbuch, _ d: OfflineHoerbuch.Datei) -> URL {
        ordner.appending(path: "h/\(h.id)/\(d.name)")
    }

    nonisolated static func dateien(in unterordner: String) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: ordner.appending(path: unterordner), includingPropertiesForKeys: nil)) ?? []
    }

    // MARK: Laden

    public func lade(_ neu: [Titel], _ client: NavidromeClient) {
        for t in neu where !titel.contains(where: { $0.id == t.id }) && wartendeTitel[t.id] == nil {
            wartendeTitel[t.id] = t
            fortschritt["t:\(t.id)"] = 0
            var anfrage = URLRequest(url: client.streamURL(t.id))
            anfrage.allowsCellularAccess = !nurWLAN
            let aufgabe = sitzung.downloadTask(with: anfrage)
            aufgabe.taskDescription = "t|\(t.id)|\(t.id).\(t.suffix ?? "mp3")"
            aufgabe.resume()
        }
        speichern()
    }

    public func lade(hoerbuch: Hoerbuch, _ abs: AudiobookshelfClient, automatisch: Bool = false) async throws {
        if let da = hoerbuecher.first(where: { $0.id == hoerbuch.id }) {
            // Schon vorgemerkt, aber hängen geblieben (App beendet, Datei gescheitert): die fehlenden Dateien holen.
            if fortschritt["h:\(da.id)"] == nil { try await ladeFehlende(da, abs, laufend: await laufendeAufgaben()) }
            return
        }
        let voll = try await abs.dateien(hoerbuch.id)
        guard !voll.dateien.isEmpty else { throw ServerFehler("Das Hörbuch hat keine Dateien.") }
        var start = 0.0
        var dateien: [OfflineHoerbuch.Datei] = []
        for (i, d) in voll.dateien.enumerated() {
            dateien.append(.init(name: String(format: "%03d.%@", i, d.endung), start: start))
            start += d.dauer
        }
        var neu = OfflineHoerbuch(id: hoerbuch.id, titel: hoerbuch.titel, autor: hoerbuch.autor,
                                  dauer: voll.dauer ?? start, kapitel: voll.kapitel, dateien: dateien)
        neu.automatisch = automatisch
        hoerbuecher.append(neu)
        fortschritt["h:\(hoerbuch.id)"] = 0
        speichern()
        for (d, quelle) in zip(dateien, voll.dateien) {
            var anfrage = URLRequest(url: try await abs.dateiURL("/api/items/\(hoerbuch.id)/file/\(quelle.ino)"))
            anfrage.allowsCellularAccess = !nurWLAN
            let aufgabe = sitzung.downloadTask(with: anfrage)
            aufgabe.taskDescription = "h|\(hoerbuch.id)|\(d.name)"
            aufgabe.resume()
        }
    }

    /// Beschreibungen der Downloads, die iOS noch bearbeitet.
    private func laufendeAufgaben() async -> Set<String> {
        await withCheckedContinuation { fortsetzung in
            sitzung.getAllTasks { aufgaben in
                fortsetzung.resume(returning: Set(aufgaben.filter { $0.state == .running || $0.state == .suspended }.compactMap(\.taskDescription)))
            }
        }
    }

    private func fehlend(_ h: OfflineHoerbuch) -> [OfflineHoerbuch.Datei] {
        h.dateien.filter { !FileManager.default.fileExists(atPath: Self.pfad(h, $0).path) }
    }

    /// Hängen gebliebene Downloads fortsetzen, z. B. nachdem die App beendet wurde. Beim Start der App aufrufen.
    public func haengendeFortsetzen(_ abs: AudiobookshelfClient) async {
        let laufend = await laufendeAufgaben()
        for h in hoerbuecher where !fehlend(h).isEmpty {
            if h.podcast == nil {
                try? await ladeFehlende(h, abs, laufend: laufend)
            } else if !laufend.contains(where: { $0.hasPrefix("h|\(h.id)|") }) {
                // Folgen holt der Podcast-Abgleich neu.
                loesche(hoerbuch: h.id)
            }
        }
    }

    /// Fordert nur die Dateien neu an, die fehlen und nicht gerade geladen werden.
    private func ladeFehlende(_ h: OfflineHoerbuch, _ abs: AudiobookshelfClient, laufend: Set<String>) async throws {
        guard !fehlend(h).isEmpty else { return }
        let voll = try await abs.dateien(h.id)
        // Hat sich das Hörbuch auf dem Server geändert, passt die Aufteilung nicht mehr.
        guard voll.dateien.count == h.dateien.count else {
            loesche(hoerbuch: h.id)
            throw ServerFehler("Das Hörbuch hat sich auf dem Server geändert. Bitte noch einmal laden.")
        }
        for (d, quelle) in zip(h.dateien, voll.dateien) {
            let beschreibung = "h|\(h.id)|\(d.name)"
            guard !FileManager.default.fileExists(atPath: Self.pfad(h, d).path), !laufend.contains(beschreibung) else { continue }
            var anfrage = URLRequest(url: try await abs.dateiURL("/api/items/\(h.id)/file/\(quelle.ino)"))
            anfrage.allowsCellularAccess = !nurWLAN
            let aufgabe = sitzung.downloadTask(with: anfrage)
            aufgabe.taskDescription = beschreibung
            aufgabe.resume()
        }
        if fortschritt["h:\(h.id)"] == nil { meldeFortschritt("h|\(h.id)|\(h.dateien[0].name)", 0) }
    }

    /// Läuft für ein unvollständiges Hörbuch nichts mehr, verschwindet die Ladeanzeige; „Aufs iPhone laden“ setzt dann fort.
    private func pruefeHaenger(_ id: String) {
        Task {
            let laufend = await laufendeAufgaben()
            guard let h = hoerbuecher.first(where: { $0.id == id }), !fehlend(h).isEmpty,
                  !laufend.contains(where: { $0.hasPrefix("h|\(id)|") }) else { return }
            fortschritt["h:\(id)"] = nil
        }
    }

    /// Podcasts: je Podcast die neuesten 3 ungehörten Folgen laden, gehörte wieder löschen.
    /// Angefangene Folgen bleiben, bis sie zu Ende gehört sind.
    public func podcastsAbgleichen(_ abs: AudiobookshelfClient) async {
        guard hoerbuecherAutomatisch, let bibliotheken = try? await abs.bibliotheken(typ: "podcast"),
              let stand = try? await abs.folgenFortschritt() else { return }
        var behalten = Set<String>()
        for b in bibliotheken {
            for p in (try? await abs.hoerbuecher(in: b.id, seite: 0, anzahl: 200)) ?? [] {
                let folgen = (try? await abs.folgen(p.id)) ?? []
                for f in folgen where (stand[f.id] ?? 0) > 0 && (stand[f.id] ?? 0) < 1 { behalten.insert(f.id) }
                for f in folgen.filter({ (stand[$0.id] ?? 0) < 1 }).prefix(3) {
                    behalten.insert(f.id)
                    try? await lade(folge: f, podcast: p.id, podcastTitel: p.titel, abs)
                }
            }
        }
        for h in hoerbuecher where h.podcast != nil && !behalten.contains(h.id) { loesche(hoerbuch: h.id) }
    }

    public func lade(folge: Folge, podcast: String, podcastTitel: String, _ abs: AudiobookshelfClient) async throws {
        guard !hoerbuecher.contains(where: { $0.id == folge.id }), let ino = folge.ino else { return }
        let datei = OfflineHoerbuch.Datei(name: "000.\(folge.endung ?? "m4a")", start: 0)
        var neu = OfflineHoerbuch(id: folge.id, titel: folge.titel, autor: podcastTitel, dauer: folge.duration ?? 0, kapitel: [], dateien: [datei])
        neu.podcast = podcast
        hoerbuecher.append(neu)
        fortschritt["h:\(folge.id)"] = 0
        speichern()
        var anfrage = URLRequest(url: try await abs.dateiURL("/api/items/\(podcast)/file/\(ino)"))
        anfrage.allowsCellularAccess = !nurWLAN
        let aufgabe = sitzung.downloadTask(with: anfrage)
        aufgabe.taskDescription = "h|\(folge.id)|\(datei.name)"
        aufgabe.resume()
    }

    // MARK: Löschen

    /// Automatisch geladene Hörbücher, die fertig gehört sind, wieder löschen (wie bei Podcast-Folgen).
    /// Von Hand Geladenes bleibt, ebenso Stellen, die noch nicht gemeldet sind.
    public func aufraeumen(gehoert: Set<String>) {
        for h in hoerbuecher where h.automatisch == true && h.podcast == nil && !h.positionOffen && gehoert.contains(h.id) {
            loesche(hoerbuch: h.id)
        }
    }

    public func loesche(hoerbuch id: String) {
        abbrechen("h|\(id)|")
        try? FileManager.default.removeItem(at: Self.ordner.appending(path: "h/\(id)"))
        hoerbuecher.removeAll { $0.id == id }
        fortschritt["h:\(id)"] = nil
        speichern()
    }

    public func loesche(titel ids: [String]) {
        for id in ids {
            abbrechen("t|\(id)|")
            if let datei = datei(fuerTitel: id) { try? FileManager.default.removeItem(at: datei) }
            wartendeTitel[id] = nil
            fortschritt["t:\(id)"] = nil
        }
        titel.removeAll { ids.contains($0.id) }
        speichern()
    }

    public func loescheAlles() {
        sitzung.getAllTasks { $0.forEach { $0.cancel() } }
        try? FileManager.default.removeItem(at: Self.ordner)
        try? FileManager.default.createDirectory(at: Self.ordner, withIntermediateDirectories: true)
        hoerbuecher = []
        titel = []
        wartendeTitel = [:]
        stellen = [:]
        fortschritt = [:]
        speichern()
    }

    private func abbrechen(_ praefix: String) {
        sitzung.getAllTasks { $0.filter { $0.taskDescription?.hasPrefix(praefix) == true }.forEach { $0.cancel() } }
    }

    // MARK: Hörposition offline

    /// Merkt die Stelle eines Hörbuchs; `offen` heißt: noch nicht an Audiobookshelf gemeldet.
    /// Geladene Hörbücher merken sich die Stelle immer, nur gestreamte nur, solange sie offen ist.
    public func merke(position: Double, hoerbuch id: String, offen: Bool, podcast: String? = nil, dauer: Double = 0) {
        if let i = hoerbuecher.firstIndex(where: { $0.id == id }) {
            hoerbuecher[i].position = position
            hoerbuecher[i].positionOffen = hoerbuecher[i].positionOffen || offen
            hoerbuecher[i].positionUm = Date()
        } else if offen {
            stellen[id] = OffeneStelle(id: id, podcast: podcast, position: position, dauer: dauer, um: Date())
        } else {
            return
        }
        speichern()
    }

    /// Audiobookshelf hat genau diese Stelle angenommen: Sie gilt nicht mehr als offen.
    public func gemeldet(position: Double, hoerbuch id: String) {
        if let i = hoerbuecher.firstIndex(where: { $0.id == id }), hoerbuecher[i].positionOffen, hoerbuecher[i].position == position {
            hoerbuecher[i].positionOffen = false
        } else if stellen[id]?.position == position {
            stellen[id] = nil
        } else {
            return
        }
        speichern()
    }

    /// Ob eine lokal gemerkte Stelle nachgetragen wird: nur, wenn sie neuer ist als der Stand des Servers.
    /// Sonst hat inzwischen ein anderes Gerät (z. B. der Fernseher) weitergehört, und dessen Stelle gilt.
    /// Ohne lokale Uhrzeit (gemerkt vor diesem Vergleich) gewinnt die weiter hinten liegende Stelle.
    public nonisolated static func nachtragenNoetig(lokal: Date?, server: Date?, lokaleStelle: Double, serverStelle: Double) -> Bool {
        guard let server else { return true }
        guard let lokal else { return lokaleStelle > serverStelle }
        return lokal > server
    }

    /// Meldet offen gebliebene Stellen an Audiobookshelf nach; mit `nur` allein die eines Hörbuchs bzw. einer Folge.
    public func nachtragen(_ abs: AudiobookshelfClient, nur: String? = nil) async {
        var offen = hoerbuecher.filter(\.positionOffen).map {
            OffeneStelle(id: $0.id, podcast: $0.podcast, position: $0.position, dauer: $0.dauer, um: $0.positionUm ?? .distantPast)
        } + stellen.values
        if let nur { offen = offen.filter { $0.id == nur } }
        guard !offen.isEmpty else { return }
        for o in offen {
            // Podcast-Folgen: Fortschritt gehört zum Podcast und zur Folge.
            let eintrag = o.podcast ?? o.id, folge = o.podcast != nil ? o.id : nil
            do {
                let server = try await abs.hoerstand(eintrag, folge: folge)
                if Self.nachtragenNoetig(lokal: o.um == .distantPast ? nil : o.um, server: server?.geaendert,
                                         lokaleStelle: o.position, serverStelle: server?.zeit ?? 0) {
                    try await abs.fortschrittMelden(eintrag, folge: folge, zeit: o.position, dauer: o.dauer)
                } else if let server, let i = hoerbuecher.firstIndex(where: { $0.id == o.id }), hoerbuecher[i].position == o.position {
                    // Der Server ist weiter: Dessen Stelle gilt jetzt auch für die geladene Fassung.
                    hoerbuecher[i].position = server.zeit
                    hoerbuecher[i].positionUm = server.geaendert
                    hoerbuecher[i].positionOffen = false
                }
            } catch is AudiobookshelfClient.EintragFehlt {
                // Gibt es nicht mehr (z. B. gelöschte Folge): Stelle verwerfen, sonst wird sie ewig nachgetragen.
            } catch {
                // Server nicht erreichbar: Die Stelle bleibt offen.
                continue
            }
            gemeldet(position: o.position, hoerbuch: o.id)
        }
        speichern()
    }

    // MARK: Rückmeldungen der Downloads

    fileprivate func meldeFortschritt(_ beschreibung: String, _ anteil: Double) {
        let teile = beschreibung.split(separator: "|").map(String.init)
        guard teile.count == 3 else { return }
        let schluessel = "\(teile[0]):\(teile[1])"
        if teile[0] == "h", let h = hoerbuecher.first(where: { $0.id == teile[1] }), let i = h.dateien.firstIndex(where: { $0.name == teile[2] }) {
            // Gesamtfortschritt: fertige Dateien plus Anteil der laufenden.
            let fertig = h.dateien.filter { FileManager.default.fileExists(atPath: Self.pfad(h, $0).path) }.count
            fortschritt[schluessel] = min((Double(fertig) + (i < h.dateien.count ? anteil : 0)) / Double(h.dateien.count), 0.99)
        } else {
            fortschritt[schluessel] = min(anteil, 0.99)
        }
    }

    fileprivate func fertig(_ beschreibung: String) {
        let teile = beschreibung.split(separator: "|").map(String.init)
        guard teile.count == 3 else { return }
        if teile[0] == "t" {
            if let t = wartendeTitel.removeValue(forKey: teile[1]) { titel.append(t) }
            fortschritt["t:\(teile[1])"] = nil
        } else if let h = hoerbuecher.first(where: { $0.id == teile[1] }),
                  h.dateien.allSatisfy({ FileManager.default.fileExists(atPath: Self.pfad(h, $0).path) }) {
            fortschritt["h:\(teile[1])"] = nil
        } else {
            pruefeHaenger(teile[1])
        }
        speichern()
    }

    fileprivate func fehlgeschlagen(_ beschreibung: String) {
        let teile = beschreibung.split(separator: "|").map(String.init)
        guard teile.count == 3 else { return }
        if teile[0] == "t" {
            wartendeTitel[teile[1]] = nil
            fortschritt["t:\(teile[1])"] = nil
            speichern()
        } else if hoerbuecher.first(where: { $0.id == teile[1] })?.podcast != nil {
            // Einzelne Folge: weg damit, der Podcast-Abgleich holt sie neu.
            loesche(hoerbuch: teile[1])
        } else {
            // Hörbuch: Die fertigen Dateien bleiben, nur die gescheiterte fehlt noch.
            pruefeHaenger(teile[1])
        }
    }
}

/// Empfängt die Rückmeldungen der Hintergrund-Downloads.
private final class Helfer: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    weak var offline: Offline?

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let beschreibung = downloadTask.taskDescription,
              (downloadTask.response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false else { return }
        let teile = beschreibung.split(separator: "|").map(String.init)
        guard teile.count == 3 else { return }
        // Die Datei muss hier sofort verschoben werden, danach löscht iOS sie.
        let ziel = Offline.ordner.appending(path: teile[0] == "h" ? "h/\(teile[1])/\(teile[2])" : "t/\(teile[2])")
        try? FileManager.default.createDirectory(at: ziel.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: ziel)
        try? FileManager.default.moveItem(at: location, to: ziel)
        Task { @MainActor in self.offline?.fertig(beschreibung) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let beschreibung = downloadTask.taskDescription, totalBytesExpectedToWrite > 0 else { return }
        let anteil = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        Task { @MainActor in self.offline?.meldeFortschritt(beschreibung, anteil) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let fehler = error != nil || !((task.response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false)
        guard fehler, let beschreibung = task.taskDescription, (error as? URLError)?.code != .cancelled else { return }
        Task { @MainActor in self.offline?.fehlgeschlagen(beschreibung) }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in
            self.offline?.hintergrundFertig?()
            self.offline?.hintergrundFertig = nil
        }
    }
}
