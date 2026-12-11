package com.huefin.desktop.ui

import androidx.compose.foundation.background
import androidx.compose.ui.unit.sp
import androidx.compose.ui.graphics.Brush
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.snapshots.SnapshotStateList
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.WindowPlacement
import androidx.compose.ui.window.WindowState
import com.huefin.desktop.core.AppState
import com.huefin.desktop.core.BaseItem
import com.huefin.desktop.player.PlayerController

private var askedProfiles = false

enum class Tab(val label: String, val icon: ImageVector, val hue: Color) {
    Home("Home", Icons.Filled.Home, Hue.home), Library("Library", Icons.Filled.GridView, Hue.library),
    Live("Live TV", Icons.Filled.LiveTv, Hue.live), Search("Search", Icons.Filled.Search, Hue.search),
    Downloads("Downloads", Icons.Filled.ArrowCircleDown, Hue.downloads),
}

sealed interface Route {
    data object Root : Route
    data class Item(val id: String, val preview: BaseItem? = null) : Route
    data object Settings : Route
    data class Path(val path: String) : Route
}

/** Where you are: a tab, a back stack per tab, and the player on top when something plays. */
object Nav {
    var tab by mutableStateOf(Tab.Home)
    private val stacks = Tab.entries.associateWith { mutableStateListOf<Route>(Route.Root) }
    val stack: SnapshotStateList<Route> get() = stacks.getValue(tab)
    val canGoBack get() = player == null && stack.size > 1
    var player by mutableStateOf<PlayerController?>(null)
    var window: WindowState? = null
    /** The main window itself (the player's controls float in a window owned by it). */
    var awtWindow: java.awt.Window? = null

    fun push(r: Route) { stack.add(r) }
    fun open(item: BaseItem) = push(Route.Item(item.id, item))
    fun back() { if (stack.size > 1) stack.removeAt(stack.lastIndex) }
    fun select(t: Tab) { if (t == tab) { val s = stacks.getValue(t); while (s.size > 1) s.removeAt(s.lastIndex) } else tab = t }
    fun reset() { Tab.entries.forEach { t -> stacks.getValue(t).apply { clear(); add(Route.Root) } }; tab = Tab.Home }

    /** The version (4K, 1080p, ...) picked on a title's page, by item id; Play uses it. */
    val chosenVersions = androidx.compose.runtime.mutableStateMapOf<String, String>()

    fun play(item: BaseItem, startTicks: Long = 0) {
        if (item.isAudio) { com.huefin.desktop.player.AudioPlayer.play(null, listOf(item)); return }
        com.huefin.desktop.player.AudioPlayer.pauseForVideo()
        player?.close()
        val p = PlayerController(item, startTicks, chosenVersions[item.id]) {
            player = null
            WindowFrame.playerClosed()
        }
        player = p
        p.start()
    }

    var focused = true
    /** A Windows notification when Huefin is in the background (Family messages). */
    fun notify(header: String, text: String) {
        if (focused) return
        runCatching {
            if (!java.awt.SystemTray.isSupported()) return
            val tray = java.awt.SystemTray.getSystemTray()
            val icon = tray.trayIcons.firstOrNull() ?: java.awt.TrayIcon(
                javax.imageio.ImageIO.read(Nav::class.java.getResource("/huefin.png")), "Huefin").apply { isImageAutoSize = true; tray.add(this) }
            icon.displayMessage(header, text, java.awt.TrayIcon.MessageType.INFO)
        }
    }

    /** Huefin itself full screen (see WindowFrame): remembered between launches. */
    val appFullscreen get() = WindowFrame.full && !WindowFrame.forPlayer
    fun changeAppFullscreen(on: Boolean) = WindowFrame.setFull(on)

    /** F in the player: full screen for this video only, when Huefin is in a window. */
    fun toggleFullscreen() = WindowFrame.togglePlayerFullscreen()

