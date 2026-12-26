package com.huefin.app.playback

import android.content.Context
import android.content.Intent
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import com.huefin.app.core.BaseItem
import com.huefin.app.downloads.DownloadManager
import com.huefin.app.downloads.DownloadState

data class PlaybackRequest(
    val item: BaseItem,
    val startTicks: Long = 0,
    val mediaSourceId: String? = null,
    /** A finished download to play from the phone instead of the server. */
    val localPath: String? = null,
)

/** Opens the full-screen player. */
object Player {
    @Volatile var pending: PlaybackRequest? = null

    /** Goes up each time something finished playing and the server was told where: pages reload what they show about it. */
    var finished by mutableIntStateOf(0); private set
    /** Where things watched since the app opened were left, so Play is right even before a page has reloaded. */
    private val leftAt = java.util.concurrent.ConcurrentHashMap<String, Long>()

    /** Same rule as the server: the first 5% counts as not started, the last 10% as watched. */
    fun left(item: BaseItem, ticks: Long) {
        val total = item.runTimeTicks ?: return
        if (total <= 0) return
        leftAt[item.id] = if (ticks < total * 0.05 || ticks > total * 0.9) 0L else ticks
    }

    fun reported() { finished++ }

    fun play(context: Context, item: BaseItem, startTicks: Long = 0, mediaSourceId: String? = null) {
        val rec = DownloadManager.records[item.id]
        val local = rec?.takeIf { it.state == DownloadState.Completed }?.localPath
        // "Resume" from a page that was opened before the last viewing carries an old spot: use the newer one.
        val wanted = if (startTicks == item.resumeTicks) leftAt[item.id] ?: startTicks else startTicks
        val start = rec?.positionTicks?.takeIf { local != null && it > wanted } ?: wanted
        open(context, PlaybackRequest(item, start, mediaSourceId, local))
    }

    fun open(context: Context, request: PlaybackRequest) {
        AudioPlayer.pauseForVideo()
        pending = request
        context.startActivity(Intent(context, PlayerActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}
