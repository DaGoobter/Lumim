package com.huefin.desktop.ui

import androidx.compose.foundation.background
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
    Box(modifier.height(height).clip(CircleShape).background(Color.White.copy(alpha = 0.18f))) {
        Box(Modifier.fillMaxHeight().fillMaxWidth(value.toFloat().coerceIn(0f, 1f)).clip(CircleShape).background(Hue.spectrum))
    }
}

private val CardShape = RoundedCornerShape(16.dp)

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
            item.progress?.let { ProgressBar(it, Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(10.dp)) }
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
    Row(modifier, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Box(Modifier.size(8.dp).glow(LocalHue.current, 0.8f, 8.dp).background(LocalHue.current, CircleShape))
        Text(title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.ExtraBold)
    }
}

@Composable
fun Shelf(title: String, content: LazyListScope.() -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        ShelfTitle(title, Modifier.padding(horizontal = PageMargin))
        LazyRow(contentPadding = PaddingValues(horizontal = PageMargin, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(24.dp), content = content)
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

@Composable
fun VSpace(h: Dp) = Spacer(Modifier.height(h))

/** The Huefin "h": one stroke of the spectrum, glowing on a deep tile (the app icon). */
@Composable
fun HuefinMark(size: Dp, tile: Boolean = true) {
    androidx.compose.foundation.Canvas(Modifier.size(size)) {
        val k = this.size.width / 100f
        if (tile) drawRoundRect(Brush.radialGradient(listOf(Color(0xFF3A2A7A), Hue.night), center = androidx.compose.ui.geometry.Offset(55 * k, 55 * k), radius = 60 * k),
            cornerRadius = androidx.compose.ui.geometry.CornerRadius(23 * k))
        val h = androidx.compose.ui.graphics.Path().apply {
            moveTo(36 * k, 16 * k); lineTo(36 * k, 84 * k)
            moveTo(36 * k, 58 * k); cubicTo(36 * k, 44 * k, 46 * k, 38 * k, 54 * k, 38 * k)
            cubicTo(63 * k, 38 * k, 66 * k, 45 * k, 66 * k, 54 * k); lineTo(66 * k, 84 * k)
        }
        val spectrum = Brush.linearGradient(listOf(Hue.coral, Hue.amber, Hue.sun, Hue.mint, Hue.sky, Hue.violet),
            start = androidx.compose.ui.geometry.Offset(20 * k, 84 * k), end = androidx.compose.ui.geometry.Offset(80 * k, 16 * k))
        val stroke = androidx.compose.ui.graphics.drawscope.Stroke(12 * k, cap = androidx.compose.ui.graphics.StrokeCap.Round, join = androidx.compose.ui.graphics.StrokeJoin.Round)
        drawPath(h, spectrum, alpha = 0.35f, style = androidx.compose.ui.graphics.drawscope.Stroke(20 * k, cap = androidx.compose.ui.graphics.StrokeCap.Round, join = androidx.compose.ui.graphics.StrokeJoin.Round))
        drawPath(h, spectrum, style = stroke)
    }
}

/** "huefin" with its glowing spectrum line. */
@Composable
fun Wordmark(size: androidx.compose.ui.unit.TextUnit) {
    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
        Text("huefin", fontSize = size, fontWeight = FontWeight.ExtraBold, letterSpacing = (-0.8).sp, color = Hue.text)
        Box(Modifier.fillMaxWidth(0.98f).height(3.dp).glow(Hue.violet, 0.5f, 8.dp).clip(CircleShape).background(Hue.spectrum))
    }
}
