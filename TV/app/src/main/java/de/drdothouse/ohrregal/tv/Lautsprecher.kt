package de.drdothouse.ohrregal.tv

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.tv.material3.*
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject

/** Ein Lautsprecher im Haus (z. B. HomePod). Er spielt selbst, der Fernseher ist nur die Fernbedienung. */
data class Geraet(val id: String, val name: String, val bereit: Boolean, val spielt: Boolean, val titel: String?, val kuenstler: String?,
                  val position: Double, val dauer: Double, val lautstaerke: Int?, val hoerbuch: Boolean)

/** Wiedergabe auf Lautsprechern über den eigenen Dienst. Jeder hat seine eigene Wiedergabe, Pause und Lautstärke. */
object Lautsprecher {
    private val bereich = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    var liste by mutableStateOf<List<Geraet>>(emptyList()); private set
    var fehler by mutableStateOf<String?>(null); private set
    /** Wohin neue Wiedergabe geht; null = dieser Fernseher. Gilt bis zum Beenden der App oder Personenwechsel. */
    var zielId by mutableStateOf<String?>(null); private set
    val zielName get() = liste.firstOrNull { it.id == zielId }?.name

    /** Hat diese Person auch Hörbücher und Podcasts auf den Lautsprechern? Sonst laufen sie auf dem Fernseher. */
    private var mitHoerbuechern = false

    /** Zuletzt von hier Gestartetes je Lautsprecher (Titel und Cover). */
    private val gestartet = mutableMapOf<String, List<Pair<String, String?>>>()

    /** Hörbücher heißen in Audiobookshelf nicht immer genau gleich: Bei einem einzelnen zählt, dass überhaupt eins läuft. */
    fun cover(g: Geraet) = gestartet[g.id]?.let { l -> (l.firstOrNull { it.first == g.titel } ?: l.singleOrNull()?.takeIf { g.hoerbuch })?.second }

    fun zuruecksetzen() { liste = emptyList(); zielId = null; mitHoerbuechern = false; fehler = null; gestartet.clear() }

    /** Fernseher → erster Lautsprecher → zweiter … → Fernseher. */
    fun naechstesZiel() { zielId = liste.getOrNull(liste.indexOfFirst { it.id == zielId } + 1)?.id }

    suspend fun laden() {
        val n = Wiedergabe.navidrome ?: return
        val (code, text) = try { Netz.hole(n.server + "/wunsch-api/lautsprecher", kopf = n.dienstKopf) } catch (e: java.io.IOException) { 0 to "" }
        if (n !== Wiedergabe.navidrome) return   // Person inzwischen gewechselt
        // Ohne eigenen Dienst (oder mit älterem) kommt kein JSON zurück: dann gibt es hier einfach keine Lautsprecher.
        val j = if (code == 200) runCatching { JSONObject(text) }.getOrNull() else null
        if (j == null) { if (liste.isNotEmpty()) fehler = "Lautsprecher gerade nicht erreichbar"; return }
        fehler = null
        mitHoerbuechern = j.optBoolean("hoerbuecher")
        liste = j.liste("lautsprecher").map {
            Geraet(it.getString("id"), it.optString("name"), it.optBoolean("bereit"), it.optBoolean("spielt"), it.text("titel"), it.text("kuenstler"),
                it.optDouble("position", 0.0), it.optDouble("dauer", 0.0), it.text("lautstaerke")?.toDoubleOrNull()?.toInt(), it.optString("art") == "hoerbuch")
        }
    }

    private fun sende(id: String, was: String, json: JSONObject) {
        val n = Wiedergabe.navidrome ?: return
        bereich.launch {
            val (code, text) = runCatching { Netz.hole("${n.server}/wunsch-api/lautsprecher/$id/$was", "POST", json, n.dienstKopf) }.getOrDefault(0 to "")
            delay(400)   // Der Lautsprecher braucht einen Moment, bis er den neuen Stand meldet.
            laden()
            if (code != 200) fehler = runCatching { JSONObject(text).text("text") }.getOrNull() ?: "Lautsprecher gerade nicht erreichbar"
        }
    }

