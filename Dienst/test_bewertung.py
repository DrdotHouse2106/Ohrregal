"""Tests für die Bewertung der Suchtreffer. Nur erfundene Titel.
Aufruf: python3 -m unittest test_bewertung.py"""
import unittest

import hoerbuch_wunsch as h

W = {"titel": "Die Glocken von Morhaven", "autor": "Lena Brückmann", "reihe": None, "teil": None,
     "sprache": "de", "laufzeitMin": 600}


def r(titel, mb=600, **x):
    return {"title": titel, "size": mb * 1_000_000, "grabs": 0, "age": 10, **x}


class Bewertung(unittest.TestCase):
    def test_ungekuerzt_vor_gekuerzt(self):
        a, _ = h.bewerte(r("Lena.Brueckmann.-.Die.Glocken.von.Morhaven.(Ungekuerzt)"), W)
        b, hinweis = h.bewerte(r("Lena Brueckmann - Die Glocken von Morhaven (gekuerzt)"), W)
        self.assertGreater(a, b)
        self.assertIn("gekürzt", hinweis)

    def test_hoerspiel_wird_verworfen(self):
        p, _ = h.bewerte(r("Lena Brueckmann - Die Glocken von Morhaven - Hoerspiel"), W)
        self.assertIsNone(p)

    def test_falscher_titel(self):
        p, _ = h.bewerte(r("Lena Brueckmann - Die Schatten von Morhaven"), W)
        self.assertIsNone(p)

    def test_groesse_passt_nicht(self):
        p, _ = h.bewerte(r("Lena Brueckmann - Die Glocken von Morhaven", mb=20), W)
        self.assertIsNone(p)

    def test_englisch_bei_deutschem_wunsch(self):
        p, _ = h.bewerte(r("Lena Brueckmann - Die Glocken von Morhaven ENGLISH"), W)
        self.assertIsNone(p)

    def test_teil_der_reihe_gibt_punkte(self):
        w = dict(W, reihe="Morhaven", teil="2")
        mit, _ = h.bewerte(r("Lena Brueckmann - Morhaven 02 - Die Glocken von Morhaven"), w)
        ohne, _ = h.bewerte(r("Lena Brueckmann - Die Glocken von Morhaven"), w)
        self.assertGreater(mit, ohne)

    def test_kurztitel_und_nachname(self):
        self.assertEqual(h.kurztitel("Die Glocken: Ein Morhaven-Roman"), "Die Glocken")
        self.assertEqual(h.nachname("Lena Brückmann, Tom Weller"), "brueckmann")


class Hoerspiel(unittest.TestCase):
    W = {"titel": "Die vier ??? und das Nebelschiff", "autor": "Mara Quell", "reihe": "Die vier ???",
         "teil": "42", "sprache": "de", "laufzeitMin": 70, "hoerspiel": 1}

    def test_hoerspiel_wird_bevorzugt(self):
        hs, _ = h.bewerte(r("Die.vier.Fragezeichen.042.und.das.Nebelschiff.Hoerspiel", mb=70), self.W)
        normal, _ = h.bewerte(r("Die.vier.Fragezeichen.042.und.das.Nebelschiff", mb=70), self.W)
        self.assertIsNotNone(hs)
        self.assertGreater(hs, normal)

    def test_folge_nur_mit_nummer(self):
        p, _ = h.bewerte(r("Die vier Fragezeichen - Folge 42 - Hoerspiel", mb=70), self.W)
        self.assertIsNotNone(p)

    def test_falsche_folge(self):
        p, _ = h.bewerte(r("Die vier Fragezeichen - Folge 41 - Hoerspiel", mb=70), self.W)
        self.assertIsNone(p)

    def test_buch_wunsch_lehnt_hoerspiel_weiter_ab(self):
        p, _ = h.bewerte(r("Lena Brueckmann - Die Glocken von Morhaven - Hoerspiel"), W)
        self.assertIsNone(p)

    def test_flac_erlaubt_aber_mp3_vorn(self):
        flac, _ = h.bewerte(r("Die Vier Fragezeichen-042 und das Nebelschiff-DE-AUDIOBOOK-CD-FLAC", mb=480), self.W)
        mp3, _ = h.bewerte(r("Die Vier Fragezeichen-042 und das Nebelschiff-DE-AUDIOBOOK-MP3", mb=70), self.W)
        self.assertIsNotNone(flac)
        self.assertGreater(mp3, flac)

    def test_unterreihe_ist_nicht_die_folge(self):
        """Reihe + Nummer allein reicht nicht, wenn der Name auf eine Unterreihe deutet (Fall 01.12.2026)."""
        w = {**self.W, "autor": "N.N."}
        p, grund = h.bewerte(r("Die.vier.Fragezeichen.Kurzgeschichten.-.42.-.Mondgruppe", mb=70), w)
        self.assertIsNone(p)
        self.assertIn("kurzgeschichten", grund)
        self.assertIsNotNone(h.bewerte(r("Die.vier.Fragezeichen.Folge.042.Hoerspiel-Mondgruppe", mb=70), w)[0])

    def test_fragezeichen_werden_wort(self):
        self.assertEqual(h.norm("Die vier ???"), "die vier fragezeichen")


