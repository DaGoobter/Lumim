package com.huefin.app.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.EmojiEvents
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavHostController
import com.huefin.app.core.AppState
import com.huefin.app.core.RewindData
import com.huefin.app.core.RewindSeason
import com.huefin.app.core.RewindSlide
import com.huefin.app.core.rewindStory
import com.huefin.app.core.setRewindSharing
import kotlinx.coroutines.launch

/** Opens one year's Rewind as a full-screen story (route "rewind/story/{year}"). */
@Composable
fun RewindStoryScreen(year: Int, nav: NavHostController) {
    var data by remember { mutableStateOf<RewindData?>(null) }
    var loaded by remember { mutableStateOf(false) }
    LaunchedEffect(year) { data = AppState.client?.rewindStory(year); loaded = true }
    val d = data
    androidx.compose.ui.window.Dialog(
        onDismissRequest = { nav.popBackStack() },
        properties = androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false),
    ) { StoryOrEmpty(year, loaded, d, nav) }
}

@Composable
private fun StoryOrEmpty(year: Int, loaded: Boolean, d: RewindData?, nav: NavHostController) {
    when {
        !loaded -> Box(Modifier.fillMaxSize().background(Hue.night), Alignment.Center) { CircularProgressIndicator() }
        d == null || d.titles == 0 -> Box(Modifier.fillMaxSize().background(Hue.night).padding(32.dp), Alignment.Center) {
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
                Text("Nothing yet for $year", fontSize = 28.sp, fontWeight = FontWeight.Black, color = Color.White)
                Text("Finish a movie or an episode and it'll show up in your Rewind.", color = Color.White.copy(alpha = 0.8f))
                Button(onClick = { nav.popBackStack() }) { Text("Back") }
            }
        }
        else -> RewindStory(d) { nav.popBackStack() }
    }
}

private object Sizes {
    var tv = false
    val big get() = if (tv) 96.sp else 60.sp
    val mid get() = if (tv) 52.sp else 32.sp
    val body get() = if (tv) 26.sp else 18.sp
    val small get() = if (tv) 20.sp else 14.sp
    val pad get() = if (tv) 96.dp else 24.dp
    /** Room for the progress bar and close button above each slide. */
    val topInset get() = if (tv) 110.dp else 76.dp
    val chart get() = if (tv) 320.dp else 240.dp
    val backdrop get() = if (tv) 300.dp else 200.dp
    val posters get() = if (tv) 900.dp else 560.dp
}

private fun hueOf(s: RewindSlide): Pair<Color, Color> = when (s) {
    RewindSlide.Intro -> Hue.coral to Hue.violet
    RewindSlide.Hours -> Hue.amber to Hue.coral
    RewindSlide.Months -> Hue.sun to Hue.mint
    RewindSlide.TopShows -> Hue.sky to Hue.violet
    RewindSlide.TopMovies -> Hue.violet to Hue.coral
    RewindSlide.Genres -> Hue.mint to Hue.sky
    RewindSlide.BigDays -> Hue.coral to Hue.amber
    RewindSlide.LittleThings -> Hue.sky to Hue.mint
    RewindSlide.Persona -> Hue.violet to Hue.coral
    RewindSlide.Together -> Hue.mint to Hue.sun
    RewindSlide.Summary -> Hue.amber to Hue.violet
}

/**
 * Huefin Rewind as a story: full-screen slides, one idea each, every slide its own colour.
 * Phones and tablets: tap the right side for next, the left side for back. TV: left/right on the remote, OK for next.
 */
