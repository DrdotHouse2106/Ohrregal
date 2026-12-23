import XCTest
@testable import Kern

final class NavidromeClientTests: XCTestCase {
    /// Beispiel aus der Subsonic-Dokumentation.
    func testToken() {
        XCTAssertEqual(NavidromeClient.token(passwort: "sesame", salt: "c19b2d"), "26719a1196d2a940705a59634eb18eab")
    }

    func testAdresse() {
        let client = NavidromeClient(server: URL(string: "https://musik.example")!, benutzer: "ich", passwort: "sesame")
        let url = client.adresse("getAlbumList2", ["type": "frequent"], salt: "c19b2d").absoluteString
        XCTAssertTrue(url.hasPrefix("https://musik.example/rest/getAlbumList2?"))
        XCTAssertTrue(url.contains("t=26719a1196d2a940705a59634eb18eab"))
        XCTAssertTrue(url.contains("type=frequent"))
        XCTAssertTrue(url.contains("u=ich"))
        XCTAssertFalse(url.contains("sesame"))
    }

    /// Cover-Adressen bleiben gleich, damit sie zwischengespeichert werden.
    func testCoverAdresseBleibtGleich() {
        let client = NavidromeClient(server: URL(string: "https://musik.example")!, benutzer: "ich", passwort: "x")
        XCTAssertEqual(client.coverURL("al-1", groesse: 300), client.coverURL("al-1", groesse: 300))
    }

    func testAlbenLesen() throws {
        let json = """
        {"subsonic-response":{"status":"ok","version":"1.16.1","albumList2":{"album":[
          {"id":"al-1","name":"4630 Bochum","artist":"Herbert Grönemeyer","artistId":"ar-1","coverArt":"al-1","year":1984,"songCount":10}
        ]}}}
        """
        let alben = try NavidromeClient.lies(Data(json.utf8)).albumList2?.album
        XCTAssertEqual(alben?.first?.name, "4630 Bochum")
        XCTAssertEqual(alben?.first?.year, 1984)
    }

    func testMehrfachParameter() {
        let client = NavidromeClient(server: URL(string: "https://musik.example")!, benutzer: "ich", passwort: "x")
        let url = client.adresse("updatePlaylist", ["playlistId": "p1"], mehrfach: [("songIdToAdd", "a"), ("songIdToAdd", "b")]).absoluteString
        XCTAssertTrue(url.contains("songIdToAdd=a&songIdToAdd=b"))
    }

    func testSongtext() throws {
        let json = #"{"subsonic-response":{"status":"ok","lyricsList":{"structuredLyrics":[{"synced":true,"line":[{"start":1500,"value":"Erste Zeile"},{"start":4000,"value":"Zweite"}]}]}}}"#
        let text = try NavidromeClient.lies(Data(json.utf8)).lyricsList?.structuredLyrics?.first?.line
        XCTAssertEqual(text?.first?.value, "Erste Zeile")
        XCTAssertEqual(text?.last?.start, 4000)
    }

    func testFehlerWirdGemeldet() {
        let json = #"{"subsonic-response":{"status":"failed","error":{"code":40,"message":"Wrong username or password"}}}"#
        XCTAssertThrowsError(try NavidromeClient.lies(Data(json.utf8))) { fehler in
            XCTAssertEqual(fehler.localizedDescription, "Benutzername oder Passwort falsch.")
        }
    }
}

final class MusikwunschTests: XCTestCase {
    func testAlbumTolerant() throws {
        let json = #"{"alben":[{"mbid":"m1","titel":"Beispielalbum","kuenstler":"Beispielband","jahr":2003,"typ":"Album","status":"fehlt"},{"mbid":"m2","titel":"Single"}]}"#
        struct Liste: Decodable { let alben: [LidarrAlbum] }
        let alben = try JSONDecoder().decode(Liste.self, from: Data(json.utf8)).alben
        XCTAssertEqual(alben.first?.jahr, "2003")
        XCTAssertEqual(alben.last?.status, "fehlt")
        XCTAssertEqual(alben.first?.statusText, "Fehlt")
    }
}

final class MusikordnerTests: XCTestCase {
    func testIdAlsZahlOderText() throws {
        let json = #"{"subsonic-response":{"status":"ok","musicFolders":{"musicFolder":[{"id":1,"name":"Musik"},{"id":"2","name":"Youtube Musik"}]}}}"#
        let ordner = try NavidromeClient.lies(Data(json.utf8)).musicFolders?.musicFolder
        XCTAssertEqual(ordner?.map(\.id), ["1", "2"])
    }
}

