package com.huefin.desktop

import androidx.compose.ui.input.key.Key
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
        // Opens full screen: a borderless window covering the whole screen (no title bar, over the taskbar). A bar
        // slides down from the top edge when the pointer goes there. "Window" on that bar (or F11) switches to a
        // normal window, remembered. Switching makes the window again (Windows can't add or remove a title bar
        // on a window that's showing). Not Windows' exclusive full-screen mode, so the player's controls window
        // can still sit on top.
        val full = Nav.appFullscreen
        androidx.compose.runtime.key(full) {
        val screen = remember { java.awt.GraphicsEnvironment.getLocalGraphicsEnvironment().defaultScreenDevice.defaultConfiguration.bounds }
        val state = if (full) rememberWindowState(placement = WindowPlacement.Floating,
                position = WindowPosition(screen.x.dp, screen.y.dp), size = DpSize(screen.width.dp, screen.height.dp))
            else rememberWindowState(size = DpSize(1360.dp, 860.dp), position = WindowPosition.PlatformDefault, placement = WindowPlacement.Maximized)
        Nav.window = state
        Window(onCloseRequest = { Nav.player?.close(); exitApplication() }, state = state, title = "Huefin",
            undecorated = full, resizable = !full,
            icon = painterResource("huefin.png"),
            onPreviewKeyEvent = { e ->
                if (e.type != KeyEventType.KeyDown) return@Window false
                val p = Nav.player
                when {
                    p != null -> Nav.playerKey(e.key)
                    e.key == Key.F11 -> { Nav.changeAppFullscreen(!Nav.appFullscreen); true }
                    e.key == Key.Escape && Nav.canGoBack -> { Nav.back(); true }
                    else -> false
                }
            }) {
            window.minimumSize = java.awt.Dimension(900, 600)
            Nav.awtWindow = window
            LaunchedEffect(window) {
                window.addWindowFocusListener(object : java.awt.event.WindowFocusListener {
                    override fun windowGainedFocus(e: java.awt.event.WindowEvent?) { Nav.focused = true }
                    override fun windowLostFocus(e: java.awt.event.WindowEvent?) { Nav.focused = false }
                })
            }
            HuefinRoot()
        }
        }
    }
}
