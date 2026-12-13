package com.huefin.desktop.ui

import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.ui.input.pointer.PointerType
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.dp
import com.huefin.desktop.core.Prefs
import java.awt.Cursor
import java.awt.MouseInfo
import java.awt.Rectangle

/**
 * Huefin's window has no Windows title bar, full screen or not, so all of the app shows. Full screen covers the
 * whole monitor (taskbar too); windowed is a normal-sized window you move by dragging the bar that slides down from
 * the top edge, and resize from its sides and bottom corners. Both are remembered between launches.
 */
object WindowFrame {
    var full by mutableStateOf(Prefs.bool("appFullscreen", true)); private set
    /** Full screen only while a video plays (F in the player); goes back to the window when the player closes. */
    var forPlayer = false; private set

    private fun window() = Nav.awtWindow
    private fun screen(): Rectangle = window()?.graphicsConfiguration?.bounds
        ?: java.awt.GraphicsEnvironment.getLocalGraphicsEnvironment().defaultScreenDevice.defaultConfiguration.bounds

    /** Where the window was last, windowed (centred 1360×860 the first time), kept on the screen. */
    fun windowedBounds(): Rectangle {
        val s = screen()
        val w = Prefs.int("win.w", 1360).coerceIn(900, s.width); val h = Prefs.int("win.h", 860).coerceIn(600, s.height)
        val x = Prefs.int("win.x", s.x + (s.width - w) / 2).coerceIn(s.x, s.x + s.width - w)
        val y = Prefs.int("win.y", s.y + (s.height - h) / 2).coerceIn(s.y, s.y + s.height - h)
        return Rectangle(x, y, w, h)
    }
    fun startBounds(): Rectangle = if (full) screen() else windowedBounds()

    /** Called when the window moves or changes size: remembers it, while windowed. */
    fun windowChanged() {
        val w = window() ?: return
        if (full || w.width < 300 || aspect != null) return   // the player's video-shaped window isn't the app's window
        if (NativeFrame.isMaximised()) return                 // snapped to the top: keep the size to come back to
        Prefs.set("win.x", w.x); Prefs.set("win.y", w.y); Prefs.set("win.w", w.width); Prefs.set("win.h", w.height)
    }

    fun setFull(on: Boolean, remember: Boolean = true) {
        if (remember) Prefs.set("appFullscreen", on)
        if (on == full) return
        if (!on) forPlayer = false
        full = on
        // Maximised by Windows (snapped to the top)? Back to a normal window first, then Huefin's own size.
        if (NativeFrame.isMaximised()) (window() as? java.awt.Frame)?.extendedState = java.awt.Frame.NORMAL
        NativeFrame.setFullScreen(on)
        window()?.bounds = if (on) screen() else windowedBounds()
        if (!on && aspect != null) { if (appSize == null) appSize = window()?.size; fitToVideo() }
    }

    /** F in the player, or its full screen button. */
    fun togglePlayerFullscreen() {
        if (full && !forPlayer) return   // Huefin already fills the screen
        if (full) setFull(false, remember = false) else { setFull(true, remember = false); forPlayer = true }
    }
    fun playerClosed() {
        // Back from the video-shaped window to the app's own size, centred where the player was.
        val w = window(); val size = appSize
        aspect = null; appSize = null
        w?.minimumSize = APP_MIN
        if (forPlayer) setFull(false, remember = false)
        else if (w != null && !full && size != null) placeCentred(w, size.width, size.height)
    }

    // The player in a window wraps the picture: the window takes the video's shape (no black bars) and keeps it
    // while you resize it. Full screen is unchanged.
    private val APP_MIN = java.awt.Dimension(900, 600)
    private val PLAYER_MIN = java.awt.Dimension(480, 200)
    /** The playing video's width ÷ height, while the player is open. */
    private var aspect: Double? = null
    /** The app window's size before the player reshaped it (put back when the player closes). */
    private var appSize: java.awt.Dimension? = null

    /** The player knows the picture's shape (and again whenever it changes); null for no picture (music). */
    fun playerVideoShape(widthOverHeight: Double?) {
        val w = window() ?: return
        if (widthOverHeight == null || widthOverHeight !in 0.3..5.0) return
        if (aspect == null && !full) appSize = w.size
        aspect = widthOverHeight
        w.minimumSize = PLAYER_MIN
        fitToVideo()
    }

    /** Windowed with a video playing: the window becomes the video's shape, the same width where it fits on screen. */
    private fun fitToVideo() {
        val w = window() ?: return; val a = aspect ?: return
        if (full) return
        val s = screen()
        var width = w.width; var height = Math.round(width / a).toInt()
        if (height > s.height * 0.92) { height = (s.height * 0.92).toInt(); width = Math.round(height * a).toInt() }
        if (width > s.width * 0.96) { width = (s.width * 0.96).toInt(); height = Math.round(width / a).toInt() }
        placeCentred(w, width, height)
    }

    /** New size around the window's current centre, kept on its screen. */
    private fun placeCentred(w: java.awt.Window, width: Int, height: Int) {
        val s = screen()
        val cx = w.x + w.width / 2; val cy = w.y + w.height / 2
        val x = (cx - width / 2).coerceIn(s.x, maxOf(s.x, s.x + s.width - width))
        val y = (cy - height / 2).coerceIn(s.y, maxOf(s.y, s.y + s.height - height))
        w.bounds = Rectangle(x, y, width, height)
        w.validate()
    }

    fun minimise() { (window() as? java.awt.Frame)?.extendedState = java.awt.Frame.ICONIFIED }

