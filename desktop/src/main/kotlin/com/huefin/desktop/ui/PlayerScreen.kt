package com.huefin.desktop.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.VolumeOff
import androidx.compose.material.icons.automirrored.filled.VolumeUp
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.onPointerEvent
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.focus.focusRequester
import androidx.compose.foundation.focusable
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.key.key
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.huefin.desktop.core.AppState
import com.huefin.desktop.player.PlayerController
import com.huefin.desktop.player.SyncPlay
import kotlinx.coroutines.delay

private fun clock(ms: Long): String { val s = ms / 1000; return if (s >= 3600) "%d:%02d:%02d".format(s / 3600, s / 60 % 60, s % 60) else "%d:%02d".format(s / 60, s % 60) }

/**
 * Full-window player. The picture is a native window the Huefin Engine draws into with Direct3D 11 (that's what lets
 * HDR reach the screen). Compose can't paint over a native window, so the controls live in a see-through window
 * that sits exactly on top of it and follows the main window around.
 */
@Composable
fun PlayerScreen(p: PlayerController) {
    Box(Modifier.fillMaxSize().background(Color.Black)) {
        androidx.compose.ui.awt.SwingPanel(background = Color.Black, modifier = Modifier.fillMaxSize(),
            factory = { VideoHost { p.attachWindow(it) } })
    }
    Nav.awtWindow?.let { owner -> OverlayWindow(owner) { PlayerControls(p) } }
}

/** The native window mpv draws into. */
private class VideoHost(private val onHandle: (Long) -> Unit) : java.awt.Canvas() {
    init { background = java.awt.Color.BLACK }
    override fun addNotify() {
        super.addNotify()
        runCatching { onHandle(com.sun.jna.Native.getComponentID(this)) }
    }
}

/** A borderless, see-through window kept exactly over the main window's content, for the player controls. */
@Composable
private fun OverlayWindow(owner: java.awt.Window, content: @Composable () -> Unit) {
    val latest by rememberUpdatedState(content)
    DisposableEffect(owner) {
        val d = androidx.compose.ui.awt.ComposeDialog(owner, java.awt.Dialog.ModalityType.MODELESS)
        d.isUndecorated = true
        d.isTransparent = true
        d.isResizable = false
        d.title = "Huefin"
        d.setContent {
            HuefinTheme(dark = true, seeThrough = true) { CompositionLocalProvider(LocalWidthClass provides WidthClass.Expanded) {
                // The player's keyboard shortcuts work while this window has focus, same as in the main window.
                val focus = remember { androidx.compose.ui.focus.FocusRequester() }
                Box(Modifier.fillMaxSize().focusRequester(focus).focusable()
                    .onPreviewKeyEvent { e -> e.type == androidx.compose.ui.input.key.KeyEventType.KeyDown && Nav.playerKey(e.key) }) {
                    latest()
                    // The window's sides and bottom corners resize it while something plays, too (windowed only).
                    ResizeEdges()
                }
                LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
            } }
        }
        val pane = (owner as? javax.swing.RootPaneContainer)?.contentPane
        fun sync() {
            val c: java.awt.Component = pane ?: owner
            if (!c.isShowing) return
            val at = c.locationOnScreen
            val r = java.awt.Rectangle(at.x, at.y, c.width, c.height)
            if (d.bounds != r) d.bounds = r
        }
        val follow = object : java.awt.event.ComponentAdapter() {
            override fun componentMoved(e: java.awt.event.ComponentEvent?) = sync()
            override fun componentResized(e: java.awt.event.ComponentEvent?) = sync()
        }
        owner.addComponentListener(follow); pane?.addComponentListener(follow)
        val timer = javax.swing.Timer(300) { sync() }.apply { start() }
        sync()
        d.isVisible = true
        d.toFront()
        onDispose {
            timer.stop(); owner.removeComponentListener(follow); pane?.removeComponentListener(follow)
            d.isVisible = false; d.dispose()
        }
    }
}

@OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
@Composable
private fun PlayerControls(p: PlayerController) {
    var lastMove by remember { mutableStateOf(System.currentTimeMillis()) }
    var now by remember { mutableStateOf(System.currentTimeMillis()) }
    var menuOpen by remember { mutableStateOf(false) }
    var scrubbing by remember { mutableStateOf(false) }
    var watchTogether by remember { mutableStateOf(false) }
    var streamInfo by remember { mutableStateOf(false) }
    // Where the mouse pointer is on the screen, checked 4 times a second: moving it anywhere over Huefin brings the
    // controls back, even when Windows hands the mouse to the video picture instead of this see-through window.
    var lastScreenPointer by remember { mutableStateOf<java.awt.Point?>(null) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(250); now = System.currentTimeMillis()
            val at = runCatching { java.awt.MouseInfo.getPointerInfo()?.location }.getOrNull()
            if (at != null && lastScreenPointer != null && at != lastScreenPointer && java.awt.KeyboardFocusManager.getCurrentKeyboardFocusManager().activeWindow != null) { lastMove = now; p.userActivity() }
            lastScreenPointer = at
        }
    }
    // Controls hide 5 s after the last mouse move, click, scroll or key, playing or paused. They stay while a menu is
    // open, while scrubbing and while "Are you still watching?" is up; once that ends the 5 s start again.
    val busy = menuOpen || scrubbing || watchTogether || streamInfo || p.loading || p.error != null || p.stillWatchingIn != null
    LaunchedEffect(busy) { if (!busy) lastMove = System.currentTimeMillis() }
    val show = busy || now - maxOf(lastMove, p.lastKeyAt) < 5000
    // Almost-clear (not fully clear) so Windows still sends the mouse here rather than to the video underneath.
    // Where the mouse really is: Compose also sends "moves" when the screen changes under a still mouse, so only a
    // real change of position counts (otherwise the controls fading out would bring themselves straight back).
    var lastPointer by remember { mutableStateOf<Offset?>(null) }
    val noPointer = remember { PointerIcon(java.awt.Toolkit.getDefaultToolkit().createCustomCursor(
        java.awt.image.BufferedImage(1, 1, java.awt.image.BufferedImage.TYPE_INT_ARGB), java.awt.Point(0, 0), "none")) }
    Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.004f))
        .onPointerEvent(PointerEventType.Move) { e ->
            val at = e.changes.firstOrNull()?.position
            if (at != null && at != lastPointer) {
                lastMove = System.currentTimeMillis()
                if (lastPointer != null) p.userActivity()
            }
            lastPointer = at
        }
        .onPointerEvent(PointerEventType.Press) { lastMove = System.currentTimeMillis(); p.userActivity() }
        .onPointerEvent(PointerEventType.Scroll) { lastMove = System.currentTimeMillis(); p.userActivity() }
        // The mouse pointer hides with the controls and comes back as soon as it moves.
        .pointerHoverIcon(if (show) PointerIcon.Default else noPointer)
        .pointerInput(Unit) { detectTapGestures(onDoubleTap = { Nav.toggleFullscreen() }, onTap = { if (p.stillWatchingIn == null) p.togglePlay(); lastMove = System.currentTimeMillis() }) }) {
        if (p.item.isAudio && !p.loading && p.error == null) {
            RemoteImage(AppState.client?.albumArtURL(p.item, 800), Modifier.align(Alignment.Center).size(420.dp).clip(RoundedCornerShape(24.dp)))
        }
        if (p.loading && p.error == null) CircularProgressIndicator(Modifier.align(Alignment.Center).size(56.dp), color = Color.White)
        if (p.groupPaused && SyncPlay.groupId != null && !p.loading && p.error == null) {
            Row(Modifier.align(Alignment.Center).clip(RoundedCornerShape(18.dp)).background(HueNight.card.copy(alpha = 0.92f)).padding(horizontal = 20.dp, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.Groups, null, tint = Hue.coral)
                Text("  Paused by Watch Together — press Play to start everyone", fontWeight = FontWeight.SemiBold)
            }
        }
        p.error?.let { e ->
            Column(Modifier.align(Alignment.Center).clip(RoundedCornerShape(22.dp)).background(HueNight.card).padding(28.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Icon(Icons.Filled.Warning, null, Modifier.size(40.dp), tint = Hue.sun)
                Text("Couldn't play this", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 8.dp))
                Text(e, color = HueNight.secondaryText, modifier = Modifier.padding(vertical = 8.dp).widthIn(max = 420.dp))
                SoftButton({ p.close() }) { Text("Close") }
            }
        }

        // Skip intro / up next.
        val skip = p.activeSkip
        Column(Modifier.align(Alignment.BottomEnd).padding(end = 32.dp, bottom = if (show) 130.dp else 40.dp), horizontalAlignment = Alignment.End) {
            if (skip != null) SectionHue(Hue.coral) { HueButton({ p.skipSegment() }) { Text(p.skipLabel); Icon(Icons.Filled.SkipNext, null) } }
            val next = p.nextEpisode
            if (p.upNextIn != null && next != null) {
                Row(Modifier.clip(RoundedCornerShape(18.dp)).background(HueNight.card.copy(alpha = 0.95f)).padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    RemoteImage(AppState.client?.landscapeURL(next, 400), Modifier.size(160.dp, 90.dp).clip(RoundedCornerShape(10.dp)))
                    Column(Modifier.padding(horizontal = 14.dp).widthIn(max = 260.dp)) {
                        Eyebrow("Up next in ${p.upNextIn}", Hue.coral)
                        Text(next.episodeLabel ?: next.displayTitle, fontWeight = FontWeight.SemiBold, maxLines = 2)
                        Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            SectionHue(Hue.coral) { HueButton({ p.playNext() }) { Text("Play now") } }
                            TextButton({ p.dismissUpNext() }) { Text("Keep watching") }
                        }
                    }
                }
            }
        }

        // While the controls are hidden, the top of the picture still moves the window when dragged.
        Box(Modifier.align(Alignment.TopCenter).fillMaxWidth().height(96.dp).dragMovesWindow())

        AnimatedVisibility(show, Modifier.fillMaxSize(), enter = fadeIn(), exit = fadeOut()) {
            Box(Modifier.fillMaxSize()) {
                // Top bar.
                // Drag any empty part of it to move the window, like a title bar (the picture follows).
                Row(Modifier.fillMaxWidth().background(Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.75f), Color.Transparent))).dragMovesWindow().padding(20.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    IconButton({ p.close() }) { Icon(Icons.Filled.Close, "Close (Esc)") }
                    Column(Modifier.weight(1f).padding(start = 8.dp)) {
                        Text(p.item.displayTitle, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                        (p.item.episodeLabel ?: p.item.artistLine)?.let { Text(it, color = HueNight.secondaryText) }
                    }
                    Column(Modifier.padding(end = 12.dp), horizontalAlignment = Alignment.End) {
                        Text(p.method, style = MaterialTheme.typography.labelMedium, color = HueNight.secondaryText)
                        if (p.pictureInfo.isNotEmpty()) Text(p.pictureInfo, style = MaterialTheme.typography.labelSmall, color = HueNight.secondaryText)
                    }
                    if (!p.isLive) SpeedMenu(p) { menuOpen = it }
                    if (p.chapters.size > 1) ChapterMenu(p) { menuOpen = it }
                    if (!p.isLive) QualityMenu(p) { menuOpen = it }
                    TrackMenu(p) { menuOpen = it }
                    SleepMenu(p, now) { menuOpen = it }
                    MoreMenu(p, onWatchTogether = { watchTogether = true }, onStreamInfo = { streamInfo = true }) { menuOpen = it }
                    if (!Nav.appFullscreen) IconButton({ Nav.toggleFullscreen() }) { Icon(Icons.Filled.Fullscreen, "Full screen (F)") }
                }
                // Bottom controls.
                Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth().background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.8f))))
                    .padding(horizontal = 28.dp, vertical = 18.dp)) {
                    if (!p.isLive) {
                        var drag by remember { mutableStateOf<Float?>(null) }
                        val len = p.lengthMs.coerceAtLeast(1)
                        // Scrubbing previews from the server's trickplay images.
                        var thumbs by remember(p.item.id) { mutableStateOf<TrickplayThumbs?>(null) }
                        LaunchedEffect(p.item.id) { thumbs = AppState.client?.let { TrickplayThumbs.load(it, p.item.id) } }
                        var thumb by remember { mutableStateOf<androidx.compose.ui.graphics.ImageBitmap?>(null) }
                        val dragMs = drag?.let { (it * len).toLong() }
                        LaunchedEffect(dragMs?.div(2000), thumbs) { thumb = if (dragMs != null) thumbs?.thumbnail(dragMs) else null }
                        BoxWithConstraints(Modifier.fillMaxWidth()) {
                            if (drag != null && dragMs != null) {
                                val bubbleW = 240.dp
                                val x = (maxWidth * drag!! - bubbleW / 2).coerceIn(0.dp, (maxWidth - bubbleW).coerceAtLeast(0.dp))
                                TrickplayBubble(thumb, clock(dragMs), Modifier.width(bubbleW).offset(x = x, y = if (thumb != null) (-170).dp else (-36).dp))
                            }
                            Slider(drag ?: (p.positionMs.toFloat() / len), { drag = it; scrubbing = true }, onValueChangeFinished = { drag?.let { p.seekTo((it * len).toLong()) }; drag = null; scrubbing = false },
                                colors = SliderDefaults.colors(thumbColor = Color.White, activeTrackColor = Hue.coral, inactiveTrackColor = Color.White.copy(alpha = 0.25f)))
                        }
                    }
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        if (!p.isLive) IconButton({ p.seekBy(-10) }) { Icon(Icons.Filled.Replay10, "Back 10 seconds") }
                        Box(Modifier.size(56.dp).clip(CircleShape).background(Hue.paper).clickable { p.togglePlay() }, Alignment.Center) {
                            Icon(if (p.playing) Icons.Filled.Pause else Icons.Filled.PlayArrow, if (p.playing) "Pause" else "Play", Modifier.size(32.dp), tint = Hue.ink)
                        }
                        if (!p.isLive) IconButton({ p.seekBy(30) }) { Icon(Icons.Filled.Forward30, "Forward 30 seconds") }
                        if (p.nextEpisode != null) IconButton({ p.playNext() }) { Icon(Icons.Filled.SkipNext, "Next episode") }
                        Spacer(Modifier.width(12.dp))
                        if (p.isLive) Text("LIVE", Modifier.clip(RoundedCornerShape(6.dp)).background(Hue.coral).padding(horizontal = 8.dp, vertical = 3.dp), color = Hue.ink, fontWeight = FontWeight.Black)
                        else Text("${clock(p.positionMs)} / ${clock(p.lengthMs)}", style = MaterialTheme.typography.bodyMedium)
                        Spacer(Modifier.weight(1f))
                        IconButton({ p.toggleMute() }) { Icon(if (p.muted || p.volume == 0) Icons.AutoMirrored.Filled.VolumeOff else Icons.AutoMirrored.Filled.VolumeUp, "Mute (M)") }
                        Slider(p.volume.toFloat(), { p.changeVolume(it.toInt()) }, Modifier.width(140.dp), valueRange = 0f..200f,
                            colors = SliderDefaults.colors(thumbColor = Color.White, activeTrackColor = Color.White, inactiveTrackColor = Color.White.copy(alpha = 0.25f)))
                        Text("${p.volume}%", style = MaterialTheme.typography.labelSmall, color = HueNight.secondaryText, modifier = Modifier.width(44.dp))
                    }
                }
            }
        }
        p.stillWatchingIn?.let { left -> StillWatchingCard(p, left, Modifier.align(Alignment.Center)) }
    }
    if (watchTogether) WatchTogetherDialog(p) { watchTogether = false }
    if (streamInfo) StreamInfoDialog(p) { streamInfo = false }
}

