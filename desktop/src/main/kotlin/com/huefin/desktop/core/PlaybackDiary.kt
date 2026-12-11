package com.huefin.desktop.core

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/**
 * A short diary of one playback. When playback goes wrong (an error, closing before the picture ever appeared,
 * or repeated stalls) it is sent to the person's own Jellyfin server (Dashboard → Logs, "upload_Huefin…") so
 * problems can be fixed without anyone describing them. Nothing goes anywhere else; keys are stripped first.
 */
class PlaybackDiary(private val player: String, private val title: String) {
    companion object {
        const val ENABLED = "problemReports"
        val enabled: Boolean get() = Prefs.string(ENABLED) != "off"
        fun setEnabled(on: Boolean) = Prefs.set(ENABLED, if (on) "on" else "off")
        private val secrets = Regex("(api_key|apikey|x-emby-token|token|authorization)=[^&\\s\",)]*", RegexOption.IGNORE_CASE)
        fun clean(s: String) = secrets.replace(s) { it.groupValues[1] + "=…" }
    }
    private val opened = System.currentTimeMillis()
    private val lines = mutableListOf<String>()
    private var problem: String? = null
    private var everPlayed = false
    private var heldByGroup = false
    private var stalls = 0
    private var ended = false

    init { note("opened") }

    @Synchronized fun note(s: String) {
        if (lines.size >= 200) return
        lines += String.format(java.util.Locale.US, "%7.2fs  ", (System.currentTimeMillis() - opened) / 1000.0) + clean(s)
    }
    fun playing() { if (!everPlayed) note("playing"); everPlayed = true }
    /** Watch Together is holding the picture paused until someone presses Play: waiting, not a failure. */
    fun heldByGroup() { if (!heldByGroup) note("held paused by Watch Together"); heldByGroup = true }
    fun stalled(detail: String = "") { stalls++; note("stall #$stalls $detail") }
    fun failed(why: String) { if (problem == null) problem = why; note("problem: $why") }

    /** Call once when the player closes. Sends the diary only when something went wrong. */
    fun end(client: JellyfinClient?, reason: String = "closed") {
        if (ended) return
        ended = true
        note(reason)
        val seconds = (System.currentTimeMillis() - opened) / 1000.0
        val why = when {
            problem != null -> "error: $problem"
            !everPlayed && !heldByGroup && seconds > 1.5 -> "closed after ${seconds.toInt()} s without the picture ever starting"
            stalls >= 3 -> "$stalls stalls"
            else -> null
        } ?: return
        if (!enabled) return
        send(client, why)
    }

    /** Sends the diary now, whatever happened (the player's "Send a playback report"). */
    fun sendNow(client: JellyfinClient?, why: String) { note("report: $why"); send(client, why) }

    private fun send(client: JellyfinClient?, why: String) {
        if (client == null) return
        val text = "Huefin problem report · Windows · ${JellyfinClient.VERSION} · $player\nTitle: $title\nWhat went wrong: $why\n\n" +
            synchronized(this) { lines.joinToString("\n") } + "\n"
        CoroutineScope(Dispatchers.IO).launch {
            runCatching {
                val req = Request.Builder().url(client.url("ClientLog/Document"))
                    .header("Authorization", client.authHeader)
                    .post(text.toRequestBody("text/plain".toMediaType())).build()
                JellyfinClient.http.newCall(req).execute().close()
            }
        }
    }
}