@Composable
fun RewindStory(initial: RewindData, onClose: () -> Unit) {
    Sizes.tv = isTv()
    var data by remember { mutableStateOf(initial) }
    var index by remember { mutableIntStateOf(0) }
    val slides = data.slides
    val slide = slides[index.coerceIn(0, slides.size - 1)]
    val (h1, h2) = hueOf(slide)
    val c1 by animateColorAsState(h1, tween(600), label = "glow1")
    val c2 by animateColorAsState(h2, tween(600), label = "glow2")
    val focus = remember { FocusRequester() }
    var width by remember { mutableIntStateOf(1) }
    fun next() { if (index < slides.size - 1) index++ }
    fun back() { if (index > 0) index-- }
    BackHandler { onClose() }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }

    Box(
        Modifier.fillMaxSize()
            .background(Hue.night)
            .background(Brush.radialGradient(listOf(c1.copy(alpha = 0.85f), Color.Transparent), center = Offset(Float.POSITIVE_INFINITY, 0f), radius = 1600f))
            .background(Brush.radialGradient(listOf(c2.copy(alpha = 0.5f), Color.Transparent), center = Offset(0f, Float.POSITIVE_INFINITY), radius = 1500f))
            .onSizeChanged { width = it.width }
            .focusRequester(focus)
            .focusable()
            .onKeyEvent { e ->
                if (e.type != KeyEventType.KeyDown) return@onKeyEvent false
                when (e.key) {
                    Key.DirectionLeft -> { back(); true }
                    Key.DirectionRight, Key.DirectionCenter, Key.Enter, Key.MediaPlayPause, Key.Spacebar -> { next(); true }
                    else -> false
                }
            }
            .pointerInput(slides.size) { detectTapGestures { o -> if (o.x < width / 3f) back() else next() } }
    ) {
        AnimatedContent(slide, transitionSpec = { (fadeIn(tween(350)) + scaleIn(initialScale = 0.94f)) togetherWith fadeOut(tween(200)) }, label = "slide") { s ->
            // Clear of the status bar and the progress bar/close button, and a readable width on tablets and big windows.
            Box(Modifier.fillMaxSize().then(if (Sizes.tv) Modifier else Modifier.systemBarsPadding()), contentAlignment = Alignment.TopCenter) {
                Box(Modifier.fillMaxHeight().widthIn(max = if (Sizes.tv) 1400.dp else 820.dp).fillMaxWidth()
                    .padding(start = Sizes.pad, end = Sizes.pad, top = Sizes.topInset, bottom = Sizes.pad)) {
                    SlideContent(s, data, c1, c2, onShared = { fresh -> val at = s; data = fresh; index = fresh.slides.indexOf(at).coerceAtLeast(0) })
                }
            }
        }
        Row(Modifier.fillMaxWidth().padding(horizontal = Sizes.pad * 0.6f, vertical = 12.dp).statusBarsPadding(), horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
            slides.indices.forEach { i ->
                Box(Modifier.weight(1f).height(4.dp).clip(CircleShape).background(if (i <= index) Color.White else Color.White.copy(alpha = 0.25f)))
            }
            if (!Sizes.tv) {
                IconButton(onClick = onClose) { Icon(Icons.Filled.Close, "Close Rewind", tint = Color.White) }
            }
        }
    }
}

