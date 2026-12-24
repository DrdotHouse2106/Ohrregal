package de.drdothouse.ohrregal.tv

import android.content.ComponentName
import android.content.Context
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/** Was gerade läuft, für die Anzeige. */
data class Anzeige(val titel: String, val untertitel: String, val cover: String?)

/**
 * Steuert die Wiedergabe über den Dienst: Musik (Warteschlange), Hörbücher und Podcast-Folgen (Sitzung bei
 * Audiobookshelf, mehrere Dateien als eine Zeitleiste) und Radio. Dazu Schlaf-Timer und Fortschritt.
 * Die reine Logik dazu (Schlaf-Timer, Hörzeit, Schlafmarken, Zeitleiste) steht in Logik.kt und hat Tests.
 */
object Wiedergabe {
    private val bereich = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var controller: MediaController? = null
    private var wartend: (() -> Unit)? = null

    var anzeige by mutableStateOf<Anzeige?>(null); private set
    var spielt by mutableStateOf(false); private set
    var zeit by mutableStateOf(0.0); private set
    var dauer by mutableStateOf(0.0); private set
    var istHoerbuch by mutableStateOf(false); private set
    var istRadio by mutableStateOf(false); private set
    var kapitel by mutableStateOf<List<Kapitel>>(emptyList()); private set
    var schlafenUm by mutableStateOf<Long?>(null); private set
    var schlafenAmEnde by mutableStateOf(false); private set
    var fehler by mutableStateOf<String?>(null)

    private var titel: List<Titel> = emptyList()
    private var spuren: List<Spur> = emptyList()
    private var sitzung: String? = null
    private var itemId: String? = null
    private var sender: Sender? = null
    /** In einer Gruppe als Mitspieler: kein Fortschritt an Audiobookshelf, kein Weiterschalten (das macht der Leiter). */
    var nurMitspielen = false
    private var folgeId: String? = null
    var abs: Audiobookshelf? = null
    var navidrome: Navidrome? = null
    private val hoerzeit = Hoerzeit()

    val aktuellesKapitel get() = kapitel.bei(zeit)

    private var einstellungen: android.content.SharedPreferences? = null

    // MARK: Schlafmarken (wie auf dem iPhone): Lesezeichen beim Stellen und Abschalten, am nächsten Tag fragen.

    class SchlafNacht(val item: String, val gestellt: Double, val abgeschaltet: Double?, val abgeschaltetUm: Long)
    var schlafFrage by mutableStateOf<SchlafNacht?>(null); private set

    private fun uhr() = java.text.SimpleDateFormat("d. MMM HH:mm", java.util.Locale.GERMAN).format(java.util.Date())

    private fun markeGestellt() {
        val item = itemId ?: return; if (folgeId != null) return
        val a = abs ?: return
        val alt = einstellungen?.getString("nacht.$item", null)?.let { org.json.JSONObject(it) }
        einstellungen?.edit()?.putString("nacht.$item", org.json.JSONObject().put("gestellt", zeit).toString())?.apply()
        val z = zeit
        bereich.launch {
            if (alt != null && !alt.has("abgeschaltet")) a.lesezeichenLoeschen(item, alt.getDouble("gestellt"))
            a.lesezeichenSetzen(item, z, Schlafmarken.gestellt(uhr()))
            aufraeumen(item)
        }
    }

    private fun markeAbgeschaltet() {
        val item = itemId ?: return; if (folgeId != null) return
        val a = abs ?: return
        val alt = einstellungen?.getString("nacht.$item", null)?.let { org.json.JSONObject(it) } ?: return
        einstellungen?.edit()?.putString("nacht.$item", alt.put("abgeschaltet", zeit).put("um", System.currentTimeMillis()).toString())?.apply()
        val z = zeit
        bereich.launch { a.lesezeichenSetzen(item, z, Schlafmarken.abgeschaltet(uhr())); aufraeumen(item) }
    }

