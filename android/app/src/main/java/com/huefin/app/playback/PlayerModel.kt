package com.huefin.app.playback

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.huefin.app.core.AppState
import com.huefin.app.core.BaseItem
import com.huefin.app.core.ChapterMarker
import com.huefin.app.core.JellyfinClient
import com.huefin.app.core.MediaSegment
import com.huefin.app.core.Prefs
import com.huefin.app.core.TrickplayInfo
import com.huefin.app.downloads.DownloadManager
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.Request

/** Everything about one viewing: what's playing, the server session, skipping, up next, sleep timer. */
/**
 * [sessionBitrate]: a quality picked from the player's Quality menu, for this player session only (the next episodes
 * keep it; Settings don't change). Null = the normal quality from Settings.
 */
class PlayerModel(var request: PlaybackRequest, val backend: Backend, val sessionBitrate: Int? = null) {
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val client: JellyfinClient? = AppState.client

    var item by mutableStateOf(request.item); private set
    var isPlaying by mutableStateOf(false); private set
    var loading by mutableStateOf(true); private set
    private var lastTickPos = -1L
    var buffering by mutableStateOf(false); private set
    var position by mutableStateOf(0.0); private set     // seconds
    var duration by mutableStateOf(0.0); private set
    /** Sent to the person's own server only when playback goes wrong. */
    private val diary = com.huefin.app.core.PlaybackDiary(if (backend is MpvBackend) "Huefin Engine (mpv)" else "Android player", request.item.name ?: "")
    private var errorState by mutableStateOf<String?>(null)
    var error: String?
        get() = errorState
        private set(v) { errorState = v; if (v != null) diary.failed(v) }
    var speed by mutableFloatStateOf(1f); private set
    var sleepAt by mutableStateOf<Long?>(null); private set
    var sleepAtEnd by mutableStateOf(false); private set
    var segments by mutableStateOf<List<MediaSegment>>(emptyList()); private set
    var chapters by mutableStateOf<List<ChapterMarker>>(emptyList()); private set
    var nextEpisode by mutableStateOf<BaseItem?>(null); private set
    var previousEpisode by mutableStateOf<BaseItem?>(null); private set
    /** The current season's episodes, for the Episodes list in the player. */
    var seasonEpisodes by mutableStateOf<List<BaseItem>>(emptyList()); private set
    /** Every season of the show, so the Episodes list can switch to any of them without leaving the player. */
    var seasons by mutableStateOf<List<BaseItem>>(emptyList()); private set
    private var seasonsOf: String? = null
    /** Episodes of seasons already opened in the list (by season id), so flicking between seasons is instant. */
    private val seasonCache = HashMap<String, List<BaseItem>>()
    /** Full details of what's playing (story and cast) for the paused screen. */
    var details by mutableStateOf<BaseItem?>(null); private set
    var upNextCountdown by mutableStateOf<Int?>(null); private set
    var autoSkipIn by mutableStateOf<Int?>(null); private set
    var playMethod by mutableStateOf("—"); private set
    var liveStatus by mutableStateOf<String?>(null); private set
    var fill by mutableStateOf(false)
    var volumeBoost by mutableStateOf(100)
    /** Subtitle text the screen draws itself (Huefin Engine in HDR passthrough). */
    var overlaySubtitle by mutableStateOf<String?>(null); private set

    val isLive get() = item.isLiveChannel
    /** The streaming limit in effect: the Quality menu's pick, or the one from Settings. */
    val maxBitrate get() = sessionBitrate ?: AppState.playbackBitrate

    /** "Send a playback report" from the player menu: everything about this playback, sent to your server now. */
    var reportSent by mutableStateOf(false); private set
    fun sendReport() {
        reportSent = true
        val at = runCatching { backend.positionMs / 1000 }.getOrDefault(0L)
        val diag = runCatching { backend.diagnostics() }.getOrDefault("")
        diary.sendNow(client, "report requested at $at s · $playMethod · quality ${maxBitrate / 1_000_000} Mbps" +
            (if (diag.isNotEmpty()) " · $diag" else ""))
    }
    val isOffline get() = request.localPath != null

