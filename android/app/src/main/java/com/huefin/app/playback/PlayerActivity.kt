package com.huefin.app.playback

import android.app.PictureInPictureParams
import android.content.res.Configuration
import android.graphics.Bitmap
import android.os.Build
import android.os.Bundle
import android.util.Rational
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Bookmarks
import androidx.compose.material.icons.filled.ClosedCaption
import androidx.compose.material.icons.filled.Forward10
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PictureInPictureAlt
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Replay10
import androidx.compose.material.icons.filled.SkipNext
import androidx.compose.material.icons.filled.SkipPrevious
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.lifecycleScope
import androidx.window.layout.FoldingFeature
import androidx.window.layout.WindowInfoTracker
import com.huefin.app.core.AppState
import com.huefin.app.core.Prefs
import com.huefin.app.ui.Hue
import com.huefin.app.ui.HuefinTheme
import com.huefin.app.ui.HueNight
import com.huefin.app.ui.WatchTogetherDialog
import kotlinx.coroutines.delay
import androidx.compose.runtime.SideEffect
import com.huefin.app.ui.tvFocusRing
import com.huefin.app.ui.tvSafeArea
import kotlinx.coroutines.launch

class PlayerActivity : ComponentActivity() {
    private var model by mutableStateOf<PlayerModel?>(null)
    private var inPip by mutableStateOf(false)
    /** Half-folded with the hinge horizontal (laptop/"tabletop" posture on Galaxy Z Fold/Flip, Pixel Fold, Razr). */
    private var tabletopHinge by mutableStateOf<Int?>(null)
    /** Last touch anywhere: restarts the controls' 5 s hide timer (a tap on the picture itself shows/hides them). */
    private var lastTouchAt by mutableStateOf(0L)
    /** Last remote, keyboard, game pad or mouse use: brings the controls back and restarts the timer. */
    private var lastWakeAt by mutableStateOf(0L)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        WindowInsetsControllerCompat(window, window.decorView).apply {
            hide(WindowInsetsCompat.Type.systemBars())
            systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        }
        val request = Player.pending ?: run { finish(); return }
        com.huefin.app.core.CrashReport.step("Player opened: ${request.item.type} ${request.item.id.take(8)}")
        Player.pending = null
        lifecycleScope.launch {
            WindowInfoTracker.getOrCreate(this@PlayerActivity).windowLayoutInfo(this@PlayerActivity).collect { info ->
                val fold = info.displayFeatures.filterIsInstance<FoldingFeature>().firstOrNull()
                tabletopHinge = if (fold != null && fold.state == FoldingFeature.State.HALF_OPENED &&
                    fold.orientation == FoldingFeature.Orientation.HORIZONTAL) fold.bounds.top else null
            }
        }
        lifecycleScope.launch { startModel(request) }
        setContent {
            HuefinTheme(dark = true) {
                val m = model
                if (m == null) Box(Modifier.fillMaxSize().background(Color.Black), Alignment.Center) { CircularProgressIndicator(color = Color.White) }
                else PlayerScreen(m, inPip, tabletopHinge, lastTouchAt, lastWakeAt, onClose = { finish() }, onPip = { enterPip() },
                    onControls = { controlsShowing = it })
            }
        }
        if (Build.VERSION.SDK_INT >= 31) setPictureInPictureParams(PictureInPictureParams.Builder().setAutoEnterEnabled(true)
            .setAspectRatio(Rational(16, 9)).build())
    }

    private suspend fun startModel(request: PlaybackRequest, sessionBitrate: Int? = null) {
        // A lower quality from the player's Quality menu needs the server's converted stream: the Huefin Engine
        // always plays the original file, so it's only used at the normal quality.
        val max = sessionBitrate ?: AppState.playbackBitrate
        val engine = (sessionBitrate == null || sessionBitrate >= AppState.maxBitrate) &&
            EngineDecider.useEngine(request, AppState.client, max) && SyncPlay.groupId == null
        val backend: Backend = if (engine) runCatching { MpvBackend(this@PlayerActivity) }.onFailure {
            com.huefin.app.core.CrashReport.engineStarting(false)
            com.huefin.app.core.CrashReport.note("The Huefin Engine couldn't load, so Android's player was used.", it)
        }.getOrNull() ?: ExoBackend(this@PlayerActivity) else ExoBackend(this@PlayerActivity)
        com.huefin.app.core.CrashReport.step("Player: ${backend.name} (engine wanted: $engine)")
        val m = PlayerModel(request, backend, sessionBitrate)
        m.onClose = { finish() }
        m.onQuality = { bitrate -> changeQuality(m, bitrate) }
        model = m
        m.start()
        SyncPlay.playerOpened(m)
    }

    /**
     * Something else was picked while the player is still open (another channel while this one is in picture in
     * picture, for example). The player only exists once, so the old stream is stopped completely (player released,
     * server told, live stream closed) before the new one starts.
     */
    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        val request = Player.pending ?: return
        Player.pending = null
        com.huefin.app.core.CrashReport.step("Player reused: ${request.item.type} ${request.item.id.take(8)}")
        val old = model
        model = null
        lifecycleScope.launch {
            old?.stop()
            startModel(request)
        }
    }

    /**
     * Quality menu: start what's playing again from the same spot with that limit (null = back to Settings' quality),
     * with a fresh player so the Huefin Engine / Android's player choice can change with it.
     */
    private fun changeQuality(old: PlayerModel, bitrate: Int?) {
        if (model !== old || (bitrate ?: AppState.playbackBitrate) == old.maxBitrate) return
        val at = runCatching { old.positionTicks }.getOrDefault(old.request.startTicks)
        val request = PlaybackRequest(old.item, if (old.isLive) 0 else at, old.request.mediaSourceId, old.request.localPath)
        com.huefin.app.core.CrashReport.step("Player quality: ${bitrate ?: "normal"}")
        model = null
        lifecycleScope.launch {
            old.stop()
            startModel(request, bitrate)
        }
    }

    // Any touch, key, remote button or mouse use counts as someone watching ("Are you still watching?").
    // The same input also keeps the player's controls on screen (they hide after 5 s without any).
    override fun dispatchTouchEvent(ev: android.view.MotionEvent): Boolean {
        model?.userActivity(); lastTouchAt = System.currentTimeMillis(); return super.dispatchTouchEvent(ev)
    }
    /**
     * TV (Shield, Google TV): switch the TV to the film's own frame rate (23.976 Hz for most films, 25/50 for PAL TV)
     * at the resolution it's already using, so motion is smooth with no judder; the TV goes back by itself when the
     * player closes. Only a mode that matches exactly (or an exact multiple) is used.
     */
    private var matchedFps = 0f
    fun matchDisplayTo(fps: Float) {
        if (fps <= 0f || fps == matchedFps || !com.huefin.app.ui.isTvDevice(this)) return
        if (!Prefs.bool("tv.matchFrameRate", true)) return
        val d = (if (Build.VERSION.SDK_INT >= 30) display else @Suppress("DEPRECATION") windowManager.defaultDisplay) ?: return
        val now = d.mode
        val same = d.supportedModes.filter { it.physicalWidth == now.physicalWidth && it.physicalHeight == now.physicalHeight }
        fun fit(rate: Float): Int? = (1..5).firstOrNull { n -> kotlin.math.abs(rate - fps * n) / (fps * n) < 0.0015f }
        val best = same.mapNotNull { m -> fit(m.refreshRate)?.let { n -> m to n } }.minByOrNull { it.second }?.first ?: return
        matchedFps = fps
        com.huefin.app.core.CrashReport.step("TV frame rate: ${"%.3f".format(fps)} fps → ${"%.3f".format(best.refreshRate)} Hz")
        if (best.modeId != now.modeId) window.attributes = window.attributes.apply { preferredDisplayModeId = best.modeId }
    }

    /** Whether the on-screen controls are showing (set by the player screen); the TV remote acts differently then. */
    var controlsShowing = false

    override fun dispatchKeyEvent(event: android.view.KeyEvent): Boolean {
        model?.userActivity()
        if (event.action == android.view.KeyEvent.ACTION_DOWN && remoteKey(event.keyCode)) return true
        lastWakeAt = System.currentTimeMillis(); return super.dispatchKeyEvent(event)
    }

    /**
     * TV remotes (Shield, Google TV) and media keys. With the controls hidden: select plays/pauses, left/right jump
     * back/forward, up/down just bring the controls up. Media keys work any time. With the controls showing, the
     * arrows move between buttons as usual.
     */
    private fun remoteKey(code: Int): Boolean {
        val m = model ?: return false
        fun wake() { lastWakeAt = System.currentTimeMillis() }
        when (code) {
            android.view.KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, android.view.KeyEvent.KEYCODE_HEADSETHOOK -> { m.togglePlay(); wake(); return true }
            android.view.KeyEvent.KEYCODE_MEDIA_PLAY -> { if (!m.isPlaying) m.togglePlay(); wake(); return true }
            android.view.KeyEvent.KEYCODE_MEDIA_PAUSE -> { if (m.isPlaying) m.togglePlay(); wake(); return true }
            android.view.KeyEvent.KEYCODE_MEDIA_FAST_FORWARD -> { if (!m.isLive) m.skip(Prefs.skipForward.toDouble()); wake(); return true }
            android.view.KeyEvent.KEYCODE_MEDIA_REWIND -> { if (!m.isLive) m.skip(-Prefs.skipBack.toDouble()); wake(); return true }
        }
        if (controlsShowing) return false
        when (code) {
            android.view.KeyEvent.KEYCODE_DPAD_CENTER, android.view.KeyEvent.KEYCODE_ENTER, android.view.KeyEvent.KEYCODE_NUMPAD_ENTER -> { m.togglePlay(); wake(); return true }
            android.view.KeyEvent.KEYCODE_DPAD_LEFT -> { if (!m.isLive) m.skip(-Prefs.skipBack.toDouble()); wake(); return true }
            android.view.KeyEvent.KEYCODE_DPAD_RIGHT -> { if (!m.isLive) m.skip(Prefs.skipForward.toDouble()); wake(); return true }
            android.view.KeyEvent.KEYCODE_DPAD_UP, android.view.KeyEvent.KEYCODE_DPAD_DOWN -> { wake(); return true }
        }
        return false
    }
    override fun dispatchGenericMotionEvent(ev: android.view.MotionEvent): Boolean {
        model?.userActivity(); lastWakeAt = System.currentTimeMillis(); return super.dispatchGenericMotionEvent(ev)
    }

    private fun enterPip() {
        runCatching { enterPictureInPictureMode(PictureInPictureParams.Builder().setAspectRatio(Rational(16, 9)).build()) }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (Build.VERSION.SDK_INT < 31 && model?.isPlaying == true) enterPip()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        inPip = isInPictureInPictureMode
    }

    override fun onStop() {
        super.onStop()
        // Closing the picture-in-picture window stops playback.
        if (isFinishing || (inPip && !isChangingConfigurations)) model?.backend?.pause()
    }

    override fun onDestroy() {
        val m = model
        if (m != null) AppState.scope.launch { m.stop() }
        super.onDestroy()
    }
}

