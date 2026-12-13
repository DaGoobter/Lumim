package com.huefin.desktop.ui

import androidx.compose.animation.Crossfade
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.grid.items as gridItems
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Logout
import androidx.compose.material.icons.automirrored.filled.Sort
import androidx.compose.material.icons.filled.*
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.huefin.desktop.admin.MetadataEditor
import com.huefin.desktop.admin.isAdministratorCached
import com.huefin.desktop.core.StudioBrand
import com.huefin.desktop.core.AppState
import com.huefin.desktop.core.BaseItem
import com.huefin.desktop.core.JellyfinClient
import com.huefin.desktop.core.Prefs
import com.huefin.desktop.core.ProgramInfo
import com.huefin.desktop.downloads.DownloadManager
import com.huefin.desktop.downloads.DownloadState
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/** Play now: series pick up their next episode; everything else resumes where you left off. */
fun playOrResume(item: BaseItem) {
    if (item.isSeries) AppState.scope.launch {
        val next = runCatching { AppState.client?.nextUp(item.id)?.firstOrNull() }.getOrNull()
            ?: runCatching { AppState.client?.browse(mapOf("parentId" to item.id, "includeItemTypes" to "Episode", "recursive" to "true",
                "sortBy" to "ParentIndexNumber,IndexNumber", "limit" to "1"))?.items?.firstOrNull() }.getOrNull()
        if (next != null) Nav.play(next, next.resumeTicks) else Nav.open(item)
    } else if (item.isPlayable || item.isAudio) Nav.play(item, item.resumeTicks) else Nav.open(item)
}

// MARK: Home

@kotlinx.serialization.Serializable
private data class HomeData(val resume: List<BaseItem>, val nextUp: List<BaseItem>, val myList: List<BaseItem>,
                            val latest: List<Pair<BaseItem, List<BaseItem>>>, val collections: List<BaseItem>)
private object HomeCache {
    var data: HomeData? = null; var key: String? = null
    /** Last time's Home, from memory or (right after launching) from disk, so it shows instantly while it refreshes. */
    fun saved(key: String?): HomeData? = if (this.key == key && data != null) data
        else key?.let { com.huefin.desktop.core.ScreenCache.load("home-" + it.hashCode(), HomeData.serializer()) }
    fun remember(key: String?, d: HomeData) {
        data = d; this.key = key
        key?.let { com.huefin.desktop.core.ScreenCache.save("home-" + it.hashCode(), d, HomeData.serializer()) }
    }
}