final class AdresseTests: XCTestCase {
    func testAufbereiten() {
        XCTAssertEqual(Adresse.aufbereiten("musik.example.de")?.absoluteString, "https://musik.example.de")
        XCTAssertEqual(Adresse.aufbereiten("http://musik.example.de/app/")?.absoluteString, "https://musik.example.de")
        XCTAssertEqual(Adresse.aufbereiten("http://192.168.1.10:4533")?.absoluteString, "http://192.168.1.10:4533")
        XCTAssertEqual(Adresse.aufbereiten("http://nas.local:13378")?.absoluteString, "http://nas.local:13378")
        XCTAssertNil(Adresse.aufbereiten(""))
    }

    func testDeutscheMeldung() {
        XCTAssertTrue(URLError(.appTransportSecurityRequiresSecureConnection).deutsch.contains("https://"))
        XCTAssertEqual(ServerFehler("Benutzername oder Passwort falsch.").deutsch, "Benutzername oder Passwort falsch.")
    }
}

final class UnscharfTests: XCTestCase {
    func testTippfehlerUndUmlaute() {
        XCTAssertGreaterThan(Unscharf.aehnlichkeit("Grönemeier", "Herbert Grönemeyer"), 0.7)
        XCTAssertGreaterThan(Unscharf.aehnlichkeit("groenemeyer", "Herbert Grönemeyer"), 0.9)
        XCTAssertGreaterThan(Unscharf.aehnlichkeit("fitzk", "Sebastian Fitzek"), 0.7)
        XCTAssertLessThan(Unscharf.aehnlichkeit("Metallica", "Herbert Grönemeyer"), 0.5)
    }
}

final class PodcastTests: XCTestCase {
    func testNeueFolgeLesen() throws {
        let json = #"{"episodes":[{"libraryItemId":"li-1","id":"ep-1","title":"Folge 1","description":"<p>Text</p>","publishedAt":null,"addedAt":1762992000000,"duration":1234.5,"audioFile":{"duration":1234.5},"podcast":{"metadata":{"title":"Nachrichten","author":"Kanal"}}}],"limit":20,"page":0}"#
        struct Liste: Decodable { let episodes: [Folge] }
        let f = try JSONDecoder().decode(Liste.self, from: Data(json.utf8)).episodes[0]
        XCTAssertEqual(f.podcastTitel, "Nachrichten")
        XCTAssertEqual(f.duration, 1234.5)
        XCTAssertEqual(f.description?.trimmingCharacters(in: .whitespacesAndNewlines), "Text")
        XCTAssertNotNil(f.datum)
    }

    func testPodcastAutor() throws {
        let json = #"{"id":"li-1","mediaType":"podcast","media":{"metadata":{"title":"Nachrichten","author":"Kanal"}}}"#
        let p = try JSONDecoder().decode(Hoerbuch.self, from: Data(json.utf8))
        XCTAssertEqual(p.autor, "Kanal")
        XCTAssertEqual(p.mediaType, "podcast")
    }
}

final class SenderTests: XCTestCase {
    func testNavidromeSenderOhneBild() throws {
        let json = #"{"subsonic-response":{"status":"ok","internetRadioStations":{"internetRadioStation":[{"id":"1","name":"WDR 4","streamUrl":"https://icecast.wdr.de/wdr/wdr4/rheinruhr/mp3/128/stream.mp3"}]}}}"#
        let s = try NavidromeClient.lies(Data(json.utf8)).internetRadioStations?.internetRadioStation?.first
        XCTAssertEqual(s?.name, "WDR 4")
        XCTAssertNil(s?.bild)
    }
}

final class PodcastAboTests: XCTestCase {
    func testSucheUndAbos() throws {
        let suche = #"{"treffer":[{"feedUrl":"https://f.example/rss","titel":"Beispiel","autor":"Sender","cover":null,"genre":"News","folgen":120,"itunesId":123,"absItemId":null}]}"#
        struct Liste: Decodable { let treffer: [PodcastTreffer] }
        let t = try JSONDecoder().decode(Liste.self, from: Data(suche.utf8)).treffer[0]
        XCTAssertNil(t.absItemId)
        XCTAssertEqual(PodcastTreffer(kopie: t, absItemId: "li-9").absItemId, "li-9")
        let abos = #"{"abos":[{"absItemId":"li-9","titel":"Beispiel","feedUrl":"https://f.example/rss","vonMir":true,"erstellt":"2026-11-13T20:00:00Z"}],"eingerichtet":false}"#
        let a = try JSONDecoder().decode(PodcastAbos.self, from: Data(abos.utf8))
        XCTAssertFalse(a.eingerichtet)
        XCTAssertEqual(a.abos.first?.vonMir, true)
    }
}