private fun fmt(s: Double): String {
    val t = s.toLong().coerceAtLeast(0)
    return if (t >= 3600) "%d:%02d:%02d".format(t / 3600, t / 60 % 60, t % 60) else "%d:%02d".format(t / 60, t % 60)
}

@Composable
private fun PlayerScreen(m: PlayerModel, inPip: Boolean, tabletopHinge: Int?, lastTouchAt: Long, lastWakeAt: Long,
                         onClose: () -> Unit, onPip: () -> Unit, onControls: (Boolean) -> Unit = {}) {
    var visible by remember { mutableStateOf(true) }
    var scrubbing by remember { mutableStateOf<Float?>(null) }
    var lastTouch by remember { mutableStateOf(System.currentTimeMillis()) }
    var showSync by remember { mutableStateOf(false) }
    var menuOpen by remember { mutableStateOf(false) }
    // Controls hide 5 s after the last touch, remote, keyboard or mouse use, playing or paused. They stay while
    // scrubbing, while a menu, panel or dialog is open and while "Are you still watching?" is up; the 5 s start
    // again once that closes.
    val busy = scrubbing != null || menuOpen || showSync || m.stillWatchingIn != null
    LaunchedEffect(busy) { if (!busy) visible = true }
    LaunchedEffect(lastWakeAt) { if (lastWakeAt > 0) { visible = true; lastTouch = System.currentTimeMillis() } }
    LaunchedEffect(lastTouch, lastTouchAt, busy) {
        if (busy) return@LaunchedEffect
        delay(5000)
        visible = false
    }
    val touch = { visible = true; lastTouch = System.currentTimeMillis() }
    val shown = visible || busy
    SideEffect { onControls(shown) }
    // TV: run the screen at the film's own frame rate.
    val activity = androidx.compose.ui.platform.LocalContext.current as? PlayerActivity
    LaunchedEffect(m.contentFrameRate) { activity?.matchDisplayTo(m.contentFrameRate) }
    // On a TV remote the play button takes the highlight whenever the controls come up.
    val playFocus = remember { androidx.compose.ui.focus.FocusRequester() }
    val tv = com.huefin.app.ui.isTv()
    LaunchedEffect(shown) { if (shown && tv) { delay(80); runCatching { playFocus.requestFocus() } } }

    BoxWithConstraints(Modifier.fillMaxSize().background(Color.Black)) {
        val density = androidx.compose.ui.platform.LocalDensity.current
        val hingeDp = tabletopHinge?.let { with(density) { it.toDp() } }
        // Tabletop: video on the top half, controls on the bottom half.
        val videoModifier = if (hingeDp != null) Modifier.fillMaxWidth().height(hingeDp) else Modifier.fillMaxSize()
        AndroidView({ ctx -> m.backend.createView(ctx) }, videoModifier
            .pointerInput(Unit) { detectTapGestures(onTap = { visible = !visible; lastTouch = System.currentTimeMillis() },
                onDoubleTap = { m.toggleFill() }) })
        m.overlaySubtitle?.let { line ->
            Text(line.replace("\\N", "\n"), Modifier.align(if (hingeDp != null) Alignment.TopCenter else Alignment.BottomCenter)
                .padding(start = 32.dp, end = 32.dp, top = ((hingeDp ?: 0.dp) - 90.dp).coerceAtLeast(0.dp), bottom = if (inPip) 6.dp else 48.dp)
                .background(Color.Black.copy(alpha = 0.55f), RoundedCornerShape(6.dp)).padding(horizontal = 10.dp, vertical = 4.dp),
                color = Color.White, fontSize = if (inPip) 11.sp else 20.sp, fontWeight = FontWeight.SemiBold,
                textAlign = androidx.compose.ui.text.style.TextAlign.Center, lineHeight = if (inPip) 13.sp else 26.sp)
        }
        if (inPip) {
            if (m.stillWatchingIn != null) Text("Are you still watching?", Modifier.align(Alignment.Center)
                .background(Color.Black.copy(alpha = 0.7f), RoundedCornerShape(6.dp)).padding(horizontal = 8.dp, vertical = 4.dp),
                color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
            return@BoxWithConstraints
        }

        if (m.loading && m.error == null || m.liveStatus != null) {
            Column(Modifier.align(if (hingeDp != null) Alignment.TopCenter else Alignment.Center).padding(top = if (hingeDp != null) (hingeDp / 2 - 20.dp).coerceAtLeast(0.dp) else 0.dp),
                horizontalAlignment = Alignment.CenterHorizontally) {
                CircularProgressIndicator(color = Color.White)
                m.liveStatus?.let { Text(it, color = Color.White, modifier = Modifier.padding(top = 8.dp)) }
            }
        }
        m.subtitleNote?.let { n ->
            Text(n, color = Color.White, style = MaterialTheme.typography.labelLarge,
                modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = 120.dp).background(Color.Black.copy(alpha = 0.6f), RoundedCornerShape(50)).padding(horizontal = 14.dp, vertical = 7.dp))
        }
        m.error?.let { e ->
            Column(Modifier.align(Alignment.Center).background(HueNight.card, RoundedCornerShape(20.dp)).padding(24.dp),
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("Can't play this", fontWeight = FontWeight.Bold); Text(e, color = HueNight.secondaryText)
                com.huefin.app.ui.SoftButton(onClose) { Text("Close") }
            }
        }

        val controlsArea = if (hingeDp != null) Modifier.fillMaxWidth().offset(y = hingeDp).height(maxHeight - hingeDp).background(Color.Black)
        else Modifier.fillMaxSize()
        if (hingeDp != null) Box(controlsArea.pointerInput(Unit) {
            detectTapGestures(onTap = { visible = !visible; lastTouch = System.currentTimeMillis() }) })
        AnimatedVisibility(!shown && !m.isPlaying && !m.loading && m.error == null && m.details != null && hingeDp == null,
            enter = fadeIn(), exit = fadeOut()) {
            PausedInfo(m, Modifier)
        }
        AnimatedVisibility(visible || busy, enter = fadeIn(), exit = fadeOut()) {
            Box(controlsArea.then(if (hingeDp == null) Modifier.background(Brush.verticalGradient(0f to Color.Black.copy(alpha = 0.6f),
                0.25f to Color.Transparent, 0.7f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.75f))) else Modifier)
                .safeDrawingPadding().tvSafeArea()) {
                TopBar(m, onClose, onPip, onSync = { showSync = true; touch() }, onTouch = touch, onMenu = { menuOpen = it }, modifier = Modifier.align(Alignment.TopCenter))
                Transport(m, touch, Modifier.align(Alignment.Center), playFocus)
                Scrubber(m, scrubbing, { scrubbing = it; touch() }, Modifier.align(Alignment.BottomCenter))
            }
        }
        Cast.deviceName?.let { tv ->
            Column(Modifier.align(Alignment.Center).background(HueNight.card, RoundedCornerShape(22.dp)).padding(24.dp),
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("Playing on $tv", fontWeight = FontWeight.Bold)
                val c = androidx.compose.ui.platform.LocalContext.current
                com.huefin.app.ui.SoftButton({ Cast.stop(c) }) { Text("Stop casting") }
            }
        }
        SkipAndUpNext(m, visible || busy, Modifier.align(Alignment.BottomEnd).safeDrawingPadding().tvSafeArea().padding(end = 20.dp, bottom = if (visible || busy) 110.dp else 40.dp))
    }
    if (showSync) WatchTogetherDialog(m) { showSync = false }
    if (!inPip) m.stillWatchingIn?.let { left -> StillWatchingDialog(m, left) }
}

