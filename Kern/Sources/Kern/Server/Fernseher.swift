import CryptoKit
import Foundation
import Network
import Observation

/// „Vom iPhone auf den Fernseher“: findet Ohrregal-TV-Apps im Heimnetz (Bonjour `_ohrregal._tcp`)
/// und schickt ihnen, was gerade läuft. Gestreamt wird danach direkt vom eigenen Server zum Fernseher.
@MainActor @Observable
public final class Fernseher {
    public static let geteilt = Fernseher()

    public struct Geraet: Identifiable, Hashable, @unchecked Sendable {
        public let name: String
        let endpunkt: NWEndpoint
        /// Ziel für Rückfragen („192.168.1.20“).
        public var adresse: String { if case let .hostPort(h, _) = endpunkt { return "\(h)" }; return name }
        public var id: String { name }

        /// Von Hand eingegebene Adresse bzw. Adresse aus dem QR-Code („192.168.1.20“ oder „192.168.1.20:47811“).
        /// Nur private IPv4-Adressen im Heimnetz, keine Hostnamen: Zugangsdaten dürfen nie ins Internet gehen.
        public static func manuell(_ text: String) -> Geraet? {
            let t = text.trimmingCharacters(in: .whitespaces)
            let teile = t.split(separator: ":")
            guard let host = teile.first, Fernseher.istHeimnetz(String(host)) else { return nil }
            let port = teile.count > 1 ? UInt16(teile[1]) : 47811
            guard let port, let p = NWEndpoint.Port(rawValue: port) else { return nil }
            return Geraet(name: t, endpunkt: .hostPort(host: NWEndpoint.Host(String(host)), port: p))
        }
    }

    /// 10/8, 172.16/12, 192.168/16, 169.254/16 – sonst nein.
    public nonisolated static func istHeimnetz(_ ip: String) -> Bool {
        // Zurückgeschrieben muss derselbe Text herauskommen: „010.1.2.3“ läse die Verbindung sonst oktal als öffentliche Adresse.
        let z = ip.split(separator: ".").compactMap { UInt8($0) }
        guard z.count == 4, z.map(String.init).joined(separator: ".") == ip else { return false }
        return z[0] == 10 || (z[0] == 172 && (16...31).contains(z[1])) || (z[0] == 192 && z[1] == 168) || (z[0] == 169 && z[1] == 254)
    }

    /// Zugänge für den QR-Weg verschlüsseln (AES-GCM, Schlüssel = SHA-256 des Codes auf dem Bildschirm).
    /// Der Code selbst geht nicht übers Netz; nur der Fernseher, der ihn anzeigt, kann die Daten lesen.
    public nonisolated static func verschluesseln(_ json: [String: Any], code: String) throws -> String {
        let schluessel = SymmetricKey(data: SHA256.hash(data: Data(code.utf8)))
        let daten = try JSONSerialization.data(withJSONObject: json)
        guard let paket = try AES.GCM.seal(daten, using: schluessel).combined else { throw ServerFehler("Verschlüsseln fehlgeschlagen.") }
        return paket.base64EncodedString()
    }

    public private(set) var geraete: [Geraet] = []
    @ObservationIgnored private var browser: NWBrowser?