@Composable
private fun SlideContent(s: RewindSlide, d: RewindData, hue: Color, hue2: Color, onShared: (RewindData) -> Unit) {
    val white = Color.White
    when (s) {
        RewindSlide.Intro -> Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.Center) {
            T("Huefin Rewind", Sizes.mid * 0.6f, hue, FontWeight.Black)
            T("Your ${d.year}", Sizes.big * 1.2f, white, FontWeight.Black)
            T("A year of pressing play. Let's look back.", Sizes.body)
            d.estimateNote?.let { Spacer(Modifier.height(12.dp)); T(it, Sizes.small, white.copy(alpha = 0.7f)) }
            Spacer(Modifier.height(40.dp))
            T(if (Sizes.tv) "Press right on the remote to begin" else "Tap to begin", Sizes.small, white.copy(alpha = 0.6f))
        }

        RewindSlide.Hours -> Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.Center) {
            T("You watched", Sizes.body)
            CountUp(d.hours, Sizes.big * 1.4f, hue)
            T(if (d.hours == 1) "hour" else "hours", Sizes.mid, white, FontWeight.Black)
            T("${d.titles.n()} titles · ${d.movies.n()} movies · ${d.episodes.n()} episodes", Sizes.body)
            Spacer(Modifier.height(8.dp))
            val p = d.percentile
            if (p != null && p >= 10) T("That's more than $p% of the people on this server.", Sizes.body, white, FontWeight.Bold)
            else if (d.minutes >= 60) { val days = maxOf(1, d.minutes / 60 / 24); T("That's about $days full day${if (days == 1) "" else "s"} of screen time.", Sizes.body) }
            if (d.liveMinutes >= 60) T("Plus ${d.liveMinutes / 60} hours of Live TV.", Sizes.small, white.copy(alpha = 0.75f))
        }

        RewindSlide.Months -> Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterVertically)) {
            T("Your year, month by month", Sizes.body)
            d.busiestMonth?.let { m ->
                T(RewindData.monthName(m), Sizes.big, hue, FontWeight.Black)
                T(if (d.offline) "was your busiest month: ${d.months[m]} titles." else "was your busiest month: ${d.months[m] / 60} hours.", Sizes.body)
            }
            Spacer(Modifier.height(12.dp))
            MonthBars(d.months, hue, d.busiestMonth, Modifier.fillMaxWidth().height(Sizes.chart))
        }

        RewindSlide.TopShows -> Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterVertically)) {
            T("Your #1 show", Sizes.body)
            d.topShows.firstOrNull()?.let { top ->
                Art(top.id, "Backdrop", Modifier.fillMaxWidth().height(Sizes.backdrop).clip(RoundedCornerShape(20.dp)))
                T(top.name, Sizes.mid, white, FontWeight.Black, maxLines = 2)
                T("${top.count} episode${if (top.count == 1) "" else "s"}${if (top.minutes > 0) " · ${top.minutes / 60} hours" else ""}", Sizes.body, hue, FontWeight.Bold)
            }
            Ranked(d.topShows.drop(1).map { it.name to "${it.count} ep" }, 2, hue)
        }

        RewindSlide.TopMovies -> Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically)) {
            T("Your top movies", Sizes.body)
            Row(Modifier.widthIn(max = Sizes.posters), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                d.topMovies.take(3).forEachIndexed { i, m ->
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Box {
                            Art(m.id, "Primary", Modifier.fillMaxWidth().aspectRatio(2f / 3f).clip(RoundedCornerShape(14.dp)))
                            T("${i + 1}", Sizes.mid * 0.8f, white, FontWeight.Black, modifier = Modifier.padding(8.dp))
                        }
                        T(m.name, Sizes.small, white, FontWeight.Bold, maxLines = 2)
                        if (m.count > 1) T("Watched ${m.count}×", Sizes.small, hue)
                    }
                }
                repeat(3 - d.topMovies.take(3).size) { Spacer(Modifier.weight(1f)) }
            }
            Ranked(d.topMovies.drop(3).map { it.name to (if (it.count > 1) "${it.count}×" else "") }, 4, hue)
        }

        RewindSlide.Genres -> Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.Center) {
            T("You were mostly in the mood for", Sizes.body)
            d.topGenres.firstOrNull()?.let { T(it.name, Sizes.big, hue, FontWeight.Black, maxLines = 2) }
            Spacer(Modifier.height(16.dp))
            GenreBars(d.topGenres.take(5), hue)
        }

        RewindSlide.BigDays -> Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(28.dp, Alignment.CenterVertically)) {
            d.binge?.let { b ->
                Column {
                    T("Biggest binge", Sizes.body, hue, FontWeight.Bold)
                    T("${b.episodes} episodes of ${b.name}", Sizes.mid * 0.9f, white, FontWeight.Black, maxLines = 3)
                    T("in one day — ${RewindData.pretty(b.date)}.", Sizes.body)
                }
            }
            d.busiestDay?.let { day ->
                Column {
                    T("Your biggest day", Sizes.body, hue2, FontWeight.Bold)
                    T(RewindData.pretty(day.date), Sizes.mid * 0.9f, white, FontWeight.Black)
                    T(if (day.minutes > 0) "${hoursText(day.minutes)} of watching, ${day.titles} titles." else "${day.titles} titles in one day.", Sizes.body)
                }
            }
            if (d.lateNightPercent >= 15) T("${d.lateNightPercent}% of your plays started after 10 pm.", Sizes.body, white, FontWeight.Bold)
        }

        RewindSlide.LittleThings -> Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(28.dp, Alignment.CenterVertically)) {
            d.first?.let { f -> Fact("Where it started", f.name, f.date?.let { "Your first watch of the year, ${RewindData.pretty(it)}." } ?: "Your first watch of the year.", hue) }
            d.favoriteDevice?.let { Fact("Favourite screen", it, "Where you spent most of your watching time.", hue2) }
            if (d.rewatches > 0) Fact("On repeat", "${d.rewatches} rewatch${if (d.rewatches == 1) "" else "es"}", "Titles you came back to more than once.", hue)
        }

        RewindSlide.Persona -> Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.Center) {
            T("Your watcher type", Sizes.body)
            T(d.persona.name, Sizes.big, hue, FontWeight.Black, maxLines = 2)
            if (d.persona.blurb.isNotEmpty()) T(d.persona.blurb, Sizes.body)
        }

        RewindSlide.Together -> Together(d, hue, hue2, onShared)

        RewindSlide.Summary -> SummarySlide(d)
    }
}

