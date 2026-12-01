package com.huefin.app.playback

import android.content.Context
import android.graphics.Bitmap
import android.graphics.RectF
import android.os.Build
import android.os.Handler
import android.view.PixelCopy
import android.view.SurfaceView
import android.widget.FrameLayout
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Holds the video surface when the phone's decoder draws straight onto it (the decoder stretches its picture over the
 * whole surface). The surface is given the video frame's shape and, when the film's black bars are part of the
 * picture itself (4K Blu-ray discs store 2.39:1 films in a 16:9 frame), it is made bigger than the screen so the bars
 * fall off the edges and the film itself fills the screen.
 */
class PictureFrame(context: Context) : FrameLayout(context) {
    /** Width ÷ height of the whole video frame; 0 = the surface simply fills this view. */
    var frameAspect = 0f
        set(v) { if (field != v) { field = v; requestLayout() } }
    /** The part of the frame that is film (fractions of the frame); the rest is baked-in black bars. */
    var crop = RectF(0f, 0f, 1f, 1f)
        set(v) { if (field != v) { field = RectF(v); requestLayout() } }
    /** Cover the screen (cutting off a little of the film) instead of fitting all of it. */
    var fill = false
        set(v) { if (field != v) { field = v; requestLayout() } }

    private var childW = 0
    private var childH = 0
    private var contentW = 0
    private var contentH = 0

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val w = MeasureSpec.getSize(widthMeasureSpec)
        val h = MeasureSpec.getSize(heightMeasureSpec)
        setMeasuredDimension(w, h)
        if (frameAspect <= 0f || w == 0 || h == 0) {
            childW = w; childH = h; contentW = w; contentH = h
        } else {
            val cw = crop.width().coerceIn(0.1f, 1f)
            val ch = crop.height().coerceIn(0.1f, 1f)
            val contentAspect = frameAspect * cw / ch
            val screenAspect = w.toFloat() / h
            val widthLimited = if (fill) contentAspect < screenAspect else contentAspect > screenAspect
            if (widthLimited) { contentW = w; contentH = (w / contentAspect).roundToInt() }
            else { contentH = h; contentW = (h * contentAspect).roundToInt() }
            childW = (contentW / cw).roundToInt()
            childH = (contentH / ch).roundToInt()
        }
        for (i in 0 until childCount) getChildAt(i).measure(
            MeasureSpec.makeMeasureSpec(childW, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(childH, MeasureSpec.EXACTLY))
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val w = r - l
        val h = b - t
        val left = if (frameAspect <= 0f) 0 else ((w - contentW) / 2f - crop.left * childW).roundToInt()
        val top = if (frameAspect <= 0f) 0 else ((h - contentH) / 2f - crop.top * childH).roundToInt()
        for (i in 0 until childCount) getChildAt(i).layout(left, top, left + childW, top + childH)
    }

    companion object {
        /**
         * Finds the film inside [area] of a snapshot of [view] (the area is in view pixels, where the video frame is
         * drawn) and returns it as fractions of that area, or null if nothing could be read (all black, or the
         * phone can't take the snapshot).
         */
        fun findPicture(view: SurfaceView, area: RectF, main: Handler, done: (RectF?) -> Unit) {
            if (Build.VERSION.SDK_INT < 24 || view.width <= 0 || view.height <= 0 || !view.holder.surface.isValid) { done(null); return }
            // A small copy is plenty to find bars, and quick.
            val scale = 4
            val bmp = runCatching { Bitmap.createBitmap(max(1, view.width / scale), max(1, view.height / scale), Bitmap.Config.ARGB_8888) }
                .getOrNull() ?: run { done(null); return }
            runCatching {
                PixelCopy.request(view, bmp, { result ->
                    val found = if (result == PixelCopy.SUCCESS) analyse(bmp, RectF(area.left / scale, area.top / scale, area.right / scale, area.bottom / scale)) else null
                    bmp.recycle()
                    done(found)
                }, main)
            }.onFailure { bmp.recycle(); done(null) }
        }

        private fun analyse(bmp: Bitmap, area: RectF): RectF? {
            val x0 = area.left.toInt().coerceIn(0, bmp.width - 1); val x1 = area.right.toInt().coerceIn(x0 + 1, bmp.width)
            val y0 = area.top.toInt().coerceIn(0, bmp.height - 1); val y1 = area.bottom.toInt().coerceIn(y0 + 1, bmp.height)
            val aw = x1 - x0; val ah = y1 - y0
            if (aw < 16 || ah < 16) return null
            val px = IntArray(aw * ah)
            bmp.getPixels(px, 0, aw, x0, y0, aw, ah)
            // A pixel is picture when any channel is clearly above black (bars are encoded at 0–16, i.e. black).
            fun lit(c: Int) = max((c shr 16) and 0xFF, max((c shr 8) and 0xFF, c and 0xFF)) > 28
            val rowLit = IntArray(ah); val colLit = IntArray(aw)
            for (y in 0 until ah) for (x in 0 until aw) if (lit(px[y * aw + x])) { rowLit[y]++; colLit[x]++ }
            val rowMin = max(2, aw / 50); val colMin = max(2, ah / 50)
            val top = rowLit.indexOfFirst { it >= rowMin }; val bottom = rowLit.indexOfLast { it >= rowMin }
            val left = colLit.indexOfFirst { it >= colMin }; val right = colLit.indexOfLast { it >= colMin }
            if (top < 0 || left < 0) return null
            return RectF(left.toFloat() / aw, top.toFloat() / ah, (right + 1f) / aw, (bottom + 1f) / ah)
        }

        /**
         * Turns snapshots of the film into the crop to use: the union of all of them (a dark scene only makes the
         * film look smaller), only on an axis whose bars are even on both sides and big enough to matter.
         */
        fun decide(samples: List<RectF>): RectF {
            val u = RectF(samples.minOf { it.left }, samples.minOf { it.top }, samples.maxOf { it.right }, samples.maxOf { it.bottom })
            val out = RectF(0f, 0f, 1f, 1f)
            val tb = u.top; val bb = 1f - u.bottom
            if (min(tb, bb) >= 0.025f && abs(tb - bb) <= 0.03f && u.height() >= 0.4f) { out.top = u.top; out.bottom = u.bottom }
            val lb = u.left; val rb = 1f - u.right
            if (min(lb, rb) >= 0.025f && abs(lb - rb) <= 0.03f && u.width() >= 0.4f) { out.left = u.left; out.right = u.right }
            return out
        }

        /** Two snapshots in a row that agree closely mean the bars have been found. */
        fun agree(a: RectF, b: RectF) = abs(a.top - b.top) < 0.015f && abs(a.bottom - b.bottom) < 0.015f &&
            abs(a.left - b.left) < 0.015f && abs(a.right - b.right) < 0.015f
    }
}

