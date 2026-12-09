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
