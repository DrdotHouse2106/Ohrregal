package de.drdothouse.ohrregal.tv

import org.json.JSONArray
import org.json.JSONObject
import java.net.URLEncoder

data class Eintrag(val id: String, val titel: String, val autor: String, val podcast: Boolean, val stand: Long)
data class Folge(val id: String, val itemId: String, val titel: String, val podcast: String, val datum: Long, val dauer: Double)
data class Kapitel(val start: Double, val ende: Double, val titel: String)
data class Spur(val url: String, val start: Double, val dauer: Double)
data class Sitzung(val id: String, val titel: String, val autor: String, val position: Double, val dauer: Double, val spuren: List<Spur>, val kapitel: List<Kapitel>)

/** Audiobookshelf hat mit einem Fehlercode geantwortet (z. B. 404: Sitzung unbekannt). */
class AbsFehler(val code: Int) : Exception("Audiobookshelf meldet Fehler $code.")

/** Audiobookshelf: Hörbücher und Podcasts mit Fortschritt. */
class Audiobookshelf(val server: String, private val benutzer: String, private val passwort: String) {
    @Volatile private var token: String? = null
    @Volatile private var angemeldetUm = 0L

    suspend fun anmelden(): String {
        val (code, text) = Netz.hole("$server/login", "POST", JSONObject().put("username", benutzer).put("password", passwort))
        if (code != 200) throw Exception("Audiobookshelf: Benutzername oder Passwort falsch.")
        val u = JSONObject(text).getJSONObject("user")
        return (u.text("token") ?: u.getString("accessToken")).also { token = it; angemeldetUm = System.currentTimeMillis() }
    }

    /**
     * Audioadresse mit gültigem Token. Es gilt nur eine Stunde, der Player lädt lange Dateien aber stückweise mit der
     * Adresse vom Start: Ohne frisches Token bräche die Wiedergabe mittendrin mit 401 ab. Andere Adressen bleiben, wie sie sind.
     */
    suspend fun frisch(url: String): String {
        if (!url.startsWith("$server/api/")) return url
        val t = token?.takeIf { System.currentTimeMillis() - angemeldetUm < TOKEN_ALTER } ?: anmelden()
        return mitToken(url, t)
    }

    private suspend fun hole(pfad: String, methode: String = "GET", json: JSONObject? = null): String {
        for (versuch in 0..1) {
            val t = token ?: anmelden()
            val (code, text) = Netz.hole(server + pfad, methode, json, mapOf("Authorization" to "Bearer $t"))
            if (code == 401 && versuch == 0) { token = null; continue }
            if (code !in 200..299) throw AbsFehler(code)
            return text
        }
        throw Exception("Anmeldung bei Audiobookshelf abgelehnt.")
    }

    /** Cover verkleinert (Audiobookshelf rechnet es einmal um und merkt es sich), nicht in Originalgröße. */
    fun cover(id: String, stand: Long = 0, breite: Int = 400) = token?.let { "$server/api/items/$id/cover?width=$breite&token=$it&ts=$stand" }
    private fun datei(pfad: String) = server + pfad + (if ("?" in pfad) "&" else "?") + "token=$token"

    private fun eintrag(j: JSONObject): Eintrag {
        val m = j.getJSONObject("media").getJSONObject("metadata")
        return Eintrag(j.getString("id"), m.optString("title", "Ohne Titel"), m.text("authorName") ?: m.text("author") ?: "",
            j.optString("mediaType") == "podcast", j.optLong("updatedAt"))
    }

    suspend fun bibliotheken(typ: String) = JSONObject(hole("/api/libraries")).liste("libraries").filter { it.optString("mediaType") == typ }.map { it.getString("id") }

    suspend fun eintraege(bibliothek: String, neueste: Boolean = false, anzahl: Int = 60): List<Eintrag> {
        val sortierung = if (neueste) "&sort=addedAt&desc=1" else "&sort=media.metadata.title"
        return JSONObject(hole("/api/libraries/$bibliothek/items?limit=$anzahl&page=0&minified=1$sortierung")).liste("results").map(::eintrag)
    }

    /** Wie auf dem iPhone: ohne Bücher, die in Audiobookshelf aus „Weiterhören“ entfernt oder fertig gehört sind. */
    suspend fun angefangen(): List<Eintrag> {
        val verborgen = runCatching {
            JSONObject(hole("/api/me")).liste("mediaProgress")
                .filter { it.text("episodeId") == null && (it.optBoolean("hideFromContinueListening") || it.optBoolean("isFinished")) }
                .map { it.getString("libraryItemId") }.toSet()
        }.getOrDefault(emptySet())
        return JSONObject(hole("/api/me/items-in-progress")).liste("libraryItems").map(::eintrag)
            .filter { !it.podcast && it.id !in verborgen }
    }

    private fun folge(j: JSONObject, itemId: String, podcast: String) = Folge(j.getString("id"), itemId, j.optString("title"), podcast,
        if (j.isNull("publishedAt")) j.optLong("addedAt") else j.optLong("publishedAt"),
        j.optDouble("duration", j.optJSONObject("audioFile")?.optDouble("duration") ?: 0.0))

    suspend fun neueFolgen(anzahl: Int = 20): List<Folge> = bibliotheken("podcast").flatMap { b ->
        JSONObject(hole("/api/libraries/$b/recent-episodes?limit=$anzahl&page=0")).liste("episodes").map {
            folge(it, it.getString("libraryItemId"), it.optJSONObject("podcast")?.optJSONObject("metadata")?.optString("title") ?: "")
        }
    }.sortedByDescending { it.datum }.take(anzahl)

