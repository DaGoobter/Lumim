package com.huefin.desktop.player

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.huefin.desktop.core.AppState
import com.huefin.desktop.core.BaseItem
import com.huefin.desktop.core.SessionSocket
import com.huefin.desktop.downloads.DownloadManager
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.util.Locale

/**
 * Music, audiobooks and the DJ on Windows, played in the background while you browse by the Huefin Engine (libmpv,
 * the same engine as video, in its own audio-only player). The next song waits in mpv's playlist so it starts
 * without a gap.
 */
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

    val current: BaseItem? get() = queue.getOrNull(index)?.item
    private val played = mutableSetOf<String>()
    private var mp: Mpv? = null
    private var currentEntry = -1L          // mpv playlist entry of the song playing now
    private var nextEntry: Long? = null      // mpv playlist entry waiting to play next (gapless)
    private var nextIndex: Int? = null       // its place in the queue
    private var ticker: Job? = null
    private var djJob: Job? = null
    private var refilling = false
    private var lastReport = 0L
    private var reportedId: String? = null
    private var order: List<Int> = emptyList()   // play order when shuffled

    var loadError: String? = null; private set

    private fun player(): Mpv? = mp ?: Mpv.create(buildMap {
        put("vid", "no"); put("vo", "null"); put("audio-display", "no"); put("force-window", "no")
        put("idle", "yes"); put("keep-open", "no"); put("terminal", "no"); put("msg-level", "all=warn")
        put("input-default-bindings", "no"); put("osc", "no"); put("ytdl", "no")
        put("audio-client-name", "Huefin"); put("user-agent", com.huefin.desktop.core.Platform.clientName); put("network-timeout", "30")
        put("cache", "yes"); put("gapless-audio", "weak"); put("prefetch-playlist", "yes")
        put("volume", "100"); put("volume-max", "100")
    })?.also { p ->
        mp = p
        p.onEntryEvent = { id, entry, reason -> AppState.scope.launch { onEntryEvent(id, entry, reason) } }
    }.also { if (it == null) loadError = MpvApi.loadError ?: "Couldn't start the Huefin Engine." }

    private fun onEntryEvent(id: Int, entry: Long, reason: Int) {
        when (id) {
            MpvApi.EVENT_START_FILE -> if (entry == nextEntry) {
                // mpv moved on to the song we lined up: no gap, no reload.
                val i = nextIndex ?: return
                currentEntry = entry; nextEntry = null; nextIndex = null
                mp?.command("playlist-clear")   // drops the finished song; the playing one stays
                started(i)
                lineUpNext()
            }
            MpvApi.EVENT_END_FILE -> if (entry == currentEntry && (reason == MpvApi.END_EOF || reason == MpvApi.END_ERROR) && nextEntry == null) {
                // Nothing lined up (end of the queue, or the next song couldn't be prepared): carry on the old way.
                advance(auto = true)
            }
        }
    }

    fun play(context: Any?, items: List<BaseItem>, start: Int = 0, shuffled: Boolean = false) {
        station = null; shuffle = shuffled
        load(items.map { QueueEntry(it) }, start)
    }

    fun playStation(context: Any?, s: Station) {
        station = s; played.clear()
        AppState.scope.launch {
            val c = AppState.client ?: return@launch
            val first = runCatching { s.refill(c, emptySet()) }.getOrDefault(emptyList())
            if (first.isEmpty()) { SessionSocket.notice = SessionSocket.Notice(header = s.name, text = "Couldn't build this station. Is there music in your library?"); return@launch }
            first.firstNotNullOfOrNull { it.intro }?.let { launch { DJVoice.prefetch(it) } }
            shuffle = false
            load(first, 0)
        }
    }

    private fun load(entries: List<QueueEntry>, start: Int) {
        com.huefin.desktop.ui.Nav.player?.let { if (it.isPlaying) it.togglePlay() }
        queue = entries
        order = if (shuffle) (entries.indices - start).shuffled().let { listOf(start) + it } else entries.indices.toList()
        playAt(start)
        startTicker()
    }

    private fun playAt(i: Int) {
        val e = queue.getOrNull(i) ?: return
        val p = player() ?: run { SessionSocket.notice = SessionSocket.Notice(header = "Music", text = loadError ?: "Couldn't start the Huefin Engine."); return }
        val url = urlFor(e) ?: return
        p.command("loadfile", url, "replace")
        currentEntry = p.long("playlist/0/id") ?: -1L; nextEntry = null; nextIndex = null
        p.set("pause", "no")
        p.set("speed", speed.toString())
        started(i)
        lineUpNext()
        isPlaying = true
    }

    private fun urlFor(e: QueueEntry): String? = DownloadManager.localFile(e.id)?.absolutePath ?: AppState.client?.audioURL(e.id)

    /** Bookkeeping when a song starts, whether we started it or mpv moved on to it by itself. */
    private fun started(i: Int) {
        val e = queue.getOrNull(i) ?: return
        val old = queue.getOrNull(index)
        if (old != null && reportedId == old.id) report("Sessions/Playing/Stopped", true, old)
        index = i; position = 0; duration = (e.item.runTimeTicks ?: 0) / 10_000; reportedId = null
        played += e.id
        onEntryStarted(e)
        maybeRefill()
    }

    /** The song that plays after this one, by the same rules as [advance]. */
    private fun upcoming(): Int? {
        if (queue.isEmpty()) return null
        val nextPos = order.indexOf(index) + 1
        return when {
            nextPos < order.size -> order[nextPos]
            repeat && station == null -> order.firstOrNull()
            else -> null
        }
    }

    /** Puts the next song in mpv's playlist so it follows without a gap. */
    private fun lineUpNext() {
        val p = mp ?: return
        val i = upcoming() ?: return
        val url = queue.getOrNull(i)?.let { urlFor(it) } ?: return
        if (p.command("loadfile", url, "append") < 0) return
        val count = p.long("playlist-count") ?: return
        nextEntry = p.long("playlist/${count - 1}/id"); nextIndex = i
    }

    /** The queue, its order or repeat changed: line up the right next song. */
    private fun refreshNext() {
        val p = mp ?: return
        if (queue.isEmpty() || currentEntry < 0) return
        if (nextEntry != null && upcoming() == nextIndex) return   // already right
        // mpv already moved on to the lined-up song; its start-file event lines up the one after.
        if ((p.long("playlist-pos") ?: 0L) != 0L) return
        p.command("playlist-clear")
        nextEntry = null; nextIndex = null
        lineUpNext()
    }

    private fun advance(auto: Boolean) {
        if (queue.isEmpty()) return
        val pos = order.indexOf(index)
        val nextPos = pos + 1
        when {
            nextPos < order.size -> playAt(order[nextPos])
            repeat && station == null -> playAt(order.first())
            auto -> { isPlaying = false; report("Sessions/Playing/Stopped", true) }
        }
    }

    private fun onEntryStarted(e: QueueEntry) {
        djJob?.cancel(); DJVoice.stop()
        val p = mp ?: return
        val line = e.intro
        if (line == null) { djLine = null; p.set("volume", "100"); return }
        djJob = AppState.scope.launch {
            djLine = DJVoice.display(line)
            p.set("volume", "18")
            DJVoice.say(line)
            for (i in 1..10) { if (!isActive) break; p.set("volume", (18 + (82 * i) / 10).toString()); delay(60) }
            p.set("volume", "100")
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
                val start = queue.size
                queue = queue + more
                order = order + (start until queue.size)
                refreshNext()
            } finally { refilling = false }
        }
    }

    private fun startTicker() {
        if (ticker?.isActive == true) return
        ticker = AppState.scope.launch {
            while (isActive) {
                mp?.let { m ->
                    m.double("time-pos")?.let { position = (it * 1000).toLong().coerceAtLeast(0) }
                    m.double("duration")?.takeIf { it > 0 }?.let { duration = (it * 1000).toLong() }
                    val was = isPlaying
                    isPlaying = queue.isNotEmpty() && !m.flag("pause") && (m.long("playlist-pos") ?: -1L) >= 0
                    if (was && !isPlaying) report("Sessions/Playing/Progress", true)
                }
                report("Sessions/Playing/Progress")
                delay(500)
            }
        }
    }

    private fun report(path: String, force: Boolean = false, entry: QueueEntry? = queue.getOrNull(index)) {
        val e = entry ?: return
        val c = AppState.client ?: return
        val now = System.currentTimeMillis()
        val first = reportedId != e.id
        if (!force && !first && now - lastReport < 10_000) return
        if (first && !isPlaying) return
        lastReport = now
        val realPath = if (first && path != "Sessions/Playing/Stopped") { reportedId = e.id; "Sessions/Playing" } else path
        val ticks = (if (entry === queue.getOrNull(index)) position else duration) * 10_000
        val paused = !isPlaying
        AppState.scope.launch {
            c.reportPlayback(realPath, buildJsonObject {
                put("ItemId", e.id); put("PositionTicks", ticks); put("IsPaused", paused); put("PlayMethod", "DirectPlay"); put("CanSeek", true)
            })
        }
    }

    fun addNext(items: List<BaseItem>) {
        if (queue.isEmpty()) return play(null, items)
        val at = index + 1
        queue = queue.take(at) + items.map { QueueEntry(it) } + queue.drop(at)
        val pos = order.indexOf(index)
        val shifted = order.map { if (it >= at) it + items.size else it }
        order = shifted.take(pos + 1) + (at until at + items.size) + shifted.drop(pos + 1)
        nextIndex = nextIndex?.let { if (it >= at) it + items.size else it }
        refreshNext()
    }
    fun addToQueue(items: List<BaseItem>) {
        if (queue.isEmpty()) return play(null, items)
        val start = queue.size
        queue = queue + items.map { QueueEntry(it) }
        order = order + (start until queue.size)
        refreshNext()
    }

    fun pause() { if (mp?.set("pause", "yes") == 0 && isPlaying) { isPlaying = false; report("Sessions/Playing/Progress", true) } }
    fun resume() {
        if (queue.isEmpty()) return
        val p = mp ?: return
        // After the last song finished mpv is idle: start the current song again, like a CD player.
        if ((p.long("playlist-pos") ?: -1L) < 0) { playAt(index); return }
        if (p.set("pause", "no") == 0) isPlaying = true
    }
    fun togglePlay() { if (isPlaying) pause() else resume() }
    fun pauseForVideo() { DJVoice.stop(); pause() }
    fun next() = advance(auto = false)
    fun previous() {
        if (position > 3000) { seek(0); return }
        val pos = order.indexOf(index)
        if (pos > 0) playAt(order[pos - 1]) else seek(0)
    }
    fun seek(ms: Long) {
        val to = ms.coerceAtLeast(0)
        mp?.command("seek", String.format(Locale.US, "%.3f", to / 1000.0), "absolute+exact"); position = to
    }
    /** Where the song is right now, to the millisecond (for synced lyrics). */
    val exactPosition: Long get() = mp?.double("time-pos")?.let { (it * 1000).toLong().coerceAtLeast(0) } ?: position
    fun jump(to: Int) { if (to in queue.indices) playAt(to) }
    fun toggleShuffle() {
        shuffle = !shuffle
        order = if (shuffle) listOf(index) + (queue.indices - index).shuffled() else queue.indices.toList()
        refreshNext()
    }
    fun toggleRepeat() { repeat = !repeat; refreshNext() }
    fun changeSpeed(s: Float) { speed = s; mp?.set("speed", s.toString()) }

    fun stop() {
        report("Sessions/Playing/Stopped", true)
        djJob?.cancel(); DJVoice.stop(); ticker?.cancel()
        mp?.command("stop")   // also empties mpv's playlist
        currentEntry = -1L; nextEntry = null; nextIndex = null
        queue = emptyList(); station = null; djLine = null; isPlaying = false; reportedId = null; showNowPlaying = false
    }
}