@Composable
fun HomeScreen() {
    val key = AppState.session?.key
    var data by remember { mutableStateOf(HomeCache.saved(key)) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    suspend fun load() {
        val c = AppState.client ?: return
        try {
            data = coroutineScope {
                val r = async { runCatching { c.resume() }.getOrDefault(emptyList()) }
                val n = async { runCatching { c.nextUp() }.getOrDefault(emptyList()) }
                val v = async { c.userViews() }
                val fav = async { c.favorites() }
                val col = async { c.collections() }
                val views = v.await().filter { it.collectionType in setOf("movies", "tvshows", "homevideos", "musicvideos", "mixed", null) }
                val latest = views.map { lib -> async { lib to runCatching { c.latest(lib.id) }.getOrDefault(emptyList()) } }.map { it.await() }.filter { it.second.isNotEmpty() }
                HomeData(r.await(), n.await(), fav.await(), latest, col.await())
            }
            data?.let { HomeCache.remember(key, it) }; error = null
            runCatching { com.huefin.desktop.core.StudioCatalog.load(c) }
        } catch (e: Exception) { error = e.message }
    }
    LaunchedEffect(key) { load() }
    val d = data
    val featured = (d?.resume.orEmpty() + d?.latest?.flatMap { it.second }.orEmpty().filter { it.backdropImageTags?.isNotEmpty() == true })
        .distinctBy { it.id }.take(8)
    BoxWithConstraints(Modifier.fillMaxSize()) {
    // Like the Apple TV app: the featured title fills most of the screen, and the first row peeks up below it.
    val heroHeight = (maxHeight * (if (Look.navStyle == Look.NavStyle.TopBar) 0.72f else 0.62f)).coerceIn(420.dp, 1000.dp)
    LazyColumn(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(36.dp)) {
        item { if (featured.isNotEmpty()) Hero(featured, heroHeight) else Spacer(Modifier.height(if (Look.navStyle == Look.NavStyle.TopBar) TopBarHeight + 20.dp else 20.dp)) }
        error?.let { item { ErrorBanner(it) { scope.launch { load() } } } }
        if (d == null && error == null) item { Box(Modifier.fillMaxWidth().padding(40.dp), Alignment.Center) { CircularProgressIndicator() } }
        d?.let { h ->
            if (h.resume.isNotEmpty()) item { Shelf("Continue Watching") { items(h.resume, key = { it.id }) { LandscapeCard(it, { playOrResume(it) }) } } }
            if (h.nextUp.isNotEmpty()) item { Shelf("Up Next") { items(h.nextUp, key = { it.id }) { LandscapeCard(it, { playOrResume(it) }) } } }
            if (com.huefin.desktop.core.RewindSeason.featuredYear() != null) item { RewindBanner(nav, Modifier.padding(horizontal = 24.dp)) }
            if (h.myList.isNotEmpty()) item { Shelf("My List") { items(h.myList, key = { it.id }) { PosterCard(it, { Nav.open(it) }) } } }
            h.latest.forEach { (lib, list) ->
                item(key = "latest-${lib.id}") {
                    Shelf("New in ${lib.name ?: "Library"}") {
                        items(list, key = { it.id }) { if (it.type == "Episode") LandscapeCard(it, { Nav.open(it) }) else PosterCard(it, { Nav.open(it) }) }
                    }
                }
            }
            if (h.collections.isNotEmpty()) item { Shelf("Collections") { items(h.collections, key = { it.id }) { PosterCard(it, { Nav.open(it) }) } } }
            // Studios and networks, biggest first; a tile opens everything from that studio or network.
            listOf(com.huefin.desktop.core.StudioBrand.Kind.Studio to "Studios", com.huefin.desktop.core.StudioBrand.Kind.Network to "Networks").forEach { (kind, title) ->
                val brands = com.huefin.desktop.core.StudioCatalog.brands.filter { it.kind == kind }.take(14)
                if (brands.isNotEmpty()) item(key = "brands-$title") {
                    Shelf(title) { items(brands, key = { it.id }) { b -> StudioHomeCard(b, { Nav.push(Route.Path("studio/" + b.id)) }) } }
                }
            }
        }
        item { Spacer(Modifier.height(60.dp)) }
    }
    }
}

@Composable
private fun Hero(items: List<BaseItem>, height: androidx.compose.ui.unit.Dp) {
    var index by remember { mutableIntStateOf(0) }
    LaunchedEffect(items, index) { delay(9000); index = (index + 1) % items.size }
    val c = AppState.client
    val m = LocalPageMargin.current
    val scope = rememberCoroutineScope()
    val favs = remember { mutableStateMapOf<String, Boolean>() }
    Box(Modifier.fillMaxWidth().height(height)) {
        Crossfade(items[index.coerceIn(0, items.lastIndex)], animationSpec = androidx.compose.animation.core.tween(900)) { item ->
            Box(Modifier.fillMaxSize()) {
                RemoteImage(c?.backdropURL(item, 2560), Modifier.fillMaxSize())
                Box(Modifier.fillMaxSize().background(Brush.horizontalGradient(0f to Hue.panel.copy(alpha = 0.9f), 0.42f to Hue.panel.copy(alpha = 0.5f), 0.7f to Color.Transparent)))
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Hue.panel.copy(alpha = 0.35f), 0.16f to Color.Transparent, 0.55f to Color.Transparent, 1f to Hue.panel)))
                Column(Modifier.align(Alignment.BottomStart).padding(start = m, end = m, bottom = 48.dp).widthIn(max = 640.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Eyebrow(if ((item.progress ?: 0.0) > 0) "Continue watching" else if (item.type == "Episode") "Up next" else "New in your library", Accent.color)
                    val logo = c?.logoURL(item)
                    if (logo != null && item.type != "Episode") RemoteImage(logo, Modifier.height(110.dp).widthIn(max = 460.dp).background(Color.Transparent), ContentScale.Fit)
                    else Text(item.seriesName?.takeIf { item.type == "Episode" } ?: item.displayTitle, style = MaterialTheme.typography.displayMedium,
                        fontWeight = FontWeight.ExtraBold, letterSpacing = (-1.5).sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    item.episodeLabel?.let { Text(it, fontWeight = FontWeight.SemiBold, color = Hue.text) }
                    MetaLine(item)
                    item.overview?.let { Text(it, maxLines = 2, overflow = TextOverflow.Ellipsis, color = Color(0xFFC9CED8), style = MaterialTheme.typography.bodyLarge, lineHeight = 24.sp) }
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.padding(top = 6.dp)) {
                        PlayButton({ playOrResume(item) }) { Icon(Icons.Filled.PlayArrow, null, Modifier.size(20.dp)); Text(if ((item.progress ?: 0.0) > 0) "  Resume" else "  Play") }
                        SoftButton({ Nav.open(item) }) { Icon(Icons.Outlined.Info, null, Modifier.size(18.dp)); Text("  Details") }
                        val fav = favs[item.id] ?: (item.userData?.isFavorite == true)
                        SoftButton({ favs[item.id] = !fav; scope.launch { c?.setFavorite(item.id, !fav) } }) {
                            Icon(if (fav) Icons.Filled.Check else Icons.Filled.Add, null, Modifier.size(18.dp)); Text(if (fav) "  In My List" else "  My List")
                        }
                    }
                }
            }
        }
        if (items.size > 1) Row(Modifier.align(Alignment.BottomEnd).padding(end = m, bottom = 52.dp), horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically) {
            RoundIconButton(Icons.Filled.ChevronLeft, "Previous", size = 34.dp) { index = (index - 1 + items.size) % items.size }
            items.indices.forEach { i -> Box(Modifier.size(if (i == index) 20.dp else 6.dp, 5.dp).clip(CircleShape).background(if (i == index) Hue.text else Hue.text.copy(alpha = 0.35f)).clickable { index = i }) }
            RoundIconButton(Icons.Filled.ChevronRight, "Next", size = 34.dp) { index = (index + 1) % items.size }
        }
    }
}

// MARK: Library

@Composable
fun LibrariesScreen() {
    var views by remember { mutableStateOf<List<BaseItem>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(AppState.client) { runCatching { AppState.client?.userViews() ?: emptyList() }.onSuccess { views = it }.onFailure { error = it.message } }
    var mode by remember { mutableStateOf(Prefs.string("huefin.libraryMode") ?: "libraries") }
    Column {
        PageHeader("Library")
        Box(Modifier.widthIn(max = 520.dp).padding(horizontal = 8.dp)) {
            BrowseModeRow(mode) { mode = it; Prefs.set("huefin.libraryMode", it) }
        }
        if (mode == "studios" || mode == "networks") {
            StudioGrid(if (mode == "studios") StudioBrand.Kind.Studio else StudioBrand.Kind.Network) { Nav.push(Route.Path("studio/" + it.id)) }
            return@Column
        }
        LazyVerticalGrid(GridCells.Adaptive(340.dp), contentPadding = PaddingValues(24.dp), horizontalArrangement = Arrangement.spacedBy(18.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {
            error?.let { item(span = { GridItemSpan(maxLineSpan) }) { ErrorBanner(it) } }
            gridItems(views, key = { it.id }) { lib ->
                Box(Modifier.fillMaxWidth().aspectRatio(16f / 9f).clip(RoundedCornerShape(20.dp)).border(1.dp, Hue.hairline, RoundedCornerShape(20.dp))
                    .clickable { if (lib.collectionType == "livetv") Nav.select(Tab.Live) else Nav.open(lib) }) {
                    LibraryArt(lib, 800, Modifier.fillMaxSize())
                    Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.4f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.85f))))
                    Text(lib.name ?: "", style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.ExtraBold, modifier = Modifier.align(Alignment.BottomStart).padding(18.dp))
                }
            }
        }
    }
}

