package com.huefin.app.playback

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.huefin.app.core.AppState
import com.huefin.app.core.BaseItem
import com.huefin.app.core.JellyfinClient
import com.huefin.app.core.Prefs
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import okhttp3.Request
import java.io.File

/** How good music sounds when it isn't already saved on the phone. Separate choices for Wi‑Fi and mobile data. */
enum class MusicQuality(val label: String, val kbps: Int?, val rank: Int) {
    Auto("Automatic", null, 0),
    Lossless("Lossless", null, 4),
    High("High", 256, 3),
    Normal("Normal", 128, 2),
    Saver("Data Saver", 64, 1);

    val optionLabel: String get() = kbps?.let { "$label ($it kbps)" } ?: label

    fun lowered(steps: Int): MusicQuality {
        if (steps <= 0 || this == Auto) return this
        val i = LEVELS.indexOf(this)
        return LEVELS[minOf(LEVELS.size - 1, i + steps)]
    }

    companion object {
        val LEVELS = listOf(Lossless, High, Normal, Saver)
        fun of(name: String?) = entries.firstOrNull { it.name == name }
    }
}

val BaseItem.isAudiobook: Boolean get() = type == "AudioBook"

/** Music streaming choices and what the network is doing right now. */
object MusicStreaming {
    var wifiQuality by mutableStateOf(MusicQuality.Lossless)
    var cellularQuality by mutableStateOf(MusicQuality.Auto)
    var cacheLimitMb by mutableIntStateOf(2048)
    var smartCache by mutableStateOf(true)
    var onCellular by mutableStateOf(false); private set
    var isOnline by mutableStateOf(true); private set
    /** Levels below the chosen quality we've dropped because the signal struggled. */
    var stepDown by mutableIntStateOf(0); private set
    /** Converted streams use HLS (seekable mid-song); if the server's doesn't play, use a plain stream. */
    var hlsWorks = true
    var onBackOnline: (() -> Unit)? = null

    fun init(context: Context) {
        wifiQuality = MusicQuality.of(Prefs.string("huefin.music.wifi")) ?: MusicQuality.Lossless
        cellularQuality = MusicQuality.of(Prefs.string("huefin.music.cellular")) ?: MusicQuality.Auto
        cacheLimitMb = Prefs.int("huefin.music.cacheMB", 2048)
        smartCache = Prefs.bool("huefin.music.smart", true)
        val cm = context.getSystemService(ConnectivityManager::class.java) ?: return
        fun refresh() {
            val caps = cm.activeNetwork?.let(cm::getNetworkCapabilities)
            val online = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true ||
                caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
            val metered = cm.isActiveNetworkMetered
            AppState.scope.launch {
                val was = isOnline
                if (metered != onCellular) stepDown = 0
                onCellular = metered
                isOnline = online
                if (online && !was) { stepDown = 0; onBackOnline?.invoke() }
            }
        }
        refresh()
        cm.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) = refresh()
            override fun onLost(network: Network) = refresh()
            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) = refresh()
        })
    }

    fun save() {
        Prefs.set("huefin.music.wifi", wifiQuality.name)
        Prefs.set("huefin.music.cellular", cellularQuality.name)
        Prefs.set("huefin.music.cacheMB", cacheLimitMb)
        Prefs.set("huefin.music.smart", smartCache)
        MusicCache.trim()
    }

    /** The quality to fetch songs at right now. */
    val quality: MusicQuality
        get() {
            val chosen = if (onCellular) cellularQuality else wifiQuality
            val q = if (chosen != MusicQuality.Auto) chosen else {
                val m = AppState.measuredBitrate
                when {
                    m == null -> if (onCellular) MusicQuality.Normal else MusicQuality.High
                    m >= 20_000_000 && !onCellular -> MusicQuality.Lossless
                    m >= 3_000_000 -> MusicQuality.High
                    m >= 800_000 -> MusicQuality.Normal
                    else -> MusicQuality.Saver
                }
            }
            return q.lowered(stepDown)
        }

    /** Smart-cache songs are saved at what you'd hear on mobile data, so they stay small. */
    val cacheQuality: MusicQuality get() = if (cellularQuality == MusicQuality.Auto) MusicQuality.High else cellularQuality

    fun stepDownForWeakSignal(): Boolean {
        if (quality == MusicQuality.Saver) return false
        stepDown += 1
        return true
    }

    fun signalSteady() { if (stepDown > 0) stepDown -= 1 }

    /** For playing while it downloads. Converted streams use HLS so seeking works mid-song. */
    fun streamUrl(c: JellyfinClient, itemId: String, q: MusicQuality): String {
        val kbps = q.kbps ?: return c.audioURL(itemId)
        val (container, protocol, codec) = if (hlsWorks) Triple("ts", "hls", "aac") else Triple("mp3", "http", "mp3")
        return c.url("Audio/$itemId/universal", mapOf(
            "userId" to c.userId, "deviceId" to JellyfinClient.deviceId, "ApiKey" to c.accessToken,
            "maxStreamingBitrate" to (kbps * 1000).toString(), "audioBitRate" to (kbps * 1000).toString(),
            "container" to "mp3,aac,m4a|aac,m4b|aac,opus,ogg",
            "transcodingContainer" to container, "transcodingProtocol" to protocol, "audioCodec" to codec))
    }

    fun isHls(q: MusicQuality) = q.kbps != null && hlsWorks

    /** For saving a whole song to the phone (one plain file). */
    fun fileUrl(c: JellyfinClient, itemId: String, q: MusicQuality): String {
        val kbps = q.kbps ?: return c.audioURL(itemId)
        return c.url("Audio/$itemId/universal", mapOf(
            "userId" to c.userId, "deviceId" to JellyfinClient.deviceId, "ApiKey" to c.accessToken,
            "maxStreamingBitrate" to (kbps * 1000).toString(), "audioBitRate" to (kbps * 1000).toString(),
            "container" to "mp3,aac,m4a|aac,m4b|aac,opus,ogg",
            "transcodingContainer" to "mp3", "transcodingProtocol" to "http", "audioCodec" to "mp3"))
    }
}

