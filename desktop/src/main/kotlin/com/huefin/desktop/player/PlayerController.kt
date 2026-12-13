package com.huefin.desktop.player

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.huefin.desktop.core.AppState
import com.huefin.desktop.core.BaseItem
import com.huefin.desktop.core.JellyfinClient
import com.huefin.desktop.core.MediaSegment
import com.huefin.desktop.core.Prefs
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.async
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject

/** A track in the menu. lang is the file's language code ("eng", "ja"), used to remember the choice as your default. */
data class TrackChoice(val id: Int, val label: String, val lang: String? = null, val forced: Boolean = false)
/** A track as the shared track-preference code sees it. */
data class Track(val id: String, val label: String, val selected: Boolean, val language: String? = null)

/**
 * Plays one item (and the next episodes) in the Huefin Engine (mpv + libplacebo, drawing with Direct3D 11 into
 * the player window), reports progress to the server, skips intros and credits.
 *
 * Picture: with Windows HDR on, HDR10 / HDR10+ / HLG go to the screen as real HDR; with it off they're tone-mapped
 * properly. Dolby Vision is reshaped from its own metadata (true colours for Profile 5, the DV grade for 7 and 8).
 */
class PlayerController(start: BaseItem, private val startTicks: Long, startVersion: String? = null, val onClose: () -> Unit) {
    companion object {
        var active: PlayerController? = null
        /** Remembered player choices: volume, and the quality picked in the player (0 = your Settings choice). */
        const val VOLUME_KEY = "player.volume"
        const val QUALITY_KEY = "player.qualityCap"
        /** Ask after this many episodes in a row start by themselves, or after this long on a live channel, with no input. */
        const val STILL_WATCHING_EPISODES = 3
        /** …and at least this long with no input, so short sitcoms don't trigger it after an hour. */
        const val STILL_WATCHING_IDLE_MS = 2 * 60 * 60 * 1000L
        const val STILL_WATCHING_LIVE_MS = 3 * 60 * 60 * 1000L
        const val STILL_WATCHING_SECONDS = 60

        /** Instant Play: the server's playback answer, fetched while the item page is open, kept for 2 minutes. */
        private val prefetched = java.util.concurrent.ConcurrentHashMap<String, Pair<Long, kotlinx.coroutines.Deferred<com.huefin.desktop.core.PlaybackInfoResponse?>>>()
        private val prefetchScope = kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.SupervisorJob() + kotlinx.coroutines.Dispatchers.IO)
        private fun key(id: String) = "$id|${AppState.playbackBitrate}|${AppState.client?.baseUrl}"
        fun prefetch(item: BaseItem) {
            val c = AppState.client ?: return
            if (item.isLiveChannel || !(item.type == "Movie" || item.type == "Episode" || item.type == "Video")) return
            val k = key(item.id)
            if (prefetched[k]?.let { System.currentTimeMillis() - it.first < 60_000 } == true) return
            prefetched[k] = System.currentTimeMillis() to prefetchScope.async {
                runCatching { c.playbackInfo(item.id, AppState.playbackBitrate, profile(), item.userData?.playbackPositionTicks ?: 0) }.getOrNull()
            }
        }
        suspend fun takePrefetched(id: String): com.huefin.desktop.core.PlaybackInfoResponse? {
            val (at, d) = prefetched.remove(key(id)) ?: return null
            return if (System.currentTimeMillis() - at < 120_000) d.await() else null
        }

