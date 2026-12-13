package com.huefin.desktop

import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.isCtrlPressed
import androidx.compose.ui.input.key.isMetaPressed
import androidx.compose.ui.input.key.isAltPressed
import androidx.compose.ui.input.key.utf16CodePoint
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.type
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.WindowPlacement
import androidx.compose.ui.window.WindowPosition
import androidx.compose.ui.window.application
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.window.rememberWindowState
import coil3.ImageLoader
import coil3.SingletonImageLoader
import coil3.disk.DiskCache
import coil3.memory.MemoryCache
import coil3.request.crossfade
import com.huefin.desktop.core.AppState
import com.huefin.desktop.ui.HuefinRoot
import com.huefin.desktop.ui.Nav
import com.huefin.desktop.ui.NativeFrame
import com.huefin.desktop.ui.WindowFrame
import okio.Path.Companion.toOkioPath
import java.io.File

fun main() {
    com.huefin.desktop.downloads.DownloadManager.init()
    AppState.init()
    SingletonImageLoader.setSafe { ctx ->
        ImageLoader.Builder(ctx)
            .memoryCache { MemoryCache.Builder().maxSizePercent(ctx, 0.25).build() }
            .diskCache { DiskCache.Builder().directory(File(System.getProperty("user.home"), ".huefin/images").toOkioPath()).maxSizeBytes(300L * 1024 * 1024).build() }
            .crossfade(true)
            .build()
    }
    application {
        // No Windows title bar, ever: full screen (the whole monitor) or a normal-sized window, both borderless, so
        // all of Huefin shows. A bar slides down from the top edge with minimise, full screen/window and close, and
        // drags the window around; the sides and bottom corners resize it (WindowFrame). Not Windows' exclusive
        // full-screen mode, so the player's controls window can sit on top.
        val start = remember { WindowFrame.startBounds() }
        val state = rememberWindowState(placement = WindowPlacement.Floating,
            position = WindowPosition(start.x.dp, start.y.dp), size = DpSize(start.width.dp, start.height.dp))
        Nav.window = state
        Window(onCloseRequest = { Nav.player?.close(); exitApplication() }, state = state, title = "Huefin",
            undecorated = true,
            icon = painterResource("huefin.png"),
            // A letter typed anywhere but the player (and not into a text box, which takes it first) opens
            // Spotlight with that letter already searched for.
            onKeyEvent = { e ->
                val ch = e.utf16CodePoint.toChar()
                if (e.type == KeyEventType.KeyDown && Nav.player == null && !com.huefin.desktop.ui.Look.searchOpen &&
                    com.huefin.desktop.core.AppState.client != null && ch.isLetter() && !e.isCtrlPressed && !e.isAltPressed && !e.isMetaPressed) {
                    com.huefin.desktop.ui.Look.searchFrom(ch); true
                } else false
            },
            onPreviewKeyEvent = { e ->
                if (e.type != KeyEventType.KeyDown) return@Window false
                val p = Nav.player
                when {
                    p != null -> Nav.playerKey(e.key)
                    e.key == Key.F11 -> { Nav.changeAppFullscreen(!Nav.appFullscreen); true }
                    e.key == Key.K && (e.isCtrlPressed || e.isMetaPressed) -> { com.huefin.desktop.ui.Look.searchOpen = !com.huefin.desktop.ui.Look.searchOpen; true }
                    e.key == Key.Escape && com.huefin.desktop.ui.Look.searchOpen -> { com.huefin.desktop.ui.Look.searchOpen = false; true }
                    e.key == Key.Escape && Nav.canGoBack -> { Nav.back(); true }
                    else -> false
                }
            }) {
            window.minimumSize = java.awt.Dimension(900, 600)
            Nav.awtWindow = window
            LaunchedEffect(window) {
                // Windows: snapping, Win + arrow keys and Windows' own resizing for the borderless window.
                NativeFrame.install(window)
                window.addComponentListener(object : java.awt.event.ComponentAdapter() {
                    override fun componentMoved(e: java.awt.event.ComponentEvent?) = WindowFrame.windowChanged()
                    override fun componentResized(e: java.awt.event.ComponentEvent?) = WindowFrame.windowChanged()
                })
                window.addWindowFocusListener(object : java.awt.event.WindowFocusListener {
                    override fun windowGainedFocus(e: java.awt.event.WindowEvent?) { Nav.focused = true }
                    override fun windowLostFocus(e: java.awt.event.WindowEvent?) { Nav.focused = false }
                })
            }
            HuefinRoot()
        }
    }
}