    private var mediaSourceId: String? = null
    private var playSessionId: String? = null
    private var liveStreamId: String? = null
    private var reportedMethod = "DirectPlay"
    private var trickplay: TrickplayInfo? = null
    private var stopped = false
    private var upNextDismissed = false
    private var upNextShownAt: Long? = null
    private var autoSkipSeg: Double? = null
    private var autoSkipSince = 0L
    private val autoSkipDeclined = mutableSetOf<Double>()
    private var sleepJob: Job? = null
    private var tickJob: Job? = null
    private var lastReport = 0L
    private var reconnects = mutableListOf<Long>()
    var onClose: () -> Unit = {}
    /** Set by the player screen: restart with another quality (null = the one from Settings). */
    var onQuality: (Int?) -> Unit = {}

    init {
        backend.onEnded = { com.huefin.app.core.CrashReport.step("Video ended"); scope.launch { ended() } }
        backend.onError = { msg -> com.huefin.app.core.CrashReport.step("Playback error: $msg"); scope.launch { if (isLive) { diary.stalled(msg); reconnectLive() } else { error = msg; loading = false } } }
        backend.onReady = {
            com.huefin.app.core.CrashReport.step("Video playing"); diary.playing(); scope.launch { loading = false }
            // A few seconds in, once the picture has settled: how it's being drawn (for problem reports).
            scope.launch { kotlinx.coroutines.delay(5000); if (!stopped) backend.diagnostics().takeIf { it.isNotEmpty() }?.let(diary::note) }
        }
    }

    fun start() {
        active = this
        scope.launch { load(request.startTicks); loadExtras() }
        tickJob = scope.launch { while (isActive) { tick(); delay(500) } }
    }

    // MARK: Loading

    private suspend fun load(startTicks: Long) {
        loading = true; error = null
        val startMs = startTicks / 10_000
        request.localPath?.let { path ->
            playMethod = "Offline (downloaded)"
            item.mediaSources?.firstOrNull()?.videoStream?.let { v -> backend.setVideoHint(v.videoRangeType ?: v.videoRange, v.codec, v.width, v.height) }
            backend.prepare(java.io.File(path).toURI().toString(), startMs, emptyList(), path.endsWith(".m3u8"))
            return
        }
        val c = client ?: run { error = "Not connected to your server."; return }
        val max = maxBitrate
        val first = try {
            // The engine plays the original file, so the item page's answer is all it needs (Instant Play).
            (if (backend is MpvBackend) EngineDecider.recentInfo(item.id, request.mediaSourceId, max) else null)
                ?: c.playbackInfo(item.id, max, EngineDecider.profile(max), startTicks, mediaSourceId = request.mediaSourceId,
                    enableDirectPlay = true, subtitleStreamIndex = if (backend is MpvBackend) null else -1)
        } catch (e: Exception) { error = e.message ?: "Couldn't start playback."; loading = false; return }
        val firstSrc = first.mediaSources.firstOrNull { it.id == request.mediaSourceId } ?: first.mediaSources.firstOrNull()
            ?: run { error = "Nothing playable in this item."; loading = false; return }
        // A converted stream has only the one sound track the server picks (the file's default, often a dub), so ask
        // for the viewer's language instead.
        var retry: com.huefin.app.core.PlaybackInfoResponse? = null
        if (!isLive && backend !is MpvBackend && firstSrc.supportsDirectPlay != true && firstSrc.transcodingUrl != null) {
            val pick = com.huefin.app.core.TrackPrefs.preferredServerAudio(firstSrc.audioStreams, item.seriesId ?: item.id)
            if (pick != null && pick != firstSrc.defaultAudioStreamIndex) {
                diary.note("asking the server for sound track $pick instead of ${firstSrc.defaultAudioStreamIndex}")
                retry = try {
                    c.playbackInfo(item.id, max, EngineDecider.profile(max), startTicks, audioStreamIndex = pick,
                        mediaSourceId = firstSrc.id, enableDirectPlay = true, subtitleStreamIndex = -1)
                } catch (e: Exception) { null }
            }
        }
        val retrySrc = retry?.mediaSources?.firstOrNull { it.id == firstSrc.id && it.transcodingUrl != null }
        val info = if (retrySrc != null) retry!! else first
        val src = retrySrc ?: firstSrc
        // Closed while the server was answering: don't leave the live stream it just opened running.
        if (stopped) { src.liveStreamId?.let { c.closeLiveStream(it) }; return }
        mediaSourceId = src.id; playSessionId = info.playSessionId; liveStreamId = src.liveStreamId
        src.videoStream?.let { v -> backend.setVideoHint(v.videoRangeType ?: v.videoRange, v.codec, v.width, v.height) }
        contentFrameRate = src.videoStream?.realFrameRate ?: 0f
        val subs = mutableListOf<SubtitleSource>()
        val url: String
        var hls = false
        when {
            isLive -> {
                url = src.transcodingUrl?.let { c.absoluteURL(it, live = true) }
                    ?: c.liveHLSURL(item.id, src.id, src.liveStreamId, info.playSessionId, max, com.huefin.app.core.DeviceProfile.capabilities(com.huefin.app.HuefinApp.instance).hevc)
                hls = true; reportedMethod = "Transcode"; playMethod = "Live stream (HLS)"
            }
            backend is MpvBackend || src.supportsDirectPlay == true -> {
                url = c.directPlayURL(item.id, src.id, src.container)
                reportedMethod = "DirectPlay"
                playMethod = if (backend is MpvBackend) "Huefin Engine (original file)" else "Direct Play (original file)"
                src.subtitleStreams.filter { it.isExternal == true }.forEach { s -> subtitleFor(c, src.id, s)?.let(subs::add) }
            }
            src.transcodingUrl != null -> {
                url = c.absoluteURL(src.transcodingUrl)
                hls = true
                reportedMethod = if (src.supportsDirectStream == true) "DirectStream" else "Transcode"
                playMethod = if (src.supportsDirectStream == true) "Direct Stream (remux, full quality)" else "Transcode (server converts)"
                // Only subtitle files are added up front. Subtitles inside the video are fetched when they're actually
                // turned on: the server has to read the whole file to pull one out (minutes for a 4K remux), and the
                // player waited for every one of them before starting (endless buffering).
                src.subtitleStreams.forEach { s ->
                    subtitleFor(c, src.id, s)?.let { if (s.isExternal == true) subs.add(it) else lazySubs.add(it) }
                }
            }
            else -> { error = "The server can't stream this item."; loading = false; return }
        }
        com.huefin.app.core.CrashReport.step("Starting: $playMethod · ${src.container} · ${src.videoStream?.codec} ${src.videoStream?.videoRangeType} · audio ${src.audioStreams.joinToString { it.codec ?: "?" }}")
        diary.note("$playMethod · ${src.container} · ${src.videoStream?.codec} ${src.videoStream?.videoRangeType} · audio ${src.audioStreams.joinToString { it.codec ?: "?" }} · $url")
        streamURL = url; streamIsHls = hls; readySubs.clear(); readySubs.addAll(subs)
        backend.prepare(url, if (isLive) 0 else startMs, subs, hls)
        restoreSubtitleDelay()
        report("Sessions/Playing")
    }

