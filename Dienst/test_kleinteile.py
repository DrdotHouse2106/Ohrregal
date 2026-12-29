"""Kleine Bausteine des Dienstes, die sich ohne Server prüfen lassen: Dateinamen und Zielordner, Sperre nach
Fehlversuchen, erlaubte Ohrwurm-Aufrufe, Bereinigen von Fehlertexten und YouTube-Titeln. Nur erfundene Namen.
Aufruf: python3 -m unittest test_kleinteile.py"""
import re, types, unittest
from datetime import timezone
from unittest import mock

import hoerbuch_wunsch as h


class Ablage(unittest.TestCase):
    """Aus Titel und Autor wird ein Ordner in der Bibliothek – nie einer außerhalb."""

    def setUp(self):
        h.E = types.SimpleNamespace(bibliothek="/bib", sab_pfade=[("/downloads", "/daten/dl")])

    def test_dateiname_ohne_verbotene_zeichen(self):
        self.assertEqual(h.dateiname('a/b\\c:d*e?f"g<h>i|j'), "a b c d e f g h i j")
        self.assertEqual(h.dateiname("Tom  &   Jerry."), "Tom & Jerry")
        self.assertEqual(h.dateiname("...Titel..."), "Titel")

    def test_dateiname_nie_leer_und_begrenzt(self):
        for s in ("", None, "..", "  .. ", "///"):
            self.assertEqual(h.dateiname(s), "Unbekannt")
        self.assertEqual(len(h.dateiname("x" * 300)), 120)

    def test_zielordner_mit_reihe_und_teil(self):
        w = dict(autor="Mara Quell; Zweiter Autor", titel="Das Nebelschiff: Roman", reihe="Nebel/Meer", teil="2")
        self.assertEqual(h.zielordner(w), "/bib/Mara Quell/Nebel Meer/2 - Das Nebelschiff Roman")

    def test_zielordner_ohne_reihe(self):
        self.assertEqual(h.zielordner(dict(autor="A & B", titel="T", reihe=None, teil=None)), "/bib/A/T")
        self.assertEqual(h.zielordner(dict(autor="A", titel="T", reihe="R", teil=None)), "/bib/A/R/T")

    def test_zielordner_bleibt_in_der_bibliothek(self):
        for w in (dict(autor="../..", titel="../../x", reihe=None, teil=None),
                  dict(autor="/etc", titel="passwd", reihe="..", teil="../.."),
                  dict(autor="", titel="", reihe="", teil="")):
            ziel = h.zielordner(w)
            self.assertTrue(ziel.startswith("/bib/"), ziel)
            self.assertNotIn("..", ziel.split("/"))

    def test_sab_pfad_wird_uebersetzt(self):
        self.assertEqual(h.sab_pfad("/downloads/complete/x"), "/daten/dl/complete/x")
        self.assertEqual(h.sab_pfad("/anders/x"), "/anders/x")


class Sperre(unittest.TestCase):
    """Nach 10 Fehlversuchen in 10 Minuten ist eine Adresse 15 Minuten gesperrt."""

    def setUp(self):
        h.FEHLVERSUCHE.clear()
        self.addCleanup(h.FEHLVERSUCHE.clear)

    def test_sperrt_erst_bei_der_grenze_und_nur_diese_adresse(self):
        with mock.patch.object(h, "log"):
            for _ in range(h.FEHL_GRENZE - 1):
                h.fehlversuch("192.0.2.1")
            self.assertFalse(h.gesperrt("192.0.2.1"))
            h.fehlversuch("192.0.2.1")
        self.assertTrue(h.gesperrt("192.0.2.1"))
        self.assertFalse(h.gesperrt("192.0.2.2"))

    def test_sperre_laeuft_ab(self):
        with mock.patch.object(h, "log"), mock.patch.object(h.time, "time", return_value=1000.0):
            for _ in range(h.FEHL_GRENZE):
                h.fehlversuch("192.0.2.1")
            self.assertTrue(h.gesperrt("192.0.2.1"))
        with mock.patch.object(h.time, "time", return_value=1000.0 + h.FEHL_DAUER - 1):
            self.assertTrue(h.gesperrt("192.0.2.1"))
        with mock.patch.object(h.time, "time", return_value=1000.0 + h.FEHL_DAUER + 1):
            self.assertFalse(h.gesperrt("192.0.2.1"))

    def test_alte_fehlversuche_zaehlen_nicht(self):
        with mock.patch.object(h, "log"):
            with mock.patch.object(h.time, "time", return_value=1000.0):
                for _ in range(h.FEHL_GRENZE - 1):
                    h.fehlversuch("192.0.2.1")
            with mock.patch.object(h.time, "time", return_value=1000.0 + h.FEHL_FENSTER + 1):
                h.fehlversuch("192.0.2.1")
                self.assertFalse(h.gesperrt("192.0.2.1"))


