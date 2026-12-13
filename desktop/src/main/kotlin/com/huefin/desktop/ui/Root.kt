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
import androidx.compose.ui.draw.blur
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
    /** A section from its very start, optionally with one page opened on it (a library from the sidebar). */
    fun openRoot(t: Tab, r: Route?) {
        tab = t
        val s = stacks.getValue(t)
        while (s.size > 1) s.removeAt(s.lastIndex)
        r?.let { s.add(it) }
    }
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
    // New requests waiting for your approval: a notice when one comes in (only for people who can approve).
    LaunchedEffect(AppState.session?.key) {
        runCatching { com.huefin.desktop.core.Seerr.activate(AppState.session?.key, AppState.session?.serverURL) }
        com.huefin.desktop.admin.RequestWatcher.watch()
    }
    if (profiles) { ProfilePickerDialog(atLaunch = launchLocked) { profiles = false; launchLocked = false }; return }
    PinGate(inPicker = false)
    LaunchedEffect(AppState.client) { ShellData.load() }
    // Laid out like the redesign: a floating glass sidebar beside a rounded content panel (or the sidebar docked to the
    // window's edge, or the sections in a floating capsule along the top). Search opens over everything (Spotlight).
    SectionHue(Nav.tab.hue) {
        // The empty strip along the top of the window (beside the page title, above the content) moves the window,
        // like a title bar; buttons and other controls there still take their clicks.
        Box(Modifier.fillMaxSize().then(if (Look.searchOpen) Modifier.blur(14.dp) else Modifier).dragMovesWindow(topBand = 76.dp)) {
            when (Look.navStyle) {
                Look.NavStyle.Floating -> Row(Modifier.fillMaxSize().padding(12.dp)) {
                    Sidebar(attached = false)
                    if (Look.compact) Spacer(Modifier.width(12.dp)) else SidebarResizeHandle(Modifier.width(12.dp).fillMaxHeight())
                    val shape = RoundedCornerShape(18.dp)
                    Box(Modifier.weight(1f).fillMaxHeight().clip(shape).background(Hue.panel).border(1.dp, Color.White.copy(alpha = 0.06f), shape)) {
                        CompositionLocalProvider(LocalPageMargin provides 28.dp) { PageContent(0.dp) }
                    }
                }
                Look.NavStyle.Attached -> Row(Modifier.fillMaxSize()) {
                    Sidebar(attached = true)
                    Box(Modifier.weight(1f).fillMaxHeight().background(Hue.night)) {
                        CompositionLocalProvider(LocalPageMargin provides 36.dp) { PageContent(0.dp) }
                    }
                }
                Look.NavStyle.TopBar -> Box(Modifier.fillMaxSize()) {
                    val underBar = Nav.stack.last() == Route.Root && Nav.tab == Tab.Home
                    CompositionLocalProvider(LocalPageMargin provides 48.dp) { PageContent(if (underBar) 0.dp else TopBarHeight) }
                    TopNav(overArt = underBar)
                }
            }
        }
        if (Look.searchOpen) Spotlight()
    }
}

/** The page you're on, with the mini player under it. */
@Composable
private fun PageContent(top: androidx.compose.ui.unit.Dp) {
    val r = Nav.stack.last()
    Column(Modifier.fillMaxSize()) {
        Box(Modifier.weight(1f).fillMaxWidth().padding(top = top)) {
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

/** A page title with a back arrow when there's somewhere to go back to. */
@Composable
fun PageHeader(title: String, actions: @Composable RowScope.() -> Unit = {}) {
    val m = LocalPageMargin.current
    Row(Modifier.fillMaxWidth().padding(start = m - 8.dp, end = m - 8.dp, top = 22.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        if (showsBack()) RoundIconButton(Icons.Filled.ChevronLeft, "Back", size = 38.dp) { Nav.back() }
        Text(title, style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.ExtraBold, letterSpacing = (-0.5).sp, modifier = Modifier.weight(1f).padding(start = 8.dp))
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