/** After a few episodes in a row (or hours of live TV) with nobody touching anything. Stops by itself after a minute. */
@Composable
private fun StillWatchingDialog(m: PlayerModel, secondsLeft: Int) {
    val focus = remember { androidx.compose.ui.focus.FocusRequester() }
    // The TV remote lands on Continue straight away.
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
    androidx.compose.material3.AlertDialog(
        onDismissRequest = { m.keepWatching() },
        confirmButton = { TextButton({ m.keepWatching() }, Modifier.focusRequester(focus)) { Text("Continue") } },
        dismissButton = { TextButton({ m.stopWatching() }) { Text("Stop") } },
        title = { Text("Are you still watching?") },
        text = { Text(if (m.isLive) "${m.item.displayTitle} has been on for a while. Playback stops in $secondsLeft s."
                      else "Playback stops in $secondsLeft s.") },
    )
}

private fun syncLabel(d: Double): String {
    if (d == 0.0) return "in sync"
    val v = kotlin.math.abs(d)
    val n = if (Math.round(v * 100) % 10 == 0L) "%.1f".format(v) else "%.2f".format(v)
    return "${if (d > 0) "+" else "−"}$n s ${if (d > 0) "later" else "earlier"}"
}

/** Subtitle timing: nudge subtitles earlier or later while the video keeps playing. */
@Composable
private fun SubtitleSyncPanel(m: PlayerModel, onClose: () -> Unit) {
    Column(Modifier.padding(12.dp).widthIn(max = 380.dp).background(Color(0xEE1C1C22), RoundedCornerShape(20.dp)).padding(16.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Subtitle timing", color = Color.White, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
            TextButton(onClose) { Text("Done") }
        }
        if (!m.backend.supportsSubtitleDelay) {
            Text("Only the Huefin Engine can shift subtitles. Switch Player to Huefin Engine in Settings to use this.",
                color = Color.White.copy(alpha = 0.8f), style = MaterialTheme.typography.bodySmall)
        } else {
            Text(syncLabel(m.subtitleDelay), color = Color.White, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(-0.5, -0.1).forEach { d -> OutlinedButton({ m.changeSubtitleDelay(m.subtitleDelay + d) }, contentPadding = PaddingValues(horizontal = 10.dp)) { Text("%.1f".format(d).replace("-", "−"), color = Color.White) } }
                OutlinedButton({ m.changeSubtitleDelay(0.0) }, enabled = m.subtitleDelay != 0.0, contentPadding = PaddingValues(horizontal = 10.dp)) { Text("Reset", color = Color.White) }
                listOf(0.1, 0.5).forEach { d -> OutlinedButton({ m.changeSubtitleDelay(m.subtitleDelay + d) }, contentPadding = PaddingValues(horizontal = 10.dp)) { Text("+%.1f".format(d), color = Color.White) } }
            }
            Text("Subtitles too early? Press +. Too late? Press −.", color = Color.White.copy(alpha = 0.6f), style = MaterialTheme.typography.labelSmall)
        }
    }
}