    // Moving and resizing by hand (there's no title bar or frame to do it).
    private var grabbedAt: java.awt.Point? = null
    private var grabbedBounds: Rectangle? = null
    fun grab() { grabbedAt = MouseInfo.getPointerInfo()?.location; grabbedBounds = window()?.bounds }

    /**
     * Start moving the window by its top. Full screen, it first drops back to a window (as Windows does when you drag a
     * maximised window's title bar), placed so the pointer keeps the same spot across the top of it.
     */
    fun beginMove() {
        val w = window() ?: return
        if (full) {
            val at = MouseInfo.getPointerInfo()?.location
            val old = w.bounds
            val across = if (at != null && old.width > 0) (at.x - old.x).toDouble() / old.width else 0.5
            setFull(false, remember = !forPlayer)
            if (at != null) w.setLocation(at.x - (across * w.width).toInt(), at.y - 24)
        }
        grab()
    }
    fun dragTo(edges: Set<Edge>) {
        val w = window() ?: return; val at = grabbedAt ?: return; val b = grabbedBounds ?: return
        val now = MouseInfo.getPointerInfo()?.location ?: return
        val dx = now.x - at.x; val dy = now.y - at.y
        if (edges.isEmpty()) { w.setLocation(b.x + dx, b.y + dy); return }
        val min = w.minimumSize
        var x = b.x; var y = b.y; var width = b.width; var height = b.height
        if (Edge.Right in edges) width = (b.width + dx).coerceAtLeast(min.width)
        if (Edge.Bottom in edges) height = (b.height + dy).coerceAtLeast(min.height)
        if (Edge.Left in edges) { width = (b.width - dx).coerceAtLeast(min.width); x = b.x + b.width - width }
        // A video playing in a window keeps its shape: dragging a side or corner sets the width, the bottom the height.
        aspect?.let { a ->
            if (Edge.Left in edges || Edge.Right in edges) height = Math.round(width / a).toInt().coerceAtLeast(min.height)
            else width = Math.round(height * a).toInt().coerceAtLeast(min.width)
            if (Edge.Left in edges) x = b.x + b.width - width
        }
        w.bounds = Rectangle(x, y, width, height)
        w.validate()
    }
    enum class Edge { Left, Right, Bottom }
}

/**
 * Press on this area (anywhere a button or other control didn't take the click) and drag to move the window, like a
 * title bar. A plain click without moving still reaches whatever is underneath (e.g. play/pause in the player).
 */
fun Modifier.dragMovesWindow(topBand: androidx.compose.ui.unit.Dp? = null): Modifier = pointerInput(topBand) {
    awaitEachGesture {
        // requireUnconsumed: a press a button (or anything clickable inside) has taken doesn't move the window.
        val down = awaitFirstDown(requireUnconsumed = true)
        if (down.type != PointerType.Mouse) return@awaitEachGesture
        // [topBand]: only presses near the top of the area count (the empty strip along the top of the window).
        if (topBand != null && down.position.y > topBand.toPx()) return@awaitEachGesture
        var moving = false
        while (true) {
            val ev = awaitPointerEvent()
            val ch = ev.changes.firstOrNull { it.id == down.id } ?: break
            if (!ch.pressed) break
            if (!moving && ch.isConsumed) break   // something inside took this drag (a slider, or a smaller move area)
            if (!moving && (ch.position - down.position).getDistance() > viewConfiguration.touchSlop) {
                moving = true; WindowFrame.beginMove()
                // On Windows, Windows itself does the move from here, so it snaps to edges and corners like any window.
                // (Not while a video plays: that window keeps the picture's shape.)
                if (Nav.player == null && NativeFrame.startMove()) { ch.consume(); return@awaitEachGesture }
            }
            if (moving) { ch.consume(); WindowFrame.dragTo(emptySet()) }
        }
        if (moving) WindowFrame.windowChanged()
    }
}

/** Grab handles along the window's sides and bottom corners, windowed only. */
@Composable
fun ResizeEdges() {
    if (WindowFrame.full) return
    @Composable
    fun handle(m: Modifier, edges: Set<WindowFrame.Edge>, cursor: Int) {
        Box(m.pointerHoverIcon(PointerIcon(Cursor.getPredefinedCursor(cursor)))
            .pointerInput(edges) { detectDragGestures(onDragStart = { WindowFrame.grab() }, onDragEnd = { WindowFrame.windowChanged() }) { c, _ -> c.consume(); WindowFrame.dragTo(edges) } })
    }
    val e = 6.dp
    Box(Modifier.fillMaxSize()) {
        handle(Modifier.align(Alignment.CenterStart).width(e).fillMaxHeight(), setOf(WindowFrame.Edge.Left), Cursor.W_RESIZE_CURSOR)
        handle(Modifier.align(Alignment.CenterEnd).width(e).fillMaxHeight(), setOf(WindowFrame.Edge.Right), Cursor.E_RESIZE_CURSOR)
        handle(Modifier.align(Alignment.BottomCenter).height(e).fillMaxWidth(), setOf(WindowFrame.Edge.Bottom), Cursor.S_RESIZE_CURSOR)
        handle(Modifier.align(Alignment.BottomEnd).size(16.dp), setOf(WindowFrame.Edge.Right, WindowFrame.Edge.Bottom), Cursor.SE_RESIZE_CURSOR)
        handle(Modifier.align(Alignment.BottomStart).size(16.dp), setOf(WindowFrame.Edge.Left, WindowFrame.Edge.Bottom), Cursor.SW_RESIZE_CURSOR)
    }
}
