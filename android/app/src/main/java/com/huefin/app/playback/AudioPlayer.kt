package com.huefin.app.playback

import android.content.ComponentName
import android.content.Context
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player as M3Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.huefin.app.HuefinApp
import com.huefin.app.core.AppState
import com.huefin.app.core.BaseItem
import com.huefin.app.downloads.DownloadManager
import com.huefin.app.downloads.DownloadState
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.io.File

/** Music, audiobooks and the DJ. Runs in the background with a notification, lock screen controls and Android Auto. */
object AudioPlayer {
    var queue by mutableStateOf<List<QueueEntry>>(emptyList()); private set
    var index by mutableStateOf(0); private set
    var isPlaying by mutableStateOf(false); private set
    var position by mutableLongStateOf(0L); private set
    var duration by mutableLongStateOf(0L); private set
    var station by mutableStateOf<Station?>(null); private set
    var djLine by mutableStateOf<String?>(null); private set
    var shuffle by mutableStateOf(false); private set
    var repeat by mutableStateOf(false); private set
    var showNowPlaying by mutableStateOf(false)
    var speed by mutableStateOf(1f); private set
    /** How the current song is heard when it isn't the untouched original (null = original quality). */
    var playingQuality by mutableStateOf<MusicQuality?>(null); private set
    /** The current song plays from a copy saved on this phone. */
    var playingSaved by mutableStateOf(false); private set
    /** A short note when the connection is struggling. */
    var connectionNote by mutableStateOf<String?>(null); private set

    val current: BaseItem? get() = queue.getOrNull(index)?.item
    private val played = mutableSetOf<String>()
    private var exo: ExoPlayer? = null
    private var controller: MediaController? = null
    private var ticker: Job? = null
    private var djJob: Job? = null
    private var refilling = false
    private var lastReport = 0L
    private var reportedId: String? = null
    private val qualityById = mutableMapOf<String, MusicQuality?>()
    private var retryJob: Job? = null
    private var retryDelay = 2_000L
    private var stallSince = 0L
    private var steadySince = System.currentTimeMillis()
    private var lastRouteCheck = 0L

    init {
        // Signal back: carry on right away instead of waiting for the next retry.
        MusicStreaming.onBackOnline = { retryNow() }
    }