    /** Keyboard in the player: space/K pause, ←/→ 10 s, J/L 10 s, ↑/↓ volume, F full screen, M mute, S skip, Esc close. */
    fun playerKey(k: Key): Boolean {
        val p = player ?: return false
        p.userActivity()
        p.keyPressed()
        // "Are you still watching?" on screen: Enter or Space carries on, Esc stops.
        if (p.stillWatchingIn != null) {
            when (k) { Key.Enter, Key.NumPadEnter, Key.Spacebar -> p.keepWatching(); Key.Escape -> p.stopWatching(); else -> return false }
            return true
        }
        when (k) {
            Key.Spacebar, Key.K -> p.togglePlay()
            Key.DirectionLeft, Key.J -> p.seekBy(-10)
            Key.DirectionRight, Key.L -> p.seekBy(10)
            Key.DirectionUp -> p.changeVolume(p.volume + 5)
            Key.DirectionDown -> p.changeVolume(p.volume - 5)
            Key.F, Key.F11 -> toggleFullscreen()
            Key.M -> p.toggleMute()
            Key.G -> p.changeSubtitleDelay(p.subtitleDelay - 0.1)   // subtitles earlier (same keys as VLC)
            Key.H -> p.changeSubtitleDelay(p.subtitleDelay + 0.1)   // subtitles later
            Key.S -> if (p.activeSkip != null) p.skipSegment() else if (p.upNextIn != null) p.playNext()
            Key.Escape -> if (WindowFrame.forPlayer) toggleFullscreen() else p.close()
            else -> return false
        }
        return true
    }
}

@Composable
fun HuefinRoot() {
    if (Demo.on) LaunchedEffect(Unit) { Demo.start() }
    HuefinTheme {
        CompositionLocalProvider(LocalWidthClass provides WidthClass.Expanded) {
            Box(Modifier.fillMaxSize()) {
                val client = AppState.client
                if (client == null) LoginScreen(adding = false) {} else key(AppState.session?.key) { MainScaffold() }
                if (client != null && com.huefin.desktop.player.AudioPlayer.showNowPlaying) Surface(Modifier.fillMaxSize(), color = Hue.night) {
                    NowPlayingContent { com.huefin.desktop.player.AudioPlayer.showNowPlaying = false }
                }
                Nav.player?.let { PlayerScreen(it) }
                if (Nav.player == null) { if (!NativeFrame.active) ResizeEdges(); WindowBar() }
                NoticeOverlay()
            }
        }
    }
}

@Composable
private fun MainScaffold() {
    var profiles by remember { mutableStateOf(false) }
    var launchLocked by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        Nav.reset()
        if (Demo.on) { Demo.open(); return@LaunchedEffect }
        if (!askedProfiles && AppState.session?.let { com.huefin.desktop.core.ProfileLock.hasPIN(it.key) } == true) { askedProfiles = true; launchLocked = true; profiles = true }
        if (com.huefin.desktop.core.Prefs.bool(com.huefin.desktop.core.Prefs.Keys.askWho, true) && AppState.accounts.size > 1 && !askedProfiles) { askedProfiles = true; profiles = true }
    }
    LaunchedEffect(AppState.client) {
        val c = AppState.client ?: return@LaunchedEffect
        com.huefin.desktop.core.ServerDefaults.apply()
        com.huefin.desktop.core.TrackPrefsSync.pull()   // audio & subtitle languages chosen on any of your devices
        com.huefin.desktop.core.SessionSocket.connect(c)
    }
    if (profiles) { ProfilePickerDialog(atLaunch = launchLocked) { profiles = false; launchLocked = false }; return }
    PinGate(inPicker = false)
    // Laid out like the Apple TV app: the page fills the whole window and the sections float along the top.
    // Home's backdrop runs underneath them, edge to edge; other pages start just below.
    Box(Modifier.fillMaxSize()) {
        val r = Nav.stack.last()
        val underBar = r == Route.Root && Nav.tab == Tab.Home
        SectionHue(Nav.tab.hue) {
            Column(Modifier.fillMaxSize()) {
                Box(Modifier.weight(1f).fillMaxWidth().padding(top = if (underBar) 0.dp else TopBarHeight)) {
                    when (r) {
                        Route.Root -> when (Nav.tab) {
                            Tab.Home -> HomeScreen(); Tab.Library -> LibrariesScreen(); Tab.Live -> LiveTVScreen(); Tab.Downloads -> DownloadsScreen(nav); Tab.Search -> SearchScreen(nav)
                        }
                        is Route.Item -> key(r.id) { ItemScreen(r.id, r.preview) }
                        Route.Settings -> SettingsScreen(nav)
                        is Route.Path -> key(r.path) { PathScreen(r.path) }
                    }
                }
                MiniPlayer()
            }
        }
        TopBar(overArt = underBar)
    }
}