/** Audio sync: shift the sound against the picture while it plays. */
@Composable
private fun AudioSyncPanel(m: PlayerModel, onClose: () -> Unit) {
    Column(Modifier.padding(12.dp).widthIn(max = 380.dp).background(Color(0xEE1C1C22), RoundedCornerShape(20.dp)).padding(16.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Audio sync", color = Color.White, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
            TextButton(onClose) { Text("Done") }
        }
        Text(syncLabel(m.audioDelay), color = Color.White, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf(-0.25, -0.05).forEach { d -> OutlinedButton({ m.changeAudioDelay(m.audioDelay + d) }, contentPadding = PaddingValues(horizontal = 8.dp)) { Text("%.2f".format(d).replace("-", "−"), color = Color.White) } }
            OutlinedButton({ m.changeAudioDelay(0.0) }, enabled = m.audioDelay != 0.0, contentPadding = PaddingValues(horizontal = 8.dp)) { Text("Reset", color = Color.White) }
            listOf(0.05, 0.25).forEach { d -> OutlinedButton({ m.changeAudioDelay(m.audioDelay + d) }, contentPadding = PaddingValues(horizontal = 8.dp)) { Text("+%.2f".format(d), color = Color.White) } }
        }
        Text("Voices before lips move? Press +. After? Press −.", color = Color.White.copy(alpha = 0.6f), style = MaterialTheme.typography.labelSmall)
    }
}

@Composable
private fun RoundIcon(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, onClick: () -> Unit) {
    IconButton(onClick, Modifier.size(42.dp).background(Color.White.copy(alpha = 0.14f), CircleShape)) { Icon(icon, label, tint = Color.White) }
}