    private fun subtitleFor(c: JellyfinClient, sourceId: String, s: com.huefin.app.core.MediaStream): SubtitleSource? {
        val idx = s.index ?: return null
        val codec = (s.codec ?: "").lowercase()
        if (codec in setOf("pgssub", "dvdsub", "dvbsub", "pgs")) return null   // picture subtitles can't be sent as text
        val (ext, mime) = when (codec) { "ass", "ssa" -> "ass" to "text/x-ssa"; "srt", "subrip" -> "srt" to "application/x-subrip"; else -> "vtt" to "text/vtt" }
        val label = listOfNotNull(s.displayTitle ?: s.title, if (s.isForced == true) "Forced" else null).joinToString(" · ").ifEmpty { s.language ?: "Subtitles" }
        return SubtitleSource(c.url("Videos/${item.id}/$sourceId/Subtitles/$idx/0/Stream.$ext", mapOf("ApiKey" to c.accessToken)), mime, s.language, label)
    }

    private suspend fun loadExtras() {
        val c = client ?: return
        if (isLive) return
        segments = c.mediaSegments(item.id)
        val extras = c.playbackExtras(item.id)
        chapters = extras.chapters ?: emptyList()
        trickplay = extras.trickplay?.values?.firstOrNull()?.values?.maxByOrNull { it.width ?: 0 }
        nextEpisode = when (item.type) {
            "Episode" -> c.episodeAfter(item)
            "Movie" -> c.additionalParts(item.id).firstOrNull()
            else -> null
        }
        val playing = item
        details = runCatching { c.item(playing.id) }.getOrNull()
        if (playing.type == "Episode") {
            previousEpisode = c.episodeBefore(playing)
            val sid = playing.seriesId; val season = playing.seasonId
            if (sid != null && season != null) {
                seasonEpisodes = runCatching { c.episodes(sid, season) }.getOrDefault(emptyList())
                if (seasonEpisodes.isNotEmpty()) seasonCache[season] = seasonEpisodes
            }
            // The show's seasons only change with the show, so they're fetched once per series.
            if (sid != null && sid != seasonsOf) {
                val list = runCatching { c.seasons(sid) }.getOrNull()
                if (list != null && item.seriesId == sid) { seasons = list; seasonsOf = sid }
            }
        }
    }