@Composable
private fun Together(d: RewindData, hue: Color, hue2: Color, onShared: (RewindData) -> Unit) {
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(18.dp, Alignment.CenterVertically)) {
        T("This server's year", Sizes.body)
        T("${d.server.hours.n()} hours", Sizes.mid, hue, FontWeight.Black)
        val line = buildString {
            append("watched by ${d.server.people} people")
            d.server.topShow?.let { append(". The favourite show: ${it.name}") }
            d.server.topMovie?.let { append("; the favourite movie: ${it.name}") }
            append(".")
        }
        T(line, Sizes.body)
        if (d.sharing) {
            d.twin?.let { t ->
                Column {
                    T("Your watch twin", Sizes.body, hue2, FontWeight.Bold)
                    T(t.name, Sizes.mid * 0.9f, Color.White, FontWeight.Black)
                    val more = if (t.shared > t.titles.size) " and ${t.shared - t.titles.size} more" else ""
                    T("You both watched ${t.titles.joinToString(", ") { it.name }}$more.", Sizes.body)
                }
            }
            if (d.awards.isNotEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    T("Server awards", Sizes.body, hue2, FontWeight.Bold)
                    d.awards.forEach { a ->
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Icon(Icons.Filled.EmojiEvents, null, tint = if (a.you) Hue.sun else Color.White.copy(alpha = 0.6f))
                            T("${a.title}: " + (if (a.you) "You! (${a.detail})" else "${a.name} (${a.detail})"), Sizes.small, Color.White, if (a.you) FontWeight.Bold else FontWeight.Normal)
                        }
                    }
                }
            } else T("Awards show up once at least two people here share their Rewind.", Sizes.small, Color.White.copy(alpha = 0.75f))
        } else {
            T("Share your Rewind with the people on this server to find your watch twin and see who wins the server awards. Only people who share are named.", Sizes.small, Color.White.copy(alpha = 0.85f))
            if (Sizes.tv) T("Turn it on in Settings → Huefin Rewind.", Sizes.body, Color.White, FontWeight.Bold)
            else Button(
                onClick = {
                    busy = true
                    scope.launch {
                        val c = AppState.client
                        if (c != null && c.setRewindSharing(true)) c.rewindStory(d.year)?.let(onShared)
                        busy = false
                    }
                },
                enabled = !busy,
                colors = ButtonDefaults.buttonColors(containerColor = hue, contentColor = Hue.ink),
            ) { Text(if (busy) "Sharing…" else "Share my Rewind", fontWeight = FontWeight.Bold) }
        }
    }
}

@Composable
private fun SummarySlide(d: RewindData) {
    val layer = rememberGraphicsLayer()
    val ctx = androidx.compose.ui.platform.LocalContext.current
    val scope = rememberCoroutineScope()
    Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically)) {
        RewindSummaryCard(d, Modifier.weight(1f, fill = false).drawWithContent { layer.record { this@drawWithContent.drawContent() }; drawLayer(layer) })
        if (Sizes.tv) T("Open Huefin Rewind on your phone to share this card.", Sizes.small, Color.White.copy(alpha = 0.75f))
        else Button(
            onClick = { scope.launch { shareCard(ctx, layer, d.year) } },
            colors = ButtonDefaults.buttonColors(containerColor = Hue.paper, contentColor = Hue.ink),
        ) {
            Icon(Icons.Filled.Share, null); Spacer(Modifier.width(8.dp)); Text("Share my Rewind", fontWeight = FontWeight.Bold)
        }
    }
}