class TeilDerReihe(unittest.TestCase):
    """Haupttitel gleich Reihenname: Es muss der richtige Teil sein (Fall 24.12.2026)."""
    def passt(self, name, **w):
        return h.bewerte(r(name), dict(W, **w))[0] is not None

    def test_name_nach_dem_strich(self):
        w = dict(titel="TORE - Nebelwacht", reihe="TORE - Staffel 2", teil="2")
        self.assertTrue(self.passt("Lena.Brueckmann.-.TORE.-.Nebelwacht.(Ungekuerzt)", **w))
        self.assertFalse(self.passt("Lena.Brueckmann.-.TORE.-.Sturmflut.(Ungekuerzt)", **w))
        self.assertFalse(self.passt("Lena Brueckmann - TORE - Staffel 2 - Sturmflut", **w))

    def test_nur_die_nummer_unterscheidet(self):
        for titel in ("Morhaven", "Morhaven (Buch 3): Eine Abenteuer-Serie"):
            w = dict(titel=titel, reihe="Morhaven", teil="3")
            self.assertTrue(self.passt("Lena Brueckmann - Morhaven 03-DE-2020", **w))
            self.assertFalse(self.passt("Lena Brueckmann - Morhaven 02-DE-2020", **w))
            self.assertFalse(self.passt("Lena Brueckmann - Morhaven-DE-2020", **w))

    def test_buch_mit_nummer_im_titel(self):
        w = dict(titel="Nebelgang Buch 8", reihe="Freiherr Morhaven", teil="8")
        self.assertTrue(self.passt("Lena.Brueckmann.-.Freiherr.Morhaven.08.-.Nebelgang.8.DE.AudioBook", **w))
        self.assertTrue(self.passt("Lena.Brueckmann.-.Nebelgang.08.-.Freiherr.Morhaven", **w))
        self.assertFalse(self.passt("Lena.Brueckmann.-.Nebelgang.09.-.Freiherr.Morhaven", **w))

    def test_erster_teil_ohne_nummer(self):
        w = dict(titel="Morhaven", reihe="Morhaven", teil="1")
        self.assertTrue(self.passt("Lena Brueckmann - Morhaven-DE-2020", **w))
        self.assertFalse(self.passt("Lena Brueckmann - Morhaven 02-DE-2020", **w))

    def test_untertitel_statt_nummer(self):
        w = dict(titel="Morhaven: Die Glocken", reihe="Morhaven", teil="2")
        self.assertTrue(self.passt("Lena Brueckmann - Morhaven - Die Glocken", **w))

    def test_hinweis_fuer_die_app(self):
        self.assertEqual(h.suchhinweis({"Titel passt nicht": 4}, 4, 0), "Nur andere Bücher gefunden, sucht nachts weiter")
        self.assertIn("englische Fassung", h.suchhinweis({"Titel passt nicht": 4, "englische Fassung": 1}, 5, 0))
        self.assertIn("Noch nichts", h.suchhinweis({}, 0, 0))
        self.assertIn("unbrauchbar", h.suchhinweis({}, 2, 2))


class Adressen(unittest.TestCase):
    """Schutz vor Abrufen ins Heimnetz (nur IP-Literale, kein DNS nötig)."""
    def test_private_ziele_abgelehnt(self):
        for u in ("https://127.0.0.1/x", "https://10.0.0.5/feed", "https://192.168.1.2/", "https://[::1]/",
                  "https://169.254.169.254/latest", "http://100.64.0.1/"):
            self.assertFalse(h.oeffentliche_url(u, http_erlaubt=True), u)

    def test_schema_und_hosts(self):
        self.assertFalse(h.oeffentliche_url("ftp://1.1.1.1/x"))
        self.assertFalse(h.oeffentliche_url("http://1.1.1.1/x"))
        self.assertTrue(h.oeffentliche_url("http://1.1.1.1/x", http_erlaubt=True))
        self.assertFalse(h.oeffentliche_url("https://1.1.1.1/x", hosts=h.COVER_HOSTS))
        self.assertFalse(h.oeffentliche_url("https://user:pw@1.1.1.1/x"))


if __name__ == "__main__":
    unittest.main()