    /** One season's episodes for the in-player list: from the cache, or the server the first time. */
    suspend fun episodesOf(seasonId: String): List<BaseItem> {
        if (seasonId == item.seasonId && seasonEpisodes.isNotEmpty()) return seasonEpisodes
        seasonCache[seasonId]?.let { return it }
        val c = client ?: return emptyList()
        val sid = item.seriesId ?: return emptyList()
        return runCatching { c.episodes(sid, seasonId) }.getOrDefault(emptyList()).also { if (it.isNotEmpty()) seasonCache[seasonId] = it }
    }

    suspend fun playPrevious() {
        val prev = previousEpisode ?: run { seek(0.0); return }
        if (advancing) return
        advancing = true
        try { switchItem(prev, 0) } finally { advancing = false }
    }

    /** Play an episode picked from the season list (from where it was left, unless it was finished). */
    suspend fun playEpisode(ep: BaseItem) {
        if (ep.id == item.id || advancing) return
        val ticks = ep.userData?.takeIf { it.played != true }?.playbackPositionTicks ?: 0L
        advancing = true
        try { switchItem(ep, ticks) } finally { advancing = false }
    }

    // MARK: Clock

    private suspend fun tick() {
        if (stopped) return
        position = backend.positionMs / 1000.0
        val d = backend.durationMs / 1000.0
        duration = if (d > 0) d else (item.runTimeTicks ?: 0) / 10_000_000.0
        isPlaying = backend.isPlaying
        overlaySubtitle = backend.overlaySubtitle
        if (backend is MpvBackend && playMethod.startsWith("Huefin Engine")) playMethod = "Huefin Engine · ${backend.detail}"
        // Some streams keep reporting "buffering" while they play; if the clock is moving, it's playing.
        val pos = backend.positionMs
        val moving = backend.isPlaying && pos > lastTickPos + 50
        lastTickPos = pos
        if (moving && loading) loading = false
        buffering = backend.isBuffering && !moving
        if (isLive) liveStatus = if (buffering && !loading) "Buffering…" else null
        val now = System.currentTimeMillis()
        if (now - lastReport > 10_000 && !loading) { lastReport = now; report("Sessions/Playing/Progress") }
        updateAutoSkip(); updateUpNext()
        updateStillWatching(now)
        applyTrackPrefs()
        applyWantedSubtitle()
    }

    private var tracksApplied = false
    /** Picks audio and subtitles from Settings → Audio & Subtitles once the tracks are known. */
    private fun applyTrackPrefs() {
        if (tracksApplied || loading) return
        val audio = backend.audioTracks()
        if (audio.isEmpty()) return
        tracksApplied = true
        val (a, sub) = com.huefin.app.core.TrackPrefs.choose(audio, subtitleTracks(), item.seriesId ?: item.id)
        a?.let { if (!audio.first { t -> t.id == it }.selected) backend.selectAudio(it) }
        selectSubtitle(sub)
    }

    // MARK: Subtitles fetched when turned on

    private val lazySubs = mutableListOf<SubtitleSource>()
    private val readySubs = mutableListOf<SubtitleSource>()
    private var streamURL: String? = null
    private var streamIsHls = false
    private var wantLabel: String? = null
    /** "Getting subtitles…" while the server pulls one out of the file. */
    var subtitleNote by mutableStateOf<String?>(null); private set

    /** The player's subtitles, plus the ones still inside the video (fetched when picked). */
    fun subtitleTracks(): List<Track> {
        val loaded = backend.subtitleTracks()
        return loaded + lazySubs.mapIndexedNotNull { i, s -> if (loaded.any { it.label == s.label }) null else Track("lazy:$i", s.label, false, s.language) }
    }

