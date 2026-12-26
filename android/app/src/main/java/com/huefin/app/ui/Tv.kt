package com.huefin.app.ui

import androidx.compose.foundation.IndicationNodeFactory
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.background
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.interaction.FocusInteraction
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.ripple.RippleAlpha
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.LocalRippleConfiguration
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.RippleConfiguration
import androidx.compose.material3.TextFieldColors
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.node.DelegatableNode
import androidx.compose.ui.node.DrawModifierNode
import androidx.compose.ui.node.invalidateDraw
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.navigation.NavHostController
import androidx.navigation.compose.currentBackStackEntryAsState
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Many TVs trim the outer few percent of the picture. On a TV this keeps things 5% clear of every side; elsewhere nothing. */
fun Modifier.tvSafeArea(): Modifier = composed {
    if (!isTv()) return@composed this
    val c = LocalConfiguration.current
    padding(horizontal = (c.screenWidthDp * 0.05f).dp, vertical = (c.screenHeightDp * 0.05f).dp)
}

/** The tint at the top of a page. On a TV the root draws it across the whole screen instead (see [HuefinRoot]), so the
 *  safe margin around the page doesn't show as a frame. */
fun Modifier.pageColor(color: Color, long: Boolean = false): Modifier = composed {
    if (isTv()) this
    else background(Brush.verticalGradient(if (long) listOf(color, Hue.night) else listOf(color, Hue.night, Hue.night)))
}

/**
 * When a page opens or closes, the thing the remote was on is gone and the highlight used to fall back to the side menu.
 * This puts it on the new page instead. Switching [tab] from the menu leaves it on the menu, where you were.
 */
@OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
fun Modifier.remoteFollows(nav: NavHostController, tab: Any): Modifier = composed {
    val page = remember { FocusRequester() }
    var here by remember { mutableStateOf(false) }
    val entry by nav.currentBackStackEntryAsState()
    var seenTab by remember { mutableStateOf<Any?>(null) }
    LaunchedEffect(entry?.id, tab) {
        entry ?: return@LaunchedEffect
        if (seenTab != tab) { seenTab = tab; return@LaunchedEffect }
        delay(450)   // the old page has slid away by now
        for (i in 0 until 12) {   // a page that's still loading has nothing to land on yet
            if (here) break
            runCatching { page.requestFocus() }
            delay(250)
        }
    }
    onFocusChanged { here = it.hasFocus }.focusRequester(page)
        // Only Left goes back to the side menu.
        .focusProperties { exit = { way -> if (way == FocusDirection.Up || way == FocusDirection.Down || way == FocusDirection.Right) FocusRequester.Cancel else FocusRequester.Default } }
        .focusGroup()
}

/**
 * Lists slide under the page's title bar on phones. On a TV they start below it: the remote's Down only finds things that
 * begin lower than where it is, so from the title bar it used to skip the whole list and land on the side menu.
 */
fun Modifier.belowBar(bar: PaddingValues): Modifier = composed { if (isTv()) padding(top = bar.calculateTopPadding()) else this }

/** The matching space at the top inside the list. */
@Composable
fun PaddingValues.underBar(): Dp = if (isTv()) 0.dp else calculateTopPadding()

