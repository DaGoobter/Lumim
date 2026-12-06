package com.huefin.desktop.player

import com.sun.jna.Callback
import com.sun.jna.Library
import com.sun.jna.Memory
import com.sun.jna.Native
import com.sun.jna.NativeLong
import com.sun.jna.Pointer
import com.sun.jna.ptr.PointerByReference
import java.util.concurrent.CompletableFuture
import java.util.concurrent.Semaphore
import java.util.concurrent.TimeUnit

/*
 * Linux: the picture is drawn by Huefin itself, not by mpv's own window code.
 *
 * mpv's X11 window code is GPL-only, so the LGPL Huefin Engine can't put its picture into a window id ("wid") the way
 * Windows does. Instead Huefin makes an OpenGL (EGL) surface on the player window and has mpv draw each frame into it
 * through libmpv's render API. VA-API hardware decoding is handed the GPU's render node so frames stay on the GPU.
 * libX11 and libEGL come from the computer itself (they belong with its graphics driver).
 */

@Suppress("FunctionName")
internal interface X11Lib : Library {
    fun XOpenDisplay(name: String?): Pointer?
    fun XCloseDisplay(display: Pointer): Int
}

@Suppress("FunctionName")
internal interface EglLib : Library {
    fun eglGetPlatformDisplay(platform: Int, native: Pointer?, attribs: Pointer?): Pointer?
    fun eglGetDisplay(native: Pointer?): Pointer?
    fun eglInitialize(dpy: Pointer, major: IntArray?, minor: IntArray?): Int
    fun eglBindAPI(api: Int): Int
    fun eglChooseConfig(dpy: Pointer, attribs: IntArray, configs: Pointer?, size: Int, num: IntArray): Int
    fun eglCreateWindowSurface(dpy: Pointer, config: Pointer, window: NativeLong, attribs: IntArray?): Pointer?
    fun eglCreateContext(dpy: Pointer, config: Pointer, share: Pointer?, attribs: IntArray?): Pointer?
    fun eglMakeCurrent(dpy: Pointer, draw: Pointer?, read: Pointer?, ctx: Pointer?): Int
    fun eglSwapBuffers(dpy: Pointer, surface: Pointer): Int
    fun eglSwapInterval(dpy: Pointer, interval: Int): Int
    fun eglQuerySurface(dpy: Pointer, surface: Pointer, attribute: Int, value: IntArray): Int
    fun eglDestroySurface(dpy: Pointer, surface: Pointer): Int
    fun eglDestroyContext(dpy: Pointer, ctx: Pointer): Int
    fun eglTerminate(dpy: Pointer): Int
    fun eglGetProcAddress(name: String): Pointer?
    fun eglGetError(): Int
}

@Suppress("FunctionName")
internal interface LibC : Library {
    fun open(path: String, flags: Int): Int
    fun close(fd: Int): Int
}

/** mpv asks for OpenGL functions by name. */
internal fun interface GetProcAddress : Callback { fun invoke(ctx: Pointer?, name: String): Pointer? }
/** mpv says a new frame (or a redraw) is ready; called on one of mpv's threads. */
internal fun interface RenderUpdate : Callback { fun invoke(data: Pointer?) }

internal class LinuxVideo private constructor(private val api: MpvApi, private val mpv: Pointer, private val window: Long) {
    private val wake = Semaphore(0)
    @Volatile private var running = true
    private lateinit var thread: Thread
    // Kept here so the JVM never collects them while mpv still holds the function pointers.
    private var procCb: GetProcAddress? = null
    private val updateCb = RenderUpdate { wake.release() }

