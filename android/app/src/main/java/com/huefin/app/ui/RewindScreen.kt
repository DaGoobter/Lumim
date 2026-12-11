package com.huefin.app.ui

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.runtime.*
import androidx.navigation.NavHostController
import com.huefin.app.core.AppState
import com.huefin.app.core.RewindSeason
import com.huefin.app.core.rewindStory
import com.huefin.app.core.setRewindSharing
import kotlinx.coroutines.launch
import java.time.LocalDate

/** Settings → Huefin Rewind: this year's Rewind (December and January), past years, and the sharing switch. */
@Composable
fun RewindScreen(nav: NavHostController) {
    val years = remember { RewindSeason.years() }
    var serverRewind by remember { mutableStateOf(false) }
    var sharing by remember { mutableStateOf(false) }
    var loaded by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(Unit) {
        val r = AppState.client?.rewindStory(years.firstOrNull() ?: LocalDate.now().year)
        if (r != null && !r.offline) { serverRewind = true; sharing = r.sharing }
        loaded = true
    }
    FormScreen("Huefin Rewind", nav) {
        item {
            if (years.isEmpty()) {
                FormSection(footer = null) {
                    FormRow("Your first Rewind arrives in December", "Huefin is keeping track of what you watch until then.", Icons.Filled.AutoAwesome, Hue.sun)
                }
            } else {
                FormSection(footer = "Rewind comes out every December and stays here afterwards.") {
                    years.forEach { y ->
                        FormRow(if (y == RewindSeason.featuredYear()) "Your $y Rewind" else "Rewind $y", null, Icons.Filled.AutoAwesome, Hue.sun,
                            chevron = true, onClick = { nav.navigate("rewind/story/$y") })
                    }
                }
            }
        }
        item {
            if (serverRewind) {
                FormSection(footer = "People who share see each other in Rewind: your watch twin (who watched the most of the same things) and the server awards. Nobody who doesn't share is ever named.") {
                    FormToggle("Share my Rewind on this server", sharing) { on ->
                        sharing = on
                        scope.launch { if (AppState.client?.setRewindSharing(on) != true) sharing = !on }
                    }
                }
            } else if (loaded) {
                FormSection {
                    FormRow("The full Rewind needs the Huefin DJ plugin", "Accurate hours, binges and sharing with others. Ask your server's admin to install it.", Icons.Filled.AutoAwesome, Hue.secondaryText)
                }
            }
        }
    }
}