/** A header line inside a player menu. */
@Composable
private fun MenuHeader(text: String) =
    Text(text, Modifier.padding(horizontal = 14.dp, vertical = 6.dp), style = MaterialTheme.typography.labelMedium, color = HueNight.secondaryText)

private fun checked(on: Boolean, label: String) = (if (on) "✓  " else "     ") + label

/** Playback speed, like the iPhone app (0.5× to 2×). */
@Composable
private fun SpeedMenu(p: PlayerController, onOpen: (Boolean) -> Unit) {
    var open by remember { mutableStateOf(false) }
    fun label(s: Double) = if (s == 1.0) "Normal" else "${"%.2f".format(java.util.Locale.US, s).trimEnd('0').trimEnd('.')}×"
    Box {
        IconButton({ open = true; onOpen(true) }) { Icon(Icons.Filled.Speed, "Speed · ${label(p.speed)}", tint = if (p.speed != 1.0) Hue.sun else Color.White) }
        DropdownMenu(open, { open = false; onOpen(false) }) {
            MenuHeader("Speed")
            listOf(0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0).forEach { s ->
                DropdownMenuItem({ Text(checked(s == p.speed, label(s))) }, { p.changeSpeed(s); open = false; onOpen(false) })
            }
        }
    }
}

/** Jump to a chapter. */
@Composable
private fun ChapterMenu(p: PlayerController, onOpen: (Boolean) -> Unit) {
    var open by remember { mutableStateOf(false) }
    val current = p.chapters.indexOfLast { it.start * 1000 <= p.positionMs + 500 }
    Box {
        IconButton({ open = true; onOpen(true) }) { Icon(Icons.Filled.Bookmarks, "Chapters") }
        DropdownMenu(open, { open = false; onOpen(false) }, Modifier.heightIn(max = 520.dp)) {
            MenuHeader("Chapters")
            p.chapters.forEachIndexed { i, ch ->
                val name = ch.name?.takeIf { it.isNotBlank() } ?: "Chapter ${i + 1}"
                DropdownMenuItem({ Text(checked(i == current, "$name  ·  ${clock((ch.start * 1000).toLong())}")) },
                    { p.seekTo((ch.start * 1000).toLong()); open = false; onOpen(false) })
            }
        }
    }
}