private enum class SortOpt(val label: String, val by: String, val order: String) {
    Name("Name", "SortName", "Ascending"), Added("Recently added", "DateCreated,SortName", "Descending"),
    Released("Release date", "PremiereDate,ProductionYear,SortName", "Descending"), Rating("Rating", "CommunityRating,SortName", "Descending"),
    Random("Random", "Random", "Ascending"),
}
private enum class FilterOpt(val label: String, val api: String?) {
    All("All", null), Unwatched("Unwatched", "IsUnplayed"), Watched("Watched", "IsPlayed"), Favorites("Favorites", "IsFavorite"), InProgress("In progress", "IsResumable"),
}

/** Everything inside a library or folder, with sort, filter and genres. */
@Composable
fun LibraryGrid(parent: BaseItem) {
    val items = remember(parent.id) { mutableStateListOf<BaseItem>() }
    var total by remember(parent.id) { mutableIntStateOf(Int.MAX_VALUE) }
    var loading by remember { mutableStateOf(false) }
    var sort by remember { mutableStateOf(SortOpt.Name) }
    var filter by remember { mutableStateOf(FilterOpt.All) }
    var genre by remember { mutableStateOf<String?>(null) }
    var genres by remember { mutableStateOf<List<String>>(emptyList()) }
    var gen by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    val (types, recursive) = when (parent.collectionType) {
        "movies" -> "Movie" to true; "tvshows" -> "Series" to true; "music" -> "MusicAlbum" to true; "musicvideos" -> "MusicVideo" to true
        "boxsets" -> "BoxSet" to true; "books" -> "Book,AudioBook" to true; else -> null to false
    }
    fun loadMore() {
        val c = AppState.client ?: return
        if (loading || items.size >= total) return
        loading = true
        val g = gen
        scope.launch {
            runCatching { c.items(parent.id, types, recursive, sort.by, sort.order, items.size, 120, filter.api, genre) }
                .onSuccess { if (g == gen) { items += it.items; total = it.totalRecordCount ?: items.size } }
                .onFailure { total = items.size }
            loading = false
        }
    }
    fun reload() { gen++; items.clear(); total = Int.MAX_VALUE; loading = false; loadMore() }
    LaunchedEffect(parent.id) { genres = AppState.client?.genres(parent.id) ?: emptyList(); loadMore() }
    val m = LocalPageMargin.current
    Column {
        PageHeader(parent.name ?: "Library") {
            if (total != Int.MAX_VALUE) Text("${total} titles", color = Hue.secondaryText, fontSize = 13.sp, modifier = Modifier.padding(end = 8.dp))
        }
        Row(Modifier.fillMaxWidth().padding(horizontal = m, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Segmented(FilterOpt.entries.filter { it != FilterOpt.Watched }.map { it to it.label }, filter) { filter = it; reload() }
            Spacer(Modifier.weight(1f))
            if (genres.isNotEmpty()) Menu(genre ?: "Genre", Icons.Filled.Category, listOf("All genres" to { genre = null; reload() }) + genres.map { g -> g to { genre = g; reload() } })
            Menu(sort.label, Icons.AutoMirrored.Filled.Sort, SortOpt.entries.map { it.label to { sort = it; reload() } })
        }
        LazyVerticalGrid(GridCells.Adaptive(160.dp), contentPadding = PaddingValues(m, 14.dp, m, 40.dp),
            horizontalArrangement = Arrangement.spacedBy(18.dp), verticalArrangement = Arrangement.spacedBy(22.dp)) {
            itemsIndexed(items, key = { _, it -> it.id }) { i, it ->
                if (i >= items.size - 20) LaunchedEffect(i) { loadMore() }
                if (it.type == "MusicAlbum" || it.type == "Audio") SquareCard(it, { Nav.open(it) }, Dp.Unspecified) else PosterCard(it, { Nav.open(it) }, Dp.Unspecified)
            }
            if (loading) item(span = { GridItemSpan(maxLineSpan) }) { Box(Modifier.fillMaxWidth().padding(20.dp), Alignment.Center) { CircularProgressIndicator() } }
        }
    }
}

@Composable
fun Menu(label: String, icon: androidx.compose.ui.graphics.vector.ImageVector, options: List<Pair<String, () -> Unit>>) {
    var open by remember { mutableStateOf(false) }
    Box(Modifier.padding(start = 8.dp)) {
        SoftButton({ open = true }, padding = PaddingValues(horizontal = 14.dp, vertical = 8.dp)) { Icon(icon, null, Modifier.size(18.dp)); Text(" $label") }
        DropdownMenu(open, { open = false }, Modifier.heightIn(max = 480.dp)) { options.forEach { (l, f) -> DropdownMenuItem({ Text(l) }, { open = false; f() }) } }
    }
}

private typealias Dp = androidx.compose.ui.unit.Dp

// MARK: Item

/** Opens the right page for any item: a folder grid, a show, a movie, an album. */
@Composable
fun ItemScreen(id: String, preview: BaseItem?) {
    // Opens straight away: from the full details seen earlier, or from what the poster already knew; the rest fills in.
    var item by remember(id) { mutableStateOf(com.huefin.desktop.core.ScreenCache.items[id]) }
    var error by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(id) {
        runCatching { AppState.client!!.item(id) }
            .onSuccess { item = it; com.huefin.desktop.core.ScreenCache.items[id] = it }
            .onFailure { if (item == null) error = it.message }
    }
    val it = item ?: preview?.takeIf { p -> p.type != null && p.id == id }
    when {
        it == null -> Column { PageHeader(preview?.displayTitle ?: ""); Box(Modifier.fillMaxSize(), Alignment.Center) { if (error != null) ErrorBanner(error!!) else CircularProgressIndicator() } }
        (it.type == "CollectionFolder" || it.type == "UserView") && it.collectionType == "music" -> MusicLibraryScreen(it, nav)
        (it.type == "CollectionFolder" || it.type == "UserView") && it.collectionType == "books" -> BooksLibraryScreen(it, nav)
        (it.type == "CollectionFolder" || it.type == "UserView") && it.collectionType == "livetv" -> LiveTVScreen()
        it.type == "Book" || it.type == "AudioBook" -> BookScreen(it.id, nav)
        it.type == "MusicAlbum" || it.type == "Playlist" && it.mediaType == "Audio" -> AlbumScreen(it, nav)
        it.type == "MusicArtist" -> ArtistScreen(it, nav)
        it.type in setOf("CollectionFolder", "Folder", "BoxSet", "UserView", "Playlist") -> LibraryGrid(it)
        else -> DetailScreen(it)
    }
}

@Composable
private fun DetailScreen(start: BaseItem) {
    var item by remember(start.id) { mutableStateOf(start) }
    LaunchedEffect(start) { item = start }   // the full details arrived after the page opened
    var seasons by remember { mutableStateOf<List<BaseItem>>(emptyList()) }
    var season by remember { mutableStateOf<BaseItem?>(null) }
    var episodes by remember { mutableStateOf<List<BaseItem>>(emptyList()) }
    var similar by remember { mutableStateOf<List<BaseItem>>(emptyList()) }
    val scope = rememberCoroutineScope()
    val c = AppState.client
    val showId = if (item.type == "Season") item.seriesId else if (item.isSeries) item.id else null
    LaunchedEffect(item.id) {
        val cl = c ?: return@LaunchedEffect
        com.huefin.desktop.player.PlayerController.prefetch(item)   // Instant Play: Play won't wait for the server
        // "More Like This" and the seasons at the same time (they used to load one after the other).
        coroutineScope {
            val sim = async { cl.similar(if (item.type == "Season" || item.type == "Episode") item.seriesId ?: item.id else item.id) }
            val ss = async { if (showId != null) runCatching { cl.seasons(showId) }.getOrDefault(emptyList()) else emptyList() }
            seasons = ss.await()
            similar = sim.await()
        }
        if (showId != null) {
            season = if (item.type == "Season") seasons.firstOrNull { it.id == item.id } else
                seasons.firstOrNull { s -> (s.userData?.unplayedItemCount ?: 0) > 0 && (s.indexNumber ?: 0) > 0 } ?: seasons.firstOrNull()
        }
    }
    LaunchedEffect(season?.id) { val s = season ?: return@LaunchedEffect; episodes = runCatching { c!!.episodes(showId!!, s.id) }.getOrDefault(emptyList()) }
    fun refresh() = scope.launch { runCatching { c!!.item(item.id) }.onSuccess { item = it } }
    var isAdmin by remember { mutableStateOf(false) }
    var editing by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { isAdmin = c?.isAdministratorCached() == true }
    if (editing) {
        MetadataEditor(item.id, item.displayTitle, onClose = { editing = false }, onChanged = { refresh() })
        return
    }
    val m = LocalPageMargin.current
    LazyColumn(Modifier.fillMaxSize()) {
        item {
            Box(Modifier.fillMaxWidth().height(500.dp)) {
                RemoteImage(c?.backdropURL(item, 1920), Modifier.fillMaxSize())
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.25f to Color.Transparent, 1f to Hue.panel)))
                Box(Modifier.fillMaxSize().background(Brush.horizontalGradient(0f to Hue.panel.copy(alpha = 0.88f), 0.6f to Color.Transparent)))
                RoundIconButton(Icons.Filled.ChevronLeft, "Back", Modifier.padding(start = m, top = 24.dp), size = 38.dp) { Nav.back() }
                Column(Modifier.align(Alignment.BottomStart).padding(start = m, end = m, bottom = 18.dp).widthIn(max = 820.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    val logo = c?.logoURL(item)
                    if (logo != null && item.type != "Episode") RemoteImage(logo, Modifier.height(110.dp).widthIn(max = 440.dp).background(Color.Transparent), ContentScale.Fit)
                    else Text(item.displayTitle, style = MaterialTheme.typography.displaySmall, fontWeight = FontWeight.ExtraBold, letterSpacing = (-1).sp)
                    item.episodeLabel?.let { Text(it, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold) }
                    MetaLine(item, listOfNotNull(seasons.size.takeIf { it > 0 && item.isSeries }?.let { if (it == 1) "1 Season" else "$it Seasons" }))
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(top = 6.dp)) {
                        if (item.isPlayable || item.isSeries || item.isAudio) PlayButton({ playOrResume(item) }) {
                            Icon(Icons.Filled.PlayArrow, null, Modifier.size(20.dp)); Text(if ((item.progress ?: 0.0) > 0) "  Resume ${item.runTimeTicks?.let { formatLeft(it - item.resumeTicks) } ?: ""}" else "  Play")
                        }
                        if ((item.progress ?: 0.0) > 0) SoftButton({ Nav.play(item, 0) }) { Icon(Icons.Filled.Replay, null, Modifier.size(18.dp)); Text("  From Start") }
                        val played = item.userData?.played == true
                        RoundIconButton(if (played) Icons.Filled.CheckCircle else Icons.Filled.Check, if (played) "Mark unwatched" else "Mark watched",
                            tint = if (played) Accent.color else Hue.text) { scope.launch { c?.markPlayed(item.id, !played); refresh() } }
                        val fav = item.userData?.isFavorite == true
                        RoundIconButton(if (fav) Icons.Filled.Favorite else Icons.Filled.FavoriteBorder, if (fav) "Remove from My List" else "Add to My List",
                            tint = if (fav) Hue.coral else Hue.text) { scope.launch { c?.setFavorite(item.id, !fav); refresh() } }
                        if (item.isPlayable && !item.isLiveChannel) DesktopDownloadButton(item)
                        item.mediaSources?.takeIf { it.size > 1 && item.isPlayable }?.let { VersionPicker(item.id, it) }
                        if (isAdmin) RoundIconButton(Icons.Filled.Edit, "Edit metadata") { editing = true }
                    }
                    item.progress?.let { ProgressBar(it, Modifier.width(300.dp), 3.dp) }
                }
            }
        }
        // The story on the left, the facts on the right.
        item {
            Row(Modifier.fillMaxWidth().padding(horizontal = m, vertical = 18.dp), horizontalArrangement = Arrangement.spacedBy(40.dp)) {
                Text(item.overview ?: "", Modifier.weight(1.4f), color = Color(0xFFD5D9E1), style = MaterialTheme.typography.bodyLarge, lineHeight = 24.sp)
                val people = item.people.orEmpty()
                val video = item.mediaSources?.firstOrNull()?.mediaStreams?.firstOrNull { it.type == "Video" }
                val audio = item.mediaSources?.firstOrNull()?.mediaStreams?.firstOrNull { it.type == "Audio" }
                val facts = listOfNotNull(
                    people.filter { it.type == "Actor" }.take(3).mapNotNull { it.name }.takeIf { it.isNotEmpty() }?.let { "Starring" to it.joinToString(", ") },
                    people.filter { it.type == "Director" }.take(2).mapNotNull { it.name }.takeIf { it.isNotEmpty() }?.let { "Director" to it.joinToString(", ") },
                    item.genres?.takeIf { it.isNotEmpty() }?.let { "Genres" to it.take(4).joinToString(", ") },
                    audio?.let { "Audio" to (if (it.isAtmos) "Dolby Atmos" else it.displayTitle ?: it.codec?.uppercase() ?: "") },
                    video?.let { "Quality" to listOfNotNull(video.height?.let { h -> if (h >= 2000) "4K UHD" else if (h >= 1000) "1080p" else "${h}p" },
                        video.videoRangeType?.takeIf { it != "SDR" }?.let { r -> if (r.startsWith("DOVI")) "Dolby Vision" else r }).joinToString(" · ") },
                )
                if (facts.isNotEmpty()) Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    facts.forEach { (k, v) -> Row { Text(k, Modifier.width(88.dp), color = Hue.tertiaryText, fontSize = 13.sp); Text(v, fontSize = 13.sp, color = Hue.text) } }
                }
            }
        }
        if (seasons.isNotEmpty()) {
            item {
                Row(Modifier.fillMaxWidth().padding(horizontal = m, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.weight(1f)) {
                        ScrollRow(horizontalArrangement = Arrangement.spacedBy(0.dp)) {
                            item { Segmented(seasons.map { it to (it.name ?: "Season") }, season ?: seasons.first()) { season = it } }
                        }
                    }
                    val pending = episodes.filter { DownloadManager.records[it.id] == null }
                    SoftButton({ pending.forEach { DownloadManager.start(it) } }, enabled = pending.isNotEmpty()) {
                        Icon(Icons.Filled.Download, null, Modifier.size(16.dp)); Text(if (pending.isEmpty()) "  Season Downloaded" else "  Download Season")
                    }
                    showId?.let { sid ->
                        val rule = DownloadManager.smartRules[sid]
                        Menu(if (rule == null) "Smart Downloads: Off" else "Smart Downloads: Next ${rule.count}", Icons.Filled.AutoMode,
                            listOf("Off" to { DownloadManager.setSmart(sid, item.seriesName ?: item.name ?: "Show", 0) }) +
                            listOf(1, 3, 5, 10).map { n -> "Next $n unwatched" to { DownloadManager.setSmart(sid, item.seriesName ?: item.name ?: "Show", n) } })
                    }
                }
            }
            items(episodes.chunked(2), key = { row -> row.first().id }) { row ->
                Row(Modifier.fillMaxWidth().padding(horizontal = m, vertical = 7.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    row.forEach { ep -> EpisodeCard(ep, Modifier.weight(1f)) }
                    if (row.size == 1) Spacer(Modifier.weight(1f))
                }
            }
        }
        val cast = item.people.orEmpty().filter { it.type == "Actor" || it.type == "Director" || it.type == "Writer" }.take(20)
        if (cast.isNotEmpty()) item {
            Column(Modifier.padding(top = 26.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                ShelfTitle("Cast & Crew", Modifier.padding(horizontal = m))
                ScrollRow(contentPadding = PaddingValues(horizontal = m), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                    items(cast, key = { (it.id ?: "") + it.name + it.type }) { p ->
                        Column(Modifier.width(104.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Box(Modifier.size(84.dp).clip(CircleShape).background(Hue.control), Alignment.Center) {
                                Text((p.name ?: "?").take(1), fontWeight = FontWeight.Bold, color = Hue.secondaryText)
                                if (p.id != null && p.primaryImageTag != null) RemoteImage(c?.imageURL(p.id, maxWidth = 200, tag = p.primaryImageTag), Modifier.fillMaxSize())
                            }
                            Text(p.name ?: "", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(p.role?.takeIf { it.isNotBlank() } ?: p.type ?: "", fontSize = 12.sp, color = Hue.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                    }
                }
            }
        }
        if (similar.isNotEmpty()) item { Column(Modifier.padding(top = 30.dp)) { Shelf("More Like This") { items(similar, key = { it.id }) { PosterCard(it, { Nav.open(it) }) } } } }
        item { Spacer(Modifier.height(60.dp)) }
    }
}

/** An episode on a show's page: picture, number, length, watched / downloaded, name and the start of its story. */
@Composable
private fun EpisodeCard(ep: BaseItem, modifier: Modifier) {
    val c = AppState.client
    val hover = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    val hovered by hover.collectIsHoveredAsState()
    Row(modifier.clip(RoundedCornerShape(16.dp)).background(if (hovered) Hue.control else Hue.card.copy(alpha = 0.85f))
        .border(1.dp, if (hovered) Color.White.copy(alpha = 0.14f) else Hue.hairline, RoundedCornerShape(16.dp))
        .hoverable(hover).clickable { Nav.play(ep, ep.resumeTicks) }.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.width(176.dp).aspectRatio(16f / 9f).clip(RoundedCornerShape(10.dp))) {
            RemoteImage(c?.landscapeURL(ep, 500), Modifier.fillMaxSize())
            ep.progress?.let { ProgressBar(it, Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(8.dp), 3.dp) }
        }
        Column(Modifier.weight(1f).padding(start = 16.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("EPISODE ${ep.indexNumber ?: ""}", Modifier.weight(1f), fontSize = 11.sp, fontWeight = FontWeight.Bold, letterSpacing = 1.sp, color = Hue.secondaryText)
                val downloaded = DownloadManager.records[ep.id]?.state == DownloadState.Completed
                Text(listOfNotNull(ep.runtimeText, "Watched".takeIf { ep.userData?.played == true }, "Downloaded".takeIf { downloaded }).joinToString(" · "),
                    fontSize = 12.sp, color = Hue.secondaryText, maxLines = 1)
            }
            Text(ep.name ?: "", fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            ep.overview?.let { Text(it, maxLines = 2, overflow = TextOverflow.Ellipsis, color = Hue.secondaryText, fontSize = 13.sp, lineHeight = 18.sp) }
        }
        if (hovered) RoundIconButton(Icons.Filled.Info, "Episode details", Modifier.padding(start = 8.dp), size = 32.dp) { Nav.open(ep) }
    }
}

private fun formatLeft(ticks: Long): String { val m = (ticks / 600_000_000L).toInt(); return if (m >= 60) "· ${m / 60}h ${m % 60}m left" else "· ${m}m left" }

// MARK: Live TV

private val timeFmt = DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT).withZone(ZoneId.systemDefault())

private enum class GuideCategory(val label: String, val test: (ProgramInfo) -> Boolean) {
    All("All", { true }), Movies("Movies", { it.isMovie == true }), Shows("Shows", { it.isSeries == true && it.isMovie != true }),
    Sports("Sports", { it.isSports == true }), News("News", { it.isNews == true }), Kids("Kids", { it.isKids == true }),
}

/** Minutes of guide per dp: half an hour is 150 dp wide. */
private const val GuideDpPerMinute = 5f

/** TV Guide: every channel against time, what's on now picked out, and the program you pick shown big above it. */
@Composable
fun LiveTVScreen() {
    var channels by remember { mutableStateOf<List<BaseItem>>(emptyList()) }
    var guide by remember { mutableStateOf<Map<String, List<ProgramInfo>>>(emptyMap()) }
    var loading by remember { mutableStateOf(true) }
    var search by remember { mutableStateOf("") }
    var category by remember { mutableStateOf(GuideCategory.All) }
    var now by remember { mutableStateOf(Instant.now()) }
    var picked by remember { mutableStateOf<Pair<BaseItem, ProgramInfo?>?>(null) }
    LaunchedEffect(AppState.client) {
        val c = AppState.client ?: return@LaunchedEffect
        channels = runCatching { c.liveChannels() }.getOrDefault(emptyList())
        guide = runCatching { c.liveGuide(8.0) }.getOrDefault(emptyMap()); loading = false
    }
    LaunchedEffect(Unit) { while (true) { delay(30_000); now = Instant.now() } }
    fun nowOn(ch: BaseItem) = guide[ch.id]?.firstOrNull { (it.start ?: Instant.MAX) <= now && (it.end ?: Instant.MIN) > now } ?: ch.currentProgram
    val q = search.trim()
    val list = channels.filter { ch ->
        val n = nowOn(ch)
        (q.isEmpty() || (ch.name ?: "").contains(q, true) || (ch.channelNumber ?: "").startsWith(q) || guide[ch.id].orEmpty().any { (it.name ?: "").contains(q, true) }) &&
            (category == GuideCategory.All || (n != null && category.test(n)) || guide[ch.id].orEmpty().any(category.test))
    }
    val m = LocalPageMargin.current
    // The guide starts at the last half hour; ‹ › move it by half an hour.
    var shift by remember { mutableIntStateOf(0) }
    val zone = ZoneId.systemDefault()
    val windowStart = remember(now.epochSecond / 1800, shift) {
        now.atZone(zone).withSecond(0).withNano(0).let { it.withMinute(if (it.minute >= 30) 30 else 0) }.toInstant().plusSeconds(shift * 1800L)
    }
    val hScroll = rememberScrollState()
    Column(Modifier.fillMaxSize().padding(horizontal = m), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Spacer(Modifier.height(10.dp))
        PageTitle("TV Guide", if (channels.isEmpty()) null else "${channels.size} Channels · ${timeFmt.format(now)}")
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Segmented(GuideCategory.entries.map { it to it.label }, category) { category = it }
            Spacer(Modifier.weight(1f))
            Row(Modifier.width(240.dp).clip(RoundedCornerShape(50)).background(Hue.card).border(1.dp, Hue.hairline, RoundedCornerShape(50)).padding(horizontal = 12.dp, vertical = 9.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.Search, null, Modifier.size(16.dp), tint = Hue.secondaryText)
                androidx.compose.foundation.text.BasicTextField(search, { search = it }, Modifier.weight(1f).padding(start = 8.dp), singleLine = true,
                    textStyle = androidx.compose.ui.text.TextStyle(color = Hue.text, fontSize = 13.sp, fontFamily = MaterialTheme.typography.bodyMedium.fontFamily),
                    cursorBrush = androidx.compose.ui.graphics.SolidColor(Accent.color),
                    decorationBox = { inner -> Box { if (search.isEmpty()) Text("Filter channels or shows", color = Hue.tertiaryText, fontSize = 13.sp); inner() } })
            }
            Row(Modifier.clip(RoundedCornerShape(50)).background(Hue.card).border(1.dp, Hue.hairline, RoundedCornerShape(50)).padding(3.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(32.dp).clip(CircleShape).clickable { shift-- }, Alignment.Center) { Icon(Icons.Filled.ChevronLeft, "Earlier", Modifier.size(18.dp)) }
                Text(if (shift == 0) "Now" else timeFmt.format(windowStart), Modifier.clip(RoundedCornerShape(50)).clickable { shift = 0 }.padding(horizontal = 14.dp, vertical = 6.dp),
                    fontSize = 13.sp, fontWeight = FontWeight.Bold)
                Box(Modifier.size(32.dp).clip(CircleShape).clickable { shift++ }, Alignment.Center) { Icon(Icons.Filled.ChevronRight, "Later", Modifier.size(18.dp)) }
            }
        }
        when {
            loading -> Box(Modifier.fillMaxSize(), Alignment.Center) { CircularProgressIndicator() }
            channels.isEmpty() -> Text("No Live TV on this server.", color = Hue.secondaryText)
            else -> {
                val sel = picked ?: list.firstOrNull()?.let { it to nowOn(it) }
                sel?.let { (ch, prog) -> GuideBanner(ch, prog, now) }
                Column(Modifier.fillMaxWidth().weight(1f).padding(bottom = 16.dp).panelCard(16.dp)) {
                    // Time ruler.
                    Row(Modifier.fillMaxWidth().height(40.dp).background(Hue.card), verticalAlignment = Alignment.CenterVertically) {
                        Row(Modifier.width(188.dp).padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                            SectionLabel("Channel", Modifier.weight(1f)); Text(timeFmt.format(now), color = Accent.color, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                        }
                        Box(Modifier.weight(1f).fillMaxHeight().horizontalScroll(hScroll)) {
                            Box(Modifier.width((GuideDpPerMinute * 60 * 8).dp).fillMaxHeight()) {
                                (0 until 16).forEach { i ->
                                    val t = windowStart.plusSeconds(i * 1800L)
                                    Text(timeFmt.format(t), Modifier.offset(x = (i * 30 * GuideDpPerMinute).dp).padding(start = 10.dp).align(Alignment.CenterStart),
                                        fontSize = 12.sp, color = Hue.secondaryText, fontWeight = FontWeight.SemiBold)
                                }
                                val nowX = ((now.epochSecond - windowStart.epochSecond) / 60f * GuideDpPerMinute)
                                if (nowX >= 0) Text(timeFmt.format(now), Modifier.offset(x = (nowX - 28).coerceAtLeast(0f).dp).align(Alignment.CenterStart)
                                    .clip(RoundedCornerShape(50)).background(Accent.color).padding(horizontal = 7.dp, vertical = 2.dp),
                                    fontSize = 11.sp, color = Hue.ink, fontWeight = FontWeight.Bold)
                            }
                        }
                    }
                    Box(Modifier.fillMaxWidth().height(1.dp).background(Hue.hairline))
                    LazyColumn(Modifier.fillMaxSize()) {
                        items(list, key = { it.id }) { ch ->
                            GuideRow(ch, guide[ch.id].orEmpty().ifEmpty { listOfNotNull(ch.currentProgram) }, windowStart, now, hScroll,
                                selected = sel?.second?.id, onPick = { p -> picked = ch to p }, onPlay = { Nav.play(ch) })
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun GuideBanner(ch: BaseItem, prog: ProgramInfo?, now: Instant) {
    Row(Modifier.fillMaxWidth().panelCard(18.dp).background(Brush.horizontalGradient(listOf(Color.Transparent, Accent.color.copy(alpha = 0.06f))))
        .padding(horizontal = 22.dp, vertical = 18.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                ch.channelNumber?.let { Text(it, color = Accent.color, fontWeight = FontWeight.Bold, fontSize = 13.sp) }
                Text(ch.name ?: "", fontWeight = FontWeight.Bold, fontSize = 13.sp)
                val s = prog?.start; val e = prog?.end
                if (s != null && e != null) {
                    val live = s <= now && e > now
                    val left = java.time.Duration.between(now, e).toMinutes()
                    Text("·  ${timeFmt.format(s)} – ${timeFmt.format(e)}" + (if (live) " · On Now · " + (if (left >= 60) "${left / 60}h ${left % 60}m left" else "${left}m left") else ""),
                        color = Hue.secondaryText, fontSize = 13.sp)
                }
                prog?.officialRating?.let { MetaBadge(it) }
                if (prog?.isMovie == true) MetaBadge("MOVIE")
            }
            Text(prog?.name ?: ch.name ?: "Live", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            (prog?.overview ?: prog?.episodeTitle)?.let { Text(it, color = Hue.secondaryText, fontSize = 13.sp, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.widthIn(max = 640.dp)) }
        }
        PlayButton({ Nav.play(ch) }) { Icon(Icons.Filled.PlayArrow, null, Modifier.size(18.dp)); Text("  Watch Live") }
    }
}

@Composable
private fun GuideRow(ch: BaseItem, programs: List<ProgramInfo>, windowStart: Instant, now: Instant, hScroll: androidx.compose.foundation.ScrollState,
                     selected: String?, onPick: (ProgramInfo) -> Unit, onPlay: () -> Unit) {
    Row(Modifier.fillMaxWidth().height(70.dp)) {
        Row(Modifier.width(188.dp).fillMaxHeight().clickable(onClickLabel = "Watch ${ch.name}") { onPlay() }.padding(horizontal = 12.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Box(Modifier.size(40.dp).clip(RoundedCornerShape(9.dp)).background(Hue.control).border(1.dp, Hue.hairline, RoundedCornerShape(9.dp)), Alignment.Center) {
                Text((ch.name ?: "TV").filter { it.isLetterOrDigit() }.take(4).uppercase(), fontSize = 10.sp, fontWeight = FontWeight.ExtraBold, color = Hue.secondaryText)
                if (ch.imageTag("Primary") != null) RemoteImage(AppState.client?.imageURL(ch.id, maxWidth = 120, tag = ch.imageTag("Primary")),
                    Modifier.fillMaxSize().background(Hue.control).padding(4.dp), ContentScale.Fit)
            }
            Column {
                ch.channelNumber?.let { Text(it, color = Accent.color, fontWeight = FontWeight.Bold, fontSize = 12.sp) }
                Text(ch.name ?: "", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        Box(Modifier.weight(1f).fillMaxHeight().horizontalScroll(hScroll)) {
            Box(Modifier.width((GuideDpPerMinute * 60 * 8).dp).fillMaxHeight()) {
                val windowEnd = windowStart.plusSeconds(8 * 3600L)
                programs.forEach { p ->
                    val s = p.start ?: return@forEach; val e = p.end ?: return@forEach
                    if (e <= windowStart || s >= windowEnd) return@forEach
                    val from = maxOf(s.epochSecond, windowStart.epochSecond); val to = minOf(e.epochSecond, windowEnd.epochSecond)
                    val x = (from - windowStart.epochSecond) / 60f * GuideDpPerMinute
                    val w = (to - from) / 60f * GuideDpPerMinute
                    val live = s <= now && e > now
                    val isSel = p.id == selected
                    val shape = RoundedCornerShape(10.dp)
                    Column(Modifier.offset(x = x.dp).padding(3.dp).width((w - 6).coerceAtLeast(8f).dp).fillMaxHeight().clip(shape)
                        .background(if (live) Hue.control else Hue.card)
                        .border(if (isSel) 1.5.dp else 1.dp, if (isSel) Accent.color else Hue.hairline, shape)
                        .clickable { if (isSel && live) onPlay() else onPick(p) }.padding(horizontal = 12.dp, vertical = 7.dp),
                        verticalArrangement = Arrangement.SpaceBetween) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(p.name ?: "", Modifier.weight(1f, fill = false), fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Spacer(Modifier.weight(1f))
                            if (live && w > 120) MetaBadge("LIVE", filled = true) else if (p.isPremiere == true && w > 120) MetaBadge("NEW")
                        }
                        Text(listOfNotNull("${timeFmt.format(s)} – ${timeFmt.format(e)}", p.episodeTitle, p.productionYear?.toString()).joinToString(" · "),
                            fontSize = 12.sp, color = Hue.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        if (live) p.progress(now)?.let { ProgressBar(it, Modifier.fillMaxWidth(), 2.dp) }
                    }
                }
                val nowX = (now.epochSecond - windowStart.epochSecond) / 60f * GuideDpPerMinute
                if (nowX >= 0) Box(Modifier.offset(x = nowX.dp).width(2.dp).fillMaxHeight().background(Accent.color.copy(alpha = 0.85f)))
            }
        }
    }
}

@Composable
private fun Section(title: String? = null, footer: String? = null, content: @Composable ColumnScope.() -> Unit) {
    Column {
        title?.let { Eyebrow(it, Hue.secondaryText); Spacer(Modifier.height(8.dp)) }
        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(Hue.card), content = content)
        footer?.let { Text(it, Modifier.padding(6.dp, 8.dp), style = MaterialTheme.typography.bodySmall, color = Hue.secondaryText) }
    }
}

@Composable
private fun Toggle(title: String, on: Boolean, change: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().clickable { change(!on) }.padding(horizontal = 14.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f))
        Switch(on, change, colors = SwitchDefaults.colors(checkedTrackColor = LocalHue.current, checkedThumbColor = Hue.ink))
    }
}

/** Pages reached by name from shared screens (Settings → Family, Requests, Admin…). */
@Composable
fun PathScreen(path: String) {
    when {
        path == "settings" -> SettingsScreen(nav)
        path == "rewind" -> RewindScreen(nav)
        path.startsWith("rewind/story/") -> RewindStoryScreen(path.removePrefix("rewind/story/").toIntOrNull() ?: 0, nav)
        path == "requests" -> RequestsScreen(nav)
        path == "family" -> FamilyScreen(nav)
        path == "quickconnect" -> QuickConnectApproveScreen(nav)
        path == "licences" -> LicencesScreen(nav)
        path.startsWith("licences/") -> LicenceTextScreen(path.removePrefix("licences/").toIntOrNull() ?: -1, nav)
        path == "nowplaying" -> NowPlayingScreen(nav)
        path == "admin" -> com.huefin.desktop.admin.AdminDashboardScreen(nav)
        path.startsWith("admin/user/") -> com.huefin.desktop.admin.AdminUserScreen(path.removePrefix("admin/user/"), nav)
        path.startsWith("admin/") -> com.huefin.desktop.admin.AdminSectionScreen(path.removePrefix("admin/"), nav)
        path.startsWith("book/") -> BookScreen(path.removePrefix("book/"), nav)
        path.startsWith("studio/") -> StudioBrandScreen(path.removePrefix("studio/"), nav)
        else -> PageHeader("Not found")
    }
}

/** Save to this PC: tap to download, shows progress, tap again to retry if it failed. */
@Composable
fun DesktopDownloadButton(item: BaseItem) {
    val rec = DownloadManager.records[item.id]
    SoftButton({ when (rec?.state) { null -> DownloadManager.start(item); DownloadState.Failed -> DownloadManager.retry(item.id); DownloadState.Paused -> DownloadManager.resume(item.id); else -> {} } },
        padding = PaddingValues(10.dp)) {
        when (rec?.state) {
            null -> Icon(Icons.Filled.Download, "Download to this PC")
            DownloadState.Completed -> Icon(Icons.Filled.DownloadDone, "Downloaded", tint = Hue.mint)
            DownloadState.Failed -> Icon(Icons.Filled.Sync, "Download failed, click to retry", tint = Hue.coral)
            DownloadState.Paused -> Icon(Icons.Filled.Pause, "Paused, click to resume")
            else -> Box(Modifier.size(24.dp), Alignment.Center) { CircularProgressIndicator({ rec.progress }, Modifier.size(22.dp), color = Hue.mint, strokeWidth = 3.dp) }
        }
    }
}


/** A version label: its name on the server, else resolution, HDR and size ("4K · Dolby Vision · 58 GB"). */
fun versionLabel(v: com.huefin.desktop.core.MediaSource): String {
    val video = v.videoStream
    val res = video?.height?.let { h -> if (h >= 2000) "4K" else if (h >= 1000) "1080p" else if (h >= 700) "720p" else "${h}p" }
    val range = video?.videoRangeType?.takeIf { it != "SDR" }?.let { r -> when { r.startsWith("DOVI") -> "Dolby Vision"; r.startsWith("HDR10Plus") -> "HDR10+"; else -> r } }
    val size = v.size?.let { "%.1f GB".format(java.util.Locale.US, it / 1_073_741_824.0) }
    val name = v.name?.takeIf { it.isNotBlank() }
    return (listOfNotNull(name) + listOfNotNull(res, range, size).filter { name == null || it !in name }).joinToString(" · ").ifEmpty { "Version" }
}

/** Which version Play uses, when the server has more than one (4K and 1080p, say), like the iPhone app. */
@Composable
private fun VersionPicker(itemId: String, versions: List<com.huefin.desktop.core.MediaSource>) {
    var open by remember { mutableStateOf(false) }
    val current = versions.firstOrNull { it.id == Nav.chosenVersions[itemId] } ?: versions.first()
    Box {
        SoftButton({ open = true }) { Icon(Icons.Filled.VideoLibrary, null); Text(" " + versionLabel(current), maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.widthIn(max = 260.dp)) }
        DropdownMenu(open, { open = false }) {
            Text("Version", Modifier.padding(horizontal = 14.dp, vertical = 6.dp), style = MaterialTheme.typography.labelMedium, color = Hue.secondaryText)
            versions.forEach { v ->
                DropdownMenuItem({ Text((if (v.id == current.id) "✓  " else "     ") + versionLabel(v)) }, { Nav.chosenVersions[itemId] = v.id; open = false })
            }
        }
    }
}
