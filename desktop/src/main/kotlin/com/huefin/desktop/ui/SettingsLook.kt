package com.huefin.desktop.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.VolumeUp
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** Which part of Settings is open (the list on the left). */
object SettingsPane {
    data class Pane(val id: String, val title: String, val blurb: String, val icon: ImageVector)
    val panes = listOf(
        Pane("appearance", "Appearance", "Navigation, accent & glass", Icons.Outlined.Palette),
        Pane("playback", "Playback", "Quality, HDR & skipping", Icons.Outlined.PlayArrow),
        Pane("audio", "Audio & Subtitles", "Languages & text style", Icons.AutoMirrored.Outlined.VolumeUp),
        Pane("connection", "Connection", "Home network & speed", Icons.Outlined.Wifi),
        Pane("accounts", "Accounts", "Profiles & Quick Connect", Icons.Outlined.Person),
        Pane("downloads", "Downloads", "Storage & smart rules", Icons.Outlined.Download),
        Pane("general", "Extras", "Rewind, Watch Together & feedback", Icons.Outlined.AutoAwesome),
        Pane("about", "About", "Version, licences & sign out", Icons.Outlined.Info),
    )
    val headline = mapOf(
        "appearance" to "Choose navigation layout, accent colour and frosted glass depth.",
        "playback" to "How video plays: quality, HDR and skipping intros and credits.",
        "audio" to "Languages picked automatically, and how subtitles look.",
        "connection" to "How Huefin reaches your server, at home and away.",
        "accounts" to "Switch profiles, add a server, approve Quick Connect.",
        "downloads" to "Titles saved on this computer for watching offline.",
        "general" to "Your year in review, watching with friends and sending feedback.",
        "about" to "Huefin and the open-source parts it is made from.",
    )
    var selected by mutableStateOf("appearance")
}

/** Settings: the parts listed on the left, the open part's settings on the right. */
@Composable
fun SettingsLayout(state: LazyListState, content: LazyListScope.() -> Unit) {
    val m = LocalPageMargin.current
    val pane = SettingsPane.panes.firstOrNull { it.id == SettingsPane.selected } ?: SettingsPane.panes.first()
    LaunchedEffect(pane.id) { runCatching { state.scrollToItem(0) } }
    Row(Modifier.fillMaxSize().padding(start = m, end = m, top = 26.dp), horizontalArrangement = Arrangement.spacedBy(32.dp)) {
        Column(Modifier.width(236.dp).fillMaxHeight().verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.padding(bottom = 14.dp)) {
                if (Nav.stack.size > 1) RoundIconButton(Icons.Outlined.ChevronLeft, "Back", size = 36.dp) { Nav.back() }
                Text("Settings", style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.ExtraBold, letterSpacing = (-0.5).sp)
            }
            SettingsPane.panes.forEach { p -> PaneRow(p, p.id == pane.id) { SettingsPane.selected = p.id } }
        }
        Column(Modifier.weight(1f).fillMaxHeight()) {
            Text(pane.title, style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
            SettingsPane.headline[pane.id]?.let { Text(it, color = Hue.secondaryText, fontSize = 13.sp, modifier = Modifier.padding(top = 4.dp, bottom = 6.dp)) }
            LazyColumn(Modifier.fillMaxSize(), state = state, contentPadding = PaddingValues(bottom = 40.dp), verticalArrangement = Arrangement.spacedBy(6.dp), content = content)
        }
    }
}

@Composable
private fun PaneRow(p: SettingsPane.Pane, selected: Boolean, onClick: () -> Unit) {
    val hover = remember { MutableInteractionSource() }
    val hovered by hover.collectIsHoveredAsState()
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp))
        .background(if (selected) Hue.control else if (hovered) Color.White.copy(alpha = 0.04f) else Color.Transparent)
        .hoverable(hover).clickable(onClick = onClick).padding(horizontal = 10.dp, vertical = 9.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Box(Modifier.size(30.dp).clip(RoundedCornerShape(8.dp)).background(Color.White.copy(alpha = 0.05f)).border(1.dp, Hue.hairline, RoundedCornerShape(8.dp)), Alignment.Center) {
            Icon(p.icon, null, Modifier.size(16.dp), tint = if (selected) Accent.color else Hue.secondaryText)
        }
        Column {
            Text(p.title, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = if (selected) Hue.text else Color(0xFFD5D9E1))
            Text(p.blurb, fontSize = 12.sp, color = Hue.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

/** A setting: its name and what it does on the left, the control on the right. */
@Composable
fun SettingLine(title: String, subtitle: String? = null, trailing: @Composable RowScope.() -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 64.dp).padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title, fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
            subtitle?.let { Text(it, fontSize = 13.sp, color = Hue.secondaryText) }
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp), content = trailing)
    }
}

@Composable
private fun AccentSwitch(on: Boolean, change: (Boolean) -> Unit) =
    Switch(on, change, colors = SwitchDefaults.colors(checkedTrackColor = Accent.color, checkedThumbColor = Hue.ink, uncheckedTrackColor = Hue.control, uncheckedThumbColor = Color.White))