    fun selectSubtitle(id: String?) {
        if (id == null || !id.startsWith("lazy:")) { backend.selectSubtitle(id); return }
        val sub = lazySubs.getOrNull(id.removePrefix("lazy:").toIntOrNull() ?: return) ?: return
        val url = streamURL ?: return
        subtitleNote = "Getting subtitles…"
        scope.launch {
            val file = withContext(Dispatchers.IO) {
                runCatching {
                    val ext = sub.url.substringAfterLast('.').substringBefore('?')
                    val f = java.io.File(com.huefin.app.HuefinApp.instance.cacheDir, "sub-${item.id}-${sub.label.hashCode()}.$ext")
                    if (!f.exists() || f.length() == 0L) com.huefin.app.core.JellyfinClient.http.newCall(okhttp3.Request.Builder().url(sub.url).build()).execute().use { r ->
                        if (!r.isSuccessful) error("HTTP ${r.code}")
                        f.outputStream().use { out -> r.body?.byteStream()?.copyTo(out) }
                    }
                    f
                }.getOrNull()
            }
            if (stopped) return@launch
            if (file == null) { subtitleNote = "Couldn't get those subtitles"; delay(3000); subtitleNote = null; return@launch }
            subtitleNote = null
            // Picks up the subtitle file with the video, from where you are (a second of buffering, once).
            lazySubs.remove(sub)
            readySubs.add(sub.copy(url = file.toURI().toString()))
            wantLabel = sub.label
            backend.prepare(url, backend.positionMs, readySubs.toList(), streamIsHls)
        }
    }

    /** After the player reloads with a fetched subtitle, switch it on. */
    private fun applyWantedSubtitle() {
        val label = wantLabel ?: return
        backend.subtitleTracks().firstOrNull { it.label == label }?.let { backend.selectSubtitle(it.id); wantLabel = null }
    }

    val activeSkip: MediaSegment?
        get() = segments.firstOrNull { it.type in setOf("Intro", "Recap", "Preview", "Commercial") && position >= it.start && position < it.end - 1 }
    val skipLabel get() = when (activeSkip?.type) { "Recap" -> "Skip Recap"; "Preview" -> "Skip Preview"; "Commercial" -> "Skip Ad"; else -> "Skip Intro" }
    private val outroStart: Double? get() = segments.firstOrNull { it.type == "Outro" }?.start?.takeIf { it > 0 }
    // No credits marker from the server: show Up Next for the last 15 seconds, but only move on at the real end.
    private val creditsStart: Double?
        get() = outroStart ?: if (duration > 120) duration - 15 else null

    fun skipSegment() { activeSkip?.let { autoSkipIn = null; seek(it.end) } }
    fun cancelAutoSkip() { activeSkip?.let { autoSkipDeclined += it.start }; autoSkipIn = null }

    private fun updateAutoSkip() {
        val seg = activeSkip
        if (seg == null || !isPlaying || SyncPlay.controls(this)) { if (seg == null) { autoSkipIn = null; autoSkipSeg = null }; return }
        val wanted = if (seg.type == "Recap") Prefs.autoSkipRecap else Prefs.autoSkipIntro
        if (!wanted || seg.start in autoSkipDeclined) { autoSkipIn = null; return }
        if (autoSkipSeg != seg.start) { autoSkipSeg = seg.start; autoSkipSince = System.currentTimeMillis() }
        val left = Prefs.autoSkipDelay - ((System.currentTimeMillis() - autoSkipSince) / 1000).toInt()
        if (left <= 0) { autoSkipDeclined += seg.start; skipSegment() } else autoSkipIn = left
    }

    private fun updateUpNext() {
        val start = creditsStart
        if (nextEpisode == null || upNextDismissed || sleepAtEnd || start == null || position < start || loading) {
            if (upNextCountdown != null && position < (start ?: Double.MAX_VALUE)) { upNextCountdown = null; upNextShownAt = null }
            return
        }
        if (Prefs.autoSkipCredits && isPlaying && outroStart != null) { scope.launch { autoNext() }; return }
        if (upNextShownAt == null) upNextShownAt = System.currentTimeMillis()
        if (!isPlaying) return
        val left = if (outroStart != null) 10 - ((System.currentTimeMillis() - (upNextShownAt ?: 0)) / 1000).toInt()
                   else kotlin.math.ceil(duration - position).toInt()
        upNextCountdown = left.coerceAtLeast(0)
        if (left <= 0) scope.launch { autoNext() }
    }

    fun dismissUpNext() { upNextDismissed = true; upNextCountdown = null }
    fun disableAutoNext() = dismissUpNext()