@Composable
private fun TopBar(m: PlayerModel, onClose: () -> Unit, onPip: () -> Unit, onSync: () -> Unit, onTouch: () -> Unit,
                   onMenu: (Boolean) -> Unit, modifier: Modifier) {
    var tracks by remember { mutableStateOf(false) }
    var sync by remember { mutableStateOf(false) }
    var audioSync by remember { mutableStateOf(false) }
    var more by remember { mutableStateOf(false) }
    var info by remember { mutableStateOf(false) }
    var episodes by remember { mutableStateOf(false) }
    var chapterList by remember { mutableStateOf(false) }
    // While any of these is open the controls stay up; when it closes their 5 s hide timer starts again.
    val open = tracks || sync || audioSync || more || info || episodes || chapterList
    androidx.compose.runtime.DisposableEffect(open) {
        onMenu(open)
        onDispose { if (open) { onMenu(false); onTouch() } }
    }
    val ctx = androidx.compose.ui.platform.LocalContext.current
    Row(modifier.fillMaxWidth().padding(12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        RoundIcon(Icons.Filled.Close, "Close", onClose)
        Column(Modifier.weight(1f)) {
            Text(m.item.displayTitle, fontWeight = FontWeight.Bold, color = Color.White, maxLines = 1)
            Text(listOfNotNull(m.item.episodeLabel, if (m.backend is MpvBackend) "Huefin Engine" else null).joinToString(" · "),
                color = Color.White.copy(alpha = 0.7f), style = MaterialTheme.typography.labelMedium, maxLines = 1)
        }
        Box {
            RoundIcon(Icons.Filled.ClosedCaption, "Audio and subtitles") { tracks = true; onTouch() }
            DropdownMenu(tracks, { tracks = false }) {
                Text("Audio", style = MaterialTheme.typography.labelMedium, modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp), color = HueNight.secondaryText)
                m.backend.audioTracks().forEach { t -> DropdownMenuItem({ Text((if (t.selected) "✓ " else "") + t.label) }, { m.backend.selectAudio(t.id); com.huefin.app.core.TrackPrefs.rememberAudio(m.item.seriesId ?: m.item.id, t.label); tracks = false }) }
                HorizontalDivider()
                Text("Subtitles", style = MaterialTheme.typography.labelMedium, modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp), color = HueNight.secondaryText)
                val subs = m.subtitleTracks()
                DropdownMenuItem({ Text((if (subs.none { it.selected }) "✓ " else "") + "Off") }, { m.selectSubtitle(null); com.huefin.app.core.TrackPrefs.rememberSubtitle(m.item.seriesId ?: m.item.id, null); tracks = false })
                subs.forEach { t -> DropdownMenuItem({ Text((if (t.selected) "✓ " else "") + t.label) }, { m.selectSubtitle(t.id); com.huefin.app.core.TrackPrefs.rememberSubtitle(m.item.seriesId ?: m.item.id, t.label); tracks = false }) }
                HorizontalDivider()
                DropdownMenuItem({ Text("Subtitle timing" + if (m.subtitleDelay != 0.0) " (${syncLabel(m.subtitleDelay)})" else "") }, { tracks = false; sync = true })
            }
            if (sync) androidx.compose.ui.window.Popup(alignment = Alignment.TopEnd, offset = androidx.compose.ui.unit.IntOffset(0, 140),
                onDismissRequest = { sync = false }) { SubtitleSyncPanel(m) { sync = false } }
            if (audioSync) androidx.compose.ui.window.Popup(alignment = Alignment.TopEnd, offset = androidx.compose.ui.unit.IntOffset(0, 140),
                onDismissRequest = { audioSync = false }) { AudioSyncPanel(m) { audioSync = false } }
        }
        if (m.item.type == "Episode" && !m.isLive) {
            RoundIcon(Icons.AutoMirrored.Filled.List, "Episodes") { episodes = true; onTouch() }
        }
        // A single chapter is just the whole video, so there's nothing to jump between.
        if (!m.isLive && m.chapters.size > 1) {
            RoundIcon(Icons.Filled.Bookmarks, "Chapters") { chapterList = true; onTouch() }
        }
        if (!m.isLive) {
            RoundIcon(Icons.Filled.PictureInPictureAlt, "Picture in picture", onPip)
        }
        Box {
            RoundIcon(Icons.Filled.MoreVert, "More options") { more = true; onTouch() }
            DropdownMenu(more, { more = false }) {
                if (!m.isLive) {
                    Text("Speed", style = MaterialTheme.typography.labelMedium, modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp), color = HueNight.secondaryText)
                    listOf(0.5f, 0.75f, 1f, 1.25f, 1.5f, 1.75f, 2f).forEach { s ->
                        DropdownMenuItem({ Text((if (s == m.speed) "✓ " else "") + if (s == 1f) "Normal" else "${s}×") }, { m.changeSpeed(s); more = false })
                    }
                    HorizontalDivider()
                }
                // Quality: the same choices on every Huefin app. For this player session only (Settings stay as they are).
                if (!m.isOffline) {
                    Text("Quality", style = MaterialTheme.typography.labelMedium, modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp), color = HueNight.secondaryText)
                    val top = AppState.maxBitrate
                    val now = m.maxBitrate
                    DropdownMenuItem({ Text((if (now >= top) "✓ " else "") + "Maximum (original file)") }, {
                        more = false
                        // Back to the normal choice, or Settings' maximum if automatic quality had lowered it.
                        m.onQuality(if (AppState.playbackBitrate >= top) null else top)
                    })
                    listOf(40, 20, 10, 8, 4, 2).forEach { mbps ->
                        val v = mbps * 1_000_000
                        DropdownMenuItem({ Text((if (now == v && v < top) "✓ " else "") + "$mbps Mbps") }, { more = false; m.onQuality(v) })
                    }
                    HorizontalDivider()
                }
                Text("Sleep timer", style = MaterialTheme.typography.labelMedium, modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp), color = HueNight.secondaryText)
                DropdownMenuItem({ Text((if (m.sleepAt == null && !m.sleepAtEnd) "✓ " else "") + "Off") }, { m.setSleepTimer(null); more = false })
                listOf(15, 30, 45, 60, 90).forEach { n -> DropdownMenuItem({ Text("$n minutes") }, { m.setSleepTimer(n); more = false }) }
                if (!m.isLive) DropdownMenuItem({ Text((if (m.sleepAtEnd) "✓ " else "") + "End of this ${if (m.item.type == "Episode") "episode" else "video"}") }, { m.setSleepAtEnd(); more = false })
                if (m.backend.supportsSubtitleDelay) {
                    HorizontalDivider()
                    Text("Sound", style = MaterialTheme.typography.labelMedium, modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp), color = HueNight.secondaryText)
                    DropdownMenuItem({ Text((if (m.nightMode) "✓ " else "") + "Night mode (dialogue boost)") }, { m.toggleNightMode(); more = false })
                    DropdownMenuItem({ Text("Audio sync" + if (m.audioDelay != 0.0) " (${syncLabel(m.audioDelay)})" else "") }, { more = false; audioSync = true })
                }
                if (m.backend.supportsBoost) {
                    HorizontalDivider()
                    Text("Volume boost", style = MaterialTheme.typography.labelMedium, modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp), color = HueNight.secondaryText)
                    listOf(100, 125, 150, 200).forEach { v -> DropdownMenuItem({ Text((if (v == m.volumeBoost) "✓ " else "") + if (v == 100) "Normal" else "$v%") }, { m.setBoost(v); more = false }) }
                }
                HorizontalDivider()
                DropdownMenuItem({ Text(if (m.fill) "Fit to screen" else "Fill screen") }, { m.toggleFill(); more = false })
                if (!m.isLive && !m.isOffline) DropdownMenuItem({ Text(if (SyncPlay.groupId == null) "Watch Together" else "Watch Together · On") }, { more = false; onSync() })
                if (!m.isLive && !m.isOffline) DropdownMenuItem({ Text("Cast to a TV") }, { more = false; Cast.showPicker(ctx, m) })
                DropdownMenuItem({ Text("Stream info") }, { more = false; info = true })
                // Stays open so the "Report sent" tick is seen.
                if (AppState.client != null) DropdownMenuItem({ Text(if (m.reportSent) "✓ Report sent" else "Send a playback report") },
                    { if (!m.reportSent) m.sendReport() })
            }
        }
    }
    if (episodes) EpisodesDialog(m) { episodes = false }
    if (chapterList) ChaptersDialog(m) { chapterList = false }
    if (info) androidx.compose.material3.AlertDialog({ info = false }, confirmButton = { androidx.compose.material3.TextButton({ info = false }) { Text("Done") } },
        title = { Text("Stream info") }, text = {
            val screen = androidx.compose.ui.platform.LocalContext.current.resources.displayMetrics
            Text("Engine: ${m.backend.name}\nMethod: ${m.playMethod}\nServer: ${if (AppState.route == AppState.Route.Local) "Home network" else "Remote"}" +
                "\nBuild ${com.huefin.app.BuildConfig.VERSION_CODE} · window ${screen.widthPixels}x${screen.heightPixels}" +
                m.backend.diagnostics().takeIf { it.isNotEmpty() }?.let { "\n\n" + it.replace(" · ", "\n") }.orEmpty(),
                fontSize = 13.sp)
        })
}

