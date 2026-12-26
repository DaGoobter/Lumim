package com.huefin.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.TextFieldColors
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay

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
