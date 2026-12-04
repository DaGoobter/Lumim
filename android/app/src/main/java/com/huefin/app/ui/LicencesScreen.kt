package com.huefin.app.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavHostController
import com.huefin.app.core.OpenSource

// MARK: Open-source licences

/** Settings → Open-source licences: Huefin's copyright, then every third-party part with its licence. */
@Composable
fun LicencesScreen(nav: NavHostController) {
    FormScreen("Open-source licences", nav) {
        item {
            FormSection(footer = OpenSource.INTRO) {
                FormRow(OpenSource.COPYRIGHT, "Huefin ${com.huefin.app.BuildConfig.VERSION_NAME}")
            }
        }
        OpenSource.groups.forEach { (group, note) ->
            item {
                FormSection(group, note) {
                    OpenSource.components.withIndex().filter { it.value.group == group }.forEachIndexed { i, (index, c) ->
                        if (i > 0) FormDivider()
                        FormRow(c.name, "${c.version} · ${c.licence}", chevron = true, onClick = { nav.navigate("licences/$index") })
                    }
                }
            }
        }
    }
}

/** One part: who made it, where it comes from, and the full licence text. */
@Composable
fun LicenceDetailScreen(index: Int, nav: NavHostController) {
    val c = OpenSource.components.getOrNull(index) ?: return
    val ctx = LocalContext.current
    val uri = LocalUriHandler.current
    val paragraphs = remember(c) {
        c.licenceFiles.flatMap { f ->
            val text = runCatching { ctx.assets.open("licences/$f").bufferedReader().use { it.readText() } }.getOrDefault("(Licence text missing: $f)")
            listOf("— $f —") + text.split(Regex("\n\\s*\n"))
        }
    }
    FormScreen(c.name, nav) {
        item {
            FormSection {
                FormRow("Version", value = c.version); FormDivider()
                FormRow("Licence", c.licence); FormDivider()
                FormRow("Copyright", c.copyright); FormDivider()
                FormRow("Project", c.url, onClick = { runCatching { uri.openUri(c.url) } })
                c.source?.let { FormDivider(); FormRow("Source code", it) }
            }
        }
        items(paragraphs.size) { i ->
            val p = paragraphs[i]
            Box(Modifier.widthIn(max = 720.dp).fillMaxWidth().padding(horizontal = 6.dp, vertical = 2.dp)) {
                SelectionContainer {
                    if (p.startsWith("— ")) Text(p, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 14.dp))
                    else Text(p.trim('\n'), style = MaterialTheme.typography.bodySmall, fontFamily = FontFamily.Monospace, fontSize = 11.sp, lineHeight = 15.sp, color = Hue.secondaryText)
                }
            }
        }
    }
}
