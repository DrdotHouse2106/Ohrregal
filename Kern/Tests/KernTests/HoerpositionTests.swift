import XCTest
@testable import Kern

final class RestzeitTests: XCTestCase {
    func testRestzeitMitTempo() {
        XCTAssertEqual(Restzeit.sekunden(von: 600, bis: 1800), 1200)
        XCTAssertEqual(Restzeit.sekunden(von: 600, bis: 1800, tempo: 1.5), 800)
        XCTAssertEqual(Restzeit.sekunden(von: 2000, bis: 1800, tempo: 2), 0)
    }

    func testText() {
        XCTAssertEqual(Restzeit.text(20), "unter 1 Min.")
        XCTAssertEqual(Restzeit.text(42 * 60), "42 Min.")
        XCTAssertEqual(Restzeit.text(3 * 3600 + 5 * 60), "3 Std. 5 Min.")
    }

    /// Ein Abbruch zählt nur nahe am Schluss als Ende, mitten in der Datei ist es ein Netzabbruch.
    func testAbbruchNurAmSchlussIstEnde() {
        XCTAssertTrue(Restzeit.amEnde(3598, ende: 3600))
        XCTAssertFalse(Restzeit.amEnde(1200, ende: 3600))
        XCTAssertFalse(Restzeit.amEnde(1200, ende: 0))
    }
}

final class NachtragenTests: XCTestCase {
    private let frueher = Date(timeIntervalSince1970: 1_000_000), spaeter = Date(timeIntervalSince1970: 1_000_600)

    func testServerKenntNichts() {
        XCTAssertTrue(Offline.nachtragenNoetig(lokal: frueher, server: nil, lokaleStelle: 100, serverStelle: 0))
    }

    func testLokalNeuer() {
        XCTAssertTrue(Offline.nachtragenNoetig(lokal: spaeter, server: frueher, lokaleStelle: 100, serverStelle: 900))
    }

    /// Am Fernseher weitergehört: Die alte Stelle vom iPhone darf den Server nicht überschreiben.
    func testServerNeuer() {
        XCTAssertFalse(Offline.nachtragenNoetig(lokal: frueher, server: spaeter, lokaleStelle: 100, serverStelle: 900))
        XCTAssertFalse(Offline.nachtragenNoetig(lokal: frueher, server: spaeter, lokaleStelle: 900, serverStelle: 100))
    }

    /// Stellen ohne Uhrzeit (vor dem Update gemerkt): Die weiter hinten liegende gewinnt.
    func testOhneUhrzeit() {
        XCTAssertTrue(Offline.nachtragenNoetig(lokal: nil, server: spaeter, lokaleStelle: 900, serverStelle: 100))
        XCTAssertFalse(Offline.nachtragenNoetig(lokal: nil, server: spaeter, lokaleStelle: 100, serverStelle: 900))
    }

    func testHoerstandLesen() throws {
        let json = #"{"id":"p1","libraryItemId":"li_1","episodeId":null,"duration":3600,"progress":0.25,"currentTime":900,"isFinished":false,"lastUpdate":1765230000000}"#
        let s = try JSONDecoder().decode(Hoerstand.self, from: Data(json.utf8))
        XCTAssertEqual(s.anteil, 0.25)
        XCTAssertEqual(s.rest, 2700)
        XCTAssertEqual(s.geaendert, Date(timeIntervalSince1970: 1_765_230_000))
    }
}

