package com.huefin.desktop.player

import com.sun.jna.Library
import com.sun.jna.Memory
import com.sun.jna.Native
import com.sun.jna.NativeLibrary
import com.sun.jna.Pointer
import java.io.File
import java.util.concurrent.locks.ReentrantReadWriteLock
import kotlin.concurrent.read
import kotlin.concurrent.write

internal interface Kernel32 : Library {
    @Suppress("FunctionName") fun SetDllDirectoryW(path: com.sun.jna.WString): Boolean
}

/** The parts of libmpv's C API Huefin uses (client.h). */
@Suppress("FunctionName")
interface MpvApi : Library {
    fun mpv_create(): Pointer?
    fun mpv_initialize(ctx: Pointer): Int
    fun mpv_terminate_destroy(ctx: Pointer)
    fun mpv_set_option_string(ctx: Pointer, name: String, data: String): Int
    fun mpv_set_property_string(ctx: Pointer, name: String, data: String): Int
    fun mpv_get_property_string(ctx: Pointer, name: String): Pointer?
    fun mpv_get_property(ctx: Pointer, name: String, format: Int, data: Pointer): Int
    fun mpv_command(ctx: Pointer, args: Array<String?>): Int
    fun mpv_free(data: Pointer)
    fun mpv_wait_event(ctx: Pointer, timeout: Double): Pointer
    fun mpv_error_string(error: Int): String
    // Render API (render.h, render_gl.h): Linux draws the picture itself into the player window (see LinuxVideo.kt).
    fun mpv_render_context_create(res: com.sun.jna.ptr.PointerByReference, mpv: Pointer, params: Pointer): Int
    fun mpv_render_context_set_update_callback(ctx: Pointer, callback: com.sun.jna.Callback?, data: Pointer?)
    fun mpv_render_context_update(ctx: Pointer): Long
    fun mpv_render_context_render(ctx: Pointer, params: Pointer): Int
    fun mpv_render_context_report_swap(ctx: Pointer)
    fun mpv_render_context_free(ctx: Pointer)

    companion object {
        const val FORMAT_FLAG = 3
        const val FORMAT_INT64 = 4
        const val FORMAT_DOUBLE = 5
        const val EVENT_NONE = 0
        const val EVENT_SHUTDOWN = 1
        const val EVENT_START_FILE = 6
        const val EVENT_END_FILE = 7
        const val EVENT_FILE_LOADED = 8
        const val EVENT_VIDEO_RECONFIG = 17
        const val EVENT_PLAYBACK_RESTART = 21
        const val END_EOF = 0
        const val END_STOP = 2
        const val END_ERROR = 4

        @Volatile private var api: MpvApi? = null
        var loadError: String? = null; private set

        /** libmpv ships inside Huefin (app resources/mpv); a libmpv-2.dll on PATH (libmpv.so.2 on Linux) works too. */
        fun get(): MpvApi? {
            api?.let { return it }
            return try {
                val res = System.getProperty("compose.application.resources.dir")
                if (com.huefin.desktop.core.Platform.isLinux) {
                    // libmpv.so.2 and the libraries it needs sit together in resources/mpv (they find each other via
                    // $ORIGIN); without it, a libmpv the computer has installed is used.
                    val bundled = res?.let { File(it, "mpv/libmpv.so.2") }?.takeIf { it.exists() }?.absolutePath
                    return Native.load(bundled ?: "mpv", MpvApi::class.java, mapOf(Library.OPTION_STRING_ENCODING to "UTF-8")).also { api = it }
                }
                res?.let { File(it, "mpv") }?.takeIf { File(it, "libmpv-2.dll").exists() }?.let {
                    NativeLibrary.addSearchPath("libmpv-2", it.absolutePath)
                    // libmpv's own DLLs (FFmpeg, libass, libplacebo, ...) sit next to it; let Windows find them there.
                    runCatching { Native.load("kernel32", Kernel32::class.java).SetDllDirectoryW(com.sun.jna.WString(it.absolutePath)) }
                }
                Native.load("libmpv-2", MpvApi::class.java, mapOf(Library.OPTION_STRING_ENCODING to "UTF-8")).also { api = it }
            } catch (t: Throwable) {
                loadError = "Couldn't start the Huefin Engine (${t.message}). Reinstall Huefin to fix it."
                null
            }
        }
    }
}