/** Which version plays (4K, 1080p, ...) and a quality limit for this video, like the iPhone app. */
@Composable
private fun QualityMenu(p: PlayerController, onOpen: (Boolean) -> Unit) {
    var open by remember { mutableStateOf(false) }
    fun pick(action: () -> Unit) { action(); open = false; onOpen(false) }
    Box {
        IconButton({ open = true; onOpen(true) }) { Icon(Icons.Filled.HighQuality, "Quality", tint = if (p.qualityCap != null) Hue.sun else Color.White) }
        DropdownMenu(open, { open = false; onOpen(false) }, Modifier.heightIn(max = 560.dp)) {
            if (p.versions.size > 1) {
                MenuHeader("Version")
                p.versions.forEach { v ->
                    val res = v.videoStream?.let { s -> s.height?.let { h -> if (h >= 2000) "4K" else if (h >= 1000) "1080p" else if (h >= 700) "720p" else "${h}p" } }
                    val name = v.name?.takeIf { it.isNotBlank() } ?: res ?: "Version"
                    val extra = listOfNotNull(res?.takeIf { it !in name }, v.bitrate?.let { "%.0f Mbps".format(java.util.Locale.US, it / 1_000_000.0) }).joinToString(" · ")
                    DropdownMenuItem({ Text(checked(v.id == p.versionId, if (extra.isEmpty()) name else "$name  ·  $extra")) }, { pick { p.chooseVersion(v.id) } })
                }
                HorizontalDivider()
            }
            MenuHeader("Quality")
            DropdownMenuItem({ Text(checked(p.qualityCap == null, "Your setting (%.0f Mbps)".format(java.util.Locale.US, AppState.playbackBitrate / 1_000_000.0))) }, { pick { p.chooseQuality(null) } })
            DropdownMenuItem({ Text(checked(p.qualityCap == 1_000_000_000, "Original (no limit)")) }, { pick { p.chooseQuality(1_000_000_000) } })
            PlayerController.Quality.limits.forEach { b ->
                DropdownMenuItem({ Text(checked(p.qualityCap == b, PlayerController.Quality.qualityLabel(b))) }, { pick { p.chooseQuality(b) } })
            }
            Text("Lower limits make the server convert the video, for slow connections.", Modifier.padding(horizontal = 14.dp, vertical = 6.dp).widthIn(max = 300.dp),
                style = MaterialTheme.typography.labelSmall, color = HueNight.secondaryText)
        }
    }
}