/**
 * Finds black bars that are part of the picture (see PictureFrame) from snapshots, then hands the film's area
 * (fractions of the frame) to [apply]. Shared by both players.
 *
 * Dark scenes hide where the film ends, so it keeps looking: a snapshot every few seconds until three agree, then
 * now and then for the first several minutes, only ever widening what's shown (a bright scene reveals more film; it
 * never cuts more). Snapshots that show nothing (all black) are skipped.
 */
class BarCropper(private val main: Handler, private val apply: (RectF) -> Unit) {
    private val samples = mutableListOf<RectF>()
    private var run = 0
    private var tries = 0
    var found: RectF? = null; private set
    /** Which file this is (item and version): a result is remembered per file, so the next time (and on resume)
     *  the picture fills the screen straight away. */
    var key: String? = null
    private var fromMemory = false

    fun reset() { run++; samples.clear(); found = null; tries = 0; fromMemory = false }

    private fun remembered(): RectF? = key?.let { com.huefin.app.core.Prefs.string("bars.$it") }?.let { s ->
        s.split(",").mapNotNull { it.toFloatOrNull() }.takeIf { it.size == 4 }?.let { RectF(it[0], it[1], it[2], it[3]) }
    }
    private fun remember(c: RectF) {
        key?.let { com.huefin.app.core.Prefs.set("bars.$it", String.format(java.util.Locale.US, "%.4f,%.4f,%.4f,%.4f", c.left, c.top, c.right, c.bottom)) }
    }

    /** [surface] and [area] (where the whole frame sits on the surface) are asked for at each snapshot. */
    fun start(surface: () -> SurfaceView?, area: () -> RectF?, skip: () -> Boolean = { false }, canWiden: Boolean = true) {
        val r = run
        remembered()?.let { c ->
            found = c; fromMemory = true
            if (c != RectF(0f, 0f, 1f, 1f)) apply(c) else return   // known to have no bars: nothing to do
        }
        fun next(delay: Long) {
            main.postDelayed({
                if (r != run) return@postDelayed
                tries++
                if (!skip() && (found == null || canWiden)) snap(r, surface, area)
                // Every 1.5 s until decided, then every 20 s; stop after about 8 minutes.
                if (tries < 160 && (found == null || canWiden)) next(if (found == null) 1500L else 20000L)
            }, delay)
        }
        next(800L)
    }

    private fun snap(r: Int, surface: () -> SurfaceView?, area: () -> RectF?) {
        val sv = surface() ?: return
        val a = area() ?: return
        PictureFrame.findPicture(sv, a, main) { pic ->
            if (pic == null || r != run) return@findPicture
            samples += pic
            val n = samples.size
            val f = found
            if (f == null) {
                if (n >= 3 && PictureFrame.agree(samples[n - 1], samples[n - 2])) {
                    val c = PictureFrame.decide(samples)
                    found = c
                    remember(c)
                    if (c != RectF(0f, 0f, 1f, 1f)) apply(c)
                }
            } else if (f != RectF(0f, 0f, 1f, 1f)) {
                // Already cutting: only widen, if a brighter scene shows film outside the cut.
                val c = PictureFrame.decide(samples)
                if (c.left < f.left - 0.005f || c.top < f.top - 0.005f || c.right > f.right + 0.005f || c.bottom > f.bottom + 0.005f) {
                    val wider = RectF(minOf(c.left, f.left), minOf(c.top, f.top), maxOf(c.right, f.right), maxOf(c.bottom, f.bottom))
                    found = wider
                    remember(wider)
                    apply(wider)
                }
            }
        }
    }

    val label: String get() = found?.let { c ->
        (if (c.width() >= 1f && c.height() >= 1f) "none" else "%.0f%%".format(java.util.Locale.US, (1 - c.width() * c.height()) * 100)) +
            if (fromMemory) " (remembered)" else ""
    } ?: "looking (${samples.size} snapshots)"
}
