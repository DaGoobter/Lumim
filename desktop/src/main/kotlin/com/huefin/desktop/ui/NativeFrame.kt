package com.huefin.desktop.ui

import com.huefin.desktop.core.Platform
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import com.sun.jna.Callback
import com.sun.jna.Library
import com.sun.jna.Memory
import com.sun.jna.Native
import com.sun.jna.Pointer

/**
 * Makes Huefin's borderless window behave like any other Windows window, without showing Windows' title bar:
 *  - drag the top of the app to an edge or corner to snap it (and Snap Assist), shake, drag off a snapped spot
 *  - Win + arrow keys snap, maximise and restore it
 *  - grab any side or corner to resize it, with Windows' own resize
 *  - Windows 11 rounded corners
 *
 * How: the window keeps the styles of a normal resizable window (so Windows offers all of the above), but tells
 * Windows its whole area is the app (no visible frame). Moving hands the drag to Windows' own move, which is what
 * snaps. Anything that goes wrong here leaves Huefin's earlier, hand-made moving and resizing in place.
 */
object NativeFrame {
    /** Windows is doing the moving, snapping and resizing (false on Linux, or if setting it up failed). */
    var active by androidx.compose.runtime.mutableStateOf(false); private set
    /** Huefin's own full screen (the whole monitor, taskbar too): no frame styles, square corners, no resize edges. */
    @Volatile private var fullScreen = false

    private var hwnd: Pointer? = null
    private var oldProc: Long = 0
    private var proc: WndProc? = null   // kept so the garbage collector doesn't take it while Windows still calls it

    @Suppress("FunctionName")
    private interface User32 : Library {
        fun GetWindowLongPtrW(hwnd: Pointer, index: Int): Long
        fun SetWindowLongPtrW(hwnd: Pointer, index: Int, value: Long): Long
        fun SetWindowLongPtrW(hwnd: Pointer, index: Int, value: WndProc): Long
        fun CallWindowProcW(prev: Long, hwnd: Pointer, msg: Int, wParam: Long, lParam: Long): Long
        fun SetWindowPos(hwnd: Pointer, after: Pointer?, x: Int, y: Int, cx: Int, cy: Int, flags: Int): Boolean
        fun PostMessageW(hwnd: Pointer, msg: Int, wParam: Long, lParam: Long): Boolean
        fun IsZoomed(hwnd: Pointer): Boolean
        fun GetDpiForWindow(hwnd: Pointer): Int
        fun GetSystemMetricsForDpi(index: Int, dpi: Int): Int
        fun GetWindowRect(hwnd: Pointer, rect: Memory): Boolean
    }

    @Suppress("FunctionName")
    private interface Dwm : Library {
        fun DwmSetWindowAttribute(hwnd: Pointer, attr: Int, value: Memory, size: Int): Int
    }

    fun interface WndProc : Callback {
        fun callback(hwnd: Pointer, msg: Int, wParam: Long, lParam: Long): Long
    }

    private val user32 by lazy { Native.load("user32", User32::class.java) }

    // Window styles and messages (winuser.h).
    private const val GWL_STYLE = -16
    private const val GWLP_WNDPROC = -4
    private const val WS_CAPTION = 0x00C00000L
    private const val WS_THICKFRAME = 0x00040000L
    private const val WS_SYSMENU = 0x00080000L
    private const val WS_MINIMIZEBOX = 0x00020000L
    private const val WS_MAXIMIZEBOX = 0x00010000L
    private const val WS_POPUP = 0x80000000L
    private const val SWP_FRAMECHANGED = 0x0020
    private const val SWP_NOMOVE = 0x0002
    private const val SWP_NOSIZE = 0x0001
    private const val SWP_NOZORDER = 0x0004
    private const val SWP_NOACTIVATE = 0x0010
    private const val WM_NCCALCSIZE = 0x0083
    private const val WM_NCHITTEST = 0x0084
    private const val WM_NCACTIVATE = 0x0086
    private const val WM_SYSCOMMAND = 0x0112
    private const val SC_DRAGMOVE = 0xF012L
    private const val HTCLIENT = 1L
    private const val SM_CXSIZEFRAME = 32
    private const val SM_CYSIZEFRAME = 33
    private const val SM_CXPADDEDBORDER = 92

    /** Sets it up once the window is on screen. Windows only; quietly does nothing anywhere else. */
    fun install(window: java.awt.Window) {
        if (!Platform.isWindows || active) return
        try {
            val h = Native.getWindowPointer(window) ?: return
            // A normal resizable window as far as Windows is concerned (snap, Win + arrows, maximise), minus the popup style.
            val style = user32.GetWindowLongPtrW(h, GWL_STYLE)
            user32.SetWindowLongPtrW(h, GWL_STYLE, (style and WS_POPUP.inv()) or WS_CAPTION or WS_THICKFRAME or WS_SYSMENU or WS_MINIMIZEBOX or WS_MAXIMIZEBOX)
            val p = WndProc { hw, msg, wp, lp -> handle(hw, msg, wp, lp) }
            proc = p
            hwnd = h
            oldProc = user32.SetWindowLongPtrW(h, GWLP_WNDPROC, p)
            if (oldProc == 0L) { proc = null; return }
            active = true
            setFullScreen(WindowFrame.full)
        } catch (t: Throwable) {
            active = false
        }
    }