/** From across the room a faint tint isn't enough to see what the remote is on: on a TV every row, button and icon it
 *  lands on lights up clearly. Phones keep the normal look. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TvHighlight(content: @Composable () -> Unit) {
    if (!isTv()) { content(); return }
    CompositionLocalProvider(
        LocalIndication provides TvIndication,
        LocalRippleConfiguration provides RippleConfiguration(Color.White, RippleAlpha(draggedAlpha = 0.2f, focusedAlpha = 0.34f, hoveredAlpha = 0.1f, pressedAlpha = 0.4f)),
        content = content,
    )
}

private object TvIndication : IndicationNodeFactory {
    override fun create(interactionSource: InteractionSource): DelegatableNode = Light(interactionSource)
    override fun hashCode() = 1
    override fun equals(other: Any?) = other === this

    private class Light(val source: InteractionSource) : Modifier.Node(), DrawModifierNode {
        private var focused = 0
        private var pressed = 0
        override fun onAttach() {
            coroutineScope.launch {
                source.interactions.collect {
                    when (it) {
                        is FocusInteraction.Focus -> focused++
                        is FocusInteraction.Unfocus -> focused--
                        is PressInteraction.Press -> pressed++
                        is PressInteraction.Release, is PressInteraction.Cancel -> pressed--
                    }
                    invalidateDraw()
                }
            }
        }
        override fun ContentDrawScope.draw() {
            drawContent()
            val light = if (pressed > 0) 0.3f else if (focused > 0) 0.2f else 0f
            if (light > 0f) drawRoundRect(Color.White.copy(alpha = light), cornerRadius = CornerRadius(12.dp.toPx()))
        }
    }
}

/**
 * Huefin's text box. On phones it's a normal one. On a TV the remote's arrows always move on to the next thing, and the
 * keyboard only comes up when you press Select on the box (a normal one opens it, and traps the arrows, just by passing).
 */
@Composable
fun HueTextField(
    value: String,
    onValueChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    readOnly: Boolean = false,
    textStyle: TextStyle = LocalTextStyle.current,
    label: @Composable (() -> Unit)? = null,
    placeholder: @Composable (() -> Unit)? = null,
    leadingIcon: @Composable (() -> Unit)? = null,
    trailingIcon: @Composable (() -> Unit)? = null,
    isError: Boolean = false,
    visualTransformation: VisualTransformation = VisualTransformation.None,
    keyboardOptions: KeyboardOptions = KeyboardOptions.Default,
    keyboardActions: KeyboardActions = KeyboardActions.Default,
    singleLine: Boolean = false,
    minLines: Int = 1,
    shape: Shape = OutlinedTextFieldDefaults.shape,
    colors: TextFieldColors = OutlinedTextFieldDefaults.colors(),
) {
    val tv = isTv()
    var typing by remember { mutableStateOf(false) }
    var onBox by remember { mutableStateOf(false) }
    val focus = LocalFocusManager.current
    val keyboard = LocalSoftwareKeyboardController.current
    LaunchedEffect(typing) { if (typing) { delay(60); keyboard?.show() } }
    val remote = if (!tv) Modifier else Modifier
        .onFocusChanged { onBox = it.isFocused; if (!it.isFocused) typing = false }
        .onPreviewKeyEvent { e ->
            if (!onBox) return@onPreviewKeyEvent false   // the remote is on a button inside the box
            val way = when (e.key) {
                Key.DirectionUp -> FocusDirection.Up
                Key.DirectionDown -> FocusDirection.Down
                Key.DirectionLeft -> if (typing) null else FocusDirection.Left
                Key.DirectionRight -> if (typing) null else FocusDirection.Right
                else -> null
            }
            when {
                way != null -> { if (e.type == KeyEventType.KeyDown) { typing = false; focus.moveFocus(way) }; true }
                !typing && !readOnly && (e.key == Key.DirectionCenter || e.key == Key.Enter || e.key == Key.NumPadEnter) -> {
                    if (e.type == KeyEventType.KeyUp) typing = true
                    true
                }
                else -> false
            }
        }
    OutlinedTextField(value, onValueChange, modifier.then(remote), enabled = enabled, readOnly = readOnly || (tv && !typing),
        textStyle = textStyle, label = label, placeholder = placeholder, leadingIcon = leadingIcon, trailingIcon = trailingIcon,
        isError = isError, visualTransformation = visualTransformation, keyboardOptions = keyboardOptions,
        keyboardActions = keyboardActions, singleLine = singleLine, minLines = minLines, shape = shape, colors = colors)
}
