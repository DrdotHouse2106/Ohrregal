package de.drdothouse.ohrregal.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Prüft die reine Logik aus Logik.kt. Aufruf: `gradle testDirektDebugUnitTest` im Ordner TV. */
class LogikTest {

    @Test fun tokenWirdInDerAdresseGetauscht() {
        assertEquals("https://abs/api/items/1/file/2?token=neu", mitToken("https://abs/api/items/1/file/2?token=alt.x-y", "neu"))
        assertEquals("https://abs/a?x=1&token=n$1&ts=3", mitToken("https://abs/a?x=1&token=alt&ts=3", "n$1"))
    }

    // MARK: Schlaf-Timer

    @Test fun schlafTimerSpieltVorDenLetztenZehnSekundenInVollerLautstaerke() {
        assertEquals(SchlafTimer.Schritt(lautstaerke = 1f), SchlafTimer.schritt(endetUm = 60_000, jetzt = 0, spielt = true))
    }

    @Test fun schlafTimerWirdInDenLetztenZehnSekundenLeiser() {
        val s = SchlafTimer.schritt(endetUm = 60_000, jetzt = 55_000, spielt = true)
        assertEquals(0.5f, s.lautstaerke!!, 0.001f)
        assertFalse(s.anhalten); assertFalse(s.fertig)
    }

    @Test fun schlafTimerHaeltAmEndeAn() {
        assertEquals(SchlafTimer.Schritt(lautstaerke = 1f, anhalten = true, fertig = true), SchlafTimer.schritt(60_000, 60_000, spielt = true))
    }

    @Test fun schlafTimerLaeuftInDerPauseWeiterUndFasstNichtsAn() {
        assertEquals(SchlafTimer.Schritt(), SchlafTimer.schritt(endetUm = 60_000, jetzt = 55_000, spielt = false))
    }

    /** Punkt 8: Wer vor Ablauf pausiert, darf beim nächsten Abspielen nicht angehalten werden (keine falsche Schlafmarke). */
    @Test fun schlafTimerIstNachAblaufInDerPauseErledigtOhneAnzuhalten() {
        val s = SchlafTimer.schritt(endetUm = 60_000, jetzt = 3_600_000, spielt = false)
        assertTrue(s.fertig); assertFalse(s.anhalten)
        assertEquals(1f, s.lautstaerke!!, 0f)
    }

    @Test fun endeDesKapitelsEineSekundeVorSchluss() {
        assertFalse(SchlafTimer.amEnde(zeit = 98.9, ende = 100.0))
        assertTrue(SchlafTimer.amEnde(zeit = 99.0, ende = 100.0))
        assertFalse("ohne bekannte Länge nie", SchlafTimer.amEnde(zeit = 5.0, ende = 0.0))
    }

    // MARK: Hörzeit

    /** Punkt 9: echte Sekunden, egal mit welchem Tempo gespielt wird. */
    @Test fun hoerzeitZaehltEchteZeitNurBeimSpielen() {
        val h = Hoerzeit()
        h.takt(1_000, spielt = true)      // ab hier läuft es
        h.takt(1_500, spielt = true)
        h.takt(2_000, spielt = false)     // Pause: bis hier wurde gespielt
        h.takt(9_000, spielt = false)     // Pause zählt nicht
        h.takt(9_500, spielt = true)
        h.takt(10_000, spielt = true)
        assertEquals(1.5, h.sekunden, 0.0001)
    }

    @Test fun hoerzeitMeldetAlleFuenfzehnSekunden() {
        val h = Hoerzeit()
        assertFalse(h.takt(0, spielt = true))
        assertFalse(h.takt(14_500, spielt = true))
        assertTrue(h.takt(15_000, spielt = true))
        assertEquals(5.0 + 0.5, h.entnehmen(15_000), 0.0001)   // der lange Takt zählt höchstens 5 s
        assertEquals(0.0, h.sekunden, 0.0)
        assertFalse(h.takt(15_500, spielt = true))
        assertFalse("in der Pause wird nicht gemeldet", h.takt(60_000, spielt = false))
    }

    /** Scheitert die Meldung, geht die Zeit beim nächsten Mal mit – aber erst nach wieder 15 s, nicht bei jedem Takt. */
    @Test fun hoerzeitNachFehlerOhneDauerfeuer() {
        val h = Hoerzeit()
        h.takt(0, spielt = true)
        for (t in 500L..15_000L step 500) h.takt(t, spielt = true)
        val g = h.entnehmen(15_000)
        assertEquals(15.0, g, 0.0001)
        h.zuruecklegen(g)
        assertFalse(h.takt(15_500, spielt = true))
        assertFalse(h.takt(29_500, spielt = true))
        assertTrue(h.takt(30_000, spielt = true))
        assertEquals(15.0 + 0.5 + 5.0 + 0.5, h.entnehmen(30_000), 0.0001)
    }