    suspend fun folgen(podcast: Eintrag): List<Folge> =
        JSONObject(hole("/api/items/${podcast.id}?expanded=1")).getJSONObject("media").liste("episodes")
            .map { folge(it, podcast.id, podcast.titel) }.sortedByDescending { it.datum }

    /** Startet eine Wiedergabe-Sitzung (Hörbuch oder Folge) an der zuletzt gehörten Stelle. */
    suspend fun starte(id: String, folge: String? = null): Sitzung {
        val json = JSONObject().put("deviceInfo", JSONObject().put("clientName", "Ohrregal TV")).put("forceDirectPlay", true)
            .put("mediaPlayer", "ExoPlayer").put("supportedMimeTypes", JSONArray(listOf("audio/mpeg", "audio/mp4", "audio/x-m4a", "audio/aac", "audio/flac", "audio/x-m4b", "audio/ogg")))
        val s = JSONObject(hole("/api/items/$id/play" + (folge?.let { "/$it" } ?: ""), "POST", json))
        return Sitzung(s.getString("id"), s.optString("displayTitle"), s.optString("displayAuthor"), s.optDouble("currentTime", 0.0), s.optDouble("duration", 0.0),
            s.liste("audioTracks").map { Spur(datei(it.getString("contentUrl")), it.optDouble("startOffset"), it.optDouble("duration")) }.sortedBy { it.start },
            s.liste("chapters").map { Kapitel(it.optDouble("start"), it.optDouble("end"), it.optString("title")) })
    }

    /** Lieblings-Podcasts aus dem eigenen Dienst (leer, wenn es keinen gibt). */
    suspend fun favoriten(): List<String> = runCatching {
        val l = JSONObject(hole("/wunsch-api/podcast/favoriten")).optJSONArray("favoriten") ?: JSONArray()
        (0 until l.length()).map { l.getString(it) }
    }.getOrDefault(emptyList())

    suspend fun favoritenSpeichern(ids: List<String>) {
        runCatching { hole("/wunsch-api/podcast/favoriten", "PUT", JSONObject().put("favoriten", JSONArray(ids))) }
    }

    /** Lesezeichen (Schlafmarken) dieses Hörbuchs, älteste zuerst. */
    suspend fun lesezeichen(item: String): List<Pair<Double, String>> =
        JSONObject(hole("/api/me")).liste("bookmarks").filter { it.optString("libraryItemId") == item }
            .map { it.optDouble("time") to it.optString("title") }

    suspend fun lesezeichenSetzen(item: String, zeit: Double, titel: String) {
        runCatching { hole("/api/me/item/$item/bookmark", "POST", JSONObject().put("time", zeit.toInt()).put("title", titel)) }
    }

    suspend fun lesezeichenLoeschen(item: String, zeit: Double) {
        runCatching { hole("/api/me/item/$item/bookmark/${zeit.toInt()}", "DELETE") }
    }

    suspend fun markiereGehoert(id: String, folge: String?) {
        runCatching { hole("/api/me/progress/$id" + (folge?.let { "/$it" } ?: ""), "PATCH", JSONObject().put("isFinished", true)) }
    }

    /** Fortschritt je Folge (0…1, fertig = 1). */
    suspend fun folgenStand(): Map<String, Double> = JSONObject(hole("/api/me")).liste("mediaProgress")
        .filter { it.text("episodeId") != null }
        .associate { it.getString("episodeId") to (if (it.optBoolean("isFinished")) 1.0 else it.optDouble("progress", 0.0)) }

    /** Nächste ungehörte Folge nach dieser: zuerst die nächstältere, sonst die neueste ungehörte (wie auf dem iPhone). */
    suspend fun naechsteFolge(podcast: String, folge: String): Folge? {
        val alle = JSONObject(hole("/api/items/$podcast?expanded=1")).let { j ->
            val titel = j.getJSONObject("media").getJSONObject("metadata").optString("title")
            j.getJSONObject("media").liste("episodes").map { folge(it, podcast, titel) }.sortedByDescending { it.datum }
        }
        val stand = folgenStand()
        val i = alle.indexOfFirst { it.id == folge }
        if (i < 0) return null
        val ungehoert = { f: Folge -> (stand[f.id] ?: 0.0) < 1 && f.id != folge }
        return alle.drop(i + 1).firstOrNull(ungehoert) ?: alle.firstOrNull(ungehoert)
    }

    /**
     * Meldet die Hörposition an die Sitzung; mit `schliessen` endet sie. Wirft bei Fehlern, damit der Aufrufer
     * reagieren kann: [AbsFehler] mit 404 heißt, Audiobookshelf kennt die Sitzung nicht mehr (z. B. nach einem Neustart).
     */
    suspend fun synchronisiere(sitzung: String, zeit: Double, gehoert: Double, dauer: Double, schliessen: Boolean = false) {
        hole("/api/session/$sitzung/${if (schliessen) "close" else "sync"}", "POST",
            JSONObject().put("currentTime", zeit).put("timeListened", gehoert).put("duration", dauer))
    }

    /** Speichert die Stelle direkt am Fortschritt, ohne Sitzung (Rückfall, wenn die Sitzung verloren ist). */
    suspend fun fortschrittMelden(id: String, folge: String?, zeit: Double, dauer: Double) {
        hole("/api/me/progress/$id" + (folge?.let { "/$it" } ?: ""), "PATCH",
            JSONObject().put("currentTime", zeit).put("duration", dauer).put("progress", if (dauer > 0) (zeit / dauer).coerceIn(0.0, 1.0) else 0.0))
    }

    suspend fun suche(bibliothek: String, text: String) =
        JSONObject(hole("/api/libraries/$bibliothek/search?q=${URLEncoder.encode(text, "UTF-8")}")).liste("book").map { eintrag(it.getJSONObject("libraryItem")) }
}