    public func suchen() {
        guard browser == nil else { return }
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: "_ohrregal._tcp", domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] ergebnisse, _ in
            let liste = ergebnisse.compactMap { r -> Geraet? in
                guard case let .service(name, _, _, _) = r.endpoint else { return nil }
                // Alle Fernseh-Sticks heißen „Android.local“: direkt an die mitgeschickte IPv4 und den Port des Dienstes.
                if case let .bonjour(txt) = r.metadata, let ip = txt["ip"], Self.istHeimnetz(ip),
                   let port = txt["port"].flatMap(UInt16.init).flatMap(NWEndpoint.Port.init(rawValue:)) {
                    return Geraet(name: name, endpunkt: .hostPort(host: NWEndpoint.Host(ip), port: port))
                }
                return Geraet(name: name, endpunkt: r.endpoint)
            }.sorted { $0.name < $1.name }
            Task { @MainActor in self?.geraete = liste }
        }
        b.start(queue: .main)
        browser = b
    }

    /// Kleine HTTP-Anfrage direkt über TCP (ohne URLSession: kein ATS, keine Namensauflösung nötig).
    /// `warten`: Sekunden bis zur Antwort (beim Einrichten wartet der Fernseher auf „Übernehmen“).
    public func sende(_ g: Geraet, _ pfad: String, json: [String: Any], warten: Double = 10) async throws {
        _ = try await frage(g, pfad, json: json, warten: warten)
    }

    /// Wie `sende`, liefert aber die Antwort des Fernsehers. Ohne `json` wird nur abgefragt (GET).
    func frage(_ g: Geraet, _ pfad: String, json: [String: Any]? = nil, warten: Double = 10) async throws -> [String: Any] {
        var anfrage = Data("GET \(pfad) HTTP/1.1\r\nHost: ohrregal\r\nConnection: close\r\n\r\n".utf8)
        if let json {
            let rumpf = try JSONSerialization.data(withJSONObject: json)
            anfrage = Data("POST \(pfad) HTTP/1.1\r\nHost: ohrregal\r\nContent-Type: application/json\r\nContent-Length: \(rumpf.count)\r\nConnection: close\r\n\r\n".utf8)
            anfrage.append(rumpf)
        }
        let text = String(decoding: try await Self.austausch(g.endpunkt, anfrage, warten: warten), as: UTF8.self)
        let code = Int(text.split(separator: " ").dropFirst().first ?? "") ?? 0
        let inhalt = text.components(separatedBy: "\r\n\r\n").dropFirst().joined(separator: "\r\n\r\n")
        let antwort = (try? JSONSerialization.jsonObject(with: Data(inhalt.utf8)) as? [String: Any]) ?? [:]
        guard (200..<300).contains(code) else {
            throw ServerFehler(antwort["text"] as? String ?? (code == 0 ? "Der Fernseher antwortet nicht." : "Der Fernseher meldet Fehler \(code)."))
        }
        return antwort
    }

    // MARK: Fernbedienung

    /// Was der Fernseher gerade spielt (aus `/gruppe/stand`). Ältere TV-Apps schicken weder Dauer noch Anzeige.
    public struct Stand: Equatable, Sendable {
        /// „musik“, „hoerbuch“ oder „radio“
        public let art: String
        /// Hörbuch bzw. Podcast und Folge
        public let id: String?
        public let folge: String?
        /// Sekunden; Hörbuch: im ganzen Buch, Musik: im Titel
        public let position: Double
        public let spielt: Bool
        public let index: Int
        public let dauer: Double
        public let titel: String
        public let untertitel: String
        public let kapitel: String?
        /// Sekunden, bis der Schlaf-Timer am Fernseher anhält
        public let schlafenIn: Double?
        /// Musik: die ganze Warteschlange
        public let liste: [Titel]
        /// Radio
        public let url: String?

        init?(_ j: [String: Any]?) {
            guard let j, let art = j["art"] as? String else { return nil }
            // Der Stand kommt ungeprüft aus dem Netz: Zahlen begrenzen, Kennungen (werden Teil einer Serveradresse) und Sender prüfen.
            func zahl(_ wert: Any?) -> Double? { (wert as? NSNumber).map { min(max($0.doubleValue, 0), 1e9) } }
            for k in ["id", "folge"] where art != "radio" {
                if let t = j[k] as? String, t.range(of: "^[A-Za-z0-9_-]{1,64}$", options: .regularExpression) == nil { return nil }
            }
            if let u = j["url"] as? String, !["http", "https"].contains(URL(string: u)?.scheme?.lowercased() ?? "") { return nil }
            self.art = art
            id = j["id"] as? String
            folge = j["folge"] as? String
            position = zahl(j["position"]) ?? 0
            spielt = j["spielt"] as? Bool ?? false
            index = Int(zahl(j["index"]) ?? 0)
            schlafenIn = zahl(j["schlafenIn"])
            url = j["url"] as? String
            liste = (j["titel"] as? [[String: Any]] ?? []).compactMap { t in
                guard let id = t["id"] as? String else { return nil }
                return Titel(id: id, title: t["titel"] as? String ?? "", artist: t["kuenstler"] as? String, artistId: nil,
                             album: t["album"] as? String, albumId: nil, coverArt: t["cover"] as? String,
                             duration: zahl(t["dauer"]).map { Int($0) }, track: nil, starred: nil, suffix: nil)
            }
            let laeuft = liste.indices.contains(index) ? liste[index] : nil
            let anzeige = j["anzeige"] as? [String: Any]
            dauer = zahl(j["dauer"]) ?? Double(laeuft?.duration ?? 0)
            titel = anzeige?["titel"] as? String ?? laeuft?.title ?? j["name"] as? String ?? ""
            untertitel = anzeige?["untertitel"] as? String ?? laeuft?.artist ?? (art == "radio" ? "Internetradio" : "")
            kapitel = anzeige?["kapitel"] as? String
        }
    }

    /// Aktionen, die jede TV-App kennt. Neuere nennen in `/status` zusätzlich „pause“, „abspielen“, „springen“, „stopp“.
    static let immer: Set<String> = ["umschalten", "weiter", "zurueck"]

    /// Der Fernseher, den das iPhone gerade fernbedient (nach „Auf dem Fernseher abspielen“).
    public private(set) var aktiv: Geraet?
    public private(set) var stand: Stand?
    public private(set) var kann = Fernseher.immer
    public private(set) var erreichbar = true
    @ObservationIgnored private var gefragt = false

    public func fernbedienen(_ g: Geraet) {
        aktiv = g
        stand = nil
        kann = Self.immer
        erreichbar = true
        gefragt = false
    }

    public func loslassen() {
        aktiv = nil
        stand = nil
    }

    /// Liest neu, was am Fernseher läuft (die Fernbedienung fragt im Sekundentakt).
    public func aktualisieren() async {
        guard let g = aktiv else { return }
        do {
            if !gefragt {
                // Fehlt „steuern“, ist es eine ältere TV-App: Sie beantwortet Unbekanntes mit „ok“, ohne etwas zu tun.
                if let liste = try await frage(g, "/status", warten: 4)["steuern"] as? [String] { kann = Set(liste) }
                gefragt = true
            }
            let antwort = try await frage(g, "/gruppe/stand", warten: 4)
            guard aktiv == g else { return }
            stand = Stand(antwort["stand"] as? [String: Any])
            erreichbar = true
        } catch {
            if aktiv == g { erreichbar = false }
        }
    }

    /// Schickt eine Aktion an den Fernseher. Neuere TV-Apps antworten mit dem Stand danach
    /// (bei „stopp“: der letzte Stand vor dem Beenden).
    @discardableResult
    public func steuere(_ aktion: String, _ mehr: [String: Any] = [:]) async throws -> Stand? {
        guard let g = aktiv else { return nil }
        let antwort = try await frage(g, "/steuern", json: mehr.merging(["aktion": aktion]) { $1 })
        let neu = Stand(antwort["stand"] as? [String: Any])
        if let neu, aktiv == g, aktion != "stopp" { stand = neu }
        return neu
    }

    /// Play/Pause am Fernseher.
    public func umschalten() async throws {
        try await steuere(kann.contains("pause") ? (stand?.spielt == true ? "pause" : "abspielen") : "umschalten")
    }

    private final class Lauf: @unchecked Sendable {
        var fertig = false
        var daten = Data()
    }

    nonisolated static func austausch(_ ziel: NWEndpoint, _ daten: Data, warten: Double) async throws -> Data {
        let verbindung = NWConnection(to: ziel, using: .tcp)
        let schlange = DispatchQueue(label: "fernseher")
        let lauf = Lauf()
        return try await withCheckedThrowingContinuation { fortsetzung in
            func ende(_ ergebnis: Result<Data, Error>) {
                guard !lauf.fertig else { return }
                lauf.fertig = true
                verbindung.cancel()
                fortsetzung.resume(with: ergebnis)
            }
            func lesen() {
                verbindung.receive(minimumIncompleteLength: 1, maximumLength: 65536) { teil, _, komplett, fehler in
                    if let teil { lauf.daten.append(teil) }
                    if komplett || fehler != nil { ende(.success(lauf.daten)) } else { lesen() }
                }
            }
            verbindung.stateUpdateHandler = { zustand in
                switch zustand {
                case .ready:
                    verbindung.send(content: daten, completion: .contentProcessed { fehler in if let fehler { ende(.failure(fehler)) } })
                    lesen()
                case .failed(let fehler), .waiting(let fehler):
                    ende(.failure(fehler))
                default:
                    break
                }
            }
            verbindung.start(queue: schlange)
            schlange.asyncAfter(deadline: .now() + warten) { ende(.failure(ServerFehler("Der Fernseher antwortet nicht. Ist Ohrregal dort geöffnet?"))) }
        }
    }
}