/** Songs saved on the phone so music keeps playing through dead zones: the next few in the queue, and (on Wi‑Fi)
 *  favorites and most played. The least recently played are removed when it's full. */
object MusicCache {
    var usedBytes by mutableLongStateOf(0L); private set
    /** Songs not to remove while trimming (playing and coming up). */
    @Volatile var keep: Set<String> = emptySet()
    private val dir: File by lazy { File(com.huefin.app.HuefinApp.instance.filesDir, "HuefinMusic").apply { mkdirs() } }
    private val gate = Mutex()
    private var aheadJob: Job? = null
    private var smartJob: Job? = null

    private data class Saved(val file: File, val itemId: String, val quality: MusicQuality)

    private fun files(): List<Saved> = (dir.listFiles() ?: emptyArray()).mapNotNull { f ->
        val parts = f.name.split('.')
        val q = if (parts.size >= 3) MusicQuality.of(parts[1]) else null
        if (q == null || f.name.endsWith(".part")) null else Saved(f, parts[0], q)
    }

    fun refreshSize() { usedBytes = files().sumOf { it.file.length() } }

    fun saved(itemId: String): Pair<File, MusicQuality>? =
        files().filter { it.itemId == itemId }.maxByOrNull { it.quality.rank }?.let { it.file to it.quality }

    /** The saved copy to play instead of streaming: good enough now, or any copy when the signal can't do better. */
    fun playable(itemId: String): Pair<File, MusicQuality>? {
        val s = saved(itemId) ?: return null
        val net = MusicStreaming
        if (s.second.rank < net.quality.rank && net.isOnline && !net.onCellular && net.stepDown == 0) return null
        s.first.setLastModified(System.currentTimeMillis())
        return s
    }

    fun discard(file: File) { file.delete(); refreshSize() }