private suspend fun shareCard(ctx: android.content.Context, layer: GraphicsLayer, year: Int) {
    runCatching {
        val bmp = layer.toImageBitmap().asAndroidBitmap()
        val dir = java.io.File(ctx.cacheDir, "rewind").apply { mkdirs() }
        val file = java.io.File(dir, "huefin-rewind-$year.png")
        file.outputStream().use { bmp.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }
        val uri = androidx.core.content.FileProvider.getUriForFile(ctx, "${ctx.packageName}.files", file)
        val send = android.content.Intent(android.content.Intent.ACTION_SEND).apply {
            type = "image/png"
            putExtra(android.content.Intent.EXTRA_STREAM, uri)
            addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        ctx.startActivity(android.content.Intent.createChooser(send, "Share your Rewind").addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}

/** The one card that sums the year up, made to be saved or sent. */
@Composable
fun RewindSummaryCard(d: RewindData, modifier: Modifier = Modifier) {
    Column(
        modifier.widthIn(max = 360.dp).aspectRatio(9f / 16f).clip(RoundedCornerShape(28.dp))
            .background(Hue.night)
            .background(Brush.radialGradient(listOf(Hue.violet.copy(alpha = 0.9f), Color.Transparent), center = Offset(Float.POSITIVE_INFINITY, 0f), radius = 1100f))
            .background(Brush.radialGradient(listOf(Hue.coral.copy(alpha = 0.7f), Color.Transparent), center = Offset(0f, Float.POSITIVE_INFINITY), radius = 1000f))
            .padding(24.dp),
    ) {
        // Spread over the whole card (no empty bottom half), sized to read well when shared as a picture.
        Row { Text("Huefin Rewind", color = Color.White, fontWeight = FontWeight.Black, fontSize = 17.sp); Spacer(Modifier.weight(1f)); Text("${d.year}", color = Color.White, fontWeight = FontWeight.Black, fontSize = 17.sp) }
        Spacer(Modifier.weight(1f).heightIn(min = 10.dp))
        Text(d.persona.name, color = Hue.sun, fontWeight = FontWeight.Black, fontSize = 32.sp, maxLines = 2, lineHeight = 36.sp)
        if (d.persona.blurb.isNotEmpty()) Text(d.persona.blurb, color = Color.White.copy(alpha = 0.85f), fontWeight = FontWeight.SemiBold, fontSize = 13.sp, lineHeight = 17.sp, maxLines = 3, modifier = Modifier.padding(top = 4.dp))
        Spacer(Modifier.weight(1f).heightIn(min = 10.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(18.dp)) {
            listOf(d.hours.n() to "hours", d.movies.n() to "movies", d.episodes.n() to "episodes").forEach { (n, l) ->
                Column { Text(n, color = Color.White, fontWeight = FontWeight.Black, fontSize = 28.sp); Text(l, color = Color.White.copy(alpha = 0.8f), fontSize = 12.sp, fontWeight = FontWeight.Bold) }
            }
        }
        Spacer(Modifier.weight(1f).heightIn(min = 10.dp))
        if (d.topShows.isNotEmpty()) { CardList("Top shows", d.topShows.take(5).map { it.name }, Hue.sky); Spacer(Modifier.weight(1f).heightIn(min = 10.dp)) }
        if (d.topMovies.isNotEmpty()) { CardList("Top movies", d.topMovies.take(3).map { it.name }, Hue.coral); Spacer(Modifier.weight(1f).heightIn(min = 10.dp)) }
        Row(verticalAlignment = Alignment.Bottom) {
            d.topGenres.firstOrNull()?.let { Text("Top genre: ${it.name}", color = Hue.mint, fontWeight = FontWeight.Bold, fontSize = 14.sp, modifier = Modifier.weight(1f)) } ?: Spacer(Modifier.weight(1f))
            Text("Made with Huefin", color = Color.White.copy(alpha = 0.6f), fontWeight = FontWeight.Bold, fontSize = 12.sp)
        }
    }
}

@Composable
private fun CardList(title: String, names: List<String>, hue: Color) {
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(title, color = hue, fontWeight = FontWeight.Black, fontSize = 13.sp)
        names.forEachIndexed { i, n -> Text("${i + 1}. $n", color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis) }
    }
}

// ---------------------------------------------------------------- small pieces

@Composable
private fun T(text: String, size: TextUnit, color: Color = Color.White, weight: FontWeight = FontWeight.Normal, maxLines: Int = Int.MAX_VALUE, modifier: Modifier = Modifier) {
    Text(text, modifier, color = color, fontSize = size, fontWeight = weight, lineHeight = size * 1.15f, maxLines = maxLines, overflow = TextOverflow.Ellipsis)
}

@Composable
private fun CountUp(target: Int, size: TextUnit, color: Color) {
    val v = remember { Animatable(0f) }
    LaunchedEffect(target) { v.snapTo(0f); v.animateTo(target.toFloat(), tween(1200)) }
    T(v.value.toInt().n(), size, color, FontWeight.Black)
}

@Composable
private fun MonthBars(values: List<Int>, hue: Color, highlight: Int?, modifier: Modifier) {
    val top = maxOf(1, values.maxOrNull() ?: 1)
    val grow = remember { Animatable(0f) }
    LaunchedEffect(Unit) { grow.animateTo(1f, tween(900)) }
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.Bottom) {
        values.forEachIndexed { i, v ->
            Column(Modifier.weight(1f).fillMaxHeight(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Bottom) {
                Box(Modifier.fillMaxWidth().fillMaxHeight((v.toFloat() / top * grow.value).coerceIn(0.02f, 0.9f)).clip(RoundedCornerShape(6.dp))
                    .background(if (i == highlight) hue else Color.White.copy(alpha = 0.35f)))
                Spacer(Modifier.height(4.dp))
                T(RewindData.monthName(i).take(1), Sizes.small, Color.White.copy(alpha = 0.7f))
            }
        }
    }
}

@Composable
private fun GenreBars(genres: List<RewindData.Genre>, hue: Color) {
    val top = maxOf(1, genres.firstOrNull()?.count ?: 1)
    val grow = remember { Animatable(0f) }
    LaunchedEffect(Unit) { grow.animateTo(1f, tween(900)) }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        genres.forEachIndexed { i, g ->
            T(g.name, Sizes.small, Color.White, FontWeight.Bold)
            Box(Modifier.fillMaxWidth((g.count.toFloat() / top * grow.value).coerceIn(0.03f, 1f)).height(10.dp).clip(CircleShape)
                .background(if (i == 0) hue else Color.White.copy(alpha = 0.4f)))
        }
    }
}

@Composable
private fun Ranked(rows: List<Pair<String, String>>, start: Int, hue: Color) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        rows.forEachIndexed { i, (name, extra) ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                T("${start + i}", Sizes.body, hue, FontWeight.Black, modifier = Modifier.width(if (Sizes.tv) 56.dp else 32.dp))
                T(name, Sizes.body, Color.White, FontWeight.Bold, maxLines = 1, modifier = Modifier.weight(1f))
                T(extra, Sizes.small, Color.White.copy(alpha = 0.7f))
            }
        }
    }
}