class OhrwurmAufrufe(unittest.TestCase):
    """Die App darf über den Dienst nur diese Aufrufe an Ohrwurm schicken; Einsortieren und Stand nie."""

    def erlaubt(self, methode, rest):
        return any(m == methode and re.fullmatch(p, rest) for m, p in h.Schnittstelle.OHRWURM_ERLAUBT)

    def test_erlaubt(self):
        for methode, rest in (("GET", "status"), ("GET", "suche"), ("GET", "wuensche"), ("GET", "kuenstler/12"),
                              ("GET", "wuensche/5/treffer"), ("POST", "wuensche"), ("POST", "folgen"),
                              ("POST", "neuheiten/gesehen"), ("POST", "wuensche/5/treffer"),
                              ("DELETE", "wuensche/5"), ("DELETE", "folgen/7"), ("DELETE", "apple-mediathek")):
            self.assertTrue(self.erlaubt(methode, rest), f"{methode} {rest}")

    def test_verboten(self):
        for methode, rest in (("POST", "einsortieren"), ("GET", "stand"), ("GET", "einsortieren"), ("PUT", "wuensche"),
                              ("PATCH", "wuensche/5"), ("DELETE", "wuensche"), ("DELETE", "kuenstler/12"),
                              ("GET", "wuensche/5"), ("GET", ""), ("GET", "status/"), ("GET", "status\n"),
                              ("GET", "kuenstler/12/../../einsortieren"), ("GET", "kuenstler/abc"),
                              ("GET", "../status"), ("POST", "wuensche/5/treffer/../../einsortieren")):
            self.assertFalse(self.erlaubt(methode, rest), f"{methode} {rest!r}")

    def test_konto_kommt_aus_der_anmeldung(self):
        """Ein mitgeschicktes X-Ohrwurm-Konto zählt nicht, sonst ließe sich eine fremde Mediathek lesen."""
        h.E = types.SimpleNamespace(ohrwurm="http://ohrwurm", ohrwurm_zugang="z")
        a = mock.MagicMock(OHRWURM_ERLAUBT=h.Schnittstelle.OHRWURM_ERLAUBT, _benutzer="nd:Jörg", path="/ohrwurm/apple-mediathek?kurz=1",
                           headers={"X-Ohrwurm-Konto": "nd:fremd"})
        with mock.patch.object(h, "hole", return_value=b"{}") as hole:
            h.Schnittstelle.ohrwurm_weiter(a, "GET", ["ohrwurm", "apple-mediathek"])
        self.assertEqual(hole.call_args.args[0], "http://ohrwurm/api/apple-mediathek?kurz=1")
        self.assertEqual(hole.call_args.args[2]["X-Ohrwurm-Konto"], "nd%3AJ%C3%B6rg")


class Texte(unittest.TestCase):
    def test_fehlertext_ohne_schluessel_adressen_und_pfade(self):
        roh = "Fehler bei http://10.0.0.5:8989/api?apikey=abc123, Datei /srv/media/buch.mp3, token=xyz789"
        sauber = h.bereinigt(roh)
        for geheim in ("abc123", "xyz789", "10.0.0.5", "8989", "/srv", "media", "http"):
            self.assertNotIn(geheim, sauber)
        self.assertEqual(h.bereinigt("api_key=GEHEIM&x=1"), "api_key=…&x=1")
        self.assertEqual(h.bereinigt("Server 192.168.1.20:8080 antwortet nicht"), "Server … antwortet nicht")

    def test_fehlertext_bleibt_sonst_wie_er_ist(self):
        self.assertEqual(h.bereinigt("HTTP Error 404: Not Found"), "HTTP Error 404: Not Found")

    def test_ohne_html(self):
        self.assertEqual(h.ohne_html("<p>Eins &amp; zwei</p><p>Drei<br/>Vier</p>\n\n\n\n<b>fett</b> &lt;x&gt;&nbsp;"),
                         "Eins & zwei\nDrei\nVier\n\nfett <x>")
        self.assertEqual(h.ohne_html(None), "")

    def test_url_ok(self):
        self.assertTrue(h.url_ok("https://radio.example/stream"))
        self.assertTrue(h.url_ok(" http://radio.example/stream "))
        for u in ("ftp://radio.example", "https://radio.example/a b", "", None, 5, "https://" + "a" * 1000, "javascript:alert(1)"):
            self.assertFalse(h.url_ok(u), repr(u)[:40])

    def test_zeit_lesen(self):
        z = h.zeit_lesen("2026-12-01T10:00:00+01:00")
        self.assertEqual((z.hour, z.tzinfo), (9, timezone.utc))
        self.assertEqual(h.zeit_lesen("2026-12-01T10:00:00Z").hour, 10)
        self.assertEqual(h.zeit_lesen("2026-12-01T10:00:00").tzinfo, timezone.utc)   # ohne Zone gilt UTC
        for unsinn in ("quatsch", "", None, 5):
            self.assertIsNone(h.zeit_lesen(unsinn))