    companion object {
        private const val EGL_NONE = 0x3038
        private const val EGL_SURFACE_TYPE = 0x3033
        private const val EGL_WINDOW_BIT = 0x0004
        private const val EGL_RENDERABLE_TYPE = 0x3040
        private const val EGL_OPENGL_BIT = 0x0008
        private const val EGL_RED_SIZE = 0x3024
        private const val EGL_GREEN_SIZE = 0x3023
        private const val EGL_BLUE_SIZE = 0x3022
        private const val EGL_OPENGL_API = 0x30A2
        private const val EGL_WIDTH = 0x3057
        private const val EGL_HEIGHT = 0x3056
        private const val EGL_PLATFORM_X11_KHR = 0x31D5

        private const val PARAM_INVALID = 0
        private const val PARAM_API_TYPE = 1
        private const val PARAM_OPENGL_INIT_PARAMS = 2
        private const val PARAM_OPENGL_FBO = 3
        private const val PARAM_FLIP_Y = 4
        private const val PARAM_DRM_DISPLAY_V2 = 16
        private const val UPDATE_FRAME = 1L

        private val x11 by lazy { Native.load("X11", X11Lib::class.java) }
        private val egl by lazy { Native.load("EGL", EglLib::class.java) }
        private val libc by lazy { Native.load("c", LibC::class.java) }

        /** Starts drawing; waits until the picture surface is ready (or has failed). */
        fun start(api: MpvApi, mpv: Pointer, window: Long): Result<LinuxVideo> = runCatching {
            val v = LinuxVideo(api, mpv, window)
            val ready = CompletableFuture<Unit>()
            v.thread = Thread({ v.run(ready) }, "huefin-video").apply { isDaemon = true; start() }
            try { ready.get(10, TimeUnit.SECONDS) } catch (e: java.util.concurrent.ExecutionException) { throw e.cause ?: e }
            v
        }
    }

    /** Stops drawing and frees mpv's render context (must happen before mpv shuts down). */
    fun stop() {
        running = false
        wake.release()
        if (Thread.currentThread() !== thread) thread.join(3000)
    }

    /** A list of mpv_render_param {int type; void *data} (16 bytes each), ending with PARAM_INVALID. */
    private fun params(vararg p: Pair<Int, Pointer?>): Memory {
        val m = Memory(16L * (p.size + 1)).apply { clear() }
        p.forEachIndexed { i, (type, data) -> m.setInt(16L * i, type); m.setPointer(16L * i + 8, data) }
        m.setInt(16L * p.size, PARAM_INVALID)
        return m
    }