    /** Nur die Schlafmarken der letzten 3 Abende behalten. */
    private suspend fun aufraeumen(item: String) {
        val a = abs ?: return
        Schlafmarken.ueberzaehlig(runCatching { a.lesezeichen(item) }.getOrDefault(emptyList())).forEach { a.lesezeichenLoeschen(item, it) }
    }

    private fun schlafFragePruefen(item: String) {
        val j = einstellungen?.getString("nacht.$item", null)?.let { org.json.JSONObject(it) }
        schlafFrage = if (j != null && Schlafmarken.fragen(if (j.has("abgeschaltet")) j.optLong("um") else null, System.currentTimeMillis()))
            SchlafNacht(item, j.getDouble("gestellt"), j.getDouble("abgeschaltet"), j.optLong("um")) else null
    }

    fun schlafFrageBeantworten(ziel: Double?) {
        val n = schlafFrage ?: return
        schlafFrage = null
        einstellungen?.edit()?.remove("nacht.${n.item}")?.apply()
        if (ziel != null) springe(ziel)
    }

    fun verbinden(c: Context) {
        einstellungen = c.getSharedPreferences("wiedergabe", Context.MODE_PRIVATE)
        if (controller != null) return
        val token = SessionToken(c, ComponentName(c, WiedergabeDienst::class.java))
        val zukunft = MediaController.Builder(c, token).buildAsync()
        zukunft.addListener({
            val m = zukunft.get()
            controller = m
            m.addListener(object : Player.Listener {
                override fun onIsPlayingChanged(isPlaying: Boolean) {
                    spielt = isPlaying
                    if (isPlaying) fehler = null else synchronisiere()
                }
                override fun onMediaItemTransition(item: MediaItem?, reason: Int) { eintragGewechselt() }
                // Nur das echte Ende zählt als „gehört“: Bricht der Stream ab, meldet der Player einen Fehler statt STATE_ENDED.
                override fun onPlaybackStateChanged(state: Int) { if (state == Player.STATE_ENDED && istHoerbuch) zuEnde() }
                override fun onPlayerError(error: androidx.media3.common.PlaybackException) { fehler = "Wiedergabe gestört: ${error.errorCodeName}" }
            })
            wartend?.invoke(); wartend = null
        }, ContextCompat.getMainExecutor(c))
        bereich.launch { while (true) { delay(500); tick() } }
    }

    private fun mitController(aktion: (MediaController) -> Unit) {
        controller?.let(aktion) ?: run { wartend = { controller?.let(aktion) } }
    }

    private fun eintrag(url: String, titel: String, untertitel: String, cover: String?) = MediaItem.Builder().setUri(url)
        .setMediaMetadata(MediaMetadata.Builder().setTitle(titel).setArtist(untertitel).setArtworkUri(cover?.let(Uri::parse)).build()).build()

    // MARK: Starten

    /** Eigenes Radio: Am Ende der Liste geht es mit denselben Titeln neu gemischt weiter. */
    private var radioTitel: List<Titel> = emptyList()

    fun spieleRadio(liste: List<Titel>) { spiele(liste.shuffled(), radio = liste) }

    fun spiele(liste: List<Titel>, ab: Int = 0, startMs: Long = 0, radio: List<Titel> = emptyList()) {
        val n = navidrome ?: return
        radioTitel = radio
        folgenListe = emptyList()
        beendeSitzung()
        titel = liste; spuren = emptyList(); kapitel = emptyList(); istHoerbuch = false; istRadio = false
        mitController { c ->
            c.setMediaItems(liste.map { eintrag(n.stream(it.id), it.titel, it.kuenstler, n.cover(it.cover, 600)) }, ab, startMs)
            c.setPlaybackSpeed(1f); c.prepare(); c.play()
        }
        eintragGewechselt(ab)
    }

