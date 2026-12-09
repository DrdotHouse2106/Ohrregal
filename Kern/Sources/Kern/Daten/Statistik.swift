import Foundation
import Observation

/// Verdichtete Hörstatistik eines Tages: echte Hörzeit in Sekunden, aufgeteilt nach Art und Namen.
/// Das Hörprotokoll taugt dafür nicht: Es wird nach dem Senden geleert und ist in der Größe begrenzt.
public struct Hoertag: Codable, Equatable, Sendable {
    /// Je Art: „musik“, „hoerbuch“, „podcast“, „radio“
    public var arten: [String: Double] = [:]
    public var kuenstler: [String: Double] = [:]
    public var hoerbuecher: [String: Double] = [:]
    public var reihen: [String: Double] = [:]
    public var podcasts: [String: Double] = [:]
    /// Zu Ende gehörte Musiktitel
    public var titel = 0
    /// Zu Ende gehörte Hörbücher
    public var fertig: [String] = []

    public init() {}

    enum CodingKeys: String, CodingKey { case arten, kuenstler, hoerbuecher, reihen, podcasts, titel, fertig }

    /// Fehlende Felder sind leer: Die Dateien bleiben lesbar, wenn später etwas dazukommt.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func werte(_ k: CodingKeys) -> [String: Double] { (try? c.decode([String: Double].self, forKey: k)) ?? [:] }
        arten = werte(.arten)
        kuenstler = werte(.kuenstler)
        hoerbuecher = werte(.hoerbuecher)
        reihen = werte(.reihen)
        podcasts = werte(.podcasts)
        titel = (try? c.decode(Int.self, forKey: .titel)) ?? 0
        fertig = (try? c.decode([String].self, forKey: .fertig)) ?? []
    }

    public var sekunden: Double { arten.values.reduce(0, +) }

    public mutating func zaehle(_ sekunden: Double, art: String, kuenstler k: String? = nil, hoerbuch: String? = nil,
                                reihe: String? = nil, podcast: String? = nil) {
        guard sekunden > 0 else { return }
        arten[art, default: 0] += sekunden
        if let k, !k.isEmpty { kuenstler[k, default: 0] += sekunden }
        if let hoerbuch, !hoerbuch.isEmpty { hoerbuecher[hoerbuch, default: 0] += sekunden }
        if let reihe, !reihe.isEmpty { reihen[reihe, default: 0] += sekunden }
        if let podcast, !podcast.isEmpty { podcasts[podcast, default: 0] += sekunden }
    }

    /// Zählt einen anderen Tag dazu (für Wochen, Monate und den Jahresrückblick).
    public mutating func dazu(_ t: Hoertag) {
        arten.merge(t.arten, uniquingKeysWith: +)
        kuenstler.merge(t.kuenstler, uniquingKeysWith: +)
        hoerbuecher.merge(t.hoerbuecher, uniquingKeysWith: +)
        reihen.merge(t.reihen, uniquingKeysWith: +)
        podcasts.merge(t.podcasts, uniquingKeysWith: +)
        titel += t.titel
        fertig += t.fertig.filter { !fertig.contains($0) }
    }
}

/// Auswertungen über die Tage (Schlüssel „2026-12-09“, Ortszeit).
public enum Hoerauswertung {
    public struct Balken: Equatable, Identifiable, Sendable {
        public let beginn: Date
        public let sekunden: Double
        public var id: Date { beginn }
    }

    /// Ab so vielen Sekunden zählt ein Tag als „gehört“.
    public static let hoertagAb = 60.0

    public static func schluessel(_ datum: Date, _ kalender: Calendar = .current) -> String {
        let t = kalender.dateComponents([.year, .month, .day], from: datum)
        return String(format: "%04d-%02d-%02d", t.year ?? 0, t.month ?? 0, t.day ?? 0)
    }

    /// Alles zusammengezählt, dessen Tag mit `anfang` beginnt: „2026“ = Jahr, „2026-12“ = Monat, leer = alles.
    public static func summe(_ tage: [String: Hoertag], anfang: String = "") -> Hoertag {
        tage.filter { $0.key.hasPrefix(anfang) }.values.reduce(into: Hoertag()) { $0.dazu($1) }
    }

    /// Hörzeit der letzten Wochen, älteste zuerst; die letzte ist die laufende.
    public static func wochen(_ tage: [String: Hoertag], bis heute: Date = Date(), anzahl: Int = 8, kalender: Calendar = .current) -> [Balken] {
        guard let diese = kalender.dateInterval(of: .weekOfYear, for: heute)?.start else { return [] }
        return (0..<anzahl).reversed().compactMap { w -> Balken? in
            guard let beginn = kalender.date(byAdding: .weekOfYear, value: -w, to: diese) else { return nil }
            var sekunden = 0.0
            for t in 0..<7 {
                if let tag = kalender.date(byAdding: .day, value: t, to: beginn) { sekunden += tage[schluessel(tag, kalender)]?.sekunden ?? 0 }
            }
            return Balken(beginn: beginn, sekunden: sekunden)
        }
    }