final class TitelTests: XCTestCase {
    func testGrossbuchstaben() {
        XCTAssertEqual("DIE WAHRHEIT ÜBER DIE CDU".ohneGrossbuchstaben, "Die Wahrheit Über Die CDU")
        XCTAssertEqual("Landwirtschaft erLEEben mit Anthony Lee".ohneGrossbuchstaben, "Landwirtschaft erLEEben mit Anthony Lee")
        XCTAssertEqual("Das sagt die USA!".ohneGrossbuchstaben, "Das sagt die USA!")
    }
}

final class FolgenRichtungTests: XCTestCase {
    private func folge(_ id: String) throws -> Folge {
        try JSONDecoder().decode(Folge.self, from: Data(#"{"id":"\#(id)","title":"\#(id)"}"#.utf8))
    }

    func testNaechste() throws {
        let alle = try ["f5", "f4", "f3", "f2", "f1"].map(folge)   // neueste zuerst
        let stand = ["f3": 1.0]
        XCTAssertEqual(FolgenRichtung.naechste(nach: "f4", in: alle, stand: stand, richtung: .aelter)?.id, "f2")
        XCTAssertEqual(FolgenRichtung.naechste(nach: "f2", in: alle, stand: stand, richtung: .neuer)?.id, "f4")
        XCTAssertEqual(FolgenRichtung.naechste(nach: "f1", in: alle, stand: stand, richtung: .aelter)?.id, "f5")
        XCTAssertNil(FolgenRichtung.naechste(nach: "f4", in: alle, stand: stand, richtung: .aus))
    }
}

final class FernseherSicherheitTests: XCTestCase {
    func testNurHeimnetz() {
        XCTAssertTrue(Fernseher.istHeimnetz("192.168.1.41"))
        XCTAssertTrue(Fernseher.istHeimnetz("10.0.0.5"))
        XCTAssertTrue(Fernseher.istHeimnetz("172.20.1.1"))
        XCTAssertFalse(Fernseher.istHeimnetz("172.32.1.1"))
        XCTAssertFalse(Fernseher.istHeimnetz("8.8.8.8"))
        XCTAssertFalse(Fernseher.istHeimnetz("boese.example.com"))
        XCTAssertFalse(Fernseher.istHeimnetz("192.168.1"))
        for t in ["010.209.1.2", "10.0.0.01", "+10.0.0.1", "0x0a.0.0.1", "10..0.0.1", "10.0.0.1."] { XCTAssertFalse(Fernseher.istHeimnetz(t), t) }
    }

    func testStandVomFernseherWirdGeprueft() {
        XCTAssertNotNil(Fernseher.Stand(["art": "hoerbuch", "id": "0b1c-4e_f", "folge": "f1"]))
        XCTAssertNil(Fernseher.Stand(["art": "hoerbuch", "id": "../../api/users"]))
        XCTAssertNil(Fernseher.Stand(["art": "hoerbuch", "id": "b1", "folge": "x?y=1"]))
        XCTAssertNotNil(Fernseher.Stand(["art": "radio", "id": "https://radio.example/a", "url": "https://radio.example/a"]))
        XCTAssertNil(Fernseher.Stand(["art": "radio", "url": "file:///etc/hosts"]))
        XCTAssertEqual(Fernseher.Stand(["art": "musik", "index": 1e300])?.index, 1_000_000_000)
    }

    @MainActor func testManuellLehntAussenAb() {
        XCTAssertNil(Fernseher.Geraet.manuell("evil.example:443"))
        XCTAssertNil(Fernseher.Geraet.manuell("1.2.3.4:47811"))
        XCTAssertNotNil(Fernseher.Geraet.manuell("192.168.1.20"))
    }

    func testVerschluesseln() throws {
        let paket = try Fernseher.verschluesseln(["passwort": "geheim"], code: "abcdefgh23")
        XCTAssertFalse(paket.contains("geheim"))
        XCTAssertGreaterThan(Data(base64Encoded: paket)?.count ?? 0, 12 + 16)
    }
}