    fun spiele(sender: Sender) {
        beendeSitzung()
        this.sender = sender
        folgenListe = emptyList()
        titel = emptyList(); spuren = emptyList(); kapitel = emptyList(); istHoerbuch = false; istRadio = true
        anzeige = Anzeige(sender.name, "Internetradio", null); dauer = 0.0
        mitController { c -> c.setMediaItem(eintrag(sender.url, sender.name, "Internetradio", null)); c.prepare(); c.play() }
    }

    /** Hörbuch (folge = null) oder Podcast-Folge an der zuletzt gehörten Stelle. */
    fun spiele(id: String, folge: String? = null, cover: String? = null) {
        val a = abs ?: return
        bereich.launch {
            try {
                beendeSitzung()
                val s = a.starte(id, folge)
                sitzung = s.id; spuren = s.spuren; kapitel = s.kapitel; titel = emptyList()
                itemId = id; folgeId = folge
                if (folge == null || folgenListe.none { it.id == folge }) folgenListe = emptyList()
                if (folge == null && !nurMitspielen) schlafFragePruefen(id) else schlafFrage = null
                // Stelle gleich setzen: Bis zum nächsten Takt stünde hier sonst noch die Stelle des vorigen Titels,
                // und die würde beim Wechsel an die neue Sitzung gemeldet.
                istHoerbuch = true; istRadio = false; dauer = s.dauer; zeit = s.position
                anzeige = Anzeige(s.titel, s.autor, cover ?: a.cover(id, breite = 600))
                val (datei, ms) = spuren.stelle(s.position)
                mitController { c ->
                    c.setMediaItems(spuren.map { eintrag(it.url, s.titel, s.autor, anzeige?.cover) }, datei, ms)
                    c.prepare(); c.play()
                }
            } catch (e: Exception) {
                fehler = e.message
            }
        }
    }

    // MARK: Steuerung

    /** Beim Personenwechsel: alles anhalten und Fortschritt melden. Gibt die laufende Meldung zurück (zum Abwarten). */
    fun stopp(): Job? {
        val meldung = beendeSitzung()
        controller?.run { stop(); clearMediaItems() }
        spielt = false; anzeige = null; titel = emptyList(); spuren = emptyList(); kapitel = emptyList(); istHoerbuch = false; istRadio = false
        return meldung
    }

    /**
     * Das iPhone holt die Wiedergabe zurück: letzten Stand merken, hier beenden und (höchstens 5 s) warten,
     * bis die Stelle bei Audiobookshelf angekommen ist. Erst dann startet das iPhone an derselben Stelle.
     */
    suspend fun beenden(): org.json.JSONObject? {
        val s = stand()?.put("spielt", false)
        if (istHoerbuch) s?.let { zeit = it.getDouble("position") }
        withTimeoutOrNull(5000) { stopp()?.join() }
        return s
    }

    fun pause() = mitController { it.pause() }

    /** Nach einem Wiedergabefehler (Stream abgebrochen) lädt „Abspielen“ an derselben Stelle neu. */
    fun abspielen() = mitController { if (it.playbackState == Player.STATE_IDLE) it.prepare(); it.play() }

    fun umschalten() = mitController { if (it.isPlaying) it.pause() else abspielen() }

    /** Musik: nächster Titel. Hörbuch: 30 s vor. */
    fun weiter() = mitController { if (istHoerbuch) springe(zeit + 30) else if (it.hasNextMediaItem()) it.seekToNextMediaItem() }

    /** Musik: Anfang bzw. vorheriger Titel. Hörbuch: 15 s zurück. */
    fun zurueck() = mitController { if (istHoerbuch) springe(zeit - 15) else if (it.currentPosition > 3000 || !it.hasPreviousMediaItem()) it.seekTo(0) else it.seekToPreviousMediaItem() }

    /** Sprung auf der Gesamtzeitleiste (Hörbücher aus mehreren Dateien). */
    fun springe(ziel: Double) = mitController { c ->
        val z = ziel.coerceIn(0.0, if (dauer > 0) dauer else Double.MAX_VALUE)
        if (!istHoerbuch) { c.seekTo((z * 1000).toLong()); return@mitController }
        val (datei, ms) = spuren.stelle(z)
        c.seekTo(datei, ms)
        zeit = z
    }