@Composable
private fun Transport(m: PlayerModel, onTouch: () -> Unit, modifier: Modifier, playFocus: androidx.compose.ui.focus.FocusRequester? = null) {
    val scope = rememberCoroutineScope()
    val episode = m.item.type == "Episode" && !m.isLive
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(if (episode) 36.dp else 48.dp), verticalAlignment = Alignment.CenterVertically) {
        if (episode) IconButton({ scope.launch { m.playPrevious() }; onTouch() }, Modifier.size(52.dp).tvFocusRing(CircleShape)) {
            Icon(Icons.Filled.SkipPrevious, if (m.previousEpisode != null) "Previous episode" else "Back to the start", Modifier.size(34.dp), tint = Color.White)
        }
        if (!m.isLive) IconButton({ m.skip(-Prefs.skipBack.toDouble()); onTouch() }, Modifier.size(56.dp).tvFocusRing(CircleShape)) {
            Icon(Icons.Filled.Replay10, "Back ${Prefs.skipBack} seconds", Modifier.size(38.dp), tint = Color.White)
        }
        IconButton({ m.togglePlay(); onTouch() }, Modifier.size(78.dp).then(if (playFocus != null) Modifier.focusRequester(playFocus) else Modifier)
            .tvFocusRing(CircleShape).background(Color.White.copy(alpha = 0.16f), CircleShape)) {
            Icon(if (m.isPlaying) Icons.Filled.Pause else Icons.Filled.PlayArrow, if (m.isPlaying) "Pause" else "Play", Modifier.size(46.dp), tint = Color.White)
        }
        if (!m.isLive) IconButton({ m.skip(Prefs.skipForward.toDouble()); onTouch() }, Modifier.size(56.dp).tvFocusRing(CircleShape)) {
            Icon(Icons.Filled.Forward10, "Forward ${Prefs.skipForward} seconds", Modifier.size(38.dp), tint = Color.White)
        }
        if (episode) IconButton({ scope.launch { m.playNext() }; onTouch() }, Modifier.size(52.dp).tvFocusRing(CircleShape), enabled = m.nextEpisode != null) {
            Icon(Icons.Filled.SkipNext, "Next episode", Modifier.size(34.dp), tint = Color.White.copy(alpha = if (m.nextEpisode != null) 1f else 0.3f))
        }
    }
}

/**
 * The whole show without leaving the player: the seasons along the top (opening on the one that's playing) and that
 * season's episodes below, scrolled to the one on screen. Picking an episode plays it.
 */
