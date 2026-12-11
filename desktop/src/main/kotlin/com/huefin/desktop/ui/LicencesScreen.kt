package com.huefin.desktop.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.File

/**
 * Settings → Open-source licences. The list lives in resources/licenses/components.json (the same list as
 * desktop/THIRD-PARTY-NOTICES.md, which packaging/notices.py writes from it); the licence texts are the .txt files
 * next to it. The installed app also has them loose in its folder (app/resources/licenses).
 */
@Serializable
data class OpenSourceComponent(
    val name: String,
    val version: String,
    val license: String,
    val copyright: String,
    val url: String,
    /** Where the exact source code of the version in Huefin is (LGPL parts). */
    val source: String? = null,
    /** What it is in Huefin, how it was built. */
    val note: String? = null,
    /** Licence-text files in resources/licenses, shown one after another. */
    val texts: List<String> = emptyList(),
)

@Serializable
data class OpenSourceList(val header: String, val intro: String, val components: List<OpenSourceComponent>)

object OpenSourceLicences {
    val list: OpenSourceList by lazy {
        val raw = OpenSourceLicences::class.java.getResource("/licenses/components.json")?.readText() ?: """{"header":"","intro":"","components":[]}"""
        Json { ignoreUnknownKeys = true }.decodeFromString(OpenSourceList.serializer(), raw)
    }

    fun text(file: String): String =
        OpenSourceLicences::class.java.getResource("/licenses/$file")?.readText() ?: "(Licence text $file is missing.)"

    /** How the Huefin Engine in this install was built (written by the Windows build next to libmpv). */
    fun engineBuildInfo(): String? = System.getProperty("compose.application.resources.dir")
        ?.let { File(it, "mpv/LIBMPV-BUILD-INFO.txt") }?.takeIf { it.exists() }?.readText()

    fun fullText(c: OpenSourceComponent): String = buildString {
        append("${c.name} ${c.version}\nLicence: ${c.license}\n${c.copyright}\n${c.url}")
        c.source?.let { append("\n\nSource code: $it") }
        c.note?.let { append("\n\n$it") }
        c.texts.forEach { append("\n\n────────────────────\n\n"); append(text(it).trimEnd()) }
    }
}

@Composable
fun LicencesScreen(nav: NavHostController) {
    val l = OpenSourceLicences.list
    FormScreen("Open-source licences", nav) {
        item {
            FormSection(footer = l.intro) {
                FormRow(l.header, subtitle = "Huefin ${com.huefin.desktop.core.JellyfinClient.VERSION} for ${com.huefin.desktop.core.Platform.name}")
            }
        }
        item {
            FormSection("Open-source parts", "Click a part for its source address and full licence text. The texts are also in Huefin's install folder (app\\resources\\licenses).") {
                l.components.forEachIndexed { i, c ->
                    if (i > 0) FormDivider()
                    FormRow(c.name, subtitle = "${c.license}\n${c.copyright}", value = c.version, chevron = true, onClick = { nav.navigate("licences/$i") })
                }
            }
        }
        OpenSourceLicences.engineBuildInfo()?.let { info ->
            item {
                FormSection("How this install's Huefin Engine was built") {
                    SelectionContainer {
                        Text(info.trimEnd(), Modifier.padding(16.dp), fontFamily = FontFamily.Monospace, fontSize = 11.sp, color = Hue.secondaryText)
                    }
                }
            }
        }
    }
}

@Composable
fun LicenceTextScreen(index: Int, nav: NavHostController) {
    val c = OpenSourceLicences.list.components.getOrNull(index) ?: return PageHeader("Not found")
    val paragraphs = remember(index) {
        OpenSourceLicences.fullText(c).replace("\r\n", "\n").split(Regex("\n\\s*\n")).map { it.trimEnd() }.filter { it.isNotBlank() }
    }
    FormScreen(c.name, nav) {
        item {
            FormSection {
                FormRow("Project page", subtitle = c.url, icon = Icons.AutoMirrored.Filled.OpenInNew, onClick = { openInBrowser(c.url) })
                c.source?.let { src ->
                    val link = Regex("https?://\\S+").find(src)?.value?.trimEnd(',', ')', '.')
                    FormDivider(); FormRow("Source code", subtitle = src, icon = Icons.AutoMirrored.Filled.OpenInNew, onClick = link?.let { { openInBrowser(it) } })
                }
            }
        }
        items(paragraphs) { p ->
            SelectionContainer(Modifier.widthIn(max = 720.dp).fillMaxWidth()) {
                Text(p, Modifier.padding(horizontal = 6.dp, vertical = 4.dp), fontFamily = FontFamily.Monospace, fontSize = 12.sp,
                    fontWeight = FontWeight.Normal, lineHeight = 17.sp)
            }
        }
    }
}

private fun openInBrowser(url: String) { runCatching { java.awt.Desktop.getDesktop().browse(java.net.URI(url)) } }