/** Watch Together, Stream info and a playback report. */
@Composable
private fun MoreMenu(p: PlayerController, onWatchTogether: () -> Unit, onStreamInfo: () -> Unit, onOpen: (Boolean) -> Unit) {
    var open by remember { mutableStateOf(false) }
    fun pick(action: () -> Unit) { action(); open = false; onOpen(false) }
    Box {
        IconButton({ open = true; onOpen(true) }) { Icon(Icons.Filled.MoreVert, "More") }
        DropdownMenu(open, { open = false; onOpen(false) }) {
            if (!p.isLive) DropdownMenuItem({ Text(if (com.huefin.desktop.player.SyncPlay.groupId == null) "Watch Together" else "Watch Together · On") },
                { pick(onWatchTogether) }, leadingIcon = { Icon(Icons.Filled.Groups, null) })
            DropdownMenuItem({ Text("Stream info") }, { pick(onStreamInfo) }, leadingIcon = { Icon(Icons.Filled.Info, null) })
            DropdownMenuItem({ Text(if (p.reportSent) "Report sent" else "Send a playback report") }, { pick { p.sendReport() } },
                leadingIcon = { Icon(if (p.reportSent) Icons.Filled.Check else Icons.AutoMirrored.Filled.Send, null) }, enabled = !p.reportSent)
        }
    }
}