@Composable
private fun EpisodesDialog(m: PlayerModel, onClose: () -> Unit) {
    val c = AppState.client
    val tv = com.huefin.app.ui.isTv()
    var seasonId by remember { mutableStateOf(m.item.seasonId) }
    var loaded by remember { mutableStateOf<List<com.huefin.app.core.BaseItem>?>(null) }
    // The playing season comes from the player (it arrives a moment after an episode starts); others load when picked.
    val playingSeason = seasonId == m.item.seasonId
    LaunchedEffect(seasonId) {
        loaded = null
        val id = seasonId
        if (id != null && id != m.item.seasonId) loaded = m.episodesOf(id)
    }
    val episodes: List<com.huefin.app.core.BaseItem>? = if (playingSeason) m.seasonEpisodes.takeIf { it.isNotEmpty() } else loaded
    val listState = androidx.compose.foundation.lazy.rememberLazyListState()
    val currentFocus = remember { androidx.compose.ui.focus.FocusRequester() }
    var focusedOnce by remember { mutableStateOf(false) }
    // Open on the episode that's playing (and, on a TV remote, with the highlight on it); another season starts at its top.
    LaunchedEffect(seasonId, episodes?.size) {
        val list = episodes ?: return@LaunchedEffect
        val k = list.indexOfFirst { it.id == m.item.id }
        listState.scrollToItem(k.coerceAtLeast(0))
        if (k >= 0 && tv && !focusedOnce) { focusedOnce = true; delay(80); runCatching { currentFocus.requestFocus() } }
    }
    val title = if (m.seasons.size > 1) m.item.seriesName ?: "Episodes"
        else listOfNotNull(m.item.seriesName, m.item.parentIndexNumber?.let { "Season $it" }).joinToString(" · ").ifEmpty { "Episodes" }
    androidx.compose.material3.AlertDialog(onClose, confirmButton = { TextButton(onClose) { Text("Close") } },
        title = { Text(title) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                if (m.seasons.size > 1) {
                    val chips = androidx.compose.foundation.lazy.rememberLazyListState()
                    LaunchedEffect(m.seasons.size) { m.seasons.indexOfFirst { it.id == seasonId }.takeIf { it >= 0 }?.let { chips.scrollToItem(it) } }
                    androidx.compose.foundation.lazy.LazyRow(state = chips, horizontalArrangement = Arrangement.spacedBy(8.dp),
                        contentPadding = PaddingValues(4.dp)) {
                        items(m.seasons.size) { i ->
                            val s = m.seasons[i]
                            val on = s.id == seasonId
                            Text(s.name ?: "Season ${s.indexNumber ?: (i + 1)}", fontWeight = FontWeight.SemiBold, maxLines = 1,
                                color = if (on) Hue.ink else Color.White,
                                modifier = Modifier.clip(RoundedCornerShape(12.dp))
                                    .background(if (on) Hue.paper else Color.White.copy(alpha = 0.1f))
                                    .tvFocusRing(RoundedCornerShape(12.dp))
                                    .clickable { seasonId = s.id }.padding(horizontal = 14.dp, vertical = 8.dp))
                        }
                    }
                }
                when {
                    episodes == null -> Text("Loading episodes…", color = HueNight.secondaryText)
                    episodes.isEmpty() -> Text("No episodes in this season.", color = HueNight.secondaryText)
                    else -> androidx.compose.foundation.lazy.LazyColumn(Modifier.heightIn(max = 420.dp), state = listState,
                        verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        items(episodes.size) { i ->
                            val ep = episodes[i]
                            val current = ep.id == m.item.id
                            // The playing one can take the remote's highlight too (picking it just closes the list).
                            // Started on the player's own scope so closing this list doesn't cancel the switch.
                            Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp))
                                .background(if (current) Color.White.copy(alpha = 0.14f) else Color.Transparent)
                                .then(if (current) Modifier.focusRequester(currentFocus) else Modifier)
                                .tvFocusRing(RoundedCornerShape(12.dp))
                                .clickable { onClose(); if (!current) m.scope.launch { m.playEpisode(ep) } }.padding(6.dp),
                                horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                                Box(Modifier.width(112.dp).height(63.dp).clip(RoundedCornerShape(8.dp)).background(Color.White.copy(alpha = 0.08f))) {
                                    com.huefin.app.ui.RemoteImage(c?.imageURL(ep.id, "Primary", 320, ep.imageTag("Primary")), Modifier.fillMaxSize())
                                }
                                Column(Modifier.weight(1f)) {
                                    Text(listOfNotNull(ep.indexNumber?.let { "$it." }, ep.name).joinToString(" "), fontWeight = FontWeight.SemiBold, maxLines = 2)
                                    Text(if (current) "Playing now" else listOfNotNull(ep.runtimeText, if (ep.userData?.played == true) "Watched" else null).joinToString(" · "),
                                        color = HueNight.secondaryText, style = MaterialTheme.typography.labelMedium)
                                }
                            }
                        }
                    }
                }
            }
        })
}

/** The video's chapters and where each starts; picking one jumps there. The one playing now is highlighted. */
@Composable
private fun ChaptersDialog(m: PlayerModel, onClose: () -> Unit) {
    val tv = com.huefin.app.ui.isTv()
    val chapters = m.chapters
    val currentIndex = chapters.indexOfLast { it.start <= m.position }
    val listState = androidx.compose.foundation.lazy.rememberLazyListState()
    val currentFocus = remember { androidx.compose.ui.focus.FocusRequester() }
    LaunchedEffect(Unit) {
        if (currentIndex < 0) return@LaunchedEffect
        listState.scrollToItem(currentIndex)
        if (tv) { delay(80); runCatching { currentFocus.requestFocus() } }
    }
    androidx.compose.material3.AlertDialog(onClose, confirmButton = { TextButton(onClose) { Text("Close") } },
        title = { Text("Chapters") },
        text = {
            androidx.compose.foundation.lazy.LazyColumn(Modifier.heightIn(max = 460.dp), state = listState,
                verticalArrangement = Arrangement.spacedBy(4.dp)) {
                items(chapters.size) { i ->
                    val ch = chapters[i]
                    val current = i == currentIndex
                    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp))
                        .background(if (current) Color.White.copy(alpha = 0.14f) else Color.Transparent)
                        .then(if (current) Modifier.focusRequester(currentFocus) else Modifier)
                        .tvFocusRing(RoundedCornerShape(12.dp))
                        .clickable { m.seek(ch.start); onClose() }.padding(horizontal = 10.dp, vertical = 10.dp),
                        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(fmt(ch.start), color = if (current) Hue.coral else HueNight.secondaryText, fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.widthIn(min = 56.dp))
                        Column(Modifier.weight(1f)) {
                            Text(ch.name?.takeIf { it.isNotBlank() } ?: "Chapter ${i + 1}", fontWeight = FontWeight.SemiBold, maxLines = 2)
                            if (current) Text("Playing now", color = HueNight.secondaryText, style = MaterialTheme.typography.labelMedium)
                        }
                    }
                }
            }
        })
}