/** Settings → Appearance: navigation style, sidebar width, accent colour and glass. */
fun LazyListScope.appearanceItems() {
    item {
        FormSection("Navigation style") {
            Row(Modifier.fillMaxWidth().padding(14.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Look.NavStyle.entries.forEach { st -> NavStyleCard(st, Modifier.weight(1f)) }
            }
            FormDivider()
            SettingLine("Sidebar Width", "Drag the sidebar's edge or fine-tune it here (double-click the edge to reset).") {
                Slider(Look.sidebarWidth, { Look.sidebarWidth = it }, Modifier.width(160.dp), valueRange = Look.MinWidth..Look.MaxWidth,
                    onValueChangeFinished = { Look.saveWidth() },
                    colors = SliderDefaults.colors(thumbColor = Color.White, activeTrackColor = Accent.color, inactiveTrackColor = Hue.control))
                Text("${Look.sidebarWidth.toInt()} px", fontSize = 13.sp, fontWeight = FontWeight.Bold, modifier = Modifier.width(54.dp))
                SoftButton({ Look.resetWidth() }, padding = PaddingValues(horizontal = 12.dp, vertical = 6.dp)) { Text("Reset", fontSize = 13.sp) }
            }
            FormDivider()
            SettingLine("Compact Icon Sidebar", "Collapse the sidebar to a narrow rail of icons.") { AccentSwitch(Look.compact) { Look.compact = it } }
        }
    }
    item {
        FormSection("Accent & material") {
            SettingLine("Accent Color", "Progress bars, switches, active filters and focus rings.") {
                Accent.choices.forEach { c ->
                    val on = Accent.id == c.id
                    Box(Modifier.size(30.dp).then(if (on) Modifier.border(2.dp, Color.White, CircleShape).padding(3.dp) else Modifier.padding(3.dp))
                        .clip(CircleShape).background(c.color).clickable(onClickLabel = c.name) { Accent.id = c.id })
                }
            }
            FormDivider()
            SettingLine("Frosted Glass Depth", "How see-through the sidebar, bars and panels are.") {
                Segmented(Look.Glass.entries.map { it to it.label }, Look.glass) { Look.glass = it }
            }
            FormDivider()
            SettingLine("Reduce Transparency", "Use solid surfaces behind text and navigation.") { AccentSwitch(Look.reduceTransparency) { Look.reduceTransparency = it } }
        }
    }
}

@Composable
private fun NavStyleCard(st: Look.NavStyle, modifier: Modifier) {
    val on = Look.navStyle == st
    val shape = RoundedCornerShape(14.dp)
    Column(modifier.clip(shape).background(if (on) Hue.control else Color.Transparent)
        .border(1.dp, if (on) Color.White.copy(alpha = 0.22f) else Hue.hairline, shape).clickable { Look.navStyle = st }.padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)) {
        // A tiny picture of the layout.
        Box(Modifier.fillMaxWidth().aspectRatio(2.6f).clip(RoundedCornerShape(9.dp)).background(Color(0xFF07080B)).padding(6.dp)) {
            val bar = Color(0xFF2A2E38)
            when (st) {
                Look.NavStyle.Floating -> Row(Modifier.fillMaxSize(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Column(Modifier.width(36.dp).fillMaxHeight().clip(RoundedCornerShape(6.dp)).background(Color(0xFF1A1D25)).padding(6.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Box(Modifier.fillMaxWidth().height(4.dp).clip(CircleShape).background(Accent.color)); repeat(2) { Box(Modifier.fillMaxWidth(0.7f).height(4.dp).clip(CircleShape).background(bar)) }
                    }
                    Column(Modifier.weight(1f).fillMaxHeight(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Box(Modifier.fillMaxWidth().weight(1f).clip(RoundedCornerShape(5.dp)).background(Color(0xFF1A1D25)))
                        Box(Modifier.fillMaxWidth().height(10.dp).clip(RoundedCornerShape(4.dp)).background(Color(0xFF14161C)))
                    }
                }
                Look.NavStyle.Attached -> Row(Modifier.fillMaxSize().padding(start = 0.dp)) {
                    Column(Modifier.width(36.dp).fillMaxHeight().background(Color(0xFF14161C)).padding(6.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Box(Modifier.fillMaxWidth().height(4.dp).clip(CircleShape).background(Accent.color)); repeat(2) { Box(Modifier.fillMaxWidth(0.7f).height(4.dp).clip(CircleShape).background(bar)) }
                    }
                    Column(Modifier.weight(1f).fillMaxHeight().padding(start = 6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Box(Modifier.fillMaxWidth().weight(1f).clip(RoundedCornerShape(5.dp)).background(Color(0xFF1A1D25)))
                        Box(Modifier.fillMaxWidth().height(10.dp).clip(RoundedCornerShape(4.dp)).background(Color(0xFF14161C)))
                    }
                }
                Look.NavStyle.TopBar -> Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.size(8.dp).clip(RoundedCornerShape(2.dp)).background(bar)); Spacer(Modifier.weight(1f))
                        Box(Modifier.size(14.dp, 4.dp).clip(CircleShape).background(bar)); Spacer(Modifier.width(3.dp))
                        Box(Modifier.size(10.dp, 4.dp).clip(CircleShape).background(bar)); Spacer(Modifier.width(3.dp))
                        Box(Modifier.size(14.dp, 4.dp).clip(CircleShape).background(Accent.color)); Spacer(Modifier.weight(1f))
                        Box(Modifier.size(8.dp).clip(CircleShape).background(bar))
                    }
                    Box(Modifier.fillMaxWidth().weight(1f).clip(RoundedCornerShape(5.dp)).background(Color(0xFF1A1D25)))
                }
            }
        }
        Row(verticalAlignment = Alignment.Bottom) {
            Column(Modifier.weight(1f)) {
                Text(st.title, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                Text(st.blurb, fontSize = 12.sp, color = Hue.secondaryText)
            }
            if (on) Text("Active", color = Accent.color, fontSize = 12.sp, fontWeight = FontWeight.Bold)
        }
    }
}