    /** Hands a drag of the top of the app to Windows, so it snaps like any other window. Call while the mouse is down. */
    fun startMove(): Boolean {
        val h = hwnd ?: return false
        if (!active) return false
        return runCatching { user32.PostMessageW(h, WM_SYSCOMMAND, SC_DRAGMOVE, 0) }.getOrDefault(false)
    }

    private fun handle(h: Pointer, msg: Int, wParam: Long, lParam: Long): Long {
        try {
            when (msg) {
                // The whole window is the app: no frame or title bar drawn. Maximised (snapped to the top), Windows would
                // push the edges off the screen by the frame's width, so pull them back in.
                WM_NCCALCSIZE -> if (wParam != 0L) {
                    if (user32.IsZoomed(h)) {
                        val dpi = runCatching { user32.GetDpiForWindow(h) }.getOrDefault(96)
                        val pad = user32.GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi)
                        val fx = user32.GetSystemMetricsForDpi(SM_CXSIZEFRAME, dpi) + pad
                        val fy = user32.GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) + pad
                        val r = Pointer(lParam)
                        r.setInt(0, r.getInt(0) + fx); r.setInt(4, r.getInt(4) + fy)
                        r.setInt(8, r.getInt(8) - fx); r.setInt(12, r.getInt(12) - fy)
                    }
                    return 0
                }
                // Keeps Windows from drawing its own title bar for a moment when the window loses focus.
                WM_NCACTIVATE -> return user32.CallWindowProcW(oldProc, h, msg, wParam, -1)
                // Resize from any side or corner (windowed only), with Windows' own resizing.
                WM_NCHITTEST -> {
                    val hit = user32.CallWindowProcW(oldProc, h, msg, wParam, lParam)
                    if (hit != HTCLIENT || fullScreen || user32.IsZoomed(h)) return hit
                    val x = (lParam and 0xFFFF).toShort().toInt()
                    val y = ((lParam shr 16) and 0xFFFF).toShort().toInt()
                    val rect = Memory(16)
                    if (!user32.GetWindowRect(h, rect)) return hit
                    val left = rect.getInt(0); val top = rect.getInt(4); val right = rect.getInt(8); val bottom = rect.getInt(12)
                    val dpi = runCatching { user32.GetDpiForWindow(h) }.getOrDefault(96)
                    val edge = (6 * dpi) / 96
                    val l = x < left + edge; val r = x >= right - edge
                    val t = y < top + edge; val b = y >= bottom - edge
                    return when {
                        t && l -> 13L; t && r -> 14L; b && l -> 16L; b && r -> 17L
                        l -> 10L; r -> 11L; t -> 12L; b -> 15L
                        else -> hit
                    }
                }
            }
        } catch (_: Throwable) {
        }
        return user32.CallWindowProcW(oldProc, h, msg, wParam, lParam)
    }

    /**
     * Full screen drops the normal-window styles (so Windows treats it as full screen and hides the taskbar) and the
     * rounded corners; windowed puts them back so snapping, Win + arrows and resizing work.
     */
    fun setFullScreen(on: Boolean) {
        fullScreen = on
        val h = hwnd ?: return
        if (!active) return
        runCatching {
            val frame = WS_CAPTION or WS_THICKFRAME or WS_SYSMENU or WS_MINIMIZEBOX or WS_MAXIMIZEBOX
            val style = user32.GetWindowLongPtrW(h, GWL_STYLE)
            val wanted = if (on) (style and frame.inv()) or WS_POPUP else (style and WS_POPUP.inv()) or frame
            if (wanted != style) user32.SetWindowLongPtrW(h, GWL_STYLE, wanted)
            user32.SetWindowPos(h, null, 0, 0, 0, 0, SWP_FRAMECHANGED or SWP_NOMOVE or SWP_NOSIZE or SWP_NOZORDER or SWP_NOACTIVATE)
            corners(h, if (on) 1 else 2)   // DWMWCP_DONOTROUND / DWMWCP_ROUND
        }
    }

    /** Windows 11's rounded corners (ignored on Windows 10). */
    private fun corners(h: Pointer, preference: Int) {
        runCatching {
            val dwm = Native.load("dwmapi", Dwm::class.java)
            val v = Memory(4); v.setInt(0, preference)
            dwm.DwmSetWindowAttribute(h, 33, v, 4)   // DWMWA_WINDOW_CORNER_PREFERENCE
        }
    }

    /** Snapped to the top of the screen (maximised) by Windows. */
    fun isMaximised(): Boolean = (Nav.awtWindow as? java.awt.Frame)?.let { (it.extendedState and java.awt.Frame.MAXIMIZED_BOTH) == java.awt.Frame.MAXIMIZED_BOTH } ?: false
}