@Composable
private fun StreamInfoDialog(p: PlayerController, onDismiss: () -> Unit) {
    AlertDialog(onDismiss, confirmButton = { TextButton(onDismiss) { Text("Done") } }, title = { Text("Stream info") }, text = {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            (p.sourceInfo + listOfNotNull(p.pictureInfo.takeIf { it.isNotEmpty() }?.let { "Picture" to it }, "Speed" to "${p.speed}×")).forEach { (k, v) ->
                Row { Text(k, Modifier.width(120.dp), color = HueNight.secondaryText); Text(v) }
            }
        }
    })
}

/** After a few episodes in a row (or hours of live TV) with nobody touching anything. Stops by itself after a minute. */
@Composable
private fun StillWatchingCard(p: PlayerController, secondsLeft: Int, modifier: Modifier) {
    Column(modifier.clip(RoundedCornerShape(22.dp)).background(HueNight.card).padding(28.dp).widthIn(max = 440.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text("Are you still watching?", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
        Text(if (p.isLive) "${p.item.displayTitle} has been on for a while. Playback stops in $secondsLeft s."
             else "Playback stops in $secondsLeft s.", color = HueNight.secondaryText)
        Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            SectionHue(Hue.coral) { HueButton({ p.keepWatching() }) { Text("Continue") } }
            SoftButton({ p.stopWatching() }) { Text("Stop") }
        }
        Text("Enter to continue · Esc to stop", style = MaterialTheme.typography.labelSmall, color = HueNight.secondaryText)
    }
}

/** Sleep timer: pause after a while (a live channel closes), or stop at the end of this episode. */
@Composable
private fun SleepMenu(p: PlayerController, now: Long, onOpen: (Boolean) -> Unit) {
    var open by remember { mutableStateOf(false) }
    fun pick(action: () -> Unit) { action(); open = false; onOpen(false) }
    val endLabel = "End of this ${if (p.item.type == "Episode") "episode" else "video"}"
    Box {
        Row(verticalAlignment = Alignment.CenterVertically) {
            p.sleepAt?.let { at -> Text("Sleep in ${((at - now) / 60_000 + 1).coerceAtLeast(1)} min", style = MaterialTheme.typography.labelMedium, color = HueNight.secondaryText) }
            if (p.sleepAtEnd) Text("Stops at the end", style = MaterialTheme.typography.labelMedium, color = HueNight.secondaryText)
            IconButton({ open = true; onOpen(true) }) {
                Icon(Icons.Filled.Bedtime, "Sleep timer", tint = if (p.sleepAt != null || p.sleepAtEnd) Hue.sun else Color.White)
            }
        }
        DropdownMenu(open, { open = false; onOpen(false) }) {
            Text("Sleep timer", Modifier.padding(horizontal = 14.dp, vertical = 6.dp), style = MaterialTheme.typography.labelMedium, color = HueNight.secondaryText)
            DropdownMenuItem({ Text((if (p.sleepAt == null && !p.sleepAtEnd) "✓  " else "     ") + "Off") }, { pick { p.setSleepTimer(null) } })
            listOf(15, 30, 45, 60, 90).forEach { n -> DropdownMenuItem({ Text("     $n minutes") }, { pick { p.setSleepTimer(n) } }) }
            if (!p.isLive) DropdownMenuItem({ Text((if (p.sleepAtEnd) "✓  " else "     ") + endLabel) }, { pick { p.setSleepAtEnd() } })
        }
    }
}

@Composable
private fun TrackMenu(p: PlayerController, onOpen: (Boolean) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        IconButton({ open = true; onOpen(true) }) { Icon(Icons.Filled.ClosedCaption, "Audio and subtitles") }
        DropdownMenu(open, { open = false; onOpen(false) }, Modifier.heightIn(max = 520.dp)) {
            Text("Audio", Modifier.padding(horizontal = 14.dp, vertical = 6.dp), style = MaterialTheme.typography.labelMedium, color = HueNight.secondaryText)
            p.audioTracks.forEach { t -> DropdownMenuItem({ Text((if (t.id == p.audioTrack) "✓  " else "     ") + t.label) }, { p.userPickedAudio(t); open = false; onOpen(false) }) }
            HorizontalDivider()
            DropdownMenuItem({ Text((if (p.nightMode) "✓  " else "     ") + "Night mode (dialogue boost)") }, { p.toggleNightMode() })
            Text("Audio sync · " + syncLabel(p.audioDelay), Modifier.padding(horizontal = 14.dp, vertical = 6.dp),
                style = MaterialTheme.typography.labelMedium, color = HueNight.secondaryText)
            Row(Modifier.padding(horizontal = 10.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(-0.25, -0.05).forEach { d -> OutlinedButton({ p.changeAudioDelay(p.audioDelay + d) }) { Text("%.2f".format(d).replace("-", "−")) } }
                OutlinedButton({ p.changeAudioDelay(0.0) }, enabled = p.audioDelay != 0.0) { Text("Reset") }
                listOf(0.05, 0.25).forEach { d -> OutlinedButton({ p.changeAudioDelay(p.audioDelay + d) }) { Text("+%.2f".format(d)) } }
            }
            HorizontalDivider()
            Text("Subtitles", Modifier.padding(horizontal = 14.dp, vertical = 6.dp), style = MaterialTheme.typography.labelMedium, color = HueNight.secondaryText)
            DropdownMenuItem({ Text((if (p.subtitleTrack < 0) "✓  " else "     ") + "Off") }, { p.userPickedSubtitle(null); open = false; onOpen(false) })
            p.subtitleTracks.forEach { t -> DropdownMenuItem({ Text((if (t.id == p.subtitleTrack) "✓  " else "     ") + t.label) }, { p.userPickedSubtitle(t); open = false; onOpen(false) }) }
            HorizontalDivider()
            // Subtitle timing: the menu stays open so you can keep nudging while the video plays.
            Text("Subtitle timing · " + syncLabel(p.subtitleDelay) + "   (G / H keys)", Modifier.padding(horizontal = 14.dp, vertical = 6.dp),
                style = MaterialTheme.typography.labelMedium, color = HueNight.secondaryText)
            Row(Modifier.padding(horizontal = 10.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(-0.5, -0.1).forEach { d -> OutlinedButton({ p.changeSubtitleDelay(p.subtitleDelay + d) }) { Text("%.1f".format(d).replace("-", "−")) } }
                OutlinedButton({ p.changeSubtitleDelay(0.0) }, enabled = p.subtitleDelay != 0.0) { Text("Reset") }
                listOf(0.1, 0.5).forEach { d -> OutlinedButton({ p.changeSubtitleDelay(p.subtitleDelay + d) }) { Text("+%.1f".format(d)) } }
            }
            Text("Too early? Press +. Too late? Press −.", Modifier.padding(horizontal = 14.dp, vertical = 4.dp),
                style = MaterialTheme.typography.labelSmall, color = HueNight.secondaryText)
        }
    }
}

private fun syncLabel(d: Double): String {
    if (d == 0.0) return "in sync"
    val v = kotlin.math.abs(d)
    val n = if (Math.round(v * 100) % 10 == 0L) "%.1f".format(v) else "%.2f".format(v)
    return "${if (d > 0) "+" else "−"}$n s ${if (d > 0) "later" else "earlier"}"
}
