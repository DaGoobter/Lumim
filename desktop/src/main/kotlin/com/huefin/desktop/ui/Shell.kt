package com.huefin.desktop.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.MenuBook
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.huefin.desktop.core.AppState
import com.huefin.desktop.core.BaseItem

/** The server's libraries, for the sidebar and the top bar. */
object ShellData {
    var views by mutableStateOf<List<BaseItem>>(emptyList())
    suspend fun load() {
        views = runCatching { AppState.client?.userViews().orEmpty() }.getOrDefault(emptyList()).filter { it.collectionType != "livetv" }
    }
}

private fun libraryIcon(lib: BaseItem): ImageVector = when (lib.collectionType) {
    "movies" -> Icons.Outlined.Movie
    "tvshows" -> Icons.Outlined.Tv
    "music" -> Icons.Outlined.MusicNote
    "books" -> Icons.AutoMirrored.Outlined.MenuBook
    "homevideos", "photos" -> Icons.Outlined.PhotoLibrary
    "boxsets" -> Icons.Outlined.CollectionsBookmark
    "playlists" -> Icons.Outlined.QueueMusic
    "musicvideos" -> Icons.Outlined.VideoLibrary
    else -> Icons.Outlined.Folder
}

private val onSettings get() = Nav.stack.lastOrNull() == Route.Settings
private fun libraryOpen(lib: BaseItem) = !onSettings && Nav.tab == Tab.Library && (Nav.stack.getOrNull(1) as? Route.Item)?.id == lib.id
private fun tabOpen(t: Tab) = !onSettings && Nav.tab == t && (t != Tab.Library || Nav.stack.size == 1)

/** A library opened from the sidebar or top bar is a starting page: no back arrow. */
fun showsBack(): Boolean = Nav.stack.size > 1 && !(Nav.tab == Tab.Library && Nav.stack.size == 2 && Nav.stack[1] is Route.Item)

fun openLibrary(lib: BaseItem) = Nav.openRoot(Tab.Library, Route.Item(lib.id, lib))
fun openSettings(pane: String? = null) {
    pane?.let { SettingsPane.selected = it }
    if (!onSettings) Nav.push(Route.Settings)
}