    private var advancing = false
    suspend fun playNext() {
        val next = nextEpisode ?: return
        if (advancing) return
        advancing = true
        try { switchItem(next, 0) } finally { advancing = false }
    }

    /** Up Next moving on by itself (countdown, credits skip, end of the episode). */
    private suspend fun autoNext() {
        if (advancing || nextEpisode == null || stopped) return
        autoplayedInARow++
        if (autoplayedInARow >= STILL_WATCHING_EPISODES && System.currentTimeMillis() - lastInputAt >= STILL_WATCHING_IDLE_MS) askWhenReady = true
        playNext()
    }

    // MARK: Are you still watching?

    /** Episodes started by Up Next on its own since the last touch, key or remote press. */
    private var autoplayedInARow = 0
    private var lastInputAt = System.currentTimeMillis()
    private var askWhenReady = false
    private var stillWatchingJob: Job? = null
    /** The video's own frame rate (from the server), for switching a TV to match it. 0 = unknown / not video. */
    var contentFrameRate by mutableStateOf(0f); private set
    /** Seconds left to answer "Are you still watching?" (null when not asking). */
    var stillWatchingIn by mutableStateOf<Int?>(null); private set

    /** Any touch, key, remote or mouse input while the player is open. */
    fun userActivity() {
        if (stillWatchingIn != null) return   // answered with the buttons
        autoplayedInARow = 0; askWhenReady = false
        lastInputAt = System.currentTimeMillis()
    }

    private fun updateStillWatching(now: Long) {
        if (stillWatchingIn != null || loading || error != null) return
        if (askWhenReady || (isLive && now - lastInputAt >= STILL_WATCHING_LIVE_MS)) { askWhenReady = false; askStillWatching() }
    }

    private fun askStillWatching() {
        if (stopped || stillWatchingIn != null) return
        com.huefin.app.core.CrashReport.step("Asking: are you still watching?")
        // A video waits for the answer; a live channel keeps playing so it doesn't fall behind.
        if (!isLive && backend.isPlaying) { backend.pause(); isPlaying = false }
        stillWatchingIn = STILL_WATCHING_SECONDS
        stillWatchingJob = scope.launch {
            for (left in STILL_WATCHING_SECONDS downTo 1) { stillWatchingIn = left; delay(1000) }
            com.huefin.app.core.CrashReport.step("No answer: stopping playback")
            stillWatchingIn = null
            onClose()
        }
    }

    fun keepWatching() {
        stillWatchingJob?.cancel(); stillWatchingIn = null
        autoplayedInARow = 0; lastInputAt = System.currentTimeMillis()
        if (!isLive && !backend.isPlaying) { backend.play(); isPlaying = true }
    }

    fun stopWatching() {
        stillWatchingJob?.cancel(); stillWatchingIn = null
        onClose()
    }

    /** Swap what's playing without closing the player (next episode, Watch Together). */
    suspend fun switchItem(next: BaseItem, startTicks: Long) {
        if (stopped) return
        if (!isLive) Player.left(item, positionTicks)
        report("Sessions/Playing/Stopped")
        playSessionId?.let { id -> client?.stopEncoding(id) }
        nextEpisode = null; upNextCountdown = null; upNextShownAt = null; upNextDismissed = false
        previousEpisode = null; seasonEpisodes = emptyList(); details = null
        // The season being left has a new watched/resume state now; another show starts with a clean list.
        item.seasonId?.let { seasonCache.remove(it) }
        if (next.seriesId != seasonsOf) { seasons = emptyList(); seasonsOf = null; seasonCache.clear() }
        autoSkipDeclined.clear(); autoSkipIn = null; segments = emptyList(); chapters = emptyList(); trickplay = null
        val rec = DownloadManager.records[next.id]?.takeIf { it.state == com.huefin.app.downloads.DownloadState.Completed }
        request = PlaybackRequest(next, startTicks, null, rec?.localPath)
        item = next
        load(startTicks)
        loadExtras()
    }

    private suspend fun ended() {
        if (sleepAtEnd) { sleepAtEnd = false; backend.pause(); return }
        if (nextEpisode != null && !upNextDismissed && !SyncPlay.controls(this)) autoNext()
        else if (!isLive) onClose()
    }

    // MARK: Controls