    fun steuere(id: String, aktion: String) = sende(id, "steuern", JSONObject().put("aktion", aktion))
    fun springe(id: String, um: Int) = sende(id, "steuern", JSONObject().put("aktion", "springen").put("um", um))

    fun lauter(g: Geraet, um: Int) {
        val neu = ((g.lautstaerke ?: return) + um).coerceIn(0, 100)
        liste = liste.map { if (it.id == g.id) it.copy(lautstaerke = neu) else it }   // sofort zeigen, damit schnelles Drücken zählt
        sende(g.id, "steuern", JSONObject().put("aktion", "lautstaerke").put("wert", neu))
    }

    /** Startet Musik am gewählten Ziel und nennt die Seite, die dazu passt. `radio`: endlos gemischt. */
    fun starte(titel: List<Titel>, ab: Int = 0, radio: Boolean = false): Seite {
        val id = zielId
        if (id == null) {
            if (radio) Wiedergabe.spieleRadio(titel) else Wiedergabe.spiele(titel, ab)
            return Seite.Player
        }
        val folge = (if (radio) titel.shuffled() else titel.drop(ab)).take(200)
        gestartet[id] = folge.map { it.titel to Wiedergabe.navidrome?.cover(it.cover, 600) }
        sende(id, "spielen", JSONObject().put("titel", JSONArray(folge.map { it.id })).put("endlos", radio))
        return Seite.LautsprecherS(id)
    }

    /** Hörbuch oder Podcast-Folge an der gespeicherten Stelle. */
    fun hoere(id: String, folge: String?, titel: String, cover: String?): Seite {
        val ziel = zielId?.takeIf { mitHoerbuechern } ?: run { Wiedergabe.spiele(id, folge); return Seite.Player }
        return hoere(ziel, listOf(id to folge), listOf(titel to cover))
    }

    fun hoere(folgen: List<Folge>, cover: (Folge) -> String?): Seite {
        val ziel = zielId?.takeIf { mitHoerbuechern && folgen.isNotEmpty() } ?: run { Wiedergabe.spieleFolgen(folgen); return Seite.Player }
        return hoere(ziel, folgen.take(50).map { it.itemId to it.id }, folgen.map { it.titel to cover(it) })
    }

    private fun hoere(ziel: String, was: List<Pair<String, String?>>, bilder: List<Pair<String, String?>>): Seite {
        gestartet[ziel] = bilder
        val json = JSONObject().put("hoeren", JSONArray(was.map { (id, folge) -> JSONObject().put("id", id).put("folge", folge) }))
        bereich.launch {
            // Läuft hier noch ein Hörbuch, erst dessen Stelle melden: Der Lautsprecher macht genau dort weiter.
            if (Wiedergabe.istHoerbuch) kotlinx.coroutines.withTimeoutOrNull(5000) { Wiedergabe.stopp()?.join() }
            sende(ziel, "spielen", json)
        }
        return Seite.LautsprecherS(ziel)
    }

    fun radio(s: Sender, bild: String?): Seite {
        val id = zielId ?: run { Wiedergabe.spiele(s); return Seite.Player }
        gestartet[id] = listOf(s.name to bild)
        sende(id, "spielen", JSONObject().put("radio", s.url))
        return Seite.LautsprecherS(id)
    }
}

/** Hält den Stand der Lautsprecher frisch, solange die Seite offen ist. */
@Composable
private fun Auffrischen() = LaunchedEffect(Unit) { while (true) { Lautsprecher.laden(); delay(2000) } }

/** Jeder Druck wählt das nächste Ziel. Ohne Lautsprecher unsichtbar. */
@Composable
fun ZielKnopf(modifier: Modifier = Modifier) {
    if (Lautsprecher.liste.isEmpty()) return
    Button(onClick = { Lautsprecher.naechstesZiel() }, modifier = modifier) { Text("Ton auf: " + (Lautsprecher.zielName ?: "Fernseher"), maxLines = 1) }
}