    fun schlafen(minuten: Int?) {
        schlafenAmEnde = false
        schlafenUm = minuten?.let { System.currentTimeMillis() + it * 60_000L }
        controller?.volume = 1f
        if (minuten != null && istHoerbuch && !nurMitspielen) markeGestellt()
    }

    fun schlafenAmEndeAn() { schlafenUm = null; schlafenAmEnde = true; controller?.volume = 1f }

    val schlafEnde get() = when {
        kapitel.isNotEmpty() -> "Ende des Kapitels"
        istRadio || dauer <= 0 -> null
        istHoerbuch -> "Ende der Folge"
        else -> "Ende des Titels"
    }

    // MARK: Gruppe (mehrere Fernseher gleichzeitig)

    private fun schluessel(): String = when {
        istRadio -> "radio:" + (sender?.url ?: "")
        istHoerbuch -> "hoerbuch:$itemId/${folgeId ?: ""}"
        else -> "musik:" + titel.joinToString(",") { it.id }.hashCode()
    }

    /** Was gerade läuft, mit genauer Stelle jetzt (für Mitspieler und für die Fernbedienung vom iPhone). */
    fun stand(): org.json.JSONObject? {
        val c = controller ?: return null
        val a = anzeige ?: return null
        if (c.mediaItemCount == 0) return null
        val i = c.currentMediaItemIndex
        val pos = if (istHoerbuch) spuren.gesamt(i, c.currentPosition / 1000.0) else c.currentPosition / 1000.0
        val jetzt = System.currentTimeMillis()
        val j = org.json.JSONObject().put("schluessel", schluessel()).put("zeit", jetzt)
            .put("position", pos).put("spielt", c.isPlaying).put("tempo", c.playbackParameters.speed.toDouble()).put("index", i)
            // Für die Fernbedienung: Länge und was der Fernseher anzeigt (fehlt das Kapitel, lässt put es weg).
            .put("dauer", dauer).put("anzeige", org.json.JSONObject().put("titel", a.titel).put("untertitel", a.untertitel).put("kapitel", aktuellesKapitel?.titel))
        schlafenUm?.let { j.put("schlafenIn", ((it - jetzt) / 1000).coerceAtLeast(0)) }
        when {
            istRadio -> j.put("art", "radio").put("name", sender?.name).put("url", sender?.url)
            istHoerbuch -> j.put("art", "hoerbuch").put("id", itemId).put("folge", folgeId)
            else -> j.put("art", "musik").put("titel", org.json.JSONArray(titel.map {
                org.json.JSONObject().put("id", it.id).put("titel", it.titel).put("kuenstler", it.kuenstler).put("album", it.album).put("cover", it.cover).put("dauer", it.dauer)
            }))
        }
        return j
    }

