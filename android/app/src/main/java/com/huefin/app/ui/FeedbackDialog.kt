package com.huefin.app.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.huefin.app.core.AppState
import com.huefin.app.core.JellyfinClient
import kotlinx.coroutines.launch
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/**
 * Sends feedback (a bug, a comment, anything) to whoever runs this server. It lands on the Feedback list of the
 * Huefin DJ plugin's page in the server's dashboard, with the app, version and device so problems are easy to trace.
 */
suspend fun JellyfinClient.sendFeedback(text: String, screen: String? = null) {
    send("HuefinDJ/Feedback", body = buildJsonObject {
        put("Text", text); put("App", if (isTvDevice(com.huefin.app.HuefinApp.instance)) "Huefin for Android TV" else "Huefin for Android"); put("Version", JellyfinClient.VERSION)
        put("Device", JellyfinClient.deviceName); put("Screen", screen ?: "")
    })
}

/** "Send feedback": type anything and it goes to the server's admin. */
@Composable
fun FeedbackDialog(onDismiss: () -> Unit) {
    val scope = rememberCoroutineScope()
    var text by remember { mutableStateOf("") }
    var sending by remember { mutableStateOf(false) }
    var result by remember { mutableStateOf<String?>(null) }
    AlertDialog(onDismissRequest = onDismiss,
        title = { Text("Send feedback") },
        text = {
            Column {
                OutlinedTextField(text, { text = it; result = null }, Modifier.fillMaxWidth().heightIn(min = 140.dp),
                    placeholder = { Text("Found a bug? Have an idea? Anything goes.") })
                Text(result ?: "This goes to whoever runs this Jellyfin server. Huefin adds the app version and device, so a problem is easier to track down.",
                    Modifier.padding(top = 10.dp), color = Hue.secondaryText)
            }
        },
        confirmButton = {
            TextButton({
                val c = AppState.client ?: return@TextButton
                sending = true
                scope.launch {
                    result = runCatching { c.sendFeedback(text.trim()) }.fold(
                        { text = ""; "Thanks! Your feedback was sent." },
                        { "Couldn't send it. The server needs the Huefin DJ plugin (the admin can add it under Dashboard → Plugins)." })
                    sending = false
                }
            }, enabled = text.isNotBlank() && !sending) { Text(if (sending) "Sending…" else "Send") }
        },
        dismissButton = { TextButton(onDismiss) { Text("Close") } })
}
