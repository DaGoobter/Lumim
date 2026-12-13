package com.huefin.desktop.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import com.huefin.desktop.core.Prefs
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.clickable
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.hoverable

/**
 * Huefin, glowing: true black, and colour only as light. Each part of the app owns one hue (its tab dot, its glow,
 * its headings); progress bars use the accent colour you pick. Same look as the Apple TV app.
 */
object Hue {
    val coral = Color(0xFFFF4D6D)
    val amber = Color(0xFFFFA62B)
    val sun = Color(0xFFFFE45C)
    val mint = Color(0xFF3EF0A0)
    val sky = Color(0xFF3DA9FF)
    val violet = Color(0xFF9B5CFF)

    /** The old paper look is gone: always the glowing dark look. (Kept so older screens compile unchanged.) */
    val light = false
    @Suppress("UNUSED_PARAMETER") fun setLook(night: Boolean) {}

    /** Dark text on a coloured or white fill. */
    val ink = Color(0xFF090A0D)
    /** "Cloud": the white of the main buttons. */
    val paper = Color(0xFFF4F5F7)
    /** Cinema Neutral Dark: the window background. */
    val night = Color(0xFF090A0D)
    /** The content panel beside the sidebar. */
    val panel = Color(0xFF0D0F14)
    /** Cards, menus, sheets. */
    val card = Color(0xFF12141A)
    /** Buttons and fields on a card. */
    val control = Color(0xFF1A1D25)
    val hairline = Color.White.copy(alpha = 0.08f)
    val secondaryText = Color(0xFF9CA3B2)
    val tertiaryText = Color(0xFF7C8496)
    val text = Color(0xFFF4F5F7)
    val wash = Color.White.copy(alpha = 0.06f)

    val home = coral; val library = sky; val live = sun; val downloads = mint; val search = amber; val music = violet

    val spectrum = Brush.horizontalGradient(listOf(coral, amber, sun, mint, sky, violet))
    val gradient = Brush.linearGradient(listOf(sky, violet, coral))
}

/** Same colours: kept for the screens that asked to stay dark. */
object HueNight {
    val night = Hue.night
    val card = Hue.card
    val hairline = Hue.hairline
    val secondaryText = Hue.secondaryText
    val text = Hue.text
    val wash = Hue.wash
}

/**
 * The colour picked in Settings → Appearance: progress bars, the playhead, sliders and switches. Each section keeps
 * its own colour on its tab and headings unless "Section colours" is off (then the accent too). Same keys as iPhone.
 */
object Accent {
    data class Choice(val id: String, val name: String, val color: Color)
    // "sky" keeps its old id so a colour picked before the redesign carries over (it is Ice now).
    val choices = listOf(Choice("sky", "Ice", Color(0xFF7CC4FA)), Choice("amber", "Amber", Color(0xFFE8A84C)), Choice("coral", "Coral", Color(0xFFE85D75)),
        Choice("mint", "Mint", Color(0xFF4CC99B)), Choice("violet", "Violet", Color(0xFF9B82F6)), Choice("mono", "Mono", Color(0xFFE4E7EC)))
    private var idState by androidx.compose.runtime.mutableStateOf(runCatching { Prefs.string("huefin.accent") }.getOrNull() ?: "sky")
    private var sectionsState by androidx.compose.runtime.mutableStateOf(runCatching { Prefs.bool("huefin.sectionColors2", false) }.getOrDefault(false))
    var id: String
        get() = idState
        set(v) { idState = v; Prefs.set("huefin.accent", v) }
    var sectionColors: Boolean
        get() = sectionsState
        set(v) { sectionsState = v; Prefs.set("huefin.sectionColors2", v) }
    val color: Color get() = (choices.firstOrNull { it.id == idState } ?: choices.first()).color
}

/** The hue of the section you're in. */
val LocalHue = compositionLocalOf { Hue.coral }

