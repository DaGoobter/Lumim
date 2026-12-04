package com.huefin.desktop.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.huefin.desktop.core.AppState
import com.huefin.desktop.core.Rewind
import com.huefin.desktop.core.rewind
import java.time.LocalDate
import java.time.format.TextStyle
import java.util.Locale

/** Huefin Rewind — a bright recap of a year of watching. */
@Composable
fun RewindScreen(nav: NavHostController) {
    val now = LocalDate.now().year
    var year by remember { mutableIntStateOf(now) }
    var data by remember { mutableStateOf<Rewind?>(null) }
    var loading by remember { mutableStateOf(true) }
    LaunchedEffect(year) { loading = true; data = AppState.client?.rewind(year); loading = false }
    FormScreen("Huefin Rewind", nav) {
        item {
            Row(Modifier.widthIn(max = 720.dp).fillMaxWidth().padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                listOf(now, now - 1, now - 2).forEach { y ->
                    FilterChip(selected = y == year, onClick = { year = y }, label = { Text(y.toString()) })
                }
            }
        }
        val r = data
        when {
            loading -> item { Box(Modifier.fillMaxWidth().padding(60.dp), Alignment.Center) { CircularProgressIndicator() } }
            r == null || r.titles == 0 -> item {
                Text("Nothing yet for $year. Finish a movie or an episode and it'll show up here.",
                    color = Hue.secondaryText, modifier = Modifier.padding(40.dp))
            }
            else -> {
                item {
                    RewindCard(Hue.coral) {
                        Text("Your ${r.year}", fontWeight = FontWeight.Bold)
                        Text(r.persona, fontSize = 34.sp, fontWeight = FontWeight.Black, fontFamily = MaterialTheme.typography.displaySmall.fontFamily)
                        Text("${r.titles} titles · ${hoursText(r.hours)}", fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
                    }
                }
                item {
                    Row(Modifier.widthIn(max = 720.dp).fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        RewindCard(Hue.sun, Modifier.weight(1f)) { Big("${r.movies}"); Text(if (r.movies == 1) "movie" else "movies", fontWeight = FontWeight.Bold) }
                        RewindCard(Hue.mint, Modifier.weight(1f)) { Big("${r.episodes}"); Text(if (r.episodes == 1) "episode" else "episodes", fontWeight = FontWeight.Bold) }
                    }
                }
                if (r.shows.isNotEmpty()) item {
                    RewindCard(Hue.sky) {
                        Text("Your top shows", fontWeight = FontWeight.Bold)
                        r.shows.take(5).forEachIndexed { i, (name, n) ->
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
                                modifier = Modifier.semantics { contentDescription = "Number ${i + 1}, $name, $n episodes" }) {
                                Text("${i + 1}", fontSize = 22.sp, fontWeight = FontWeight.Black, modifier = Modifier.width(26.dp))
                                r.showIds[name]?.let { id ->
                                    RemoteImage(AppState.client?.imageURL(id, maxWidth = 120), Modifier.size(40.dp, 60.dp).clip(RoundedCornerShape(8.dp)))
                                }
                                Column {
                                    Text(name, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    Text("$n episode${if (n == 1) "" else "s"}", fontSize = 14.sp)
                                }
                            }
                        }
                    }
                }
                if (r.topMovies.isNotEmpty()) item {
                    RewindCard(Hue.violet) {
                        Text("Movies you loved", fontWeight = FontWeight.Bold)
                        val moviesScroll = rememberScrollState()
                        HoverScrollBox(moviesScroll) {
                        Row(Modifier.horizontalScroll(moviesScroll), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            r.topMovies.forEach { (item, detail) ->
                                Column(Modifier.width(100.dp)) {
                                    RemoteImage(AppState.client?.posterURL(item, 240), Modifier.size(100.dp, 150.dp).clip(RoundedCornerShape(12.dp)))
                                    Text(item.displayTitle, fontSize = 12.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    Text(detail, fontSize = 11.sp)
                                }
                            }
                        }
                        }
                    }
                }
                if (r.genres.isNotEmpty()) item {
                    RewindCard(Hue.amber) {
                        Text("Your genres", fontWeight = FontWeight.Bold)
                        val top = r.genres.take(5); val most = top.first().second.toFloat()
                        top.forEach { (g, n) ->
                            Column(Modifier.semantics { contentDescription = "$g, $n titles" }) {
                                Text(g, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                                Box(Modifier.fillMaxWidth((n / most).coerceAtLeast(0.05f)).height(10.dp).clip(RoundedCornerShape(5.dp)).background(Hue.ink.copy(alpha = 0.85f)))
                            }
                        }
                    }
                }
                item {
                    RewindCard(Hue.paper) {
                        Text("Month by month", fontWeight = FontWeight.Bold)
                        val most = (r.months.maxOrNull() ?: 1).coerceAtLeast(1).toFloat()
                        Row(Modifier.fillMaxWidth().height(112.dp), horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.Bottom) {
                            r.months.forEachIndexed { m, n ->
                                val name = java.time.Month.of(m + 1).getDisplayName(TextStyle.FULL, Locale.getDefault())
                                Column(Modifier.weight(1f).semantics { contentDescription = "$name, $n titles" }, horizontalAlignment = Alignment.CenterHorizontally) {
                                    Box(Modifier.fillMaxWidth().height((90 * n / most).coerceAtLeast(4f).dp).clip(RoundedCornerShape(4.dp))
                                        .background(if (m == r.busiestMonth) Hue.coral else Hue.ink.copy(alpha = 0.75f)))
                                    Text(name.take(1), fontSize = 11.sp, fontWeight = FontWeight.Bold)
                                }
                            }
                        }
                        r.busiestMonth?.let { Text("${java.time.Month.of(it + 1).getDisplayName(TextStyle.FULL, Locale.getDefault())} was your biggest month.", fontSize = 14.sp) }
                    }
                }
                r.biggestDay?.let { (day, n) ->
                    item {
                        RewindCard(Hue.mint) {
                            Text("Biggest day", fontWeight = FontWeight.Bold)
                            Text("${day.dayOfWeek.getDisplayName(TextStyle.FULL, Locale.getDefault())}, ${day.month.getDisplayName(TextStyle.FULL, Locale.getDefault())} ${day.dayOfMonth}",
                                fontSize = 24.sp, fontWeight = FontWeight.Black)
                            Text("$n titles in one sitting-ish.", fontSize = 14.sp)
                        }
                    }
                }
                r.firstOfYear?.let { first ->
                    item {
                        RewindCard(Hue.sun) {
                            Text("You kicked off the year with", fontWeight = FontWeight.Bold)
                            Text(if (first.type == "Episode") "${first.displayTitle} — ${first.name ?: ""}" else first.displayTitle,
                                fontSize = 22.sp, fontWeight = FontWeight.Black, maxLines = 3)
                        }
                    }
                }
            }
        }
    }
}

private fun hoursText(h: Double) =
    if (h >= 48) "${Math.round(h)} hours (${"%.1f".format(h / 24)} days)" else "${Math.round(h)} hours"

@Composable private fun Big(s: String) = Text(s, fontSize = 42.sp, fontWeight = FontWeight.Black, fontFamily = MaterialTheme.typography.displaySmall.fontFamily)

@Composable
private fun RewindCard(hue: Color, modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    val shape = RoundedCornerShape(22.dp)
    CompositionLocalProvider(LocalContentColor provides Hue.ink) {
        Column(
            modifier.widthIn(max = 720.dp).fillMaxWidth().padding(top = 10.dp).sticker(22.dp, 3.dp)
                .clip(shape).background(hue).border(1.75.dp, Hue.ink.copy(alpha = 0.9f), shape).padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp), content = content,
        )
    }
}
