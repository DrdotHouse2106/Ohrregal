package de.drdothouse.ohrregal.tv

/*
 * Reine Logik der Wiedergabe, ohne Android. Sie steht hier getrennt, damit JUnit sie prüfen kann
 * (app/src/test) und damit sie sich leichter mit dem iPhone (Kern/Wiedergabe/Player.swift) vergleichen lässt.
 */

/** So lange wird ein Token von Audiobookshelf für Audiodateien benutzt (gültig ist es eine Stunde). */
const val TOKEN_ALTER = 30 * 60_000L

/** Tauscht das Token in einer Adresse aus. */
fun mitToken(url: String, token: String) = url.replace(Regex("(?<=[?&]token=)[^&]*"), Regex.escapeReplacement(token))

/** Schlaf-Timer mit Minuten. Die Uhr läuft auch in der Pause weiter. */
object SchlafTimer {
    /** Die letzten Sekunden wird es leiser. */
    const val AUSBLENDEN = 10.0

    /** Was in diesem Takt zu tun ist. `lautstaerke` = null heißt: nicht anfassen. */
    data class Schritt(val lautstaerke: Float? = null, val anhalten: Boolean = false, val fertig: Boolean = false)

    /**
     * Läuft die Zeit während der Wiedergabe ab, wird angehalten (mit Schlafmarke). Läuft sie in der Pause ab,
     * ist der Timer nur erledigt: kein Anhalten und keine Marke beim nächsten Abspielen.
     */
    fun schritt(endetUm: Long, jetzt: Long, spielt: Boolean): Schritt {
        val rest = (endetUm - jetzt) / 1000.0
        return when {
            rest <= 0 -> Schritt(lautstaerke = 1f, anhalten = spielt, fertig = true)
            spielt -> Schritt(lautstaerke = (rest / AUSBLENDEN).coerceIn(0.0, 1.0).toFloat())
            else -> Schritt()
        }
    }

    /** „Ende des Kapitels“ bzw. der Folge oder des Titels: eine Sekunde vor Schluss anhalten. */
    fun amEnde(zeit: Double, ende: Double) = ende > 0 && zeit >= ende - 1
}

/**
 * Hörzeit für Audiobookshelf (`timeListened`): echte Sekunden, in denen Ton lief – unabhängig vom Tempo,
 * so wie Audiobookshelf selbst zählt. Gemessen mit einer Uhr, die nie springt (Millisekunden).
 */
class Hoerzeit {
    var sekunden = 0.0; private set
    private var seit: Long? = null
    private var gemeldetUm: Long? = null

    /**
     * Bei jedem Takt aufrufen. Gezählt wird die Zeit seit dem letzten Takt, wenn da gespielt wurde.
     * Gibt zurück, ob die nächste Meldung fällig ist: alle 15 s, solange es spielt. Das richtet sich nach der Uhr
     * und nicht nach der gesammelten Zeit, damit ein nicht erreichbarer Server nicht bei jedem Takt neu gefragt wird.
     */
    fun takt(jetzt: Long, spielt: Boolean): Boolean {
        // Höchstens 5 s je Takt: Hing die App (Gerät im Ruhezustand), zählt das nicht als gehört.
        seit?.let { sekunden += ((jetzt - it) / 1000.0).coerceIn(0.0, 5.0) }
        seit = if (spielt) jetzt else null
        if (!spielt) return false
        val zuletzt = gemeldetUm ?: jetzt.also { gemeldetUm = it }
        return jetzt - zuletzt >= MELDEN_ALLE
    }

    /** Zum Melden: gibt die gesammelte Zeit zurück und fängt bei null an. */
    fun entnehmen(jetzt: Long): Double = sekunden.also { sekunden = 0.0; gemeldetUm = jetzt }

    /** Meldung gescheitert: Die Zeit geht beim nächsten Mal mit. */
    fun zuruecklegen(s: Double) { sekunden += s }

    companion object { const val MELDEN_ALLE = 15_000L }
}

/** Schlafmarken: Lesezeichen beim Stellen des Timers und beim Abschalten, am nächsten Tag fragt die App nach. */
object Schlafmarken {
    const val ZEICHEN = "☾ "
    /** So viele Abende bleiben je Hörbuch stehen (je Abend zwei Marken). */
    const val ABENDE = 3

    fun gestellt(uhr: String) = "${ZEICHEN}Timer gestellt · $uhr"
    fun abgeschaltet(uhr: String) = "${ZEICHEN}Abgeschaltet · $uhr"

    /** Stellen der Schlafmarken, die gelöscht werden können (älteste zuerst übergeben). Eigene Lesezeichen bleiben. */
    fun ueberzaehlig(lesezeichen: List<Pair<Double, String>>): List<Double> {
        val marken = lesezeichen.filter { it.second.startsWith(ZEICHEN) }
        return marken.take((marken.size - 2 * ABENDE).coerceAtLeast(0)).map { it.first }
    }

    /** Beim nächsten Start fragen? Nur wenn der Timer wirklich abgeschaltet hat und das über eine Stunde her ist. */
    fun fragen(abgeschaltetUm: Long?, jetzt: Long) = abgeschaltetUm != null && jetzt - abgeschaltetUm > 3_600_000

    /** Auswahl „5 Min. vorher“. */
    fun fuenfMinutenVorher(abgeschaltet: Double) = (abgeschaltet - 300).coerceAtLeast(0.0)
}

/** Gesamtzeitleiste eines Hörbuchs aus mehreren Dateien: Datei und Millisekunden darin für eine Stelle im Buch. */
fun List<Spur>.stelle(zeit: Double): Pair<Int, Long> {
    val i = indexOfLast { it.start <= zeit }.coerceAtLeast(0)
    return i to ((zeit - (getOrNull(i)?.start ?: 0.0)) * 1000).toLong().coerceAtLeast(0)
}

/** Umgekehrt: Stelle im Buch aus Datei und Sekunden darin. */
fun List<Spur>.gesamt(index: Int, sekunden: Double) = (getOrNull(index)?.start ?: 0.0) + sekunden

/** Laufendes Kapitel (eine halbe Sekunde Vorlauf, damit der Sprung auf den Kapitelanfang gleich das neue zeigt). */
fun List<Kapitel>.bei(zeit: Double) = lastOrNull { it.start <= zeit + 0.5 }

fun zeitText(s: Double): String {
    val t = s.toLong().coerceAtLeast(0)
    return if (t >= 3600) "%d:%02d:%02d".format(t / 3600, t % 3600 / 60, t % 60) else "%d:%02d".format(t / 60, t % 60)
}