/**
 * One mpv player. Every call is thread-safe; events arrive on mpv's own thread through [onEvent].
 * mpv is shut down from its event thread, so nothing ever touches it after it's gone.
 */
class Mpv private constructor(private val api: MpvApi, private val h: Pointer) {
    /** Linux: what draws the picture into the player window; stopped before mpv shuts down. */
    private var video: LinuxVideo? = null

    /** Linux: starts drawing the picture into the native window [window] (an X11 window id). Null when it worked, else why not. */
    fun startVideo(window: Long): String? = use("The player has closed.") {
        LinuxVideo.start(api, h, window).fold({ video = it; null }, { it.message ?: "Couldn't show the picture." })
    }

    private val lock = ReentrantReadWriteLock()
    @Volatile private var alive = true
    private val gone = java.util.concurrent.CountDownLatch(1)
    /** (event id, end-file reason or -1, mpv error code). Called on mpv's thread. */
    var onEvent: (Int, Int, Int) -> Unit = { _, _, _ -> }
    /** Start-file and end-file events with the playlist entry they belong to: (event id, entry id, end-file reason or -1). */
    var onEntryEvent: (Int, Long, Int) -> Unit = { _, _, _ -> }

    companion object {
        fun create(options: Map<String, String>): Mpv? {
            val api = MpvApi.get() ?: return null
            val h = api.mpv_create() ?: return null
            options.forEach { (k, v) -> api.mpv_set_option_string(h, k, v) }
            if (api.mpv_initialize(h) < 0) { api.mpv_terminate_destroy(h); return null }
            return Mpv(api, h).also { it.startEvents() }
        }
    }

    private fun startEvents() {
        Thread({
            while (true) {
                val ev = api.mpv_wait_event(h, 1.0)
                val id = ev.getInt(0)
                if (id == MpvApi.EVENT_NONE) continue
                if (id == MpvApi.EVENT_SHUTDOWN) break
                var reason = -1; var err = 0; var entry = -1L
                // mpv_event: event_id (int), error (int), reply_userdata (uint64), data (pointer at 16).
                if (id == MpvApi.EVENT_END_FILE) ev.getPointer(16)?.let { d -> reason = d.getInt(0); err = d.getInt(4); entry = d.getLong(8) }
                if (id == MpvApi.EVENT_START_FILE) ev.getPointer(16)?.let { d -> entry = d.getLong(0) }
                runCatching { onEvent(id, reason, err) }
                if (id == MpvApi.EVENT_START_FILE || id == MpvApi.EVENT_END_FILE) runCatching { onEntryEvent(id, entry, reason) }
            }
            lock.write { alive = false; api.mpv_terminate_destroy(h) }
            gone.countDown()
        }, "huefin-mpv-events").apply { isDaemon = true; start() }
    }

    private inline fun <T> use(fallback: T, block: () -> T): T = lock.read { if (alive) block() else fallback }

    fun command(vararg args: String) = use(-1) { api.mpv_command(h, arrayOf(*args, null)) }
    fun set(name: String, value: String) = use(-1) { api.mpv_set_property_string(h, name, value) }
    fun string(name: String): String? = use(null) {
        api.mpv_get_property_string(h, name)?.let { p -> p.getString(0, "UTF-8").also { api.mpv_free(p) } }
    }
    fun double(name: String): Double? = use(null) {
        val m = Memory(8)
        if (api.mpv_get_property(h, name, MpvApi.FORMAT_DOUBLE, m) >= 0) m.getDouble(0) else null
    }
    fun long(name: String): Long? = use(null) {
        val m = Memory(8)
        if (api.mpv_get_property(h, name, MpvApi.FORMAT_INT64, m) >= 0) m.getLong(0) else null
    }
    fun flag(name: String): Boolean = use(false) {
        val m = Memory(4)
        api.mpv_get_property(h, name, MpvApi.FORMAT_FLAG, m) >= 0 && m.getInt(0) != 0
    }
    fun errorText(code: Int): String = runCatching { api.mpv_error_string(code) }.getOrDefault("error $code")

    /**
     * Asks mpv to quit and waits (briefly) until it has, so its video window is gone before the window it lives
     * in closes. Its event thread does the actual shutdown.
     */
    fun destroy() {
        video?.stop(); video = null   // the picture's render context has to go before mpv itself
        if (!alive) return
        command("quit")
        gone.await(2, java.util.concurrent.TimeUnit.SECONDS)
    }
}