    /// Hörzeit der letzten Monate, ältester zuerst; der letzte ist der laufende.
    public static func monate(_ tage: [String: Hoertag], bis heute: Date = Date(), anzahl: Int = 12, kalender: Calendar = .current) -> [Balken] {
        guard let dieser = kalender.dateInterval(of: .month, for: heute)?.start else { return [] }
        return (0..<anzahl).reversed().compactMap { m -> Balken? in
            guard let beginn = kalender.date(byAdding: .month, value: -m, to: dieser) else { return nil }
            let anfang = String(schluessel(beginn, kalender).prefix(7))
            var sekunden = 0.0
            for (tag, werte) in tage where tag.hasPrefix(anfang) { sekunden += werte.sekunden }
            return Balken(beginn: beginn, sekunden: sekunden)
        }
    }

    /// Die meistgehörten Namen, längste Hörzeit zuerst.
    public static func meiste(_ werte: [String: Double], _ anzahl: Int = 5) -> [(name: String, sekunden: Double)] {
        werte.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(anzahl).map { (name: $0.key, sekunden: $0.value) }
    }

    /// Tage in Folge bis heute. Lief heute noch nichts, zählt die Folge bis gestern weiter.
    public static func tageInFolge(_ tage: [String: Hoertag], bis heute: Date = Date(), kalender: Calendar = .current) -> Int {
        func gehoert(_ zurueck: Int) -> Bool {
            guard let tag = kalender.date(byAdding: .day, value: -zurueck, to: heute) else { return false }
            return (tage[schluessel(tag, kalender)]?.sekunden ?? 0) >= hoertagAb
        }
        let start = gehoert(0) ? 0 : 1
        var n = start
        while gehoert(n) { n += 1 }
        return n - start
    }

    /// Längste Folge von Hörtagen in einem Jahr (für den Jahresrückblick).
    public static func laengsteFolge(_ tage: [String: Hoertag], jahr: Int, kalender: Calendar = .current) -> Int {
        guard var tag = kalender.date(from: DateComponents(year: jahr, month: 1, day: 1)) else { return 0 }
        var beste = 0, jetzt = 0
        while kalender.component(.year, from: tag) == jahr {
            jetzt = (tage[schluessel(tag, kalender)]?.sekunden ?? 0) >= hoertagAb ? jetzt + 1 : 0
            beste = max(beste, jetzt)
            guard let naechster = kalender.date(byAdding: .day, value: 1, to: tag) else { break }
            tag = naechster
        }
        return beste
    }
}

/// Die Hörstatistik auf dem iPhone. Sie verfällt nicht und braucht keinen Server.
@MainActor @Observable
public final class Statistik {
    public static let geteilt = Statistik()

    public private(set) var tage: [String: Hoertag] = [:]
    @ObservationIgnored private let ordner: URL
    private static let schreiber = DispatchQueue(label: "statistik")

    init() {
        ordner = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "statistik")
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        var alle: [String: Hoertag] = [:]
        for datei in (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? [] where datei.pathExtension == "json" {
            guard let daten = try? Data(contentsOf: datei), let monat = try? JSONDecoder().decode([String: Hoertag].self, from: daten) else { continue }
            alle.merge(monat) { $1 }
        }
        tage = alle
    }

    public func zaehle(_ sekunden: Double, art: String, kuenstler: String? = nil, hoerbuch: String? = nil,
                       reihe: String? = nil, podcast: String? = nil) {
        aendere { $0.zaehle(sekunden, art: art, kuenstler: kuenstler, hoerbuch: hoerbuch, reihe: reihe, podcast: podcast) }
    }

    public func titelGehoert() { aendere { $0.titel += 1 } }

    public func fertig(hoerbuch: String) { aendere { if !$0.fertig.contains(hoerbuch) { $0.fertig.append(hoerbuch) } } }

    /// Alles löschen (beim Abmelden mit „Daten löschen“).
    public func loeschen() {
        tage = [:]
        let ordner = ordner
        Self.schreiber.async {
            for datei in (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: datei) }
        }
    }

    private func aendere(_ aenderung: (inout Hoertag) -> Void) {
        let tag = Hoerauswertung.schluessel(Date())
        aenderung(&tage[tag, default: Hoertag()])
        // Je Monat eine kleine Datei; geschrieben wird nebenbei und der Reihe nach.
        let monat = String(tag.prefix(7))
        let daten = try? JSONEncoder().encode(tage.filter { $0.key.hasPrefix(monat) })
        let ziel = ordner.appending(path: monat + ".json")
        Self.schreiber.async { try? daten?.write(to: ziel, options: .atomic) }
    }
}
