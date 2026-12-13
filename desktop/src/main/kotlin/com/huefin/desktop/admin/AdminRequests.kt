package com.huefin.desktop.admin

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.huefin.desktop.core.AppState
import com.huefin.desktop.core.Seerr
import com.huefin.desktop.ui.*
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Watches for new requests (for people who can approve them): keeps the waiting count for the Server Dashboard badge
 * and shows a notice when something new comes in (in Huefin when it's open in front, a Windows notification otherwise).
 */
object RequestWatcher {
    var pending by mutableStateOf(0); private set
    private const val SEEN = "huefin.requests.notifiedPending"

    suspend fun check(notify: Boolean = true) {
        val count = Seerr.pendingCount() ?: run { pending = 0; return }
        pending = count
        val last = com.huefin.desktop.core.Prefs.int(SEEN, 0)
        com.huefin.desktop.core.Prefs.set(SEEN, count)
        if (!notify || count <= last) return
        val new = count - last
        val header = if (new == 1) "New request" else "$new new requests"
        val text = if (count == 1) "1 request is waiting for your approval." else "$count requests are waiting for your approval."
        if (Nav.focused) com.huefin.desktop.core.SessionSocket.notice = com.huefin.desktop.core.SessionSocket.Notice(header = header, text = text)
        else Nav.notify(header, text)
    }

    /** Every 5 minutes while Huefin is open. */
    suspend fun watch() { while (true) { runCatching { check() }; delay(5 * 60_000L) } }
}

/** Requests waiting for approval, right in the Server Dashboard: approve or decline without leaving Huefin. */
@Composable
fun AdminRequestsSection() {
    var pending by remember { mutableStateOf<List<Seerr.Req>>(emptyList()) }
    var recent by remember { mutableStateOf<List<Seerr.Req>>(emptyList()) }
    var loaded by remember { mutableStateOf(false) }
    val busy = remember { mutableStateListOf<Int>() }
    val scope = rememberCoroutineScope()
    suspend fun withTitles(list: List<Seerr.Req>) = coroutineScope {
        list.map { r -> async { val (t, p) = Seerr.details(r); r.copy(title = t, posterPath = p) } }.awaitAll()
    }
    suspend fun load() {
        Seerr.activate(AppState.session?.key, AppState.session?.serverURL)
        if (Seerr.isConfigured && Seerr.canManage) {
            pending = withTitles(Seerr.requests("pending", 30))
            recent = withTitles(Seerr.requests("approved", 8))
        }
        loaded = true
    }
    LaunchedEffect(Seerr.isConfigured) { load() }
    fun act(r: Seerr.Req, work: suspend () -> Unit) {
        busy += r.id
        scope.launch { runCatching { work() }; busy -= r.id; load(); RequestWatcher.check(notify = false) }
    }
    FormSection("Requests" + if (pending.isNotEmpty()) " · ${pending.size} waiting" else "") {
        when {
            !Seerr.isConfigured -> FormRow("Connect requests to approve them here", "Search → Request it, then sign in once")
            !Seerr.canManage -> FormRow("Your requests account can't approve requests", "Give it the Manage Requests permission in Seerr")
            !loaded -> Box(Modifier.fillMaxWidth().padding(16.dp), Alignment.Center) { CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 2.dp) }
            pending.isEmpty() -> FormRow("All caught up", "No requests are waiting for approval", Icons.Filled.Check, Hue.mint)
            else -> pending.forEachIndexed { i, r ->
                if (i > 0) FormDivider()
                RequestRow(r) {
                    if (r.id in busy) CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 2.dp) else {
                        HueButton({ act(r) { Seerr.approve(r.id) } }, fill = Hue.mint) { Icon(Icons.Filled.Check, null, Modifier.size(18.dp)); Text(" Approve") }
                        Spacer(Modifier.width(8.dp))
                        SoftButton({ act(r) { Seerr.decline(r.id) } }) { Icon(Icons.Filled.Close, null, Modifier.size(18.dp)); Text(" Decline") }
                    }
                }
            }
        }
        if (Seerr.canManage && recent.isNotEmpty()) {
            FormDivider()
            Text("RECENTLY APPROVED", Modifier.padding(start = 16.dp, top = 12.dp, bottom = 4.dp), fontSize = 11.sp, fontWeight = FontWeight.Bold, color = Hue.secondaryText, letterSpacing = 1.sp)
            recent.take(6).forEach { r -> RequestRow(r) { Text(r.stateText, color = Hue.mint, fontSize = 13.sp, fontWeight = FontWeight.SemiBold) } }
        }
        Row(Modifier.fillMaxWidth().padding(8.dp), horizontalArrangement = Arrangement.End) {
            TextButton({ Nav.push(Route.Path("requests")) }) { Text("All requests") }
        }
    }
}

@Composable
private fun RequestRow(r: Seerr.Req, trailing: @Composable RowScope.() -> Unit) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(48.dp, 72.dp).clip(RoundedCornerShape(8.dp)).background(Hue.control)) { RemoteImage(r.posterURL, Modifier.fillMaxSize()) }
        Column(Modifier.weight(1f).padding(horizontal = 14.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(r.title ?: "…", fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
            val parts = mutableListOf(if (r.mediaType == "tv") "Show" else "Movie")
            if (r.mediaType == "tv") parts += if (r.seasons.isEmpty()) "All seasons" else if (r.seasons.size == 1) "Season ${r.seasons[0]}" else "Seasons " + r.seasons.joinToString(", ")
            if (r.requestedBy.isNotEmpty()) parts += "Asked by ${r.requestedBy}"
            r.createdAt?.let { parts += ago(it) }
            Text(parts.joinToString(" · "), color = Hue.secondaryText, fontSize = 13.sp, maxLines = 2)
        }
        trailing()
    }
}

private fun ago(t: java.time.Instant): String {
    val m = java.time.Duration.between(t, java.time.Instant.now()).toMinutes()
    return when { m < 1 -> "just now"; m < 60 -> "${m}m ago"; m < 60 * 24 -> "${m / 60}h ago"; else -> "${m / 1440}d ago" }
}