    /** Save a song at this quality (nothing to do if a copy that good is already saved). */
    suspend fun fetch(item: BaseItem, q: MusicQuality, c: JellyfinClient): File? = gate.withLock {
        saved(item.id)?.takeIf { it.second.rank >= q.rank }?.let { return@withLock it.first }
        withContext(Dispatchers.IO) {
            runCatching {
                val req = Request.Builder().url(MusicStreaming.fileUrl(c, item.id, q)).header("Authorization", c.authHeader).build()
                JellyfinClient.http.newCall(req).execute().use { res ->
                    if (!res.isSuccessful) return@runCatching null
                    val ext = when (res.body?.contentType()?.let { "${it.type}/${it.subtype}" }?.lowercase()) {
                        "audio/mpeg", "audio/mp3" -> "mp3"
                        "audio/aac", "audio/x-aac" -> "aac"
                        "audio/mp4", "audio/x-m4a", "audio/m4a" -> "m4a"
                        "audio/flac", "audio/x-flac" -> "flac"
                        "audio/ogg", "audio/opus" -> "ogg"
                        "audio/wav", "audio/x-wav" -> "wav"
                        else -> item.mediaSources?.firstOrNull()?.container?.split(',')?.firstOrNull()?.lowercase() ?: "mp3"
                    }
                    val tmp = File(dir, "${item.id}.${q.name}.$ext.part")
                    res.body?.byteStream()?.use { input -> tmp.outputStream().use { input.copyTo(it) } } ?: return@runCatching null
                    val dest = File(dir, "${item.id}.${q.name}.$ext")
                    if (!tmp.renameTo(dest)) { tmp.delete(); return@runCatching null }
                    files().filter { it.itemId == item.id && it.file != dest && it.quality.rank <= q.rank }.forEach { it.file.delete() }
                    dest
                }
            }.getOrNull()
        }
    }.also { if (it != null) trim() }

    /** Load ahead: save these songs one after another (replaces an unfinished earlier load-ahead). */
    fun loadAhead(items: List<BaseItem>, c: JellyfinClient, onSaved: (String) -> Unit) {
        aheadJob?.cancel()
        val q = MusicStreaming.quality
        aheadJob = AppState.scope.launch {
            for (item in items) {
                if (!isActive || !MusicStreaming.isOnline || item.isAudiobook) continue
                if (fetch(item, q, c) != null) onSaved(item.id)
            }
        }
    }

    fun trim() {
        val limit = MusicStreaming.cacheLimitMb.toLong() * 1_048_576
        val all = files().sortedBy { it.file.lastModified() }.toMutableList()
        var total = all.sumOf { it.file.length() }
        val it = all.iterator()
        while (total > limit && it.hasNext()) {
            val f = it.next()
            if (f.itemId in keep) continue
            total -= f.file.length(); f.file.delete()
        }
        usedBytes = total
    }

    fun clear() {
        aheadJob?.cancel(); smartJob?.cancel()
        files().filter { it.itemId !in keep }.forEach { it.file.delete() }
        refreshSize()
    }

    /** On Wi‑Fi, save favorites, most played and recently played songs (at most every 6 hours). */
    fun smartFill(c: JellyfinClient) {
        val net = MusicStreaming
        if (!net.smartCache || !net.isOnline || net.onCellular || smartJob?.isActive == true) return
        val last = Prefs.string("huefin.music.smartAt")?.toLongOrNull() ?: 0L
        if (System.currentTimeMillis() - last < 6 * 3_600_000L) return
        Prefs.set("huefin.music.smartAt", System.currentTimeMillis().toString())
        val q = net.cacheQuality
        smartJob = AppState.scope.launch {
            refreshSize()
            val songs = (c.songs(null, "Random", filters = "IsFavorite", limit = 60) +
                c.songs(null, "PlayCount", limit = 60) +
                c.songs(null, "DatePlayed", filters = "IsPlayed", limit = 60)).distinctBy { it.id }
            val room = net.cacheLimitMb.toLong() * 1_048_576 * 8 / 10
            for (s in songs) {
                if (!isActive || !net.isOnline || net.onCellular || usedBytes >= room) break
                fetch(s, q, c)
            }
        }
    }
}
