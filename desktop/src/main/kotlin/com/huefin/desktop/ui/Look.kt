package com.huefin.desktop.ui

import androidx.compose.animation.core.LinearEasing
import androidx.compose.runtime.State
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.PaintingStyle
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.huefin.desktop.core.Prefs

/**
 * The look chosen in Settings → Appearance: how the sections are laid out (floating sidebar, attached sidebar or a
 * top bar), how wide the sidebar is, and how see-through the glass panels are. Remembered between launches.
 */
object Look {
    enum class NavStyle(val id: String, val title: String, val blurb: String) {
        Floating("floating", "Floating Sidebar", "Detached glass rail beside content"),
        Attached("attached", "Attached Sidebar", "Docked flush to window edge"),
        TopBar("topbar", "Unified Top Bar", "Floating capsule + integrated search"),
    }
    enum class Glass(val id: String, val label: String, val alpha: Float) {
        Subtle("subtle", "Subtle", 0.86f), Balanced("balanced", "Balanced", 0.72f), Deep("deep", "Deep", 0.56f),
    }
    const val DefaultWidth = 224f
    const val MinWidth = 180f
    const val MaxWidth = 340f
    val RailWidth = 68.dp

    private var navState by mutableStateOf(runCatching { NavStyle.entries.firstOrNull { it.id == Prefs.string("huefin.navStyle") } }.getOrNull() ?: NavStyle.Floating)
    private var widthState by mutableStateOf(runCatching { Prefs.float("huefin.sidebarWidth", DefaultWidth) }.getOrDefault(DefaultWidth).coerceIn(MinWidth, MaxWidth))
    private var compactState by mutableStateOf(runCatching { Prefs.bool("huefin.sidebarCompact", false) }.getOrDefault(false))
    private var glassState by mutableStateOf(runCatching { Glass.entries.firstOrNull { it.id == Prefs.string("huefin.glass") } }.getOrNull() ?: Glass.Balanced)
    private var solidState by mutableStateOf(runCatching { Prefs.bool("huefin.reduceTransparency", false) }.getOrDefault(false))

    var navStyle: NavStyle get() = navState; set(v) { navState = v; Prefs.set("huefin.navStyle", v.id) }
    /** While dragging the sidebar's edge; [saveWidth] stores it when the drag ends. */
    var sidebarWidth: Float get() = widthState; set(v) { widthState = v.coerceIn(MinWidth, MaxWidth) }
    fun saveWidth() = Prefs.set("huefin.sidebarWidth", widthState)
    fun resetWidth() { widthState = DefaultWidth; saveWidth() }
    var compact: Boolean get() = compactState; set(v) { compactState = v; Prefs.set("huefin.sidebarCompact", v) }
    var glass: Glass get() = glassState; set(v) { glassState = v; Prefs.set("huefin.glass", v.id) }
    var reduceTransparency: Boolean get() = solidState; set(v) { solidState = v; Prefs.set("huefin.reduceTransparency", v) }

    /** The Spotlight search panel, opened from the sidebar or the top bar (or Ctrl+K). */
    var searchOpen by mutableStateOf(false)

    /** The letter typed to open Spotlight (it starts the search). */
    private var seed = ""
    fun takeSeed(): String = seed.also { seed = "" }
    fun searchFrom(c: Char) { seed = c.toString(); searchOpen = true }
}

/** A frosted glass panel: see-through dark with a faint light along its top edge and a hairline border. */
fun Modifier.glass(shape: Shape = RoundedCornerShape(18.dp), tint: Color = Color(0xFF101218)): Modifier = composed {
    val alpha = if (Look.reduceTransparency) 1f else Look.glass.alpha
    this.clip(shape)
        .background(if (Look.reduceTransparency) Hue.card else tint.copy(alpha = alpha), shape)
        .background(Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.045f), Color.Transparent), endY = 120f), shape)
        .border(1.dp, Color.White.copy(alpha = 0.09f), shape)
}

// MARK: The eclipse (the moving rainbow around the selected section, and the logo's background)

private val EclipseColors = listOf(
    Color.White, Color(0xFFFF4D6D), Color(0xFFFFA62B), Color(0xFFFFE45C), Color(0xFF3EF0A0), Color(0xFF3DA9FF), Color(0xFF9B5CFF),
)