@Composable
private fun Fact(label: String, big: String, small: String, hue: Color) {
    Column {
        T(label, Sizes.body, hue, FontWeight.Bold)
        T(big, Sizes.mid * 0.8f, Color.White, FontWeight.Black, maxLines = 2)
        T(small, Sizes.small, Color.White.copy(alpha = 0.8f))
    }
}

@Composable
private fun Art(id: String, type: String, modifier: Modifier) {
    val url = if (id.isEmpty()) null else AppState.client?.imageURL(id, type, if (type == "Backdrop") 1280 else 500)
    if (url != null) RemoteImage(url, modifier, ContentScale.Crop)
    else Box(modifier.background(Color.White.copy(alpha = 0.08f)), Alignment.Center) { Icon(Icons.Filled.AutoAwesome, null, tint = Color.White.copy(alpha = 0.4f)) }
}

/** 1915 → "1,915". */
private fun Int.n(): String = "%,d".format(this)

private fun hoursText(minutes: Int) = when {
    minutes >= 120 -> "${minutes / 60} hours"
    minutes >= 60 -> "1 hour ${minutes - 60} min"
    else -> "$minutes minutes"
}

/** The Home banner while Rewind is out (December and January). */
@Composable
fun RewindBanner(nav: NavHostController, modifier: Modifier = Modifier) {
    val year = RewindSeason.featuredYear() ?: return
    val tv = isTv()
    Row(
        modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp))
            .background(Brush.horizontalGradient(listOf(Hue.violet, Hue.coral, Hue.amber)))
            .tvFocusRing(RoundedCornerShape(22.dp))
            .clickableRow { nav.navigate("rewind/story/$year") }
            .padding(if (tv) 28.dp else 18.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Icon(Icons.Filled.AutoAwesome, null, tint = Color.White, modifier = Modifier.size(if (tv) 44.dp else 30.dp))
        Column(Modifier.weight(1f)) {
            Text("Your $year Rewind is here", color = Color.White, fontWeight = FontWeight.Black, fontSize = if (tv) 30.sp else 20.sp)
            Text("Your year of watching: top shows, big binges, your watcher type and more.", color = Color.White.copy(alpha = 0.9f), fontSize = if (tv) 18.sp else 13.sp)
        }
        Icon(Icons.Filled.ChevronRight, null, tint = Color.White)
    }
}

private fun Modifier.clickableRow(onClick: () -> Unit): Modifier = this.then(Modifier.clickable(onClick = onClick))
