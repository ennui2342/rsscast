package org.ecafe.rsscast

import android.content.Context
import android.graphics.Matrix
import android.view.GestureDetector
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.widget.ImageView

/** Single tap calls [onTap]. With [zoom]: pinch or double-tap to zoom, drag to move. Sideways swipes belong to the pager until zoomed in. */
class ZoomImageView(c: Context, private val zoom: Boolean) : ImageView(c) {
    var onTap: () -> Unit = {}
    private val m = Matrix()
    private var fit = 1f
    private var scale = 1f

    private val pinch = ScaleGestureDetector(c, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
        override fun onScale(d: ScaleGestureDetector): Boolean { zoomBy(d.scaleFactor, d.focusX, d.focusY); return true }
    })
    private val taps = GestureDetector(c, object : GestureDetector.SimpleOnGestureListener() {
        override fun onDown(e: MotionEvent) = true
        override fun onSingleTapConfirmed(e: MotionEvent): Boolean { onTap(); return true }
        override fun onDoubleTap(e: MotionEvent): Boolean { if (!zoom) return false; if (scale > 1.05f) reset() else zoomBy(2.5f, e.x, e.y); return true }
        override fun onScroll(a: MotionEvent?, b: MotionEvent, dx: Float, dy: Float): Boolean {
            if (scale > 1f && !pinch.isInProgress) { m.postTranslate(-dx, -dy); clamp() }
            return true
        }
    })

    init { scaleType = ScaleType.MATRIX }

    fun show(b: android.graphics.Bitmap?) { setImageBitmap(b); reset() }
    override fun onSizeChanged(w: Int, h: Int, ow: Int, oh: Int) { super.onSizeChanged(w, h, ow, oh); reset() }
    override fun onTouchEvent(e: MotionEvent): Boolean {
        if (zoom) { pinch.onTouchEvent(e); if (scale > 1f || e.pointerCount > 1) parent?.requestDisallowInterceptTouchEvent(true) }
        taps.onTouchEvent(e); return true
    }

    private fun reset() {
        val d = drawable ?: return
        if (width == 0 || height == 0) return
        fit = minOf(width / d.intrinsicWidth.toFloat(), height / d.intrinsicHeight.toFloat())
        scale = 1f; m.setScale(fit, fit); clamp()
    }

    private fun zoomBy(f: Float, x: Float, y: Float) {
        val s = (scale * f).coerceIn(1f, 8f)
        m.postScale(s / scale, s / scale, x, y); scale = s; clamp()
    }

    /** Keep the picture on screen, centred when it is smaller than the view. */
    private fun clamp() {
        val d = drawable ?: return
        val v = FloatArray(9).also { m.getValues(it) }
        fun fix(pos: Float, size: Float, room: Int) = if (size <= room) (room - size) / 2 else pos.coerceIn(room - size, 0f)
        val w = d.intrinsicWidth * fit * scale; val h = d.intrinsicHeight * fit * scale
        v[Matrix.MTRANS_X] = fix(v[Matrix.MTRANS_X], w, width); v[Matrix.MTRANS_Y] = fix(v[Matrix.MTRANS_Y], h, height)
        m.setValues(v); imageMatrix = m
    }
}