@Composable
fun SectionHue(color: Color, content: @Composable () -> Unit) {
    val hue = if (Accent.sectionColors) color else Accent.color
    CompositionLocalProvider(LocalHue provides hue) {
        // Switches and sliders take the accent; buttons and headings the section's colour.
        MaterialTheme(colorScheme = MaterialTheme.colorScheme.copy(primary = Accent.color, secondary = hue), typography = MaterialTheme.typography) {
            content()
        }
    }
}

/**
 * [dark] keeps a screen dark whatever the look (the video player). [seeThrough]: no background at all (the player's
 * controls float over the video in their own window; a background there hid the picture completely).
 */
@Composable
fun HuefinTheme(dark: Boolean = false, seeThrough: Boolean = false, content: @Composable () -> Unit) {
    val scheme = darkColorScheme(
        primary = Accent.color, onPrimary = Hue.ink, secondary = Accent.color,
        background = Hue.night, surface = Hue.night, surfaceVariant = Hue.card, surfaceContainer = Hue.card,
        surfaceContainerHigh = Hue.control, surfaceContainerHighest = Color(0xFF20232C), onSurface = Hue.text,
        onSurfaceVariant = Hue.secondaryText, onBackground = Hue.text, outline = Color.White.copy(alpha = 0.2f),
    )
    MaterialTheme(colorScheme = scheme, typography = windowsTypography()) {
        Surface(color = if (seeThrough) Color.Transparent else Hue.night, contentColor = Hue.text) { content() }
    }
}

private val ButtonShape = RoundedCornerShape(50)