    @Test fun hoerzeitZaehltEinenHaengerNichtVoll() {
        val h = Hoerzeit()
        h.takt(0, spielt = true)
        h.takt(3_600_000, spielt = true)
        assertEquals(5.0, h.sekunden, 0.0)
    }

    // MARK: Schlafmarken

    @Test fun schlafmarkenTexte() {
        assertEquals("☾ Timer gestellt · 7. Nov. 22:10", Schlafmarken.gestellt("7. Nov. 22:10"))
        assertEquals("☾ Abgeschaltet · 7. Nov. 22:40", Schlafmarken.abgeschaltet("7. Nov. 22:40"))
    }

    @Test fun nurDieMarkenDerLetztenDreiAbendeBleiben() {
        val marken = (1..8).map { it * 100.0 to Schlafmarken.gestellt("$it") }
        val eigene = listOf(50.0 to "Meine Stelle", 950.0 to "Noch eine")
        // Die zwei ältesten Schlafmarken gehen, eigene Lesezeichen nie.
        assertEquals(listOf(100.0, 200.0), Schlafmarken.ueberzaehlig(eigene + marken))
        assertEquals(emptyList<Double>(), Schlafmarken.ueberzaehlig(eigene + marken.takeLast(6)))
        assertEquals(emptyList<Double>(), Schlafmarken.ueberzaehlig(emptyList()))
    }

    @Test fun nachfrageErstEineStundeNachDemAbschalten() {
        val um = 1_000_000L
        assertFalse("Timer nur gestellt, nie abgeschaltet", Schlafmarken.fragen(null, um + 10 * 3_600_000))
        assertFalse(Schlafmarken.fragen(um, um + 3_600_000))
        assertTrue(Schlafmarken.fragen(um, um + 3_600_001))
    }

    @Test fun fuenfMinutenVorherNieVorDemAnfang() {
        assertEquals(700.0, Schlafmarken.fuenfMinutenVorher(1000.0), 0.0)
        assertEquals(0.0, Schlafmarken.fuenfMinutenVorher(120.0), 0.0)
    }

    // MARK: Zeitleiste (Hörbuch aus mehreren Dateien)

    private val spuren = listOf(Spur("a", 0.0, 100.0), Spur("b", 100.0, 50.0), Spur("c", 150.0, 200.0))

    @Test fun stelleImBuchWirdDateiUndMillisekunden() {
        assertEquals(0 to 0L, spuren.stelle(0.0))
        assertEquals(0 to 99_500L, spuren.stelle(99.5))
        assertEquals(1 to 0L, spuren.stelle(100.0))
        assertEquals(2 to 10_000L, spuren.stelle(160.0))
        assertEquals("vor dem Anfang", 0 to 0L, spuren.stelle(-5.0))
        assertEquals("ohne Dateien kein Absturz", 0, emptyList<Spur>().stelle(42.0).first)
    }

    @Test fun dateiUndSekundenWerdenStelleImBuch() {
        assertEquals(160.0, spuren.gesamt(2, 10.0), 0.0)
        assertEquals(10.0, spuren.gesamt(7, 10.0), 0.0)   // unbekannte Datei: wie eine einzelne
        for (z in listOf(0.0, 42.5, 100.0, 149.9, 349.0)) {
            val (datei, ms) = spuren.stelle(z)
            assertEquals(z, spuren.gesamt(datei, ms / 1000.0), 0.001)
        }
    }

    @Test fun laufendesKapitel() {
        val kapitel = listOf(Kapitel(0.0, 60.0, "Eins"), Kapitel(60.0, 120.0, "Zwei"))
        assertEquals("Eins", kapitel.bei(10.0)?.titel)
        assertEquals("Zwei", kapitel.bei(59.6)?.titel)   // halbe Sekunde Vorlauf
        assertEquals("Zwei", kapitel.bei(500.0)?.titel)
        assertNull(emptyList<Kapitel>().bei(10.0))
    }

    @Test fun zeitAlsText() {
        assertEquals("0:00", zeitText(-3.0))
        assertEquals("1:05", zeitText(65.9))
        assertEquals("2:03:04", zeitText(7384.0))
    }
}