class YouTubeTitel(unittest.TestCase):
    """Rohtitel eines YouTube-Videos -> (Künstler, Titel)."""

    def test_kuenstler_und_titel(self):
        self.assertEqual(h.yt_bereinigen("Lena Fuchs - Sternenstaub (Official Video) | Kanal", None, None), ("Lena Fuchs", "Sternenstaub"))
        self.assertEqual(h.yt_bereinigen("A - B - C", None, None), ("A", "B - C"))

    def test_nightcore_und_zusaetze_fallen_weg(self):
        self.assertEqual(h.yt_bereinigen("Nightcore - Sternenstaub (Lyrics)", None, None), (None, "Sternenstaub"))
        self.assertEqual(h.yt_bereinigen("【Nightcore】→ Sternenstaub (Live in Berlin)", None, None), (None, "Sternenstaub (Live in Berlin)"))

    def test_kuenstler_aus_dem_tag_wenn_der_kanal_davorsteht(self):
        self.assertEqual(h.yt_bereinigen("Sternenstaub [Official Audio]", "Kanalname, Lena Fuchs", "Kanalname"), ("Lena Fuchs", "Sternenstaub"))
        self.assertEqual(h.yt_bereinigen("Sternenstaub", "Kanalname", "Kanalname"), (None, "Sternenstaub"))

    def test_leer(self):
        self.assertEqual(h.yt_bereinigen(None, None, None), (None, ""))


class Musik(unittest.TestCase):
    def test_album_status(self):
        voll = {"statistics": {"trackFileCount": 10, "totalTrackCount": 10}}
        halb = {"id": 3, "statistics": {"trackFileCount": 5, "totalTrackCount": 10}}
        self.assertEqual(h.album_status(voll, set(), set()), "da")
        self.assertEqual(h.album_status(halb, {3}, set()), "laedt")
        self.assertEqual(h.album_status({"id": 3, "monitored": True}, set(), set()), "gewuenscht")
        self.assertEqual(h.album_status({"foreignAlbumId": "mb-1"}, set(), {"mb-1"}), "gewuenscht")
        self.assertEqual(h.album_status({"id": 3}, set(), set()), "fehlt")


class Audible(unittest.TestCase):
    def test_echte_autoren_ohne_uebersetzer(self):
        p = {"authors": [{"name": "Mara Quell"}, {"name": "Jo Beispiel - Übersetzer"}, {"name": "Tim Test -"}]}
        self.assertEqual(h.echte_autoren(p), ["Mara Quell", "Tim Test"])
        self.assertEqual(h.echte_autoren({"authors": [{"name": "Jo Beispiel - Übersetzer"}]}), ["Jo Beispiel - Übersetzer"])
        self.assertEqual(h.echte_autoren({}), [])

    def test_hoerspiel_erkennen(self):
        self.assertTrue(h.ist_hoerspiel({"content_type": "Performance"}))
        self.assertTrue(h.ist_hoerspiel({"format_type": "original_recording"}))
        self.assertTrue(h.ist_hoerspiel({"title": "Das Nebelschiff", "subtitle": "Das Hörspiel"}))
        self.assertFalse(h.ist_hoerspiel({"title": "Das Nebelschiff", "subtitle": "Roman"}))