val TopBarHeight = 88.dp

/**
 * Huefin has no Windows title bar, full screen or windowed: move the pointer to the very top edge and this bar slides
 * down with minimise, full screen / window and close; drag it to move the window. It slides away a moment after the
 * pointer leaves, so the rest of the time all of Huefin shows.
 */
@Composable
private fun WindowBar() {
    // Where the mouse pointer is on the screen, checked often: the bar comes down when it reaches the window's top
    // edge (or the top of the screen, full screen) and goes away 0.7 s after it leaves the bar.
    var show by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        var lastIn = 0L
        while (true) {
            kotlinx.coroutines.delay(80)
            val w = Nav.awtWindow ?: continue
            if (!w.isShowing || Nav.player != null) { show = false; continue }
            val at = runCatching { java.awt.MouseInfo.getPointerInfo()?.location }.getOrNull() ?: continue
            val top = runCatching { w.locationOnScreen }.getOrNull() ?: continue
            val overX = at.x >= top.x && at.x < top.x + w.width
            val dy = at.y - top.y   // window units, the same as dp here
            val inside = overX && dy >= -3 && dy < (if (show) 44 else 8)
            val now = System.currentTimeMillis()
            if (inside) { lastIn = now; show = true } else if (show && now - lastIn > 700) show = false
        }
    }
    Box(Modifier.fillMaxWidth()) {
        androidx.compose.animation.AnimatedVisibility(show,
            enter = androidx.compose.animation.slideInVertically { -it } + androidx.compose.animation.fadeIn(),
            exit = androidx.compose.animation.slideOutVertically { -it } + androidx.compose.animation.fadeOut()) {
            Row(
                Modifier.fillMaxWidth().height(40.dp)
                    .background(Hue.night.copy(alpha = 0.92f)).border(1.dp, Color.White.copy(alpha = 0.06f))
                    .padding(start = 16.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                // Drag here to move the window (windowed); double-click to switch full screen / window.
                // Double-click handling goes outside the drag (earlier in the chain) so the drag sees the press first;
                // the other way round, the double-click detector takes the press and the bar can't be dragged.
                Row(Modifier.weight(1f).fillMaxHeight()
                    .pointerInput(Unit) { detectTapGestures(onDoubleTap = { Nav.changeAppFullscreen(!WindowFrame.full) }) }
                    .dragMovesWindow(),
                    verticalAlignment = Alignment.CenterVertically) {
                    HuefinMark(20.dp)
                    Spacer(Modifier.width(10.dp))
                    Text("Huefin", style = MaterialTheme.typography.labelLarge, color = Color.White.copy(alpha = 0.8f))
                }
                WindowBarButton(Icons.Filled.Minimize, "Minimise") { WindowFrame.minimise() }
                if (WindowFrame.full) WindowBarButton(Icons.Filled.FullscreenExit, "Window (F11)") { Nav.changeAppFullscreen(false) }
                else WindowBarButton(Icons.Filled.Fullscreen, "Full screen (F11)") { Nav.changeAppFullscreen(true) }
                WindowBarButton(Icons.Filled.Close, "Close", danger = true) {
                    Nav.awtWindow?.let { w -> w.dispatchEvent(java.awt.event.WindowEvent(w, java.awt.event.WindowEvent.WINDOW_CLOSING)) }
                }
            }
        }
    }
}

@Composable
private fun WindowBarButton(icon: ImageVector, label: String, danger: Boolean = false, onClick: () -> Unit) {
    val hover = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    val hovered by hover.collectIsHoveredAsState()
    run {
        Box(
            Modifier.width(52.dp).fillMaxHeight()
                .background(if (hovered) (if (danger) Color(0xFFC42B1C) else Color.White.copy(alpha = 0.1f)) else Color.Transparent)
                .hoverable(hover).clickable(onClick = onClick),
            contentAlignment = Alignment.Center,
        ) { Icon(icon, label, Modifier.size(18.dp), tint = Color.White) }
    }
}