    private fun run(ready: CompletableFuture<Unit>) {
        var xdpy: Pointer? = null; var dpy: Pointer? = null; var surface: Pointer? = null; var ctx: Pointer? = null
        var render: Pointer? = null; var renderFd = -1
        try {
            xdpy = x11.XOpenDisplay(null) ?: error("Couldn't reach the X display (Huefin needs X11 or XWayland).")
            dpy = runCatching { egl.eglGetPlatformDisplay(EGL_PLATFORM_X11_KHR, xdpy, null) }.getOrNull() ?: egl.eglGetDisplay(xdpy)
                ?: error("No EGL display.")
            if (egl.eglInitialize(dpy, null, null) == 0) error("EGL didn't start (0x${egl.eglGetError().toString(16)}).")
            egl.eglBindAPI(EGL_OPENGL_API)
            val want = intArrayOf(EGL_SURFACE_TYPE, EGL_WINDOW_BIT, EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT,
                EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_NONE)
            val configs = Memory(8L * 64); val n = IntArray(1)
            if (egl.eglChooseConfig(dpy, want, configs, 64, n) == 0 || n[0] == 0) error("No OpenGL picture format available.")
            // The window was made by Java, so take the first format that fits its visual.
            var config: Pointer? = null
            for (i in 0 until n[0]) {
                val c = configs.getPointer(8L * i)
                surface = egl.eglCreateWindowSurface(dpy, c, NativeLong(window), null)
                if (surface != null) { config = c; break }
            }
            if (surface == null || config == null) error("Couldn't draw into the player window (0x${egl.eglGetError().toString(16)}).")
            ctx = egl.eglCreateContext(dpy, config, null, null) ?: error("No OpenGL context (0x${egl.eglGetError().toString(16)}).")
            if (egl.eglMakeCurrent(dpy, surface, surface, ctx) == 0) error("OpenGL context didn't start.")
            egl.eglSwapInterval(dpy, 1)

            val gl = runCatching { com.sun.jna.NativeLibrary.getInstance("GL") }.getOrNull()
            val proc = GetProcAddress { _, name -> egl.eglGetProcAddress(name) ?: gl?.let { runCatching { it.getFunction(name) }.getOrNull() } }
            procCb = proc
            val init = Memory(16).apply { clear(); setPointer(0, com.sun.jna.CallbackReference.getFunctionPointer(proc)) }
            val apiType = Memory(7).apply { setString(0, "opengl", "UTF-8") }
            // VA-API decodes straight into GPU memory when it's given the GPU's render node.
            renderFd = runCatching { libc.open("/dev/dri/renderD128", 2 or 0x80000) }.getOrDefault(-1)
            val drm = Memory(32).apply { clear(); setInt(0, -1); setInt(24, renderFd) }   // {fd, crtc_id, connector_id, atomic_request_ptr, render_fd}
            val create = if (renderFd >= 0) params(PARAM_API_TYPE to apiType, PARAM_OPENGL_INIT_PARAMS to init, PARAM_DRM_DISPLAY_V2 to drm)
                else params(PARAM_API_TYPE to apiType, PARAM_OPENGL_INIT_PARAMS to init)
            val ref = PointerByReference()
            val rc = api.mpv_render_context_create(ref, mpv, create)
            if (rc < 0) error("The Huefin Engine couldn't draw the picture (${runCatching { api.mpv_error_string(rc) }.getOrDefault("$rc")}).")
            val r: Pointer = ref.value ?: error("The Huefin Engine couldn't draw the picture.")
            render = r
            api.mpv_render_context_set_update_callback(r, updateCb, null)
            ready.complete(Unit)

            val fbo = Memory(16).apply { clear() }
            val flip = Memory(4).apply { setInt(0, 1) }
            val frame = params(PARAM_OPENGL_FBO to fbo, PARAM_FLIP_Y to flip)
            val w = IntArray(1); val h = IntArray(1)
            var lastW = 0; var lastH = 0
            while (running) {
                wake.tryAcquire(100, TimeUnit.MILLISECONDS)
                wake.drainPermits()
                if (!running) break
                val flags = api.mpv_render_context_update(r)
                egl.eglQuerySurface(dpy, surface, EGL_WIDTH, w); egl.eglQuerySurface(dpy, surface, EGL_HEIGHT, h)
                val resized = w[0] != lastW || h[0] != lastH
                if ((flags and UPDATE_FRAME) == 0L && !resized) continue
                lastW = w[0]; lastH = h[0]
                if (w[0] <= 0 || h[0] <= 0) continue
                fbo.setInt(0, 0); fbo.setInt(4, w[0]); fbo.setInt(8, h[0]); fbo.setInt(12, 0)
                api.mpv_render_context_render(r, frame)
                egl.eglSwapBuffers(dpy, surface)
                api.mpv_render_context_report_swap(r)
            }
        } catch (t: Throwable) {
            ready.completeExceptionally(t)
        } finally {
            render?.let { runCatching { api.mpv_render_context_set_update_callback(it, null, null); api.mpv_render_context_free(it) } }
            if (dpy != null) {
                runCatching { egl.eglMakeCurrent(dpy, null, null, null) }
                ctx?.let { runCatching { egl.eglDestroyContext(dpy, it) } }
                surface?.let { runCatching { egl.eglDestroySurface(dpy, it) } }
                runCatching { egl.eglTerminate(dpy) }
            }
            xdpy?.let { runCatching { x11.XCloseDisplay(it) } }
            if (renderFd >= 0) runCatching { libc.close(renderFd) }
        }
    }
}
