package com.huefin.desktop.ui

import androidx.compose.foundation.background
import kotlinx.coroutines.launch
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.runtime.getValue
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.WifiOff
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.runtime.remember
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import com.huefin.desktop.core.AppState
import com.huefin.desktop.core.BaseItem

/** Window width class: compact (phones, Flip/Razr outer screens), medium (unfolded Flip, small tablets), expanded (Fold inner screens). */
enum class WidthClass { Compact, Medium, Expanded }
val LocalWidthClass = compositionLocalOf { WidthClass.Compact }

@Composable
fun cardScale(): Float = when (LocalWidthClass.current) { WidthClass.Compact -> 1f; WidthClass.Medium -> 1.15f; WidthClass.Expanded -> 1.4f }

/**
 * An image from the server, fetched at exactly the size it's drawn on screen (the server resizes with
 * high quality), so it's shown pixel for pixel with no extra scaling that could make it look grainy.
 */
@Composable
fun RemoteImage(url: String?, modifier: Modifier = Modifier, contentScale: ContentScale = ContentScale.Crop) {
    androidx.compose.foundation.layout.BoxWithConstraints(if (contentScale == ContentScale.Crop) modifier.background(Color.White.copy(alpha = 0.06f)) else modifier) {
        if (url == null) return@BoxWithConstraints
        val w = if (constraints.hasBoundedWidth) constraints.maxWidth else 0
        val h = if (constraints.hasBoundedHeight) constraints.maxHeight else 0
        val sized = remember(url, w, h) { sizedURL(url, w, h, contentScale == ContentScale.Crop) }
        val ctx = coil3.compose.LocalPlatformContext.current
        val request = remember(sized) { coil3.request.ImageRequest.Builder(ctx).data(sized).size(coil3.size.Size.ORIGINAL).build() }
        AsyncImage(model = request, contentDescription = null, contentScale = contentScale, modifier = Modifier.fillMaxSize(),
            filterQuality = androidx.compose.ui.graphics.FilterQuality.Medium)
    }
}

private val sizeParams = Regex("""([?&])(maxWidth|maxHeight|fillWidth|fillHeight)=\d+""")
private fun sizedURL(url: String, w: Int, h: Int, crop: Boolean): String {
    if (w <= 0 || !url.contains("/Images/")) return url
    fun bucket(v: Int) = ((v + 15) / 16) * 16   // round up a little so nearby sizes share the cache
    val base = sizeParams.replace(url) { if (it.groupValues[1] == "?") "?" else "" }.replace("?&", "?")
    val sep = if (base.contains('?')) "&" else "?"
    return if (crop && h > 0) "$base${sep}fillWidth=${bucket(w)}&fillHeight=${bucket(h)}"
    else "$base${sep}maxWidth=${bucket(w)}" + (if (h > 0) "&maxHeight=${bucket(h)}" else "")
}

@Composable
fun ProgressBar(value: Double, modifier: Modifier = Modifier, height: Dp = 4.dp) {
    Box(modifier.height(height).clip(CircleShape).background(Color.White.copy(alpha = 0.22f))) {
        Box(Modifier.fillMaxHeight().fillMaxWidth(value.toFloat().coerceIn(0f, 1f)).clip(CircleShape).background(Accent.color))
    }
}

private val CardShape = RoundedCornerShape(14.dp)

@Composable
fun WatchedBadge(item: BaseItem, modifier: Modifier = Modifier) {
    val hue = LocalHue.current
    val played = item.userData?.played == true
    val unplayed = item.userData?.unplayedItemCount ?: 0
    if (played) Icon(Icons.Filled.CheckCircle, "Watched", tint = hue, modifier = modifier.padding(6.dp).size(20.dp).background(Hue.ink, CircleShape))
    else if (unplayed > 0) Text("$unplayed", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = Hue.ink,
        modifier = modifier.padding(6.dp).background(hue, CircleShape).padding(horizontal = 7.dp, vertical = 2.dp))
}