class ApplePush(unittest.TestCase):
    def test_b64url_ohne_fuellzeichen(self):
        self.assertEqual(h.b64url(b"\xfb\xff\xfe"), "-__-")
        self.assertEqual(h.b64url(b"a"), "YQ")

    def test_der_signatur_wird_r_und_s(self):
        r, s = bytes([0x80] + [1] * 31), bytes([2] * 31)          # r mit führender Null in DER, s kürzer als 32 Byte
        der = bytes([0x30, 2 + 33 + 2 + 31, 0x02, 33, 0]) + r + bytes([0x02, 31]) + s
        self.assertEqual(h.der_zu_roh(der), r + b"\0" + s)
        self.assertEqual(len(h.der_zu_roh(der)), 64)


class LautsprecherTest(unittest.TestCase):
    """HomePods über Music Assistant: nur für freigegebene Konten, nur geprüfte Titel."""

    def setUp(self):
        h.E = types.SimpleNamespace(lautsprecher="http://ma", lautsprecher_token="/t", lautsprecher_quelle="nd--x",
                                    lautsprecher_benutzer={"mara": "abs--m"})

    def test_nur_freigegebene_konten(self):
        self.assertTrue(h.lautsprecher_erlaubt("nd:Mara"))
        for b in ("nd:tom", "abs:mara", "mara", "nd:"):
            self.assertFalse(h.lautsprecher_erlaubt(b), b)
        h.E.lautsprecher_token = ""
        self.assertFalse(h.lautsprecher_erlaubt("nd:mara"))

    def test_spielen_uebergibt_nur_gueltige_ids(self):
        with mock.patch.object(h, "lautsprecher_ruf") as ruf:
            h.lautsprecher_spielen("p1", {"titel": ["a1", "../x", 7, "b-2"], "endlos": True})
            self.assertEqual(ruf.call_args_list[0].kwargs["media"], ["nd--x://track/a1", "nd--x://track/b-2"])
            self.assertEqual(ruf.call_args_list[1].kwargs["repeat_mode"], "all")
            ruf.reset_mock()
            self.assertRaises(ValueError, h.lautsprecher_spielen, "p1", {"titel": ["a/b"]})
            ruf.assert_not_called()

    def test_hoerbuecher_nur_mit_eigenem_zugang(self):
        d = {"hoeren": [{"id": "b1"}, {"id": "p1", "folge": "f1"}, {"id": "x/y"}]}
        self.assertEqual(h.lautsprecher_medien(d, "abs--m"), ["abs--m://audiobook/b1", "abs--m://podcast_episode/p1 f1"])
        self.assertEqual(h.lautsprecher_medien(d, ""), [])

    def test_radio_nie_ins_heimnetz(self):
        self.assertEqual(h.lautsprecher_medien({"radio": "http://127.0.0.1:8095/x"}, ""), [])
        self.assertEqual(h.lautsprecher_medien({"radio": "file:///etc/passwd"}, ""), [])

    def test_springen(self):
        with mock.patch.object(h, "lautsprecher_ruf") as ruf, \
                mock.patch.object(h, "lautsprecher_liste", return_value=[{"id": "p1", "position": 10.0}]):
            h.lautsprecher_steuern("p1", {"aktion": "springen", "um": -15})
            ruf.assert_called_once_with("player_queues/seek", queue_id="p1", position=0)

    def test_steuern(self):
        with mock.patch.object(h, "lautsprecher_ruf") as ruf:
            h.lautsprecher_steuern("p1", {"aktion": "lautstaerke", "wert": 140})
            ruf.assert_called_once_with("players/cmd/volume_set", player_id="p1", volume_level=100)
            self.assertRaises(KeyError, h.lautsprecher_steuern, "p1", {"aktion": "loeschen"})

    def test_liste_rechnet_die_stelle_weiter(self):
        p = dict(player_id="p1", name="Küche", available=True, playback_state="playing", volume_level=20,
                 current_media=dict(title="T", artist="K", duration=100, elapsed_time=10, elapsed_time_last_updated=1000))
        with mock.patch.object(h, "lautsprecher_ruf", return_value=[p, dict(p, player_id="p2", hide_in_ui=True)]), \
                mock.patch.object(h.time, "time", return_value=1005):
            liste = h.lautsprecher_liste()
        self.assertEqual([(x["id"], x["position"], x["spielt"]) for x in liste], [("p1", 15, True)])


if __name__ == "__main__":
    unittest.main()