/** Paused, once the controls fade: what's playing, its story and its cast. */
@Composable
private fun PausedInfo(m: PlayerModel, modifier: Modifier) {
    val d = m.details ?: return
    val c = AppState.client
    Box(modifier.fillMaxSize().background(Brush.horizontalGradient(0f to Color.Black.copy(alpha = 0.88f), 0.5f to Color.Black.copy(alpha = 0.6f), 0.85f to Color.Transparent))) {
        Column(Modifier.align(Alignment.CenterStart).safeDrawingPadding().padding(start = 48.dp, end = 24.dp).widthIn(max = 620.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("PAUSED", color = Color.White.copy(alpha = 0.55f), fontWeight = FontWeight.Bold, fontSize = 12.sp, letterSpacing = 3.sp)
            if (d.type == "Episode") {
                Text(d.seriesName ?: "", color = Color.White, fontWeight = FontWeight.ExtraBold, fontSize = 30.sp, lineHeight = 34.sp)
                Text(d.episodeLabel ?: "", color = Color.White.copy(alpha = 0.9f), fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
            } else Text(d.name ?: "", color = Color.White, fontWeight = FontWeight.ExtraBold, fontSize = 30.sp, lineHeight = 34.sp)
            val meta = listOfNotNull(d.productionYear?.toString(), d.officialRating, d.runtimeText).joinToString("  ·  ")
            if (meta.isNotEmpty()) Text(meta, color = Color.White.copy(alpha = 0.6f), fontSize = 13.sp)
            d.overview?.let { Text(it, color = Color.White.copy(alpha = 0.88f), fontSize = 14.sp, lineHeight = 20.sp, maxLines = 5,
                overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis) }
            val cast = d.people.orEmpty().filter { it.type == "Actor" || it.type == "GuestStar" }.take(6)
            if (cast.isNotEmpty()) Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                cast.forEach { p ->
                    Column(Modifier.width(76.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                        Box(Modifier.size(60.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.12f))) {
                            if (p.primaryImageTag != null && p.id.isNotEmpty())
                                com.huefin.app.ui.RemoteImage(c?.imageURL(p.id, "Primary", 160, p.primaryImageTag), Modifier.fillMaxSize())
                        }
                        Text(p.name ?: "", color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, maxLines = 2,
                            textAlign = androidx.compose.ui.text.style.TextAlign.Center, lineHeight = 13.sp, modifier = Modifier.padding(top = 4.dp))
                        p.role?.let { Text(it, color = Color.White.copy(alpha = 0.55f), fontSize = 10.sp, maxLines = 2,
                            textAlign = androidx.compose.ui.text.style.TextAlign.Center, lineHeight = 12.sp) }
                    }
                }
            }
        }
    }
}

@Composable
private fun Scrubber(m: PlayerModel, scrubbing: Float?, onScrub: (Float?) -> Unit, modifier: Modifier) {
    if (m.isLive) {
        Row(modifier.padding(20.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Box(Modifier.size(8.dp).background(Hue.coral, CircleShape)); Text("LIVE", color = Color.White, fontWeight = FontWeight.Bold)
        }
        return
    }
    var thumb by remember { mutableStateOf<Bitmap?>(null) }
    LaunchedEffect(scrubbing?.let { (it / 5).toInt() }) { thumb = scrubbing?.let { m.thumbnail(it.toDouble()) } }
    val dur = m.duration.coerceAtLeast(1.0).toFloat()
    val shown = scrubbing ?: m.position.toFloat()
    Column(modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 10.dp)) {
        if (scrubbing != null) {
            BoxWithConstraints(Modifier.fillMaxWidth()) {
                val x = (maxWidth - 170.dp) * (shown / dur)
                Column(Modifier.offset(x = x).width(170.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    thumb?.let { Image(it.asImageBitmap(), null, Modifier.width(170.dp).clip(RoundedCornerShape(10.dp))) }
                    m.chapterAt(shown.toDouble())?.name?.let { Text(it, color = Color.White, fontSize = 12.sp, maxLines = 1) }
                    Text(fmt(shown.toDouble()), color = Color.White, fontWeight = FontWeight.Bold)
                }
            }
        }
        Box {
            // Chapter marks under the bar.
            BoxWithConstraints(Modifier.fillMaxWidth().padding(horizontal = 10.dp).height(48.dp)) {
                m.chapters.drop(1).forEach { ch ->
                    Box(Modifier.offset(x = maxWidth * (ch.start / dur).toFloat().coerceIn(0f, 1f), y = 30.dp).size(2.dp, 6.dp).background(Color.White.copy(alpha = 0.6f)))
                }
            }
            Slider(shown, { onScrub(it) }, valueRange = 0f..dur, onValueChangeFinished = { scrubbing?.let { m.seek(it.toDouble()) }; onScrub(null) },
                colors = SliderDefaults.colors(thumbColor = Color.White, activeTrackColor = Hue.coral,
                    inactiveTrackColor = Color.White.copy(alpha = 0.25f)))
        }
        Row(Modifier.fillMaxWidth()) {
            Text(fmt(shown.toDouble()), color = Color.White.copy(alpha = 0.85f), fontSize = 12.sp)
            Spacer(Modifier.weight(1f))
            Text("-" + fmt((m.duration - shown).coerceAtLeast(0.0)), color = Color.White.copy(alpha = 0.85f), fontSize = 12.sp)
        }
    }
}

@Composable
private fun SkipAndUpNext(m: PlayerModel, controlsShown: Boolean, modifier: Modifier) {
    val scope = rememberCoroutineScope()
    Column(modifier, horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        val next = m.nextEpisode
        if (m.upNextCountdown != null && next != null) {
            Column(Modifier.width(300.dp).background(HueNight.card.copy(alpha = 0.95f), RoundedCornerShape(18.dp)).padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text("Up next in ${m.upNextCountdown}", color = Hue.sun, fontWeight = FontWeight.ExtraBold, fontSize = 12.sp)
                Text(next.episodeLabel ?: next.displayTitle, color = Color.White, fontWeight = FontWeight.SemiBold, maxLines = 2)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    com.huefin.app.ui.PlayButton({ scope.launch { m.playNext() } }) { Icon(Icons.Filled.SkipNext, null); Text(" Play now") }
                    com.huefin.app.ui.SoftButton({ m.dismissUpNext() }) { Text("Watch credits") }
                }
            }
        } else if (m.activeSkip != null) {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                if (m.autoSkipIn != null) Text("Watch it", color = Color.White, fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.clip(RoundedCornerShape(50)).background(Color.White.copy(alpha = 0.18f)).clickable { m.cancelAutoSkip() }.padding(horizontal = 16.dp, vertical = 12.dp))
                Text((m.autoSkipIn?.let { "${m.skipLabel} in $it" } ?: m.skipLabel) + "  ›", color = Hue.ink, fontWeight = FontWeight.ExtraBold,
                    modifier = Modifier.clip(RoundedCornerShape(16.dp)).background(Hue.paper).clickable { m.skipSegment() }.padding(horizontal = 20.dp, vertical = 12.dp))
            }
        }
    }
}