@Composable
fun LautsprecherTab() {
    Auffrischen()
    Column(Modifier.padding(horizontal = 48.dp, vertical = 24.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(28.dp)) {
        ZielKnopf()
        Lautsprecher.liste.forEach { g ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                Bild(Lautsprecher.cover(g), 110.dp)
                Spacer(Modifier.width(24.dp))
                Column {
                    Text(g.name, style = MaterialTheme.typography.titleLarge, color = Color.White)
                    Text(laeuft(g), color = Farben.gedaempft, maxLines = 1)
                    Spacer(Modifier.height(12.dp))
                    GeraetKnoepfe(g)
                }
            }
        }
        Text("Mit „Ton auf“ wählst du, wo Neues startet. Die Lautsprecher spielen weiter, auch wenn der Fernseher aus ist.", color = Farben.gedaempft)
        Lautsprecher.fehler?.let { Text(it, color = Farben.violett) }
    }
}

private fun laeuft(g: Geraet) = when {
    !g.bereit -> "Nicht erreichbar"
    g.titel == null -> "Spielt nichts"
    else -> listOfNotNull(g.titel, g.kuenstler).joinToString(" · ")
}

@Composable
private fun GeraetKnoepfe(g: Geraet, fokus: FocusRequester? = null) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        Button(onClick = { if (g.hoerbuch) Lautsprecher.springe(g.id, -15) else Lautsprecher.steuere(g.id, "zurueck") }) { Text(if (g.hoerbuch) "‹ 15 s" else "⏮") }
        Button(onClick = { Lautsprecher.steuere(g.id, "umschalten") }, modifier = if (fokus != null) Modifier.focusRequester(fokus) else Modifier) {
            Text(if (g.spielt) "❚❚ Pause" else "▶ Abspielen")
        }
        Button(onClick = { if (g.hoerbuch) Lautsprecher.springe(g.id, 30) else Lautsprecher.steuere(g.id, "weiter") }) { Text(if (g.hoerbuch) "30 s ›" else "⏭") }
        if (g.lautstaerke != null) {
            Button(onClick = { Lautsprecher.lauter(g, -5) }) { Text("Leiser") }
            Text("${g.lautstaerke} %", color = Color.White)
            Button(onClick = { Lautsprecher.lauter(g, 5) }) { Text("Lauter") }
        }
    }
}

/** Großer Player für einen Lautsprecher. */
@Composable
fun LautsprecherSeite(id: String) {
    Auffrischen()
    val g = Lautsprecher.liste.firstOrNull { it.id == id }
    val fokus = remember { FocusRequester() }
    LaunchedEffect(g != null) { if (g != null) runCatching { fokus.requestFocus() } }
    if (g == null) { Hinweis(Lautsprecher.fehler ?: "Lädt …"); return }
    Row(Modifier.fillMaxSize().padding(56.dp), verticalAlignment = Alignment.CenterVertically) {
        Bild(Lautsprecher.cover(g), 280.dp)
        Spacer(Modifier.width(40.dp))
        Column(Modifier.weight(1f)) {
            Text("Spielt auf: ${g.name}", color = Farben.blau, style = MaterialTheme.typography.titleMedium)
            Text(g.titel ?: laeuft(g), style = MaterialTheme.typography.headlineMedium, color = Color.White, maxLines = 3)
            Text(g.kuenstler ?: "", style = MaterialTheme.typography.titleMedium, color = Farben.gedaempft)
            Spacer(Modifier.height(24.dp))
            if (g.dauer > 0) {
                Fortschritt((g.position / g.dauer).toFloat())
                Row(Modifier.fillMaxWidth()) {
                    Text(zeitText(g.position), color = Farben.gedaempft)
                    Spacer(Modifier.weight(1f))
                    Text("-" + zeitText(g.dauer - g.position), color = Farben.gedaempft)
                }
            }
            Spacer(Modifier.height(24.dp))
            GeraetKnoepfe(g, fokus)
            Lautsprecher.fehler?.let { Text(it, color = Farben.violett, modifier = Modifier.padding(top = 16.dp)) }
        }
    }
}