@Composable
fun PosterCard(item: BaseItem, onClick: () -> Unit, width: Dp = 120.dp) {
    val c = AppState.client
    val w = width * cardScale()
    Column(Modifier.width(w).clickable(onClick = onClick), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Box(Modifier.fillMaxWidth().aspectRatio(2f / 3f).outlined(16.dp)) {
            RemoteImage(c?.posterURL(item, 400), Modifier.fillMaxSize())
            WatchedBadge(item, Modifier.align(Alignment.TopEnd))
            item.progress?.let { ProgressBar(it, Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(8.dp)) }
        }
        Text(item.displayTitle, style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
        item.productionYear?.let { Text("$it", style = MaterialTheme.typography.labelSmall, color = Hue.secondaryText) }
    }
}

@Composable
fun LandscapeCard(item: BaseItem, onClick: () -> Unit, width: Dp = 240.dp, subtitle: String? = null) {
    val c = AppState.client
    val w = width * cardScale()
    Column(Modifier.width(w).clickable(onClick = onClick), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Box(Modifier.fillMaxWidth().aspectRatio(16f / 9f).outlined(16.dp)) {
            RemoteImage(c?.landscapeURL(item), Modifier.fillMaxSize())
            item.progress?.let { ProgressBar(it, Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(horizontal = 12.dp, vertical = 10.dp), 3.dp) }
        }
        if ((item.progress ?: 0.0) > 0) item.runTimeTicks?.let { t ->
            val m = ((t - item.resumeTicks) / 600_000_000L).toInt().coerceAtLeast(1)
            Text("CONTINUE · " + (if (m >= 60) "${m / 60}H ${m % 60}M LEFT" else "${m}M LEFT"), fontSize = 11.sp, fontWeight = FontWeight.Bold,
                letterSpacing = 0.8.sp, color = Hue.secondaryText, modifier = Modifier.padding(top = 4.dp))
        }
        Text(item.displayTitle, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
        (subtitle ?: item.episodeLabel ?: item.productionYear?.toString())?.let {
            Text(it, style = MaterialTheme.typography.labelSmall, color = Hue.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

@Composable
fun SquareCard(item: BaseItem, onClick: () -> Unit, width: Dp = 130.dp, circle: Boolean = false) {
    val c = AppState.client
    val w = width * cardScale()
    val shape = if (circle) CircleShape else CardShape
    Column(Modifier.width(w).clickable(onClick = onClick), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Box(Modifier.fillMaxWidth().aspectRatio(1f).clip(shape).border(1.dp, Hue.hairline, shape)) {
            if (item.isLiveChannel) RemoteImage(c?.imageURL(item.id, maxWidth = 300, tag = item.imageTag("Primary")),
                Modifier.fillMaxSize().padding(14.dp), ContentScale.Fit)
            else RemoteImage(c?.albumArtURL(item, 300), Modifier.fillMaxSize())
        }
        Text(item.name ?: "", style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(item.artistLine ?: item.channelNumber ?: " ", style = MaterialTheme.typography.labelSmall, color = Hue.secondaryText, maxLines = 1)
    }
}

@Composable
fun ShelfTitle(title: String, modifier: Modifier = Modifier) {
    Row(modifier, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, letterSpacing = (-0.3).sp)
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, Modifier.size(20.dp), tint = Hue.secondaryText)
    }
}

@Composable
fun Shelf(title: String, content: LazyListScope.() -> Unit) {
    val margin = LocalPageMargin.current
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        ShelfTitle(title, Modifier.padding(horizontal = margin))
        ScrollRow(contentPadding = PaddingValues(horizontal = margin, vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(18.dp), content = content)
    }
}

@Composable
fun ErrorBanner(message: String, retry: (() -> Unit)? = null) {
    Column(Modifier.fillMaxWidth().padding(16.dp).background(Hue.card, RoundedCornerShape(14.dp)).padding(16.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(Icons.Filled.WifiOff, null, Modifier.size(18.dp)); Text(message, style = MaterialTheme.typography.bodySmall)
        }
        if (retry != null) SoftButton(retry) { Text("Try again") }
    }
}

@Composable
fun Chip(text: String, color: Color = Hue.wash, textColor: Color = Hue.text) {
    Text(text, fontSize = 11.sp, fontWeight = FontWeight.Bold, color = textColor,
        modifier = Modifier.background(color, RoundedCornerShape(8.dp)).padding(horizontal = 8.dp, vertical = 4.dp))
}

@Composable
fun Avatar(name: String, size: Dp = 36.dp, color: Color = LocalHue.current) {
    Box(Modifier.size(size).background(color, CircleShape), contentAlignment = Alignment.Center) {
        Text(name.take(1).uppercase(), color = Hue.ink, fontWeight = FontWeight.ExtraBold, fontSize = (size.value * 0.42f).sp)
    }
}

/** The left and right margin of pages on a big screen (same as the Apple TV app's safe area). */
val PageMargin = 64.dp
/** Page side margin: smaller beside the sidebar (the panel already sits in from the window's edge). */
val LocalPageMargin = compositionLocalOf { PageMargin }

@Composable
fun VSpace(h: Dp) = Spacer(Modifier.height(h))

/**
 * The Huefin logo: a white "h" on a dark tile whose edges glow with the same slowly turning rainbow as the selected
 * section (the eclipse). [animated] false keeps it still (tiny copies, screenshots).
 */
@Composable
fun HuefinMark(size: Dp, tile: Boolean = true, animated: Boolean = true) {
    val turn = if (animated) eclipseTurn() else null
    androidx.compose.foundation.Canvas(Modifier.size(size).clip(RoundedCornerShape(size * 0.23f))) {
        val k = this.size.width / 100f
        if (tile) {
            drawRect(eclipseBrush(turn?.value ?: 0.08f, center))
            // A dark middle, so the colours ring the edge like an eclipse and the h stays crisp.
            drawRect(Brush.radialGradient(0f to Color(0xFF0B0D12).copy(alpha = 0.92f), 0.55f to Color(0xFF0B0D12).copy(alpha = 0.6f),
                1f to Color(0xFF0B0D12).copy(alpha = 0.1f), center = center, radius = this.size.width * 0.78f))
        }
        val h = androidx.compose.ui.graphics.Path().apply {
            moveTo(36 * k, 18 * k); lineTo(36 * k, 82 * k)
            moveTo(36 * k, 58 * k); cubicTo(36 * k, 44 * k, 46 * k, 38 * k, 54 * k, 38 * k)
            cubicTo(63 * k, 38 * k, 66 * k, 45 * k, 66 * k, 54 * k); lineTo(66 * k, 82 * k)
        }
        val round = androidx.compose.ui.graphics.StrokeCap.Round; val join = androidx.compose.ui.graphics.StrokeJoin.Round
        drawPath(h, Color.Black.copy(alpha = 0.35f), style = androidx.compose.ui.graphics.drawscope.Stroke(15 * k, cap = round, join = join))
        drawPath(h, Color.White, style = androidx.compose.ui.graphics.drawscope.Stroke(11.5f * k, cap = round, join = join))
    }
}

/** "huefin": white letters with the colours glowing softly beneath them. */
@Composable
fun Wordmark(size: androidx.compose.ui.unit.TextUnit) {
    Box(contentAlignment = Alignment.Center) {
        Row(Modifier.matchParentSize(), horizontalArrangement = Arrangement.SpaceEvenly, verticalAlignment = Alignment.CenterVertically) {
            listOf(Hue.coral, Hue.amber, Hue.mint, Hue.sky, Hue.violet).forEach { c ->
                Box(Modifier.size(size.value.dp * 0.9f).glow(c, 0.55f, size.value.dp * 0.7f))
            }
        }
        Text("huefin", fontSize = size, fontWeight = FontWeight.ExtraBold, letterSpacing = (-0.035f * size.value).sp, color = Color.White)
    }
}

/**
 * A sideways row for a mouse: hovering it shows ‹ › buttons at its edges that page it along, and Shift + the
 * mouse wheel (or a trackpad's sideways swipe) scrolls it too. Use it instead of LazyRow everywhere in the app.
 */
@Composable
fun ScrollRow(
    modifier: Modifier = Modifier,
    contentPadding: PaddingValues = PaddingValues(0.dp),
    horizontalArrangement: Arrangement.Horizontal = Arrangement.Start,
    verticalAlignment: Alignment.Vertical = Alignment.Top,
    content: LazyListScope.() -> Unit,
) {
    val state = androidx.compose.foundation.lazy.rememberLazyListState()
    HoverScrollBox(state, modifier) {
        LazyRow(state = state, contentPadding = contentPadding, horizontalArrangement = horizontalArrangement,
            verticalAlignment = verticalAlignment, content = content)
    }
}

/** Wraps anything that scrolls sideways (a ScrollRow, or a Row with horizontalScroll) with the hover ‹ › buttons. */
@Composable
fun HoverScrollBox(state: androidx.compose.foundation.gestures.ScrollableState, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    val hover = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    val hovered by hover.collectIsHoveredAsState()
    androidx.compose.foundation.layout.BoxWithConstraints(modifier.hoverable(hover)) {
        // One press moves most of a screen's width, keeping a card of overlap so you don't lose your place.
        val step = with(androidx.compose.ui.platform.LocalDensity.current) {
            if (constraints.hasBoundedWidth) (maxWidth * 0.8f).toPx() else 600.dp.toPx()
        }
        content()
        if (hovered && state.canScrollBackward)
            RowArrow(left = true, Modifier.align(Alignment.CenterStart).padding(start = 8.dp)) {
                scope.launch { state.animateScrollBy(-step) }
            }
        if (hovered && state.canScrollForward)
            RowArrow(left = false, Modifier.align(Alignment.CenterEnd).padding(end = 8.dp)) {
                scope.launch { state.animateScrollBy(step) }
            }
    }
}

@Composable
private fun RowArrow(left: Boolean, modifier: Modifier, onClick: () -> Unit) {
    Box(modifier.size(48.dp).clip(CircleShape).background(Color.Black.copy(alpha = 0.65f))
        .border(1.dp, Color.White.copy(alpha = 0.25f), CircleShape)
        .clickable(onClick = onClick)
        .pointerHoverIcon(androidx.compose.ui.input.pointer.PointerIcon.Hand),
        contentAlignment = Alignment.Center) {
        Icon(if (left) Icons.AutoMirrored.Filled.KeyboardArrowLeft else Icons.AutoMirrored.Filled.KeyboardArrowRight,
            contentDescription = if (left) "Scroll left" else "Scroll right", tint = Color.White, modifier = Modifier.size(30.dp))
    }
}