/** A filled pill that glows in its own colour (the section's hue unless told otherwise). */
@Composable
fun HueButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    fill: Color? = null,
    glow: Color? = null,
    enabled: Boolean = true,
    content: @Composable RowScope.() -> Unit,
) {
    val hue = LocalHue.current
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    val pressed by interaction.collectIsPressedAsState()
    val bg = fill ?: hue
    val light = glow ?: hue
    Row(
        modifier
            .defaultMinSize(minHeight = 42.dp)
            .graphicsLayer { val k = if (pressed) 0.97f else if (hovered) 1.02f else 1f; scaleX = k; scaleY = k }
            .glow(light, if (!enabled || glow == null) 0f else if (hovered) 0.35f else 0.2f)
            .background(if (enabled) bg else bg.copy(alpha = 0.4f), ButtonShape)
            .hoverable(interaction)
            .clickable(interaction, null, enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(horizontal = 22.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        CompositionLocalProvider(androidx.compose.material3.LocalContentColor provides Hue.ink) {
            androidx.compose.material3.ProvideTextStyle(MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.Bold)) { content() }
        }
    }
}

/** The main button (Play, Resume): Cloud white, glowing in the section's hue. */
@Composable
fun PlayButton(onClick: () -> Unit, modifier: Modifier = Modifier, content: @Composable RowScope.() -> Unit) =
    HueButton(onClick, modifier, fill = Hue.paper, glow = Color.White, content = content)

/** The quiet button: frosted glass with a faint edge. */
@Composable
fun SoftButton(onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true,
               padding: PaddingValues = PaddingValues(horizontal = 18.dp, vertical = 10.dp),
               content: @Composable RowScope.() -> Unit) {
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    Row(
        modifier
            .defaultMinSize(minHeight = 42.dp, minWidth = 42.dp)
            .background(Color(0xFF14161C).copy(alpha = if (hovered) 0.92f else 0.72f), ButtonShape)
            .border(1.dp, Color.White.copy(alpha = if (hovered) 0.22f else 0.12f), ButtonShape)
            .hoverable(interaction)
            .clickable(interaction, null, enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(padding),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        androidx.compose.material3.ProvideTextStyle(MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.SemiBold)) { content() }
    }
}

/** A soft light behind something, in [color]. */
fun Modifier.glow(color: Color, strength: Float = 0.6f, radius: androidx.compose.ui.unit.Dp = 22.dp): Modifier =
    if (strength <= 0f) this else this.drawBehind {
        val r = radius.toPx()
        drawIntoCanvas { canvas ->
            val paint = androidx.compose.ui.graphics.Paint()
            val fp = paint.asFrameworkPaint()
            fp.color = org.jetbrains.skia.Color.makeARGB((strength * 255).toInt().coerceIn(0, 255),
                (color.red * 255).toInt(), (color.green * 255).toInt(), (color.blue * 255).toInt())
            fp.maskFilter = org.jetbrains.skia.MaskFilter.makeBlur(org.jetbrains.skia.FilterBlurMode.NORMAL, r / 2f)
            canvas.drawRoundRect(0f, 0f, size.width, size.height, size.height / 2, size.height / 2, paint)
        }
    }

@Composable
fun Eyebrow(text: String, color: Color = LocalHue.current) =
    Text(text.uppercase(), color = color, fontSize = 12.sp, fontWeight = FontWeight.Bold, letterSpacing = 1.2.sp)

/** Sora, the same font as the Apple TV and iPhone apps (bundled; OFL licence in resources/fonts). */
private val Sora = androidx.compose.ui.text.font.FontFamily(
    androidx.compose.ui.text.platform.Font("fonts/Sora-400.ttf", FontWeight.Normal),
    androidx.compose.ui.text.platform.Font("fonts/Sora-600.ttf", FontWeight.Medium),
    androidx.compose.ui.text.platform.Font("fonts/Sora-600.ttf", FontWeight.SemiBold),
    androidx.compose.ui.text.platform.Font("fonts/Sora-700.ttf", FontWeight.Bold),
    androidx.compose.ui.text.platform.Font("fonts/Sora-800.ttf", FontWeight.ExtraBold),
    androidx.compose.ui.text.platform.Font("fonts/Sora-800.ttf", FontWeight.Black),
)

@Composable
private fun windowsTypography(): androidx.compose.material3.Typography {
    val t = androidx.compose.material3.Typography()
    fun f(s: androidx.compose.ui.text.TextStyle) = s.copy(fontFamily = Sora)
    return t.copy(displayLarge = f(t.displayLarge), displayMedium = f(t.displayMedium), displaySmall = f(t.displaySmall),
        headlineLarge = f(t.headlineLarge), headlineMedium = f(t.headlineMedium), headlineSmall = f(t.headlineSmall),
        titleLarge = f(t.titleLarge), titleMedium = f(t.titleMedium), titleSmall = f(t.titleSmall),
        bodyLarge = f(t.bodyLarge), bodyMedium = f(t.bodyMedium), bodySmall = f(t.bodySmall),
        labelLarge = f(t.labelLarge), labelMedium = f(t.labelMedium), labelSmall = f(t.labelSmall))
}


/** The Huefin look's button: a small, crisp ink offset under it (pair it with a fine ink border). Nothing at night. */
fun Modifier.sticker(radius: androidx.compose.ui.unit.Dp = 16.dp, depth: androidx.compose.ui.unit.Dp = 2.dp, outline: Boolean = false): Modifier =
    if (!Hue.light) this else this
        .drawBehind {
            drawRoundRect(Hue.ink.copy(alpha = 0.9f), topLeft = androidx.compose.ui.geometry.Offset(depth.toPx(), depth.toPx()), size = size,
                cornerRadius = androidx.compose.ui.geometry.CornerRadius(radius.toPx()))
        }
        .then(if (outline) Modifier.border(1.75.dp, Hue.ink.copy(alpha = 0.9f), RoundedCornerShape(radius)) else Modifier)

/** Cards and posters on the Huefin look: a fine ink line and a soft shadow. At night: the faint hairline. */
fun Modifier.outlined(radius: androidx.compose.ui.unit.Dp = 16.dp, line: androidx.compose.ui.unit.Dp = 1.5.dp): Modifier {
    val shape = RoundedCornerShape(radius)
    return this.clip(shape).border(1.dp, Hue.hairline, shape)
}