    /**
     * Mitspieler: dasselbe laden und auf die Stelle des Leiters ziehen. `versatz` = Uhr des Leiters minus eigene Uhr.
     * Kleine Abweichungen gleicht leicht geändertes Tempo aus (unhörbar), große ein Sprung.
     */
    fun angleichen(s: org.json.JSONObject, versatz: Long, verzoegerungMs: Long) {
        val c = controller ?: return
        val leiterTempo = s.optDouble("tempo", 1.0)
        val soll = s.getDouble("position") + (if (s.optBoolean("spielt")) (System.currentTimeMillis() + versatz - s.getLong("zeit")) / 1000.0 * leiterTempo else 0.0) - verzoegerungMs / 1000.0
        val leiterTitel = if (s.optString("art") == "musik") s.liste("titel").map { Titel(it.getString("id"), it.optString("titel"), it.optString("kuenstler"), it.optString("album"), it.text("cover"), it.optLong("dauer")) } else emptyList()
        // Leiter hat nur Titel angehängt: anhängen statt neu laden (kein Aussetzer).
        if (!istHoerbuch && !istRadio && anzeige != null && titel.isNotEmpty() && leiterTitel.size > titel.size && leiterTitel.take(titel.size).map { it.id } == titel.map { it.id })
            anhaengen(leiterTitel.drop(titel.size))
        if (s.optString("schluessel") != schluessel() || anzeige == null) {
            when (s.optString("art")) {
                "musik" -> spiele(leiterTitel, s.optInt("index"), (soll * 1000).toLong().coerceAtLeast(0))
                "hoerbuch" -> spiele(s.getString("id"), s.text("folge"))
                "radio" -> spiele(Sender("", s.optString("name"), s.optString("url")))
            }
            return
        }
        if (!s.optBoolean("spielt")) { if (c.isPlaying) c.pause(); return }
        if (!c.isPlaying) c.play()
        if (istRadio) return
        val i = c.currentMediaItemIndex
        if (!istHoerbuch && i != s.optInt("index")) { c.seekTo(s.optInt("index"), (soll * 1000).toLong().coerceAtLeast(0)); return }
        val ist = if (istHoerbuch) spuren.gesamt(i, c.currentPosition / 1000.0) else c.currentPosition / 1000.0
        val diff = ist - soll
        when {
            kotlin.math.abs(diff) > 1.0 -> { springe(soll + 0.15); c.setPlaybackSpeed(leiterTempo.toFloat()) }
            kotlin.math.abs(diff) > 0.025 -> c.setPlaybackSpeed((leiterTempo * (1 - diff.coerceIn(-0.05, 0.05))).toFloat())
            else -> c.setPlaybackSpeed(leiterTempo.toFloat())
        }
    }

    // MARK: Intern

    private fun eintragGewechselt(index: Int? = null) {
        if (istHoerbuch || istRadio) return
        val i = index ?: controller?.currentMediaItemIndex ?: return
        val t = titel.getOrNull(i) ?: return
        anzeige = Anzeige(t.titel, t.kuenstler, navidrome?.cover(t.cover, 600))
        dauer = t.dauer.toDouble()
        if (!nurMitspielen) bereich.launch { navidrome?.scrobble(t.id, false) }
        if (!nurMitspielen && i >= titel.size - 2) nachladen(t)
    }

    private var laedtNach = false

    /** Endlos wie auf dem iPhone: Läuft die Liste aus, kommen ähnliche Titel dazu, sonst Zufallstitel. */
    private fun nachladen(ab: Titel) {
        val n = navidrome ?: return
        if (radioTitel.isNotEmpty()) {
            // Der laufende und der nächste Titel kommen ans Ende der neuen Runde, sonst liefen sie gleich noch einmal.
            val gerade = titel.takeLast(2).map { it.id }.toSet()
            anhaengen(radioTitel.shuffled().sortedBy { it.id in gerade })
            return
        }
        if (laedtNach) return
        laedtNach = true
        bereich.launch {
            val vorher = titel
            val schon = vorher.map { it.id }.toSet()
            var neu = runCatching { n.aehnlich(ab.id) }.getOrDefault(emptyList()).filter { it.id !in schon }
            if (neu.size < 5) neu += runCatching { n.zufall(20) }.getOrDefault(emptyList()).filter { it.id !in schon }
            // Inzwischen etwas anderes gestartet? Dann nichts anhängen.
            if (titel === vorher && !istHoerbuch && !istRadio) anhaengen(neu.distinctBy { it.id }.shuffled().take(20))
            laedtNach = false
        }
    }

    private fun anhaengen(neu: List<Titel>) {
        val n = navidrome ?: return
        if (neu.isEmpty()) return
        titel = titel + neu
        mitController { c -> c.addMediaItems(neu.map { eintrag(n.stream(it.id), it.titel, it.kuenstler, n.cover(it.cover, 600)) }) }
    }

