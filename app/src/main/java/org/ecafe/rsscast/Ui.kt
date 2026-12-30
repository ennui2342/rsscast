package org.ecafe.rsscast

import android.app.Activity
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.content.res.ColorStateList
import android.view.View
import android.widget.ImageButton
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import java.io.File

fun Context.dp(v: Int) = (v * resources.displayMetrics.density).toInt()

/** The few shapes every screen is made of. */
fun Context.label(size: Float, colour: Int = R.color.text, bold: Boolean = false) = TextView(this).apply {
    textSize = size; setTextColor(getColor(colour)); if (bold) typeface = Typeface.create(Typeface.DEFAULT, 600, false)
}

fun Context.rounded(colour: Int, radius: Int = 16, tap: Boolean = false): android.graphics.drawable.Drawable {
    val shape = GradientDrawable().apply { setColor(getColor(colour)); cornerRadius = dp(radius).toFloat() }
    return if (tap) RippleDrawable(ColorStateList.valueOf(getColor(R.color.accent) and 0x33FFFFFF), shape, shape) else shape
}

/** A button of words: filled for the main thing to do, plain for the rest. */
fun Context.button(words: String, main: Boolean = false, tap: () -> Unit) = label(15f, if (main) R.color.on_accent else R.color.accent, bold = true).apply {
    text = words; gravity = android.view.Gravity.CENTER; minHeight = dp(48); setPadding(dp(16), dp(8), dp(16), dp(8))
    background = rounded(if (main) R.color.accent else R.color.background, 24, tap = true); isClickable = true; isFocusable = true
    accessibilityDelegate = object : View.AccessibilityDelegate() {
        override fun onInitializeAccessibilityNodeInfo(v: View, i: android.view.accessibility.AccessibilityNodeInfo) { super.onInitializeAccessibilityNodeInfo(v, i); i.className = "android.widget.Button" }
    }
    setOnClickListener { tap() }
}

fun Context.iconButton(icon: Int, name: String, main: Boolean = false, tap: () -> Unit) = ImageButton(this).apply {
    setImageResource(icon); contentDescription = name; scaleType = ImageView.ScaleType.FIT_CENTER
    imageTintList = ColorStateList.valueOf(getColor(if (main) R.color.on_accent else R.color.text))
    background = rounded(if (main) R.color.accent else R.color.background, 36, tap = true)
    dp(if (main) 18 else 14).let { setPadding(it, it, it, it) }
    setOnClickListener { tap() }
}

fun Activity.column(build: LinearLayout.() -> Unit) = LinearLayout(this).apply {
    orientation = LinearLayout.VERTICAL; setBackgroundColor(getColor(R.color.background)); fitsSystemWindows = true; build()
}

object Pictures {
    /** Null if the file isn't a picture. [longest] is roughly the longest side wanted. */
    fun load(f: File, longest: Int): Bitmap? {
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(f.path, o)
        if (o.outWidth <= 0 || o.outHeight <= 0) return null
        o.inJustDecodeBounds = false
        o.inSampleSize = Integer.highestOneBit((maxOf(o.outWidth, o.outHeight) / longest).coerceAtLeast(1))
        return BitmapFactory.decodeFile(f.path, o)
    }
}
