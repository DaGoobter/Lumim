package com.huefin.app.playback

import android.content.Context
import android.widget.FrameLayout
import kotlin.math.roundToInt

/**
 * Holds the video surface when the phone's decoder draws straight onto it (the decoder stretches its picture over the
 * whole surface), so the surface is given the video frame's shape: the picture plays exactly as stored, fitted to the
 * screen (or covering it, with Fill).
 */
class PictureFrame(context: Context) : FrameLayout(context) {
    /** Width ÷ height of the whole video frame; 0 = the surface simply fills this view. */
    var frameAspect = 0f
        set(v) { if (field != v) { field = v; requestLayout() } }
    /** Cover the screen (cutting off a little of the film) instead of fitting all of it. */
    var fill = false
        set(v) { if (field != v) { field = v; requestLayout() } }

    private var childW = 0
    private var childH = 0

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val w = MeasureSpec.getSize(widthMeasureSpec)
        val h = MeasureSpec.getSize(heightMeasureSpec)
        setMeasuredDimension(w, h)
        if (frameAspect <= 0f || w == 0 || h == 0) {
            childW = w; childH = h
        } else {
            val screenAspect = w.toFloat() / h
            val widthLimited = if (fill) frameAspect < screenAspect else frameAspect > screenAspect
            if (widthLimited) { childW = w; childH = (w / frameAspect).roundToInt() }
            else { childH = h; childW = (h * frameAspect).roundToInt() }
        }
        for (i in 0 until childCount) getChildAt(i).measure(
            MeasureSpec.makeMeasureSpec(childW, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(childH, MeasureSpec.EXACTLY))
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val w = r - l
        val h = b - t
        val left = (w - childW) / 2
        val top = (h - childH) / 2
        for (i in 0 until childCount) getChildAt(i).layout(left, top, left + childW, top + childH)
    }
}