    fun togglePlay() {
        val wantsPlay = !backend.isPlaying
        if (SyncPlay.controls(this)) { scope.launch { SyncPlay.request(if (wantsPlay) SyncPlay.Req.Unpause else SyncPlay.Req.Pause) }; return }
        if (wantsPlay) backend.play() else backend.pause()
        isPlaying = wantsPlay
    }
    fun seek(seconds: Double) {
        position = seconds
        if (SyncPlay.controls(this)) { scope.launch { SyncPlay.request(SyncPlay.Req.Seek((seconds * 10_000_000).toLong())) }; return }
        backend.seekTo((seconds * 1000).toLong())
    }
    fun skip(by: Double) = seek((position + by).coerceIn(0.0, if (duration > 0) duration else Double.MAX_VALUE))

    // Applied by Watch Together and family remote control (bypass the group).
    fun syncPlay() { backend.play(); isPlaying = true }
    fun syncPause() { backend.pause(); isPlaying = false }
    fun syncSeek(ticks: Long) { position = ticks / 10_000_000.0; backend.seekTo(ticks / 10_000) }
    val positionTicks get() = backend.positionMs * 10_000
    suspend fun waitUntilReady() { repeat(225) { if (!loading || stopped) return; delay(200) } }

    fun changeSpeed(s: Float) { speed = s; backend.setSpeed(s) }

    /** Subtitle timing (seconds; positive = later), remembered per title. */
    var subtitleDelay by mutableStateOf(0.0); private set
    fun changeSubtitleDelay(seconds: Double) {
        val v = Math.round(seconds * 10) / 10.0
        subtitleDelay = v
        backend.setSubtitleDelay(v)
        com.huefin.app.core.Prefs.set("huefin.subDelay.${item.id}", v.toString())
    }
    private fun restoreSubtitleDelay() {
        val v = com.huefin.app.core.Prefs.string("huefin.subDelay.${item.id}")?.toDoubleOrNull() ?: 0.0
        subtitleDelay = v
        backend.setSubtitleDelay(v)
        audioDelay = com.huefin.app.core.Prefs.string("huefin.audioDelay.${item.id}")?.toDoubleOrNull() ?: 0.0
        backend.setAudioDelay(audioDelay)
        nightMode = com.huefin.app.core.Prefs.bool("huefin.nightMode", false)
        if (nightMode) backend.setNightMode(true)
    }

    /** Audio sync (seconds; positive = sound later), remembered per title. */
    var audioDelay by mutableStateOf(0.0); private set
    fun changeAudioDelay(seconds: Double) {
        val v = Math.round(seconds * 20) / 20.0
        audioDelay = v
        backend.setAudioDelay(v)
        com.huefin.app.core.Prefs.set("huefin.audioDelay.${item.id}", v.toString())
    }
    /** Night mode: dialogue lifted, loud moments tamed (remembered until turned off). */
    var nightMode by mutableStateOf(false); private set
    fun toggleNightMode() {
        nightMode = !nightMode
        backend.setNightMode(nightMode)
        com.huefin.app.core.Prefs.set("huefin.nightMode", nightMode)
    }
    fun setBoost(p: Int) { volumeBoost = p; backend.setVolumeBoost(p) }
    fun toggleFill() { fill = !fill; backend.setFill(fill) }

    fun setSleepTimer(minutes: Int?) {
        sleepJob?.cancel(); sleepAtEnd = false
        if (minutes == null || minutes <= 0) { sleepAt = null; return }
        sleepAt = System.currentTimeMillis() + minutes * 60_000L
        sleepJob = scope.launch {
            delay(minutes * 60_000L)
            sleepAt = null
            // A live channel is closed (stream and server tuner released); anything else pauses where it is.
            if (isLive) onClose() else { backend.pause(); isPlaying = false }
        }
    }
    fun setSleepAtEnd() { sleepJob?.cancel(); sleepAt = null; sleepAtEnd = true }

    fun chapterAt(seconds: Double) = chapters.lastOrNull { it.start <= seconds }