private fun eclipseColorAt(x: Float): Color {
    val n = EclipseColors.size
    val p = (((x % 1f) + 1f) % 1f) * n
    val i = p.toInt() % n
    return lerp(EclipseColors[i], EclipseColors[(i + 1) % n], p - p.toInt())
}

/** The rainbow swept round [center], turned by [turn] (0–1 = one full turn). */
fun eclipseBrush(turn: Float, center: Offset): Brush {
    val stops = (0..28).map { i -> val f = i / 28f; f to eclipseColorAt(f - turn) }
    return Brush.sweepGradient(*stops.toTypedArray(), center = center)
}

/** One slow turn every 7.5 seconds, shared by every eclipse on screen so they move together. */
@Composable
fun eclipseTurn(): State<Float> {
    val t = rememberInfiniteTransition(label = "eclipse")
    return t.animateFloat(0f, 1f, infiniteRepeatable(tween(7500, easing = LinearEasing)), label = "turn")
}

/**
 * The selected section's look: a dark core with a thin rainbow rim and a soft blurred rainbow glow, slowly turning.
 */
fun Modifier.eclipse(corner: Dp = 12.dp, active: Boolean = true): Modifier = if (!active) this else composed {
    val turn = eclipseTurn()
    this.drawBehind {
        val cr = corner.toPx()
        val brush = eclipseBrush(turn.value, center)
        drawIntoCanvas { canvas ->
            val paint = Paint()
            paint.style = PaintingStyle.Stroke
            paint.strokeWidth = 3.dp.toPx()
            brush.applyTo(size, paint, 0.5f)
            paint.asFrameworkPaint().maskFilter = org.jetbrains.skia.MaskFilter.makeBlur(org.jetbrains.skia.FilterBlurMode.NORMAL, 6.dp.toPx())
            canvas.drawRoundRect(0f, 0f, size.width, size.height, cr, cr, paint)
        }
        drawRoundRect(Brush.verticalGradient(listOf(Color(0xFF191D27), Color(0xFF12151D))), cornerRadius = CornerRadius(cr))
        val w = 1.25.dp.toPx()
        drawRoundRect(brush, topLeft = Offset(w / 2, w / 2), size = Size(size.width - w, size.height - w),
            cornerRadius = CornerRadius(cr - w / 2), style = Stroke(w), alpha = 0.95f)
    }
}

// MARK: Small shared pieces of the look

/** A pill-shaped choice (filters, seasons, scopes): the accent when picked, quiet glass otherwise. */
@Composable
fun PillChip(text: String, selected: Boolean, modifier: Modifier = Modifier, icon: ImageVector? = null, onClick: () -> Unit) {
    val hover = remember { MutableInteractionSource() }
    val hovered by hover.collectIsHoveredAsState()
    Row(modifier.clip(RoundedCornerShape(50))
        .background(if (selected) Accent.color else if (hovered) Color.White.copy(alpha = 0.08f) else Color.Transparent)
        .hoverable(hover).clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        icon?.let { Icon(it, null, Modifier.size(15.dp), tint = if (selected) Hue.ink else Hue.secondaryText) }
        Text(text, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = if (selected) Hue.ink else if (hovered) Hue.text else Color(0xFFC9CED8))
    }
}

/** A row of [PillChip]s in one glass capsule, like a segmented control. */
@Composable
fun <T> Segmented(options: List<Pair<T, String>>, selected: T, modifier: Modifier = Modifier, onPick: (T) -> Unit) {
    Row(modifier.clip(RoundedCornerShape(50)).background(Hue.card).border(1.dp, Hue.hairline, RoundedCornerShape(50)).padding(3.dp),
        horizontalArrangement = Arrangement.spacedBy(2.dp), verticalAlignment = Alignment.CenterVertically) {
        options.forEach { (v, label) -> PillChip(label, v == selected) { onPick(v) } }
    }
}