/** The logo, the sections in a floating glass pill, and you (settings). */
@Composable
private fun TopBar(overArt: Boolean) {
    Row(
        Modifier.fillMaxWidth().height(TopBarHeight)
            .background(if (overArt) Brush.verticalGradient(listOf(Hue.night.copy(alpha = 0.75f), Color.Transparent)) else Brush.verticalGradient(listOf(Hue.night, Hue.night)))
            // Works like a title bar: drag any empty part of it to move (and snap) the window, double-click to switch
            // between full screen and a window. The double-click sits outside the drag so the drag still sees the press.
            .pointerInput(Unit) { detectTapGestures(onDoubleTap = { Nav.changeAppFullscreen(!WindowFrame.full) }) }
            .dragMovesWindow()
            .padding(horizontal = 48.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(Modifier.clip(RoundedCornerShape(10.dp)).clickable { Nav.select(Tab.Home) }) { HuefinMark(38.dp) }
            Wordmark(24.sp)
        }
        Row(
            Modifier.clip(RoundedCornerShape(50)).background(Hue.card.copy(alpha = 0.72f)).border(1.dp, Color.White.copy(alpha = 0.1f), RoundedCornerShape(50)).padding(6.dp),
            horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically,
        ) {
            Tab.entries.forEach { t ->
                val sel = t == Nav.tab && Nav.stack.lastOrNull() != Route.Settings
                val hover = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
                val hovered by hover.collectIsHoveredAsState()
                Row(
                    Modifier.then(if (sel) Modifier.glow(t.hue, 0.45f) else Modifier)
                        .clip(RoundedCornerShape(50))
                        .background(if (sel) t.hue.copy(alpha = 0.2f) else if (hovered) Color.White.copy(alpha = 0.08f) else Color.Transparent)
                        .hoverable(hover).clickable { Nav.select(t) }
                        .padding(horizontal = 18.dp, vertical = 9.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Box(Modifier.size(7.dp).clip(CircleShape).background(t.hue))
                    Text(t.label, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold,
                        color = if (sel || hovered) Hue.text else Color(0xFFD6D2EC))
                }
            }
        }
        Row(Modifier.weight(1f), horizontalArrangement = Arrangement.End, verticalAlignment = Alignment.CenterVertically) {
            val name = AppState.session?.userName ?: "?"
            Box(Modifier.clip(CircleShape).clickable { if (Nav.stack.lastOrNull() != Route.Settings) Nav.push(Route.Settings) }.glow(Nav.tab.hue, 0.35f)) {
                Avatar(name, 42.dp, Nav.tab.hue)
            }
        }
    }
}

/** A page title with a back arrow when there's somewhere to go back to. */
@Composable
fun PageHeader(title: String, actions: @Composable RowScope.() -> Unit = {}) {
    Row(Modifier.fillMaxWidth().padding(start = 12.dp, end = 20.dp, top = 14.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        if (Nav.stack.size > 1) IconButton({ Nav.back() }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") } else Spacer(Modifier.width(8.dp))
        Text(title, style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.ExtraBold, modifier = Modifier.weight(1f).padding(start = 4.dp))
        actions()
    }
}

/** A message from the family (or the server) on screen for a few seconds. */
@Composable
fun NoticeOverlay() {
    val n = com.huefin.desktop.core.SessionSocket.notice ?: return
    LaunchedEffect(n.id) { kotlinx.coroutines.delay(8000); if (com.huefin.desktop.core.SessionSocket.notice?.id == n.id) com.huefin.desktop.core.SessionSocket.notice = null }
    Box(Modifier.fillMaxSize().padding(top = 28.dp), contentAlignment = Alignment.TopCenter) {
        Row(Modifier.widthIn(max = 560.dp).clip(RoundedCornerShape(20.dp)).background(Hue.card).clickable { com.huefin.desktop.core.SessionSocket.notice = null }.padding(18.dp),
            verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Filled.Notifications, null, tint = Hue.coral)
            Column(Modifier.padding(start = 14.dp)) { Text(n.header, fontWeight = FontWeight.Bold); Text(n.text) }
        }
    }
}