    private val tileCache = HashMap<Int, Bitmap>()
    /** Scrubbing thumbnail, cut out of the server's sprite sheet. */
    suspend fun thumbnail(seconds: Double): Bitmap? {
        val info = trickplay ?: return null
        val c = client ?: return null
        val sid = mediaSourceId ?: return null
        val w = info.width ?: return null; val interval = info.interval ?: return null
        val tw = info.tileWidth ?: return null; val th = info.tileHeight ?: return null
        if (interval <= 0 || tw <= 0 || th <= 0) return null
        val perTile = tw * th
        val frame = ((seconds * 1000).toInt() / interval).coerceIn(0, ((info.thumbnailCount ?: Int.MAX_VALUE) - 1).coerceAtLeast(0))
        val tileIndex = frame / perTile
        val sheet = tileCache[tileIndex] ?: withContext(Dispatchers.IO) {
            runCatching {
                JellyfinClient.http.newCall(Request.Builder().url(c.trickplayTileURL(item.id, w, tileIndex, sid)).header("Authorization", c.authHeader).build())
                    .execute().use { r -> r.body?.byteStream()?.let(BitmapFactory::decodeStream) }
            }.getOrNull()
        }?.also { tileCache[tileIndex] = it } ?: return null
        val cell = frame % perTile
        val cw = sheet.width / tw; val ch = (info.height ?: (sheet.height / th)).coerceAtMost(sheet.height / th)
        val x = (cell % tw) * cw; val y = (cell / tw) * (sheet.height / th)
        if (x + cw > sheet.width || y + ch > sheet.height) return null
        return Bitmap.createBitmap(sheet, x, y, cw, ch)
    }

    // MARK: Live TV resilience

    private suspend fun reconnectLive() {
        val now = System.currentTimeMillis()
        reconnects.removeAll { now - it > 120_000 }
        if (reconnects.size >= 4) { error = "The channel keeps dropping. Try again in a moment."; return }
        reconnects += now
        liveStatus = "Reconnecting…"
        playSessionId?.let { client?.stopEncoding(it) }
        liveStreamId?.let { client?.closeLiveStream(it) }
        delay(1500)
        load(0)
    }

    // MARK: Server reporting

    private suspend fun report(path: String, at: Long? = null, paused: Boolean? = null) {
        val ticks = at ?: (backend.positionMs * 10_000)
        if (request.localPath != null) {
            if (!path.endsWith("Playing") && ticks > 0) DownloadManager.recordOfflineProgress(item.id, ticks)
            return
        }
        val c = client ?: return
        c.reportPlayback(path, buildJsonObject {
            put("ItemId", item.id); put("PositionTicks", ticks); put("IsPaused", paused ?: !backend.isPlaying)
            put("PlayMethod", reportedMethod); put("CanSeek", !isLive)
            mediaSourceId?.let { put("MediaSourceId", it) }
            playSessionId?.let { put("PlaySessionId", it) }
            liveStreamId?.let { put("LiveStreamId", it) }
        })
    }

    suspend fun stop() {
        if (stopped) return
        stopped = true
        // Read before anything else so nothing below can lose it.
        runCatching { diary.droppedFrames = backend.droppedFrames; backend.diagnostics().takeIf { it.isNotEmpty() }?.let(diary::note) }
        // Closed before the picture ever came up: it's still where it was, not at the very start.
        val at = runCatching { backend.positionMs * 10_000 }.getOrDefault(0L).takeIf { it > 0 } ?: request.startTicks
        val paused = runCatching { !backend.isPlaying }.getOrDefault(true)
        if (!isLive) Player.left(item, at)
        if (active === this) active = null
        sleepJob?.cancel(); tickJob?.cancel(); stillWatchingJob?.cancel()
        SyncPlay.unbind(this)
        // Let go of the player first, so it stops asking the server for the stream (a live channel's playlist
        // kept being fetched while the messages below went out), then tell the server and close its live stream.
        backend.release()
        diary.end(client)
        runCatching { report("Sessions/Playing/Stopped", at, paused) }
        Player.reported()
        playSessionId?.let { client?.stopEncoding(it) }
        liveStreamId?.let { client?.closeLiveStream(it) }
        if (item.type == "Episode") DownloadManager.runSmart(force = true)
        scope.cancel()
    }

    companion object {
        /** The player on screen right now (for family remote control and Watch Together). */
        @Volatile var active: PlayerModel? = null
        /** Ask after this many episodes in a row start by themselves, or after this long on a live channel, with no input. */
        const val STILL_WATCHING_EPISODES = 3
        /** …and at least this long with no input, so short sitcoms don't trigger it after an hour. */
        const val STILL_WATCHING_IDLE_MS = 2 * 60 * 60 * 1000L
        const val STILL_WATCHING_LIVE_MS = 3 * 60 * 60 * 1000L
        const val STILL_WATCHING_SECONDS = 60
    }
}