/** An outlined label after a title's year and runtime: PG-13, 4K, Dolby Vision, Dolby Atmos, CC. */
@Composable
fun MetaBadge(text: String, filled: Boolean = false) {
    Text(text, fontSize = 12.sp, fontWeight = FontWeight.Bold, color = if (filled) Hue.ink else Hue.text, maxLines = 1,
        modifier = Modifier.clip(RoundedCornerShape(5.dp))
            .then(if (filled) Modifier.background(Accent.color) else Modifier.border(1.dp, Color.White.copy(alpha = 0.38f), RoundedCornerShape(5.dp)))
            .padding(horizontal = 6.dp, vertical = 1.dp))
}

/** A round glass button with just an icon (✓, ♥, download, ‹ ›). */
@Composable
fun RoundIconButton(icon: ImageVector, label: String, modifier: Modifier = Modifier, size: Dp = 40.dp, tint: Color = Hue.text, onClick: () -> Unit) {
    val hover = remember { MutableInteractionSource() }
    val hovered by hover.collectIsHoveredAsState()
    Box(modifier.size(size).clip(CircleShape).background(Color(0xFF14161C).copy(alpha = if (hovered) 0.95f else 0.72f))
        .border(1.dp, Color.White.copy(alpha = if (hovered) 0.22f else 0.12f), CircleShape)
        .hoverable(hover).clickable(onClickLabel = label, onClick = onClick), Alignment.Center) {
        Icon(icon, label, Modifier.size(size * 0.45f), tint = tint)
    }
}

/** "Sci-Fi · 2024 · 2h 46m" then badges for rating, picture and sound, like the mockup's hero and title pages. */
@Composable
fun MetaLine(item: com.huefin.desktop.core.BaseItem, extra: List<String> = emptyList()) {
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        val words = listOfNotNull(item.genres?.take(2)?.joinToString(", ")?.takeIf { it.isNotEmpty() }, item.productionYear?.toString()) + extra +
            listOfNotNull(item.runtimeText.takeIf { item.type != "Series" }, item.communityRating?.let { "★ %.1f".format(java.util.Locale.US, it) })
        Text(words.joinToString("  ·  "), fontSize = 13.sp, color = Color(0xFFD5D9E1), maxLines = 1)
        qualityBadges(item).forEach { MetaBadge(it) }
    }
}

/** The rating, resolution, HDR, Atmos and subtitles of a title's (chosen) version. */
fun qualityBadges(item: com.huefin.desktop.core.BaseItem): List<String> {
    val src = item.mediaSources?.firstOrNull { it.id == Nav.chosenVersions[item.id] } ?: item.mediaSources?.firstOrNull()
    val streams = src?.mediaStreams.orEmpty()
    val v = streams.firstOrNull { it.type == "Video" }
    val res = v?.height?.let { h -> if (h >= 2000) "4K" else if (h >= 1000) "HD" else null }
    val range = v?.videoRangeType?.takeIf { it != "SDR" }?.let { r -> when { r.startsWith("DOVI") -> "Dolby Vision"; r.startsWith("HDR10Plus") -> "HDR10+"; else -> r } }
    val atmos = if (streams.any { it.type == "Audio" && it.isAtmos }) "Dolby Atmos" else null
    val cc = if (streams.any { it.type == "Subtitle" }) "CC" else null
    return listOfNotNull(item.officialRating, res, range, atmos, cc)
}

@Composable
fun SectionLabel(text: String, modifier: Modifier = Modifier) =
    Text(text.uppercase(), modifier, color = Hue.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.Bold, letterSpacing = 1.1.sp)

/** Card styling of the redesign: the panel colour, a hairline and rounded corners. */
fun Modifier.panelCard(radius: Dp = 18.dp): Modifier {
    val shape = RoundedCornerShape(radius)
    return this.clip(shape).background(Hue.card.copy(alpha = 0.85f), shape).border(1.dp, Hue.hairline, shape)
}

@Composable
fun PageTitle(title: String, subtitle: String? = null, modifier: Modifier = Modifier) {
    Row(modifier, verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(title, style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.ExtraBold, letterSpacing = (-0.5).sp)
        subtitle?.let { Text(it, Modifier.padding(bottom = 5.dp), color = Hue.secondaryText, fontSize = 13.sp, fontWeight = FontWeight.Medium) }
    }
}
