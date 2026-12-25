"""Schleifenschutz und Fehler nach dem Download (Fall 01.12.2026: dasselbe Release 429-mal geladen).
Aufruf: python3 -m unittest test_schleife.py"""
import json, os, tempfile, types, unittest
from unittest import mock

import hoerbuch_wunsch as h


class Schleife(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        t = self.tmp.name
        h.E = types.SimpleNamespace(datenbank=t + "/w.db", bibliothek=t + "/bib", abs_db=None, neuversuch_h=24, apns_schluessel=None,
                                    apns_key_id=None, apns_team_id=None, apns_topic=None)
        h.db_anlegen()
        with h.db() as v:
            spalten = {z[1]: z for z in v.execute("PRAGMA table_info(wunsch)")}
            w = {c: ("" if z[3] and z[4] is None else None) for c, z in spalten.items()}
            w.update(id="w1", titel="Das Nebelschiff", autor="Mara Quell", status="einsortieren", verworfen="[]",
                     geladenAm="[]", erstellt=h.jetzt().isoformat(), aktualisiert=h.jetzt().isoformat(), versuche=0,
                     zurueckgezogen=0, guid="g1", release="Rel.1")
            v.execute(f"INSERT INTO wunsch ({','.join(w)}) VALUES ({','.join('?' * len(w))})", list(w.values()))

    def tearDown(self):
        self.tmp.cleanup()

    def wunsch(self):
        with h.db() as v:
            return v.execute("SELECT * FROM wunsch WHERE id='w1'").fetchone()

    def test_einzelne_datei_wird_einsortiert(self):
        ordner = os.path.join(self.tmp.name, "complete", "Job.1")
        os.makedirs(ordner)
        datei = os.path.join(ordner, "01 - Nebelschiff.mp3")
        open(datei, "wb").write(b"x")
        h.setze("w1", ziel=datei)
        h.einsortieren(self.wunsch())
        w = self.wunsch()
        self.assertTrue(w["fertigSeit"])
        self.assertTrue(os.path.exists(os.path.join(w["ziel"], "01 - Nebelschiff.mp3")))

    def test_fehler_nach_download_sperrt_und_wartet(self):
        h.setze("w1", ziel=os.path.join(self.tmp.name, "gibtsnicht"))
        h.einsortieren(self.wunsch())
        w = self.wunsch()
        self.assertEqual(w["status"], "fehler")
        self.assertEqual(set(json.loads(w["verworfen"])), {"g1", "Rel.1"})
        self.assertGreater(w["naechsterVersuch"], (h.jetzt() + h.timedelta(hours=5)).isoformat())

    def test_hoechstens_drei_downloads_und_nie_dasselbe_release(self):
        treffer = [(60, "", {"guid": "g2", "title": "Rel.2"}), (50, "", {"guid": "g3", "title": "Rel.3"})]
        h.setze("w1", status="gewuenscht", hoerspiel=0)
        with mock.patch.object(h, "abs_vorhanden", return_value=None), \
             mock.patch.object(h, "suche", return_value=(treffer, {}, 2)), \
             mock.patch.object(h, "nzb_laden", return_value="nzo") as laden:
            for _ in range(5):
                h.setze("w1", status="gewuenscht")
                h.bearbeite_suche(self.wunsch())
            geladen = [a[0][1][2]["guid"] for a in laden.call_args_list]
        self.assertEqual(geladen, ["g2", "g3"])   # jedes Release nur einmal, danach keine Treffer mehr
        h.setze("w1", verworfen="[]", geladenAm=json.dumps([h.jetzt().isoformat()] * 3), status="gewuenscht")
        with mock.patch.object(h, "abs_vorhanden", return_value=None), \
             mock.patch.object(h, "suche", return_value=(treffer, {}, 2)), \
             mock.patch.object(h, "nzb_laden", return_value="nzo") as laden:
            h.bearbeite_suche(self.wunsch())
        laden.assert_not_called()
        self.assertIn("Downloads in 24 h", self.wunsch()["hinweis"])

    def test_wer_am_laengsten_wartet_kommt_zuerst(self):
        h.E.parallel = 1
        frueher = [(h.jetzt() - h.timedelta(hours=n)).isoformat() for n in (1, 50)]
        h.setze("w1", status="nicht_gefunden", naechsterVersuch=frueher[0])
        with h.db() as v:
            w = dict(v.execute("SELECT * FROM wunsch").fetchone(), id="w2", ausReihe="r1", naechsterVersuch=frueher[1],
                     erstellt=h.jetzt().isoformat())
            v.execute(f"INSERT INTO wunsch ({','.join(w)}) VALUES ({','.join('?' * len(w))})", list(w.values()))
        with mock.patch.object(h, "ruhig", return_value=True), mock.patch.object(h, "bearbeite_suche") as suche:
            h.arbeite_einmal()
            h.setze("w1", status="gewuenscht", naechsterVersuch=None)
            h.arbeite_einmal()
        self.assertEqual([a[0][0]["id"] for a in suche.call_args_list], ["w2", "w1"])

    def test_ungueltiges_ereignis_kippt_nicht_den_stapel(self):
        z = "2026-12-01T08:00:00Z"
        fehler, weg = h.ereignisse_speichern("ich", [{"uid": "a", "typ": "pause", "zeit": z, "art": "musik"},
                                                     {"uid": "b", "typ": "pause-uebergangen", "zeit": z, "art": "musik"},
                                                     "kaputt", {"uid": "c", "typ": "laden", "zeit": z, "art": "podcast"}])
        self.assertIsNone(fehler)
        self.assertEqual(weg, 2)
        with h.db() as v:
            self.assertEqual(sorted(r[0] for r in v.execute("SELECT uid FROM ereignis")), ["a", "c"])

    def test_hoerspiel_und_lesung_gleichen_titels(self):
        """Lesung in ABS verhindert kein Hörspiel gleichen Titels und umgekehrt (Fall „Todesurteil“, 10.12.2026)."""
        import sqlite3
        pfad = self.tmp.name + "/abs.db"
        v = sqlite3.connect(pfad)
        v.executescript("""
            CREATE TABLE books (id TEXT, asin TEXT, genres TEXT, tags TEXT);
            CREATE TABLE libraries (id TEXT, name TEXT);
            CREATE TABLE libraryItems (id TEXT, mediaId TEXT, mediaType TEXT, isMissing INTEGER, title TEXT,
                                       authorNamesFirstLast TEXT, relPath TEXT, libraryId TEXT);
            INSERT INTO libraries VALUES ('l1', 'Hörbücher');
            INSERT INTO books VALUES ('b1', 'B00LESUNG', '["Hörbuch"]', '[]');
            INSERT INTO libraryItems VALUES ('li1', 'b1', 'book', 0, 'Todesurteil (ungekürzt)', 'Mara Quell',
                                             'Mara Quell/Reihe/Todesurteil', 'l1');
        """)
        v.commit(); v.close()
        h.E.abs_db = pfad
        self.assertEqual(h.abs_vorhanden("B00LESUNG", "Todesurteil", "Mara Quell"), "li1")   # ASIN
        self.assertEqual(h.abs_vorhanden(None, "Todesurteil", "Mara Quell"), "li1")          # Titel, beide Lesung
        self.assertIsNone(h.abs_vorhanden("B0HOERSP", "Todesurteil – Das ungekürzte Hörspiel", "Mara Quell"))
        self.assertIsNone(h.abs_vorhanden("B0HOERSP", "Todesurteil", "Mara Quell", hoerspiel=1))
        self.assertEqual(h.abs_titel("li1"), "Todesurteil (ungekürzt)")
        # Alle Teile heißen gleich: Teil 3 im Regal ist nicht Teil 2
        v = sqlite3.connect(pfad)
        v.execute("UPDATE libraryItems SET title='Morhaven', relPath='Mara Quell/Morhaven/3 - Morhaven'")
        v.commit(); v.close()
        self.assertEqual(h.abs_vorhanden(None, "Morhaven", "Mara Quell", reihe="Morhaven", teil="3"), "li1")
        self.assertIsNone(h.abs_vorhanden(None, "Morhaven (Buch 2)", "Mara Quell", reihe="Morhaven", teil="2"))

    def test_reihe_beide_fassungen(self):
        """Je Teil die beste Lesung und das beste Hörspiel (Wunsch Marcel, 10.12.2026)."""
        def produkt(asin, minuten, hs, format_type="unabridged"):
            return {"asin": asin, "title": asin, "format_type": format_type, "runtime_length_min": minuten,
                    "language": "german", "release_date": "2020-01-01", "content_type": "Performance" if hs else "Product",
                    "authors": [{"name": "Mara Quell"}]}
        produkte = [produkt("L1", 900, 0), produkt("K1", 400, 0, "abridged"), produkt("H1", 600, 1),
                    produkt("L2", 900, 0), produkt("L3", 900, 0), produkt("H3", 500, 1)]
        rel = [{"asin": p["asin"], "relationship_type": "series", "relationship_to_product": "child", "sequence": p["asin"][1]}
               for p in produkte]
        def audible(pfad, **_):
            return {"products": produkte} if pfad == "products" else {"product": {"relationships": rel}}
        with mock.patch.object(h, "audible", side_effect=audible):
            teile = h.reihe_teile("R", "de")
        self.assertEqual([(t["asin"], t["hoerspiel"]) for t in teile], [("L1", 0), ("H1", 1), ("L2", 0), ("L3", 0), ("H3", 1)])


if __name__ == "__main__":
    unittest.main()