        fun profile(): JsonObject = buildJsonObject {
            put("Name", com.huefin.desktop.core.Platform.appName)
            put("MaxStreamingBitrate", AppState.playbackBitrate)
            put("MaxStaticBitrate", 400_000_000)
            // The Huefin Engine (mpv) plays every container and codec, so the server always sends the original file.
            putJsonArray("DirectPlayProfiles") {
                add(buildJsonObject { put("Type", "Video") })
                add(buildJsonObject { put("Type", "Audio") })
            }
            putJsonArray("TranscodingProfiles") {
                add(buildJsonObject { put("Container", "ts"); put("Type", "Video"); put("VideoCodec", "h264,hevc"); put("AudioCodec", "aac,ac3,eac3,mp3")
                    put("Protocol", "hls"); put("Context", "Streaming"); put("MaxAudioChannels", "6"); put("BreakOnNonKeyFrames", false) })
                add(buildJsonObject { put("Container", "mp3"); put("Type", "Audio"); put("AudioCodec", "mp3"); put("Protocol", "http"); put("Context", "Streaming") })
            }
            putJsonArray("SubtitleProfiles") {
                listOf("srt", "subrip", "ass", "ssa", "vtt", "webvtt", "pgssub", "dvdsub", "dvbsub", "mov_text", "ttml").forEach {
                    add(buildJsonObject { put("Format", it); put("Method", "Embed") })
                }
            }
            putJsonArray("CodecProfiles") {}
            putJsonArray("ContainerProfiles") {}
            putJsonObject("DirectPlayOptions") {}
        }
    }
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val client: JellyfinClient? = AppState.client
    private var mp: Mpv? = null
    private val hwnd = CompletableDeferred<Long>()
    /** The native window mpv draws into, from [com.huefin.desktop.ui.PlayerScreen]. */
    fun attachWindow(handle: Long) { hwnd.complete(handle) }
    private var pendingSubs = listOf<Triple<String, String, String>>()
    private var restarted = false
    /** How the picture is being drawn ("HDR10 → HDR (PQ) · hardware decode"). */
    var pictureInfo by mutableStateOf(""); private set

    var item by mutableStateOf(start); private set
    var playing by mutableStateOf(false); private set
    var loading by mutableStateOf(true); private set
    /** Sent to the person's own server only when playback goes wrong. */
    private val diary = com.huefin.desktop.core.PlaybackDiary("Huefin Engine (mpv)", start.name ?: "")
    private var errorState by mutableStateOf<String?>(null)
    var error: String?
        get() = errorState
        private set(v) { errorState = v; if (v != null) diary.failed(v) }
    var positionMs by mutableStateOf(0L); private set
    var lengthMs by mutableStateOf(0L); private set
    /** Starts where you left it last time (30% the very first time); 100 is the file's own level. */
    var volume by mutableStateOf(Prefs.int(VOLUME_KEY, 30).coerceIn(0, 200)); private set
    var muted by mutableStateOf(false); private set
    var audioTracks by mutableStateOf<List<TrackChoice>>(emptyList()); private set
    var subtitleTracks by mutableStateOf<List<TrackChoice>>(emptyList()); private set
    var audioTrack by mutableStateOf(-1); private set
    var subtitleTrack by mutableStateOf(-1); private set
    var segments by mutableStateOf<List<MediaSegment>>(emptyList()); private set
    var nextEpisode by mutableStateOf<BaseItem?>(null); private set
    /** The episode before this one (the player's ⏮ button). */
    var previousEpisode by mutableStateOf<BaseItem?>(null); private set
    var upNextIn by mutableStateOf<Int?>(null); private set
    var method by mutableStateOf(""); private set
    /** The file being played and how (Stream info). */
    var sourceInfo by mutableStateOf<List<Pair<String, String>>>(emptyList()); private set
    /** Every version of this title on the server (4K, 1080p, ...) and the one playing. */
    var versions by mutableStateOf<List<com.huefin.desktop.core.MediaSource>>(emptyList()); private set
    var versionId by mutableStateOf<String?>(null); private set
    private var chosenVersion: String? = startVersion
    /** Quality picked in the player (bits per second), kept for later videos until you change it; null = your setting in Settings. */
    var qualityCap by mutableStateOf(Prefs.int(QUALITY_KEY, 0).takeIf { it > 0 }); private set
    var speed by mutableStateOf(1.0); private set
    var chapters by mutableStateOf<List<com.huefin.desktop.core.ChapterMarker>>(emptyList()); private set
    var reportSent by mutableStateOf(false); private set

    val isLive get() = item.isLiveChannel
    val isPlaying get() = playing
    val positionTicks get() = positionMs * 10_000
    private var playSessionId: String? = null
    private var mediaSourceId: String? = null
    private var liveStreamId: String? = null
    private var reportedStart = false
    private var lastReport = 0L
    private var ticker: Job? = null
    private var upNextDismissed = false
    private val skipped = mutableSetOf<Double>()
    private var closed = false

    fun start() {
        active = this
        scope.launch {
            val wid = hwnd.await()
            val passthrough = Prefs.bool(Prefs.Keys.passthrough)
            val p = Mpv.create(buildMap {
                put("wid", wid.toString())
                put("vo", "gpu-next"); put("hwdec-codecs", "all")
                if (com.huefin.desktop.core.Platform.isWindows) { put("gpu-api", "d3d11"); put("hwdec", "d3d11va") }
                else {
                    // Linux: the picture goes into Huefin's window by its X11 id (Java runs on X11, or XWayland under
                    // Wayland), so mpv draws through X11 too; the graphics card decodes when it can (VA-API, NVDEC).
                    put("gpu-context", "x11egl,x11vk,x11"); put("hwdec", "auto-safe")
                }
                // HDR straight to the screen when Windows HDR is on; libplacebo tone-maps it otherwise.
                put("target-colorspace-hint", "yes"); put("tone-mapping", "auto"); put("hdr-compute-peak", "auto"); put("gamut-mapping-mode", "auto")
                put("keep-open", "no"); put("idle", "yes"); put("force-window", "yes")
                put("input-default-bindings", "no"); put("input-vo-keyboard", "no"); put("input-cursor", "no"); put("input-cursor-passthrough", "yes")
                put("cursor-autohide", "no"); put("osc", "no"); put("osd-level", "0"); put("terminal", "no"); put("msg-level", "all=warn")
                put("cache", "yes"); put("demuxer-max-bytes", "500MiB"); put("demuxer-max-back-bytes", "100MiB"); put("demuxer-readahead-secs", "60")
                put("demuxer-lavf-probesize", "2000000"); put("demuxer-lavf-analyzeduration", "1.5"); put("cache-pause-wait", "1")
                com.huefin.desktop.core.SubtitleStyle.mpvOptions().forEach { (k, v) -> put(k, v) }
                put("network-timeout", "30"); put("user-agent", com.huefin.desktop.core.Platform.appName); put("ytdl", "no")
                put("volume-max", "200"); put("volume", volume.toString()); put("audio-channels", "auto")
                if (passthrough) { put("audio-spdif", "ac3,eac3,dts,dts-hd,truehd"); put("audio-exclusive", "yes") }
                put("sub-ass-override", "no"); put("sub-scale-with-window", "yes"); put("sub-use-margins", "yes")
            }) ?: run { error = MpvApi.loadError ?: "Couldn't start the Huefin Engine."; loading = false; return@launch }
            p.onEvent = { id, reason, err -> scope.launch { onMpvEvent(id, reason, err) } }
            mp = p
            if (closed) { p.destroy(); return@launch }
            load(item, startTicks); SyncPlay.playerOpened(this@PlayerController)
        }
        ticker = scope.launch {
            while (isActive) {
                mp?.let { m ->
                    m.double("time-pos")?.let { positionMs = (it * 1000).toLong().coerceAtLeast(0) }
                    m.double("duration")?.takeIf { it > 0 }?.let { lengthMs = (it * 1000).toLong() }
                    val was = playing
                    playing = restarted && !m.flag("pause") && !m.flag("core-idle")
                    if (restarted) loading = m.flag("paused-for-cache") || m.flag("seeking") && !playing
                    if (was && !playing) report("Sessions/Playing/Progress", true)
                }
                report("Sessions/Playing/Progress")
                autoSkip(); upNext(); updateStillWatching()
                delay(250)
            }
        }
    }

    private fun onMpvEvent(id: Int, reason: Int, err: Int) {
        val p = mp ?: return
        when (id) {
            MpvApi.EVENT_FILE_LOADED -> {
                pendingSubs.forEach { (u, title, lang) -> p.command("sub-add", u, "auto", title, lang) }
                pendingSubs = emptyList()
            }
            MpvApi.EVENT_PLAYBACK_RESTART -> {
                restarted = true; loading = false; refreshTracks(); pictureInfo = describePicture(p)
            }
            MpvApi.EVENT_VIDEO_RECONFIG -> {
                pictureInfo = describePicture(p)
                // The picture's shape as shown (display size, so non-square pixels count): a windowed player wraps it.
                val dw = p.long("video-params/dw"); val dh = p.long("video-params/dh")
                if (dw != null && dh != null && dw > 0 && dh > 0 && !item.isAudio)
                    javax.swing.SwingUtilities.invokeLater { com.huefin.desktop.ui.WindowFrame.playerVideoShape(dw.toDouble() / dh) }
            }
            MpvApi.EVENT_END_FILE -> when (reason) {
                MpvApi.END_EOF -> onFinished()
                MpvApi.END_ERROR -> if (isLive) { diary.stalled(p.errorText(err)); scope.launch { reload() } } else { error = "This couldn't be played (${p.errorText(err)})."; loading = false }
            }
        }
    }

    private fun describePicture(m: Mpv): String {
        val src = when (m.string("video-params/gamma")) { "pq" -> "HDR10"; "hlg" -> "HLG"; null -> return ""; else -> "SDR" }
        val dst = when (m.string("video-target-params/gamma")) { "pq" -> "HDR"; "hlg" -> "HDR (HLG)"; else -> "SDR" }
        val hw = if ((m.string("hwdec-current") ?: "no") == "no") "software decode" else "hardware decode"
        return "$src → $dst${if (src != "SDR" && dst == "SDR") " (tone mapped)" else ""} · $hw"
    }


    private fun open(url: String, ticks: Long) {
        val p = mp ?: return
        restarted = false
        p.set("start", if (ticks > 0) "%.3f".format(java.util.Locale.US, ticks / 10_000_000.0) else "none")
        diary.note("open $url")
        p.command("loadfile", url, "replace")
        subtitleDelay = com.huefin.desktop.core.Prefs.string("huefin.subDelay.${item.id}")?.toDoubleOrNull() ?: 0.0
        p.set("sub-delay", "%.1f".format(java.util.Locale.US, subtitleDelay))
        audioDelay = com.huefin.desktop.core.Prefs.string("huefin.audioDelay.${item.id}")?.toDoubleOrNull() ?: 0.0
        p.set("audio-delay", "%.2f".format(java.util.Locale.US, audioDelay))
        nightMode = com.huefin.desktop.core.Prefs.string("huefin.nightMode") == "true"
        applyNightMode()
        p.set("pause", "no")
    }

    private suspend fun load(target: BaseItem, ticks: Long) {
        if (mp == null) return
        loading = true; error = null; reportedStart = false; upNextDismissed = false; upNextIn = null; skipped.clear(); tracksApplied = false
        pictureInfo = ""
        com.huefin.desktop.downloads.DownloadManager.localFile(target.id)?.let { f ->
            method = "Downloaded (offline)"; item = target; mediaSourceId = null; playSessionId = null; liveStreamId = null
            pendingSubs = emptyList()
            open(f.absolutePath, ticks)
            lengthMs = (target.runTimeTicks ?: 0) / 10_000
            client?.let { c -> runCatching { segments = c.mediaSegments(target.id); nextEpisode = if (target.type == "Episode") c.episodeAfter(target) else null
                previousEpisode = if (target.type == "Episode") c.episodeBefore(target) else null } }
            return
        }
        val c = client ?: run { error = "Not connected to your server."; return }
        if (target.id != item.id) chosenVersion = null
        val bitrate = qualityCap ?: AppState.playbackBitrate
        val info = try {
            (if (target.isLiveChannel || chosenVersion != null || qualityCap != null) null else takePrefetched(target.id))
                ?: c.playbackInfo(target.id, if (target.isLiveChannel) bitrate.coerceAtMost(40_000_000) else bitrate, profile(), ticks,
                    mediaSourceId = chosenVersion)
        } catch (e: Exception) { error = e.message ?: "Couldn't start playback."; loading = false; return }
        val src = info.mediaSources.firstOrNull { it.id == chosenVersion } ?: info.mediaSources.firstOrNull()
            ?: run { error = "Nothing playable in this item."; loading = false; return }
        if (!target.isLiveChannel) {
            // PlaybackInfo for one version lists only that one; keep the full list from the first answer.
            if (chosenVersion == null || versions.none { it.id == src.id }) versions = info.mediaSources
            versionId = src.id
        } else { versions = emptyList(); versionId = null }
        // Closed while the server was answering: don't leave the live stream it just opened running.
        if (closed || mp == null) { src.liveStreamId?.let { c.closeLiveStream(it) }; return }
        playSessionId = info.playSessionId; mediaSourceId = src.id; liveStreamId = src.liveStreamId
        val url = when {
            target.isLiveChannel -> { method = "Live stream"
                src.transcodingUrl?.let { c.absoluteURL(it, live = true) } ?: c.liveHLSURL(target.id, src.id, src.liveStreamId, info.playSessionId, 40_000_000, true) }
            src.supportsDirectPlay == true || src.transcodingUrl == null -> { method = "Original file (Huefin Engine)"; c.directPlayURL(target.id, src.id, src.container) }
            else -> { method = "Server converts (your quality limit)"; c.absoluteURL(src.transcodingUrl) }
        }
        sourceInfo = buildList {
            src.name?.let { add("Version" to it) }
            add("Playing" to method)
            src.container?.let { add("Container" to it.uppercase()) }
            src.bitrate?.let { add("File bitrate" to "%.1f Mbps".format(java.util.Locale.US, it / 1_000_000.0)) }
            add("Quality limit" to (qualityCap?.let { Quality.qualityLabel(it) } ?: "Your setting (%.0f Mbps)".format(java.util.Locale.US, AppState.playbackBitrate / 1_000_000.0)))
            src.videoStream?.let { v -> add("Video" to listOfNotNull(v.codec?.uppercase(), v.width?.let { w -> "${w}×${v.height ?: 0}" }, v.videoRangeType ?: v.videoRange).joinToString(" · ")) }
            src.size?.let { add("Size" to "%.1f GB".format(java.util.Locale.US, it / 1_073_741_824.0)) }
        }
        // Subtitle files kept next to the video on the server.
        pendingSubs = src.mediaStreams.orEmpty().filter { it.type == "Subtitle" && it.isExternal == true && it.index != null }.map { s ->
            val ext = when ((s.codec ?: "").lowercase()) { "ass", "ssa" -> "ass"; "vtt", "webvtt" -> "vtt"; else -> "srt" }
            Triple(c.url("Videos/${target.id}/${src.id}/Subtitles/${s.index}/0/Stream.$ext", mapOf("ApiKey" to c.accessToken)),
                s.displayTitle ?: s.title ?: s.language ?: "Subtitles", s.language ?: "")
        }
        open(url, if (target.isLiveChannel) 0 else ticks)
        item = target
        positionMs = ticks / 10_000; lengthMs = (target.runTimeTicks ?: 0) / 10_000
        segments = if (target.isLiveChannel) emptyList() else c.mediaSegments(target.id)
        chapters = if (target.isLiveChannel) emptyList() else runCatching { c.playbackExtras(target.id).chapters.orEmpty() }.getOrDefault(emptyList())
        nextEpisode = if (target.type == "Episode") c.episodeAfter(target) else null
        previousEpisode = if (target.type == "Episode") runCatching { c.episodeBefore(target) }.getOrNull() else null
    }

    private fun tracks(m: Mpv, type: String): List<Pair<TrackChoice, Boolean>> {
        val n = (m.long("track-list/count") ?: 0).toInt()
        return (0 until n).mapNotNull { i ->
            if (m.string("track-list/$i/type") != type) return@mapNotNull null
            val id = m.long("track-list/$i/id")?.toInt() ?: return@mapNotNull null
            val lang = m.string("track-list/$i/lang")?.let { l -> java.util.Locale.forLanguageTag(l).displayLanguage.ifBlank { l } }
            val ch = if (type == "audio") m.long("track-list/$i/demux-channel-count")?.takeIf { it > 0 }?.let {
                when (it.toInt()) { 1 -> "Mono"; 2 -> "Stereo"; 6 -> "5.1"; 8 -> "7.1"; else -> "${it}ch" } } else null
            val codec = m.string("track-list/$i/codec")?.uppercase()?.replace("PGSSUB", "PGS")?.replace("SUBRIP", "SRT")
            val forced = if (m.flag("track-list/$i/forced")) "Forced" else null
            val label = listOfNotNull(m.string("track-list/$i/title"), lang, codec, ch, forced).distinct().joinToString(" · ")
                .ifEmpty { if (type == "audio") "Track $id" else "Subtitles $id" }
            TrackChoice(id, label, m.string("track-list/$i/lang"), forced != null) to m.flag("track-list/$i/selected")
        }
    }

    private fun refreshTracks() {
        val p = mp ?: return
        val a = tracks(p, "audio"); val s = tracks(p, "sub")
        audioTracks = a.map { it.first }; subtitleTracks = s.map { it.first }
        audioTrack = a.firstOrNull { it.second }?.first?.id ?: -1
        subtitleTrack = s.firstOrNull { it.second }?.first?.id ?: -1
        if (!tracksApplied && audioTracks.isNotEmpty()) {
            tracksApplied = true
            val (au, sub) = com.huefin.desktop.core.TrackPrefs.choose(
                audioTracks.map { Track(it.id.toString(), it.label, it.id == audioTrack) },
                subtitleTracks.map { Track(it.id.toString(), it.label, it.id == subtitleTrack) }, rememberKey)
            au?.toIntOrNull()?.let { selectAudio(it) }
            selectSubtitle(sub?.toIntOrNull() ?: -1)
        }
    }
    private var tracksApplied = false

    /** A live channel dropped: close its stream on the server (and its conversion) before asking for a fresh one. */
    private suspend fun reload() {
        if (closed) return
        val c = client; val ps = playSessionId; val live = liveStreamId
        playSessionId = null; liveStreamId = null
        ps?.let { c?.stopEncoding(it) }; live?.let { c?.closeLiveStream(it) }
        delay(1500)
        if (!closed) load(item, 0)
    }

    private fun report(path: String, force: Boolean = false) {
        val c = client ?: return
        val now = System.currentTimeMillis()
        val first = !reportedStart && playing
        if (!first && !force && (now - lastReport < 10_000 || !reportedStart)) return
        lastReport = now
        if (first) { reportedStart = true; diary.playing() }
        val body = buildJsonObject {
            put("ItemId", item.id); mediaSourceId?.let { put("MediaSourceId", it) }; playSessionId?.let { put("PlaySessionId", it) }
            liveStreamId?.let { put("LiveStreamId", it) }
            put("PositionTicks", positionMs * 10_000); put("IsPaused", !playing); put("CanSeek", !isLive)
            put("PlayMethod", if (method.startsWith("Server")) "Transcode" else "DirectPlay")
            put("IsMuted", muted); put("VolumeLevel", volume)
        }
        AppState.scope.launch { c.reportPlayback(if (first) "Sessions/Playing" else path, body) }
    }

    // MARK: Skipping

    val activeSkip: MediaSegment? get() {
        val t = positionMs / 1000.0
        return segments.firstOrNull { it.type in setOf("Intro", "Recap", "Preview", "Commercial") && t >= it.start && t < it.end - 1 }
    }
    val skipLabel get() = when (activeSkip?.type) { "Recap" -> "Skip Recap"; "Preview" -> "Skip Preview"; "Commercial" -> "Skip Ad"; else -> "Skip Intro" }
    fun skipSegment() { activeSkip?.let { skipped += it.start; seekTo((it.end * 1000).toLong()) } }
    private fun autoSkip() {
        val s = activeSkip ?: return
        if (Prefs.autoSkipIntro && playing && s.start !in skipped && !SyncPlay.controls(this)) skipSegment()
    }

    private fun upNext() {
        val next = nextEpisode ?: return
        if (upNextDismissed || sleepAtEnd || lengthMs <= 0 || !playing) return
        val outroAt = segments.firstOrNull { it.type == "Outro" }?.start?.takeIf { it > 0 }?.times(1000)?.toLong()
        // No credits marker from the server: show Up Next for the last 15 seconds and move on only at the real end.
        val creditsAt = outroAt ?: (lengthMs - 15_000)
        if (positionMs < creditsAt) { upNextIn = null; return }
        if (Prefs.autoSkipCredits && outroAt != null) { autoNext(); return }
        val left = if (outroAt != null) 10 - ((positionMs - creditsAt) / 1000).toInt()
                   else ((lengthMs - positionMs + 999) / 1000).toInt()
        if (left <= 0) autoNext() else upNextIn = left
    }
    /** Up Next moving on by itself (countdown, credits skip, end of the episode). */
    private fun autoNext() {
        if (nextEpisode == null || closed || switching) return
        autoplayedInARow++
        if (autoplayedInARow >= STILL_WATCHING_EPISODES && System.currentTimeMillis() - lastInputAt >= STILL_WATCHING_IDLE_MS) askWhenReady = true
        playNext()
    }
    fun dismissUpNext() { upNextDismissed = true; upNextIn = null }
    fun playNext() {
        val next = nextEpisode ?: return
        if (switching) return   // already on its way (Up Next and the end of the file can both ask)
        switching = true
        upNextIn = null; upNextDismissed = true
        report("Sessions/Playing/Stopped", true)
        scope.launch { try { load(next, next.resumeTicks.takeIf { (next.progress ?: 0.0) < 0.9 } ?: 0) } finally { switching = false } }
    }
    /** ⏮: back to the start of this episode if it's been playing a while, otherwise the episode before. */
    fun playPrevious() {
        if (positionMs > 15_000 || previousEpisode == null) { seekTo(0); return }
        val prev = previousEpisode ?: return
        if (switching) return
        switching = true
        upNextIn = null
        report("Sessions/Playing/Stopped", true)
        scope.launch { try { load(prev, 0) } finally { switching = false } }
    }
    private var switching = false
    private fun onFinished() {
        if (switching) return
        report("Sessions/Playing/Stopped", true)
        if (isLive) { scope.launch { reload() }; return }
        if (sleepAtEnd) { sleepAtEnd = false; close(); return }   // sleep timer: stop at the end of this one
        if (nextEpisode != null && !upNextDismissed) autoNext() else if (nextEpisode != null) playNext() else close()
    }

    // MARK: Sleep timer

    /** When the sleep timer goes off (epoch ms), or null. */
    var sleepAt by mutableStateOf<Long?>(null); private set
    /** Stop at the end of this episode or film instead of moving on. */
    var sleepAtEnd by mutableStateOf(false); private set
    private var sleepJob: Job? = null

    fun setSleepTimer(minutes: Int?) {
        sleepJob?.cancel(); sleepAtEnd = false
        if (minutes == null || minutes <= 0) { sleepAt = null; return }
        sleepAt = System.currentTimeMillis() + minutes * 60_000L
        sleepJob = scope.launch {
            delay(minutes * 60_000L)
            sleepAt = null
            // A live channel is closed (stream and server tuner released); anything else pauses where it is.
            if (isLive) close() else { mp?.set("pause", "yes"); playing = false; report("Sessions/Playing/Progress", true) }
        }
    }
    fun setSleepAtEnd() { sleepJob?.cancel(); sleepAt = null; sleepAtEnd = true; upNextIn = null }

    // MARK: Are you still watching?

    /** Episodes started by Up Next on its own since the last key press or mouse use. */
    private var autoplayedInARow = 0
    private var lastInputAt = System.currentTimeMillis()
    /** Last key press meant for the player; the on-screen controls come back and their 5 s hide timer restarts. */
    var lastKeyAt by mutableStateOf(0L); private set
    fun keyPressed() { lastKeyAt = System.currentTimeMillis() }
    private var askWhenReady = false
    private var stillWatchingJob: Job? = null
    /** Seconds left to answer "Are you still watching?" (null when not asking). */
    var stillWatchingIn by mutableStateOf<Int?>(null); private set

    /** Any key, mouse or remote-control input while the player is open. */
    fun userActivity() {
        if (stillWatchingIn != null) return   // answered with the buttons
        autoplayedInARow = 0; askWhenReady = false
        lastInputAt = System.currentTimeMillis()
    }

    private fun updateStillWatching() {
        if (stillWatchingIn != null || loading || !restarted || error != null || closed) return
        if (askWhenReady || (isLive && System.currentTimeMillis() - lastInputAt >= STILL_WATCHING_LIVE_MS)) { askWhenReady = false; askStillWatching() }
    }

    private fun askStillWatching() {
        // A video waits for the answer; a live channel keeps playing so it doesn't fall behind.
        if (!isLive) { mp?.set("pause", "yes"); playing = false }
        stillWatchingIn = STILL_WATCHING_SECONDS
        stillWatchingJob = scope.launch {
            for (left in STILL_WATCHING_SECONDS downTo 1) { stillWatchingIn = left; delay(1000) }
            stillWatchingIn = null
            close()
        }
    }

    fun keepWatching() {
        stillWatchingJob?.cancel(); stillWatchingIn = null
        autoplayedInARow = 0; lastInputAt = System.currentTimeMillis()
        if (!isLive) mp?.set("pause", "no")
    }

    fun stopWatching() {
        stillWatchingJob?.cancel(); stillWatchingIn = null
        close()
    }

    // MARK: Controls

    fun togglePlay() {
        if (SyncPlay.controls(this)) { scope.launch { SyncPlay.request(if (playing) SyncPlay.Req.Pause else SyncPlay.Req.Unpause) }; return }
        mp?.set("pause", if (playing) "yes" else "no"); playing = !playing
    }
    private fun seekMpv(ms: Long) { mp?.command("seek", "%.3f".format(java.util.Locale.US, ms / 1000.0), "absolute") }
    fun seekTo(ms: Long) {
        if (isLive) return
        val t = ms.coerceIn(0, (lengthMs - 1000).coerceAtLeast(0))
        if (SyncPlay.controls(this)) { scope.launch { SyncPlay.request(SyncPlay.Req.Seek(t * 10_000)) }; return }
        positionMs = t; seekMpv(t)
    }

    // Watch Together hooks (the group's server tells every player what to do).
    fun syncPlay() { groupPaused = false; mp?.set("pause", "no") }
    fun syncPause() { groupPaused = true; diary.heldByGroup(); mp?.set("pause", "yes") }
    /** Watch Together is holding this player paused until someone in the group presses Play. */
    var groupPaused by mutableStateOf(false); private set
    fun syncSeek(ticks: Long) { positionMs = ticks / 10_000; seekMpv(ticks / 10_000) }
    fun disableAutoNext() = dismissUpNext()
    suspend fun waitUntilReady() { repeat(225) { if (!loading || closed) return; delay(200) } }
    suspend fun switchItem(next: BaseItem, startTicks: Long) { if (!closed) { report("Sessions/Playing/Stopped", true); load(next, startTicks) } }
    fun seekBy(sec: Int) = seekTo(positionMs + sec * 1000L)
    fun changeSpeed(s: Double) { speed = s; mp?.set("speed", "%.2f".format(java.util.Locale.US, s)) }
    /** Plays another version of this title (4K, 1080p, ...) from where it is now. */
    fun chooseVersion(id: String) { if (id != versionId) { chosenVersion = id; restartHere() } }
    /** A quality limit for this video only (null: back to your setting); the server converts when the file is above it. */
    fun chooseQuality(bitsPerSecond: Int?) {
        Prefs.set(QUALITY_KEY, bitsPerSecond ?: 0)
        if (bitsPerSecond != qualityCap) { qualityCap = bitsPerSecond; restartHere() }
    }
    private fun restartHere() {
        if (closed || item.isLiveChannel) return
        val at = positionMs * 10_000
        val ps = playSessionId
        scope.launch {
            ps?.let { runCatching { client?.stopEncoding(it) } }
            load(item, at)
            mp?.set("speed", "%.2f".format(java.util.Locale.US, speed))
        }
    }
    /** Sends what happened during this playback to the server's logs (Dashboard → Logs), for when something looks wrong. */
    fun sendReport() { if (!reportSent) { diary.sendNow(client, "sent by the viewer"); reportSent = true } }
    /** Quality limits offered in the player. */
    object Quality {
        val limits = listOf(120_000_000, 80_000_000, 40_000_000, 20_000_000, 10_000_000, 6_000_000, 3_000_000)
        fun qualityLabel(b: Int) = when {
            b >= 1_000_000_000 -> "Original"
            b >= 40_000_000 -> "4K · ${b / 1_000_000} Mbps"
            b >= 10_000_000 -> "1080p · ${b / 1_000_000} Mbps"
            b >= 6_000_000 -> "720p · ${b / 1_000_000} Mbps"
            else -> "480p · ${b / 1_000_000} Mbps"
        }
    }
    fun changeVolume(v: Int) { volume = v.coerceIn(0, 200); mp?.set("volume", volume.toString()); Prefs.set(VOLUME_KEY, volume) }
    fun toggleMute() { muted = !muted; mp?.set("mute", if (muted) "yes" else "no") }
    fun selectAudio(id: Int) { mp?.set("aid", id.toString()); audioTrack = id }
    fun selectSubtitle(id: Int) { mp?.set("sid", if (id < 0) "no" else id.toString()); subtitleTrack = id }

    /**
     * You picked a track in the player's menu: remembered for this show (every episode) or this movie, so it starts
     * the same way next time. Your general defaults in Settings don't change, so one foreign film or anime doesn't
     * switch the language for everything else.
     */
    private val rememberKey get() = item.seriesId ?: item.id
    fun userPickedAudio(t: TrackChoice) {
        selectAudio(t.id)
        com.huefin.desktop.core.TrackPrefs.rememberAudio(rememberKey, t.label)
    }
    fun userPickedSubtitle(t: TrackChoice?) {
        selectSubtitle(t?.id ?: -1)
        com.huefin.desktop.core.TrackPrefs.rememberSubtitle(rememberKey, t?.label)
    }

    /** Audio sync (seconds; positive = sound later), remembered per title. */
    var audioDelay by mutableStateOf(0.0); private set
    fun changeAudioDelay(seconds: Double) {
        val v = Math.round(seconds * 20) / 20.0
        audioDelay = v
        mp?.set("audio-delay", "%.2f".format(java.util.Locale.US, v))
        com.huefin.desktop.core.Prefs.set("huefin.audioDelay.${item.id}", v.toString())
    }
    /** Night mode: stereo mix, quiet speech lifted, loud moments tamed (remembered until turned off). */
    var nightMode by mutableStateOf(false); private set
    fun toggleNightMode() {
        nightMode = !nightMode
        com.huefin.desktop.core.Prefs.set("huefin.nightMode", nightMode.toString())
        applyNightMode()
    }
    private fun applyNightMode() {
        mp?.set("audio-channels", if (nightMode) "stereo" else "auto")
        mp?.set("af", if (nightMode) "lavfi=[acompressor=threshold=-26dB:ratio=3:attack=10:release=250:makeup=8],lavfi=[alimiter=limit=0.89]" else "")
    }

    /** Subtitle timing (seconds; positive = later), remembered per title. */
    var subtitleDelay by mutableStateOf(0.0); private set
    fun changeSubtitleDelay(seconds: Double) {
        val v = Math.round(seconds * 10) / 10.0
        subtitleDelay = v
        mp?.set("sub-delay", "%.1f".format(java.util.Locale.US, v))
        com.huefin.desktop.core.Prefs.set("huefin.subDelay.${item.id}", v.toString())
    }

    fun close() {
        if (closed) return
        closed = true
        diary.end(client)
        if (active === this) active = null
        // Closing the player leaves Watch Together, so the next video isn't held waiting for a paused group.
        if (SyncPlay.controls(this)) AppState.scope.launch { SyncPlay.leave() }
        SyncPlay.unbind(this)
        report("Sessions/Playing/Stopped", true)
        ticker?.cancel(); stillWatchingJob?.cancel(); sleepJob?.cancel()
        val p = mp; mp = null
        val c = client; val ps = playSessionId; val live = liveStreamId
        if (!hwnd.isCompleted) hwnd.cancel()
        p?.destroy()
        AppState.scope.launch { ps?.let { c?.stopEncoding(it) }; live?.let { c?.closeLiveStream(it) } }
        scope.cancel()
        onClose()
    }
}
