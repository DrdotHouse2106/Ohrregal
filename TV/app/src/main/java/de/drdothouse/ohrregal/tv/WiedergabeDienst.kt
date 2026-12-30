package de.drdothouse.ohrregal.tv

import android.net.Uri
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import kotlinx.coroutines.runBlocking
import java.io.IOException

/** Spielt im Hintergrund weiter (Bildschirmschoner, andere App) und meldet sich bei Fernbedienung und System. */
class WiedergabeDienst : MediaSessionService() {
    private var sitzung: MediaSession? = null

    @androidx.annotation.OptIn(UnstableApi::class)
    override fun onCreate() {
        super.onCreate()
        // Läuft bei jedem Nachladen im Lade-Thread, deshalb darf es auf die Anmeldung warten. Nach einer IOException versucht es der Player erneut.
        val quelle = ResolvingDataSource.Factory(DefaultDataSource.Factory(this)) { anfrage ->
            val abs = Wiedergabe.abs ?: return@Factory anfrage
            try {
                anfrage.withUri(Uri.parse(runBlocking { abs.frisch(anfrage.uri.toString()) }))
            } catch (e: Exception) {
                throw IOException("Audiobookshelf-Anmeldung", e)
            }
        }
        val player = ExoPlayer.Builder(this, DefaultMediaSourceFactory(quelle))
            .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(), true)
            .setHandleAudioBecomingNoisy(true)
            // Hält Gerät und WLAN wach, solange etwas spielt (sonst schläft der Stick ein bzw. das WLAN geht aus).
            .setWakeMode(C.WAKE_MODE_NETWORK)
            .build()
        sitzung = MediaSession.Builder(this, player).build()
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo) = sitzung

    override fun onDestroy() {
        sitzung?.run { player.release(); release() }
        sitzung = null
        super.onDestroy()
    }
}