    fun player(context: Context): ExoPlayer = exo ?: ExoPlayer.Builder(context.applicationContext)
        .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(), true)
        .setHandleAudioBecomingNoisy(true)
        .build().also { p ->
            exo = p
            p.addListener(object : M3Player.Listener {
                override fun onIsPlayingChanged(playing: Boolean) { isPlaying = playing; report(if (playing) "Sessions/Playing/Progress" else "Sessions/Playing/Progress", force = true) }
                override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
                    // Same song swapped for a saved copy or a lighter stream: not a new song.
                    if (reason == M3Player.MEDIA_ITEM_TRANSITION_REASON_PLAYLIST_CHANGED &&
                        p.currentMediaItemIndex == index && mediaItem?.mediaId == queue.getOrNull(index)?.id) {
                        updateSource(); return
                    }
                    val old = queue.getOrNull(index)
                    if (old != null && reportedId == old.id) report("Sessions/Playing/Stopped", force = true, entry = old)
                    index = p.currentMediaItemIndex
                    current?.let { played += it.id }
                    reportedId = null
                    onEntryStarted()
                    maybeRefill()
                    updateSource()
                    prepareAhead()
                }
                override fun onPlaybackStateChanged(state: Int) { duration = p.duration.coerceAtLeast(0) }
                override fun onPlayerError(error: PlaybackException) { recover() }
            })
        }

    private fun bindService(context: Context) {
        if (controller != null) return
        val token = SessionToken(context, ComponentName(context, AudioService::class.java))
        val f = MediaController.Builder(context, token).buildAsync()
        f.addListener({ controller = runCatching { f.get() }.getOrNull() }, { it.run() })
    }

    /** Where a song plays from: downloaded, saved ahead of time, or streamed at the quality the signal allows
     *  (audiobooks always stream untouched). */
    private fun mediaItem(e: QueueEntry): MediaItem {
        val c = AppState.client
        val rec = DownloadManager.records[e.id]?.takeIf { it.state == DownloadState.Completed }
        val local = rec?.localPath?.let { Uri.fromFile(File(it)) }
        val saved = if (local == null && !e.item.isAudiobook) MusicCache.playable(e.id) else null
        val q = if (e.item.isAudiobook) MusicQuality.Lossless else MusicStreaming.quality
        val uri = local ?: saved?.first?.let(Uri::fromFile) ?: Uri.parse(c?.let { MusicStreaming.streamUrl(it, e.id, q) } ?: "")
        qualityById[e.id] = when {
            local != null -> null
            saved != null -> saved.second.takeIf { it.kbps != null }
            else -> q.takeIf { it.kbps != null }
        }
        val art = c?.albumArtURL(e.item)
        val builder = MediaItem.Builder().setMediaId(e.id).setUri(uri)
        if (local == null && saved == null && MusicStreaming.isHls(q)) builder.setMimeType(MimeTypes.APPLICATION_M3U8)
        return builder.setMediaMetadata(MediaMetadata.Builder()
            .setTitle(e.item.name).setArtist(e.item.artistLine).setAlbumTitle(e.item.album)
            .setArtworkUri(art?.let(Uri::parse)).setIsPlayable(true).setIsBrowsable(false).build()).build()
    }

    fun play(context: Context, items: List<BaseItem>, start: Int = 0, shuffled: Boolean = false) {
        station = null
        shuffle = shuffled
        load(context, items.map { QueueEntry(it) }, start)
    }

    fun playStation(context: Context, s: Station) {
        station = s
        played.clear()
        AppState.scope.launch {
            val c = AppState.client ?: return@launch
            val first = runCatching { s.refill(c, emptySet()) }.getOrDefault(emptyList())
            if (first.isEmpty()) { com.huefin.app.core.SessionSocket.notice = com.huefin.app.core.SessionSocket.Notice(header = s.name, text = "Couldn't build this station. Is there music in your library?"); return@launch }
            first.firstNotNullOfOrNull { it.intro }?.let { launch { DJVoice.prefetch(it) } }
            load(context, first, 0)
        }
    }

    private fun load(context: Context, entries: List<QueueEntry>, start: Int) {
        val p = player(context)
        bindService(context)
        queue = entries
        index = start
        p.setMediaItems(entries.map(::mediaItem), start, 0)
        p.shuffleModeEnabled = shuffle && station == null
        p.prepare()
        p.play()
        onEntryStarted()
        startTicker()
        updateSource()
        prepareAhead()
    }

    /** Android Auto asked for a queue: remember it and hand back the items for the session to play. */
    fun adopt(context: Context, entries: List<QueueEntry>, s: Station?): List<MediaItem> {
        player(context); station = s; played.clear(); queue = entries; index = 0
        entries.firstNotNullOfOrNull { it.intro }?.let { AppState.scope.launch { DJVoice.prefetch(it) } }
        startTicker()
        return entries.map(::mediaItem)
    }

    fun addNext(items: List<BaseItem>) {
        val p = exo ?: return play(HuefinApp.instance, items)
        insertAdded((index + 1).coerceAtMost(queue.size), items, p)
    }

    /** Puts songs you added into the queue at [at], in step with the player's own list. */
    private fun insertAdded(at: Int, items: List<BaseItem>, p: M3Player) {
        val entries = items.map { QueueEntry(it, added = true) }
        queue = queue.take(at) + entries + queue.drop(at)
        p.addMediaItems(at, entries.map(::mediaItem))
    }

    private fun onEntryStarted() {
        val e = queue.getOrNull(index) ?: return
        djJob?.cancel(); DJVoice.stop()
        val line = e.intro
        if (line == null) { djLine = null; exo?.volume = 1f; return }
        djJob = AppState.scope.launch {
            val p = exo ?: return@launch
            djLine = DJVoice.display(line)
            p.volume = 0.18f
            DJVoice.say(line)
            // Fade the music back up.
            for (i in 1..10) { if (!isActive) break; p.volume = 0.18f + 0.082f * i; delay(60) }
            p.volume = 1f
            delay(2500); djLine = null
        }
    }

    private fun maybeRefill() {
        val s = station ?: return
        if (refilling || queue.size - index > 3) return
        refilling = true
        AppState.scope.launch {
            try {
                val c = AppState.client ?: return@launch
                val more = runCatching { s.refill(c, played + queue.map { it.id }) }.getOrDefault(emptyList())
                if (more.isEmpty()) return@launch
                more.firstNotNullOfOrNull { it.intro }?.let { launch { DJVoice.prefetch(it) } }
                queue = queue + more
                exo?.addMediaItems(more.map(::mediaItem))
            } finally { refilling = false }
        }
    }

    // MARK: Bad signal

    private fun updateSource() {
        val p = exo ?: return
        val item = p.currentMediaItem ?: return
        playingSaved = item.localConfiguration?.uri?.scheme == "file"
        playingQuality = qualityById[item.mediaId]
    }

    /** The playlist positions that play next (follows shuffle and repeat). */
    private fun nextIndexes(count: Int): List<Int> {
        val p = exo ?: return emptyList()
        val t = p.currentTimeline
        if (t.isEmpty) return emptyList()
        val out = mutableListOf<Int>()
        var i = p.currentMediaItemIndex
        repeat(count) {
            i = t.getNextWindowIndex(i, p.repeatMode, p.shuffleModeEnabled)
            if (i == androidx.media3.common.C.INDEX_UNSET || i in out || i == p.currentMediaItemIndex) return out
            out += i
        }
        return out
    }

    /** Save the next few songs (and this one, if it's streaming); swap each in as soon as it's saved. */
    private fun prepareAhead() {
        val p = exo ?: return
        val c = AppState.client ?: return
        val cur = queue.getOrNull(p.currentMediaItemIndex) ?: return
        if (cur.item.isAudiobook) return
        val ahead = nextIndexes(3).mapNotNull { queue.getOrNull(it) }
        MusicCache.keep = (listOf(cur) + ahead).map { it.id }.toSet()
        val list = (if (playingSaved) emptyList() else listOf(cur.item)) + ahead.map { it.item }
        MusicCache.loadAhead(list, c) { id ->
            val player = exo ?: return@loadAhead
            // Upcoming songs: point them at the saved file before they start.
            for (i in nextIndexes(3)) {
                val e = queue.getOrNull(i) ?: continue
                if (e.id == id && player.getMediaItemAt(i).localConfiguration?.uri?.scheme != "file") player.replaceMediaItem(i, mediaItem(e))
            }
        }
    }

    private fun nextSavedIndex(from: Int): Int? {
        val p = exo ?: return null
        val t = p.currentTimeline
        var i = from
        repeat(queue.size) {
            i = t.getNextWindowIndex(i, p.repeatMode, p.shuffleModeEnabled)
            if (i == androidx.media3.common.C.INDEX_UNSET) return null
            val id = queue.getOrNull(i)?.id ?: return null
            if (DownloadManager.records[id]?.state == DownloadState.Completed || MusicCache.saved(id) != null) return i
        }
        return null
    }

    /** Rebuild one song's source (saved copy, new quality or new address) and play it from a spot. */
    private fun reload(i: Int, pos: Long) {
        val p = exo ?: return
        val e = queue.getOrNull(i) ?: return
        p.replaceMediaItem(i, mediaItem(e))
        p.seekTo(i, pos)
        p.prepare()
        p.play()
        updateSource()
    }

    /** The song stopped or stalled because of the connection: switch to a saved copy, a lighter stream, a working
     *  address or the next saved song, and pick up from the same spot. */
    private fun recover() {
        val p = exo ?: return
        if (retryJob?.isActive == true) return
        val i = p.currentMediaItemIndex
        val e = queue.getOrNull(i) ?: return
        val pos = p.currentPosition.coerceAtLeast(0)
        val uri = p.currentMediaItem?.localConfiguration?.uri
        val failed = p.playerError != null
        val net = MusicStreaming
        if (uri?.scheme == "file" && failed) {
            uri.path?.let { if (it.contains("HuefinMusic")) MusicCache.discard(File(it)) }
            reload(i, pos); return
        }
        if (failed && qualityById[e.id] != null && net.isOnline && net.hlsWorks && uri?.scheme != "file") {
            net.hlsWorks = false
            reload(i, pos); return
        }
        if (uri?.scheme != "file" && !e.item.isAudiobook && MusicCache.saved(e.id) != null) { reload(i, pos); return }
        if (!net.isOnline) {
            val next = nextSavedIndex(i)
            if (next != null) {
                connectionNote = "Offline · playing saved songs"
                reload(next, 0)
            } else {
                connectionNote = "No connection · will carry on when it's back"
                p.pause()
                scheduleRetry(i, pos)
            }
            return
        }
        connectionNote = if (!e.item.isAudiobook && net.stepDownForWeakSignal()) {
            retryDelay = 500; "Weak signal · lighter stream"
        } else "Reconnecting…"
        // Maybe the other server address works better from here (at most every 30 seconds).
        if (System.currentTimeMillis() - lastRouteCheck > 30_000) {
            lastRouteCheck = System.currentTimeMillis()
            AppState.scope.launch { runCatching { AppState.refreshRoute() } }
        }
        scheduleRetry(i, pos)
    }

    private fun scheduleRetry(i: Int, pos: Long) {
        val wait = retryDelay
        retryDelay = minOf(maxOf(retryDelay * 2, 2_000L), 30_000L)
        retryJob = AppState.scope.launch {
            delay(wait)
            retryJob = null
            reload(i, pos)
        }
    }

    private fun retryNow() {
        val p = exo ?: return
        if (retryJob?.isActive != true) return
        retryJob?.cancel(); retryJob = null
        retryDelay = 2_000L
        reload(p.currentMediaItemIndex, p.currentPosition.coerceAtLeast(0))
    }

    /** Twice a second: notice a song stuck buffering over the network. */
    private fun watchConnection(p: ExoPlayer) {
        val now = System.currentTimeMillis()
        val streaming = p.currentMediaItem?.localConfiguration?.uri?.scheme?.startsWith("http") == true
        if (p.playbackState == M3Player.STATE_BUFFERING && p.playWhenReady && streaming) {
            if (stallSince == 0L) stallSince = now
            else if (now - stallSince > 8_000) { stallSince = 0L; recover() }
            steadySince = now
            return
        }
        stallSince = 0L
        if (p.isPlaying) {
            if (retryJob?.isActive != true && connectionNote != null && MusicStreaming.isOnline) connectionNote = null
            retryDelay = 2_000L
            // Five quiet minutes: try a step better again.
            if (now - steadySince > 300_000) { steadySince = now; MusicStreaming.signalSteady() }
        } else steadySince = now
    }

    private fun startTicker() {
        if (ticker?.isActive == true) return
        ticker = AppState.scope.launch {
            while (isActive) {
                exo?.let { position = it.currentPosition.coerceAtLeast(0); duration = it.duration.coerceAtLeast(0); watchConnection(it) }
                report("Sessions/Playing/Progress")
                delay(500)
            }
        }
    }

    private fun report(path: String, force: Boolean = false, entry: QueueEntry? = queue.getOrNull(index)) {
        val e = entry ?: return
        val c = AppState.client ?: return
        val now = System.currentTimeMillis()
        val p = exo ?: return
        val first = reportedId != e.id
        if (!force && !first && now - lastReport < 10_000) return
        lastReport = now
        val realPath = if (first && path != "Sessions/Playing/Stopped") { reportedId = e.id; "Sessions/Playing" } else path
        val ticks = (if (entry === queue.getOrNull(index)) p.currentPosition else duration) * 10_000
        AppState.scope.launch {
            c.reportPlayback(realPath, buildJsonObject {
                put("ItemId", e.id); put("PositionTicks", ticks); put("IsPaused", !p.isPlaying)
                put("PlayMethod", "DirectPlay"); put("CanSeek", true)
            })
        }
    }

    fun pause() { exo?.pause() }
    fun resume() { exo?.play() }
    fun togglePlay() { exo?.let { if (it.isPlaying) it.pause() else it.play() } }
    fun pauseForVideo() { DJVoice.stop(); exo?.pause() }
    fun next() { exo?.let { if (it.hasNextMediaItem()) it.seekToNextMediaItem() } }
    fun previous() { exo?.let { if (it.currentPosition > 3000 || !it.hasPreviousMediaItem()) it.seekTo(0) else it.seekToPreviousMediaItem() } }
    fun seek(ms: Long) { exo?.seekTo(ms) }
    /** Where the song is right now, to the millisecond (for synced lyrics). */
    val exactPosition: Long get() = exo?.currentPosition?.coerceAtLeast(0) ?: position
    fun jump(to: Int) { exo?.seekTo(to, 0) }
    fun toggleShuffle() { shuffle = !shuffle; exo?.shuffleModeEnabled = shuffle && station == null }
    fun toggleRepeat() { repeat = !repeat; exo?.repeatMode = if (repeat) M3Player.REPEAT_MODE_ALL else M3Player.REPEAT_MODE_OFF }
    fun changeSpeed(s: Float) { speed = s; exo?.setPlaybackSpeed(s) }
    /** After the current song and the songs you added before, but ahead of the rest of the album or playlist
     *  (which carries on afterwards), like Apple Music and Spotify. */
    fun addToQueue(items: List<BaseItem>) {
        val p = exo
        if (p == null || queue.isEmpty()) return play(HuefinApp.instance, items)
        var at = (index + 1).coerceAtMost(queue.size)
        while (at < queue.size && queue[at].added) at++
        insertAdded(at, items, p)
    }

    fun stop() {
        report("Sessions/Playing/Stopped", force = true)
        djJob?.cancel(); DJVoice.stop(); ticker?.cancel()
        retryJob?.cancel(); retryJob = null; connectionNote = null
        exo?.stop(); exo?.clearMediaItems()
        queue = emptyList(); station = null; djLine = null; isPlaying = false; reportedId = null
        controller?.release(); controller = null
    }
}