/** The floating (or attached) sidebar: logo and tools, the sections, your libraries and you. */
@Composable
fun Sidebar(attached: Boolean) {
    val compact = Look.compact
    val width = if (compact) Look.RailWidth else Look.sidebarWidth.dp
    val shape = if (attached) androidx.compose.ui.graphics.RectangleShape else RoundedCornerShape(18.dp)
    Box(Modifier.width(width).fillMaxHeight()) {
        Column(
            Modifier.fillMaxSize()
                .then(if (attached) Modifier.background(Color(0xFF0D0F14)).drawRightHairline() else Modifier.glass(shape))
                .padding(horizontal = if (compact) 10.dp else 10.dp, vertical = 12.dp),
            horizontalAlignment = if (compact) Alignment.CenterHorizontally else Alignment.Start,
        ) {
            // Header: works like a title bar (drag to move the window, double-click for full screen).
            if (compact) {
                Box(Modifier.clip(RoundedCornerShape(9.dp)).clickable { Nav.select(Tab.Home) }.dragMovesWindow()) { HuefinMark(36.dp) }
                Spacer(Modifier.height(12.dp))
                HeaderButton(Icons.Outlined.Search, "Search (Ctrl+K)") { Look.searchOpen = true }
                HeaderButton(Icons.Outlined.Settings, "Settings", active = onSettings) { openSettings() }
                HeaderButton(Icons.Outlined.ViewSidebar, "Expand sidebar") { Look.compact = false }
            } else {
                Row(Modifier.fillMaxWidth().height(44.dp)
                    .pointerInput(Unit) { detectTapGestures(onDoubleTap = { Nav.changeAppFullscreen(!WindowFrame.full) }) }
                    .dragMovesWindow().padding(start = 4.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.clip(RoundedCornerShape(9.dp)).clickable { Nav.select(Tab.Home) }) { HuefinMark(36.dp) }
                    Spacer(Modifier.weight(1f))
                    HeaderButton(Icons.Outlined.Search, "Search (Ctrl+K)") { Look.searchOpen = true }
                    HeaderButton(Icons.Outlined.Settings, "Settings", active = onSettings) { openSettings() }
                    HeaderButton(Icons.Outlined.ViewSidebar, "Collapse sidebar") { Look.compact = true }
                }
            }
            Spacer(Modifier.height(16.dp))
            NavItem(Icons.Outlined.Home, "Home", tabOpen(Tab.Home), compact) { Nav.openRoot(Tab.Home, null) }
            NavItem(Icons.Outlined.LiveTv, "Live TV", tabOpen(Tab.Live), compact) { Nav.openRoot(Tab.Live, null) }
            NavItem(Icons.Outlined.ArrowCircleDown, "Downloads", tabOpen(Tab.Downloads), compact) { Nav.openRoot(Tab.Downloads, null) }
            Box(Modifier.padding(vertical = 12.dp).fillMaxWidth().height(1.dp).background(Hue.hairline))
            if (!compact) Text("LIBRARIES", Modifier.padding(start = 10.dp, bottom = 8.dp).clip(RoundedCornerShape(6.dp)).clickable { Nav.openRoot(Tab.Library, null) },
                color = Hue.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.Bold, letterSpacing = 1.1.sp)
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(2.dp),
                horizontalAlignment = if (compact) Alignment.CenterHorizontally else Alignment.Start) {
                if (compact) NavItem(Icons.Outlined.GridView, "All libraries", tabOpen(Tab.Library), true) { Nav.openRoot(Tab.Library, null) }
                ShellData.views.forEach { lib -> NavItem(libraryIcon(lib), lib.name ?: "Library", libraryOpen(lib), compact) { openLibrary(lib) } }
            }
            Box(Modifier.padding(vertical = 10.dp).fillMaxWidth().height(1.dp).background(Hue.hairline))
            val name = AppState.session?.userName ?: "?"
            Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable { openSettings("accounts") }.padding(horizontal = if (compact) 0.dp else 8.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = if (compact) Arrangement.Center else Arrangement.spacedBy(10.dp)) {
                Avatar(name, 30.dp, Accent.color)
                if (!compact) Column {
                    Text(name, fontSize = 13.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(AppState.session?.serverName ?: "Jellyfin", fontSize = 12.sp, color = Hue.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
        if (attached && !compact) SidebarResizeHandle(Modifier.align(Alignment.CenterEnd).width(6.dp).fillMaxHeight())
    }
}

/** Drag to change the sidebar's width (180–340), double-click to put it back to 224. */
@Composable
fun SidebarResizeHandle(modifier: Modifier) {
    val density = LocalDensity.current.density
    Box(modifier
        .pointerHoverIcon(PointerIcon(java.awt.Cursor(java.awt.Cursor.E_RESIZE_CURSOR)))
        .pointerInput(Unit) { detectTapGestures(onDoubleTap = { Look.resetWidth() }) }
        .pointerInput(Unit) {
            detectHorizontalDragGestures(onDragEnd = { Look.saveWidth() }) { change, dx -> change.consume(); Look.sidebarWidth += dx / density }
        })
}

private fun Modifier.drawRightHairline(): Modifier = this.drawBehind {
    drawRect(Color.White.copy(alpha = 0.07f), topLeft = androidx.compose.ui.geometry.Offset(size.width - 1f, 0f), size = androidx.compose.ui.geometry.Size(1f, size.height))
}

@Composable
private fun HeaderButton(icon: ImageVector, label: String, active: Boolean = false, onClick: () -> Unit) {
    val hover = remember { MutableInteractionSource() }
    val hovered by hover.collectIsHoveredAsState()
    Box(Modifier.padding(2.dp).size(32.dp).eclipse(9.dp, active).clip(RoundedCornerShape(9.dp))
        .background(if (!active && hovered) Color.White.copy(alpha = 0.07f) else Color.Transparent)
        .hoverable(hover).clickable(onClickLabel = label, onClick = onClick), Alignment.Center) {
        Icon(icon, label, Modifier.size(18.dp), tint = if (active || hovered) Hue.text else Hue.secondaryText)
    }
}

@Composable
private fun NavItem(icon: ImageVector, label: String, selected: Boolean, compact: Boolean, onClick: () -> Unit) {
    val hover = remember { MutableInteractionSource() }
    val hovered by hover.collectIsHoveredAsState()
    Row(
        Modifier.then(if (compact) Modifier.size(44.dp) else Modifier.fillMaxWidth().height(38.dp))
            .eclipse(11.dp, selected)
            .clip(RoundedCornerShape(11.dp))
            .background(if (!selected && hovered) Color.White.copy(alpha = 0.05f) else Color.Transparent)
            .hoverable(hover).clickable(onClickLabel = label, onClick = onClick)
            .padding(horizontal = if (compact) 0.dp else 11.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = if (compact) Arrangement.Center else Arrangement.spacedBy(12.dp),
    ) {
        Icon(icon, label, Modifier.size(18.dp), tint = if (selected || hovered) Hue.text else Hue.secondaryText)
        if (!compact) Text(label, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis,
            color = if (selected) Hue.text else Color(0xFFC9CED8))
    }
    if (!compact) Spacer(Modifier.height(2.dp))
}

/** The Unified Top Bar: logo, the sections (with your libraries) and search in one floating capsule, you on the right. */
@Composable
fun TopNav(overArt: Boolean) {
    Row(
        Modifier.fillMaxWidth().height(TopBarHeight)
            .background(if (overArt) Brush.verticalGradient(listOf(Hue.night.copy(alpha = 0.7f), Color.Transparent)) else Brush.verticalGradient(listOf(Hue.night, Hue.night)))
            .pointerInput(Unit) { detectTapGestures(onDoubleTap = { Nav.changeAppFullscreen(!WindowFrame.full) }) }
            .dragMovesWindow()
            .padding(horizontal = 32.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.clip(RoundedCornerShape(10.dp)).clickable { Nav.select(Tab.Home) }) { HuefinMark(40.dp) }
        }
        Row(Modifier.glass(RoundedCornerShape(50)).padding(5.dp), horizontalArrangement = Arrangement.spacedBy(2.dp), verticalAlignment = Alignment.CenterVertically) {
            TopItem("Home", tabOpen(Tab.Home)) { Nav.openRoot(Tab.Home, null) }
            ShellData.views.take(5).forEach { lib -> TopItem(lib.name ?: "Library", libraryOpen(lib)) { openLibrary(lib) } }
            TopItem("Live TV", tabOpen(Tab.Live)) { Nav.openRoot(Tab.Live, null) }
            TopItem("Downloads", tabOpen(Tab.Downloads)) { Nav.openRoot(Tab.Downloads, null) }
            Box(Modifier.padding(horizontal = 6.dp).width(1.dp).height(20.dp).background(Hue.hairline))
            HeaderButton(Icons.Outlined.Search, "Search (Ctrl+K)") { Look.searchOpen = true }
            HeaderButton(Icons.Outlined.Settings, "Settings", active = onSettings) { openSettings() }
        }
        Row(Modifier.weight(1f), horizontalArrangement = Arrangement.End, verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.clip(CircleShape).clickable { openSettings("accounts") }) { Avatar(AppState.session?.userName ?: "?", 36.dp, Accent.color) }
        }
    }
}

@Composable
private fun TopItem(label: String, selected: Boolean, onClick: () -> Unit) {
    val hover = remember { MutableInteractionSource() }
    val hovered by hover.collectIsHoveredAsState()
    Box(Modifier.height(34.dp).eclipse(17.dp, selected).clip(RoundedCornerShape(50))
        .background(if (!selected && hovered) Color.White.copy(alpha = 0.06f) else Color.Transparent)
        .hoverable(hover).clickable(onClick = onClick).padding(horizontal = 14.dp), Alignment.Center) {
        Text(label, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = if (selected || hovered) Hue.text else Color(0xFFC9CED8), maxLines = 1)
    }
}

/** Spotlight: search over everything, floating above the blurred app. Esc or a click outside closes it. */
@Composable
fun Spotlight() {
    // Opening something from the results (a title, a channel, the player) closes Spotlight.
    val start = remember { Triple(Nav.tab, Nav.stack.lastOrNull(), Nav.player) }
    val now = Triple(Nav.tab, Nav.stack.lastOrNull(), Nav.player)
    SideEffect { if (now != start) Look.searchOpen = false }
    Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.5f))
        .pointerInput(Unit) { detectTapGestures { Look.searchOpen = false } }, Alignment.TopCenter) {
        Box(Modifier.padding(top = 56.dp, bottom = 40.dp).widthIn(max = 900.dp).fillMaxWidth(0.86f).fillMaxHeight()
            .glass(RoundedCornerShape(22.dp), Color(0xFF0E1015))
            .pointerInput(Unit) { detectTapGestures { } }
            .onPreviewKeyEvent { e -> if (e.type == KeyEventType.KeyDown && e.key == Key.Escape) { Look.searchOpen = false; true } else false }) {
            CompositionLocalProvider(LocalPageMargin provides 24.dp) { SearchScreen(nav, spotlight = true) }
        }
    }
}