    private fun tick() {
        val c = controller ?: return
        val i = c.currentMediaItemIndex
        val sekunden = c.currentPosition / 1000.0
        zeit = if (istHoerbuch) spuren.gesamt(i, sekunden) else sekunden
        if (!istHoerbuch && !istRadio && c.duration > 0) dauer = c.duration / 1000.0
        val laeuft = c.isPlaying
        // Schlaf-Timer: Die Uhr läuft auch in der Pause weiter. Die letzten 10 Sekunden leiser, dann anhalten.
        schlafenUm?.let { um ->
            val s = SchlafTimer.schritt(um, System.currentTimeMillis(), laeuft)
            if (s.anhalten) c.pause()
            s.lautstaerke?.let { c.volume = it }
            if (s.fertig) { schlafenUm = null; if (s.anhalten && istHoerbuch) markeAbgeschaltet() }
        }
        if (laeuft && schlafenAmEnde && SchlafTimer.amEnde(zeit, aktuellesKapitel?.ende ?: dauer)) { c.pause(); schlafenAmEnde = false }
        // Hörzeit nur, wenn dieser Fernseher den Fortschritt auch selbst meldet (nicht als Mitspieler).
        if (hoerzeit.takt(android.os.SystemClock.elapsedRealtime(), laeuft && sitzung != null && !nurMitspielen)) synchronisiere()
    }

    /** „Alle neuen Folgen“ quer über die Lieblings-Podcasts; jede andere Wiedergabe beendet die Liste. */
    private var folgenListe: List<Folge> = emptyList()

    fun spieleFolgen(liste: List<Folge>) {
        val erste = liste.firstOrNull() ?: return
        folgenListe = liste
        spiele(erste.itemId, erste.id)
    }

    /** Ende von Hörbuch oder Folge: als gehört markieren, bei Podcasts die nächste ungehörte Folge starten. */
    private fun zuEnde() {
        if (nurMitspielen) return
        val a = abs ?: return
        val id = itemId ?: return
        val folge = folgeId
        zeit = dauer
        synchronisiere(schliessen = true)
        sitzung = null
        bereich.launch {
            a.markiereGehoert(id, folge)
            if (folge == null) return@launch
            val i = folgenListe.indexOfFirst { it.id == folge }
            if (i >= 0) folgenListe.getOrNull(i + 1)?.let { spiele(it.itemId, it.id) }
            else runCatching { a.naechsteFolge(id, folge) }.getOrNull()?.let { spiele(id, it.id) }
        }
    }

    /** Meldet die Hörposition an Audiobookshelf (alle 15 s, beim Pausieren und am Ende). */
    private fun synchronisiere(schliessen: Boolean = false): Job? {
        if (nurMitspielen) return null
        val s = sitzung ?: return null
        val a = abs ?: return null
        val id = itemId ?: return null
        val folge = folgeId
        val z = zeit; val g = hoerzeit.entnehmen(android.os.SystemClock.elapsedRealtime()); val d = dauer
        return bereich.launch {
            val grund = runCatching { a.synchronisiere(s, z, g, d, schliessen) }.exceptionOrNull() ?: return@launch
            if ((grund as? AbsFehler)?.code == 404) {
                // Audiobookshelf kennt die Sitzung nicht mehr (z. B. nach einem Neustart): Stelle direkt speichern
                // und für die weitere Wiedergabe eine neue Sitzung holen, sonst ginge ab hier jede Meldung verloren.
                runCatching { a.fortschrittMelden(id, folge, z, d) }
                if (!schliessen && sitzung == s) runCatching { a.starte(id, folge).id }.getOrNull()?.let { if (sitzung == s) sitzung = it }
            } else if (!schliessen && sitzung == s) hoerzeit.zuruecklegen(g)   // Server gerade nicht erreichbar: beim nächsten Mal mitschicken
        }
    }

    private fun beendeSitzung(): Job? {
        val meldung = if (sitzung != null) synchronisiere(schliessen = true) else null
        sitzung = null
        return meldung
    }
}
