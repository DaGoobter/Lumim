package com.huefin.app.ui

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
import com.huefin.app.core.Prefs
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.clickable

/**
 * Huefin, glowing: true black, and colour only as light. Each part of the app owns one hue (its tab dot, its glow,
 * its headings); progress bars use the accent colour you pick. Same look as the iPhone, Apple TV and Windows apps.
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
    val ink = Color(0xFF07060F)
    /** Cloud: the white of the main buttons. */
    val paper = Color(0xFFF6F4FF)
    /** Abyss: the page background. */
    val night = Color(0xFF07060F)
    /** Deep: cards, menus, sheets. */
    val card = Color(0xFF141230)
    val hairline = Color.White.copy(alpha = 0.08f)
    /** Haze. */
    val secondaryText = Color(0xFFB9B4D6)
    val text = Color(0xFFF6F4FF)
    val wash = Color.White.copy(alpha = 0.07f)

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
    val choices = listOf(Choice("sky", "Sky", Hue.sky), Choice("mint", "Mint", Hue.mint), Choice("coral", "Coral", Hue.coral),
        Choice("violet", "Violet", Hue.violet), Choice("amber", "Amber", Hue.amber), Choice("sun", "Sun", Hue.sun))
    private var idState by androidx.compose.runtime.mutableStateOf(runCatching { Prefs.string("huefin.accent") }.getOrNull() ?: "sky")
    private var sectionsState by androidx.compose.runtime.mutableStateOf(runCatching { Prefs.bool("huefin.sectionColors", true) }.getOrDefault(true))
    var id: String
        get() = idState
        set(v) { idState = v; Prefs.set("huefin.accent", v) }
    var sectionColors: Boolean
        get() = sectionsState
        set(v) { sectionsState = v; Prefs.set("huefin.sectionColors", v) }
    val color: Color get() = choices.firstOrNull { it.id == idState }?.color ?: Hue.sky
}

/** The hue of the section you're in. */
val LocalHue = compositionLocalOf { Hue.coral }

@Composable
fun SectionHue(color: Color, content: @Composable () -> Unit) {
    val hue = if (Accent.sectionColors) color else Accent.color
    CompositionLocalProvider(LocalHue provides hue) {
        // Switches and sliders take the accent; buttons and headings the section's colour.
        MaterialTheme(colorScheme = MaterialTheme.colorScheme.copy(primary = Accent.color, secondary = hue), typography = MaterialTheme.typography) {
            TvHighlight(content)
        }
    }
}

