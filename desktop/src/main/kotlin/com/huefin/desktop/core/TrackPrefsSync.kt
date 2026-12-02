package com.huefin.desktop.core

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Your audio and subtitle language choices live on your Jellyfin account (the same settings Jellyfin's own apps
 *  use), so choosing them once on any Huefin app applies on every device you sign in to. */
object TrackPrefsSync {
    private val toServer = mapOf(SubtitleMode.Off to "None", SubtitleMode.Forced to "OnlyForced", SubtitleMode.Always to "Always", SubtitleMode.ForeignAudio to "Smart")
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    /** Our code for whatever ISO 639 spelling the server uses ("fra" -> "fre", "en" -> "eng"). */
    private fun code(raw: String?): String? {
        val r = raw?.lowercase()?.takeIf { it.isNotBlank() && it != "null" } ?: return null
        return TrackPrefs.languages.firstOrNull { it.first == r }?.first ?: TrackPrefs.codeFor(r) ?: r
    }

    /** Takes the account's choices, when they've been set (otherwise this device's own choices stay). */
    suspend fun pull() {
        val c = AppState.client ?: return
        val uid = c.userId ?: return
        val cfg = runCatching { JellyfinJson.parseToJsonElement(c.send("Users/$uid", method = "GET")).obj("Configuration") }.getOrNull() ?: return
        val audio = code(cfg.str("AudioLanguagePreference"))
        val sub = code(cfg.str("SubtitleLanguagePreference"))
        val mode = toServer.entries.firstOrNull { it.value == cfg.str("SubtitleMode") }?.key
        if (audio == null && sub == null && mode == null) return
        TrackPrefs.audioLanguage = audio ?: ""
        if (sub != null) TrackPrefs.subtitleLanguage = sub
        if (mode != null) TrackPrefs.subtitleMode = mode
    }

    /** Saves this device's choices to the account (after a change in Settings). */
    fun push() {
        val c = AppState.client ?: return
        val uid = c.userId ?: return
        scope.launch {
            val cfg = runCatching { JellyfinJson.parseToJsonElement(c.send("Users/$uid", method = "GET")).obj("Configuration") }.getOrNull() ?: return@launch
            val body = JsonObject(cfg + mapOf(
                "AudioLanguagePreference" to JsonPrimitive(TrackPrefs.audioLanguage),
                "PlayDefaultAudioTrack" to JsonPrimitive(TrackPrefs.audioLanguage.isEmpty()),
                "SubtitleLanguagePreference" to JsonPrimitive(TrackPrefs.subtitleLanguage),
                "SubtitleMode" to JsonPrimitive(toServer[TrackPrefs.subtitleMode] ?: "Default")))
            // Jellyfin 10.9+, then the older address.
            if (runCatching { c.send("Users/Configuration", mapOf("userId" to uid), "POST", body) }.isFailure)
                runCatching { c.send("Users/$uid/Configuration", emptyMap(), "POST", body) }
        }
    }
}