final class ReiheTests: XCTestCase {
    private func buch(_ id: String) -> Hoerbuch {
        try! JSONDecoder().decode(Hoerbuch.self, from: Data(#"{"id":"\#(id)","media":{"metadata":{"title":"Teil \#(id)"}}}"#.utf8))
    }

    func testNaechsterTeil() {
        let reihe = ["1", "2", "3", "4"].map(buch)
        XCTAssertEqual(Hoerbuch.naechsterTeil(nach: "2", in: reihe)?.id, "3")
        // Schon gehörte Teile werden übersprungen.
        XCTAssertEqual(Hoerbuch.naechsterTeil(nach: "2", in: reihe, gehoert: ["3"])?.id, "4")
        XCTAssertNil(Hoerbuch.naechsterTeil(nach: "4", in: reihe))
        XCTAssertNil(Hoerbuch.naechsterTeil(nach: "x", in: reihe))
    }
}

final class FernbedienungTests: XCTestCase {
    private func stand(_ json: String) -> Fernseher.Stand? {
        Fernseher.Stand(try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    }

    func testStandHoerbuch() {
        let s = stand(#"{"art":"hoerbuch","id":"li_1","folge":null,"position":1234.5,"spielt":true,"tempo":1.0,"index":2,"dauer":36000,"anzeige":{"titel":"Das Buch","untertitel":"Die Autorin","kapitel":"Kapitel 3"},"schlafenIn":540}"#)
        XCTAssertEqual(s?.id, "li_1")
        XCTAssertNil(s?.folge)
        XCTAssertEqual(s?.position, 1234.5)
        XCTAssertEqual(s?.spielt, true)
        XCTAssertEqual(s?.dauer, 36000)
        XCTAssertEqual(s?.titel, "Das Buch")
        XCTAssertEqual(s?.kapitel, "Kapitel 3")
        XCTAssertEqual(s?.schlafenIn, 540)
    }

    /// Ältere TV-Apps schicken weder Dauer noch Anzeige: Beides kommt dann aus der Warteschlange.
    func testStandMusikAlteApp() {
        let s = stand(#"{"art":"musik","position":12,"spielt":false,"index":1,"titel":[{"id":"a","titel":"Eins","kuenstler":"X","album":"A","cover":null,"dauer":200},{"id":"b","titel":"Zwei","kuenstler":"Y","album":"B","cover":"c1","dauer":180}]}"#)
        XCTAssertEqual(s?.liste.map(\.id), ["a", "b"])
        XCTAssertEqual(s?.titel, "Zwei")
        XCTAssertEqual(s?.untertitel, "Y")
        XCTAssertEqual(s?.dauer, 180)
        XCTAssertEqual(s?.liste.last?.coverArt, "c1")
        XCTAssertNil(stand("{}"))
        XCTAssertNil(Fernseher.Stand(nil))
    }
}

final class StatistikTests: XCTestCase {
    private var kalender: Calendar {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = TimeZone(identifier: "Europe/Berlin")!
        k.firstWeekday = 2
        return k
    }

    private func tag(_ jahr: Int, _ monat: Int, _ tag: Int) -> Date {
        kalender.date(from: DateComponents(year: jahr, month: monat, day: tag, hour: 12))!
    }

    private func hoertag(_ sekunden: Double, kuenstler: String? = nil) -> Hoertag {
        var t = Hoertag()
        t.zaehle(sekunden, art: "musik", kuenstler: kuenstler)
        return t
    }

    func testVerdichten() {
        var t = Hoertag()
        t.zaehle(600, art: "musik", kuenstler: "Lee")
        t.zaehle(300, art: "musik", kuenstler: "Lee")
        t.zaehle(1200, art: "hoerbuch", hoerbuch: "Das Buch", reihe: "Die Reihe")
        t.zaehle(60, art: "podcast", podcast: "Der Podcast")
        t.zaehle(0, art: "radio")
        XCTAssertEqual(t.sekunden, 2160)
        XCTAssertEqual(t.arten, ["musik": 900, "hoerbuch": 1200, "podcast": 60])
        XCTAssertEqual(t.kuenstler, ["Lee": 900])
        XCTAssertEqual(t.reihen, ["Die Reihe": 1200])
        XCTAssertEqual(t.podcasts, ["Der Podcast": 60])
    }

    func testSummeUndMeiste() {
        var zweiter = hoertag(100, kuenstler: "B")
        zweiter.fertig = ["Das Buch"]
        zweiter.titel = 2
        let tage = ["2026-11-30": hoertag(500, kuenstler: "A"), "2026-12-01": zweiter, "2026-12-02": hoertag(200, kuenstler: "A"),
                    "2025-12-02": hoertag(9000, kuenstler: "C")]
        let dezember = Hoerauswertung.summe(tage, anfang: "2026-12")
        XCTAssertEqual(dezember.sekunden, 300)
        XCTAssertEqual(dezember.titel, 2)
        XCTAssertEqual(dezember.fertig, ["Das Buch"])
        let jahr = Hoerauswertung.summe(tage, anfang: "2026")
        XCTAssertEqual(Hoerauswertung.meiste(jahr.kuenstler).map(\.name), ["A", "B"])
        XCTAssertEqual(Hoerauswertung.meiste(jahr.kuenstler).first?.sekunden, 700)
        XCTAssertEqual(Hoerauswertung.meiste(Hoerauswertung.summe(tage).kuenstler, 1).map(\.name), ["C"])
    }

    func testWochenUndMonate() {
        // Der 9.12.2026 ist ein Mittwoch; die Woche beginnt am Montag, 7.12.
        let tage = ["2026-12-07": hoertag(100), "2026-12-09": hoertag(200), "2026-12-06": hoertag(400), "2026-11-15": hoertag(50)]
        let wochen = Hoerauswertung.wochen(tage, bis: tag(2026, 12, 9), anzahl: 3, kalender: kalender)
        XCTAssertEqual(wochen.map(\.sekunden), [0, 400, 300])
        XCTAssertEqual(Hoerauswertung.schluessel(wochen[2].beginn, kalender), "2026-12-07")
        let monate = Hoerauswertung.monate(tage, bis: tag(2026, 12, 9), anzahl: 3, kalender: kalender)
        XCTAssertEqual(monate.map(\.sekunden), [0, 50, 700])
    }

    func testTageInFolge() {
        let tage = ["2026-12-09": hoertag(30), "2026-12-08": hoertag(600), "2026-12-07": hoertag(600), "2026-12-05": hoertag(600),
                    "2026-03-01": hoertag(90), "2026-03-02": hoertag(90), "2026-03-03": hoertag(90)]
        // Heute lief noch zu wenig: Die Folge zählt bis gestern.
        XCTAssertEqual(Hoerauswertung.tageInFolge(tage, bis: tag(2026, 12, 9), kalender: kalender), 2)
        XCTAssertEqual(Hoerauswertung.tageInFolge(tage, bis: tag(2026, 12, 8), kalender: kalender), 2)
        XCTAssertEqual(Hoerauswertung.tageInFolge(tage, bis: tag(2026, 12, 11), kalender: kalender), 0)
        XCTAssertEqual(Hoerauswertung.laengsteFolge(tage, jahr: 2026, kalender: kalender), 3)
    }

    /// Ältere Dateien ohne neue Felder bleiben lesbar.
    func testLesenOhneFelder() throws {
        let t = try JSONDecoder().decode(Hoertag.self, from: Data(#"{"arten":{"musik":120}}"#.utf8))
        XCTAssertEqual(t.sekunden, 120)
        XCTAssertEqual(t.titel, 0)
        XCTAssertEqual(try JSONDecoder().decode(Hoertag.self, from: JSONEncoder().encode(t)), t)
    }
}