/** [dark] keeps a screen dark whatever the look (the video player). */
@Composable
fun HuefinTheme(dark: Boolean = false, content: @Composable () -> Unit) {
    val scheme = darkColorScheme(
        primary = Hue.coral, onPrimary = Hue.ink, secondary = Hue.coral,
        background = Hue.night, surface = Hue.night, surfaceVariant = Hue.card, surfaceContainer = Hue.card,
        surfaceContainerHigh = Color(0xFF1C1840), surfaceContainerHighest = Color(0xFF221E4A), onSurface = Hue.text,
        onSurfaceVariant = Hue.secondaryText, onBackground = Hue.text, outline = Color.White.copy(alpha = 0.2f),
    )
    val context = androidx.compose.ui.platform.LocalContext.current
    val view = androidx.compose.ui.platform.LocalView.current
    val lightBars = false
    androidx.compose.runtime.SideEffect {
        (view.context as? android.app.Activity)?.window?.let { w ->
            androidx.core.view.WindowCompat.getInsetsController(w, view).apply {
                isAppearanceLightStatusBars = lightBars; isAppearanceLightNavigationBars = lightBars
            }
        }
    }
    val typography = remember { huefinTypography(context.assets) }
    MaterialTheme(colorScheme = scheme, typography = typography) {
        Surface(color = Hue.night, contentColor = Hue.text) { TvHighlight(content) }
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
    val pressed by interaction.collectIsPressedAsState()
    val bg = fill ?: hue
    Row(
        modifier
            .defaultMinSize(minHeight = 50.dp)
            .tvFocusRing(ButtonShape)   // the TV remote's highlight (no ripple here, so it'd be invisible otherwise)
            .graphicsLayer { val k = if (pressed) 0.97f else 1f; scaleX = k; scaleY = k }
            .glow(glow ?: hue, if (enabled) 0.6f else 0f)
            .background(if (enabled) bg else bg.copy(alpha = 0.4f), ButtonShape)
            .clickable(interaction, null, enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(horizontal = 24.dp, vertical = 13.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        CompositionLocalProvider(androidx.compose.material3.LocalContentColor provides Hue.ink) {
            androidx.compose.material3.ProvideTextStyle(MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.ExtraBold)) { content() }
        }
    }
}

/** The main button (Play, Resume): Cloud white, glowing in the section's hue. */
@Composable
fun PlayButton(onClick: () -> Unit, modifier: Modifier = Modifier, content: @Composable RowScope.() -> Unit) =
    HueButton(onClick, modifier, fill = Hue.paper, glow = LocalHue.current, content = content)

/** The quiet button: frosted glass with a faint edge. */
@Composable
fun SoftButton(onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true,
               padding: PaddingValues = PaddingValues(horizontal = 20.dp, vertical = 12.dp),
               content: @Composable RowScope.() -> Unit) {
    Row(
        modifier
            .defaultMinSize(minHeight = 50.dp)
            .tvFocusRing(ButtonShape)
            .background(Color.White.copy(alpha = 0.08f), ButtonShape)
            .border(1.dp, Color.White.copy(alpha = 0.2f), ButtonShape)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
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
            val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                this.color = color.copy(alpha = strength.coerceIn(0f, 1f)).toArgb()
                maskFilter = android.graphics.BlurMaskFilter(r / 2f, android.graphics.BlurMaskFilter.Blur.NORMAL)
            }
            canvas.nativeCanvas.drawRoundRect(0f, 0f, size.width, size.height, size.height / 2, size.height / 2, paint)
        }
    }

@Composable
fun Eyebrow(text: String, color: Color = LocalHue.current) =
    Text(text.uppercase(), color = color, fontSize = 12.sp, fontWeight = FontWeight.ExtraBold, letterSpacing = 1.4.sp)


/** The Huefin look's button: a small, crisp ink offset under it (pair it with a fine ink border). Nothing at night. */
fun Modifier.sticker(radius: androidx.compose.ui.unit.Dp = 16.dp, depth: androidx.compose.ui.unit.Dp = 2.dp, outline: Boolean = false): Modifier =
    this

/** Cards and posters on the Huefin look: a fine ink line and a soft shadow. At night: the faint hairline. */
fun Modifier.outlined(radius: androidx.compose.ui.unit.Dp = 16.dp, line: androidx.compose.ui.unit.Dp = 1.5.dp): Modifier {
    val shape = RoundedCornerShape(radius)
    return this.clip(shape).border(1.dp, Hue.hairline, shape)
}

/** Sora for everything (bundled as app font resources, res/font; OFL licence): the same type as every Huefin app. */
@Suppress("UNUSED_PARAMETER")
private fun huefinTypography(assets: android.content.res.AssetManager): androidx.compose.material3.Typography {
    val t = androidx.compose.material3.Typography()
    val family = androidx.compose.ui.text.font.FontFamily(
        androidx.compose.ui.text.font.Font(com.huefin.app.R.font.sora_400, FontWeight.Normal),
        androidx.compose.ui.text.font.Font(com.huefin.app.R.font.sora_600, FontWeight.Medium),
        androidx.compose.ui.text.font.Font(com.huefin.app.R.font.sora_600, FontWeight.SemiBold),
        androidx.compose.ui.text.font.Font(com.huefin.app.R.font.sora_700, FontWeight.Bold),
        androidx.compose.ui.text.font.Font(com.huefin.app.R.font.sora_800, FontWeight.ExtraBold),
        androidx.compose.ui.text.font.Font(com.huefin.app.R.font.sora_800, FontWeight.Black),
    )
    fun f(s: androidx.compose.ui.text.TextStyle) = s.copy(fontFamily = family)
    return t.copy(displayLarge = f(t.displayLarge), displayMedium = f(t.displayMedium), displaySmall = f(t.displaySmall),
        headlineLarge = f(t.headlineLarge), headlineMedium = f(t.headlineMedium), headlineSmall = f(t.headlineSmall),
        titleLarge = f(t.titleLarge), titleMedium = f(t.titleMedium), titleSmall = f(t.titleSmall),
        bodyLarge = f(t.bodyLarge), bodyMedium = f(t.bodyMedium), bodySmall = f(t.bodySmall),
        labelLarge = f(t.labelLarge), labelMedium = f(t.labelMedium), labelSmall = f(t.labelSmall))
}
