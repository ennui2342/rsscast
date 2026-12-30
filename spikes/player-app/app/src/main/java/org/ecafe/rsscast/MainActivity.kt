package org.ecafe.rsscast

import android.app.Activity
import android.app.Dialog
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.LinearSmoothScroller
import androidx.recyclerview.widget.PagerSnapHelper
import androidx.recyclerview.widget.RecyclerView
import com.google.common.util.concurrent.ListenableFuture

/** One screen, also shown over the lock screen: the current image, the text, and the controls. */
class MainActivity : Activity() {
    private val post by lazy { Post.load(this) }
    private val main = Handler(Looper.getMainLooper())
    private var future: ListenableFuture<MediaController>? = null
    private val player: MediaController? get() = future?.takeIf { it.isDone && !it.isCancelled }?.let { runCatching { it.get() }.getOrNull() }

    private lateinit var pictures: Pager
    private lateinit var count: TextView
    private lateinit var pane: FrameLayout
    private lateinit var section: TextView
    private lateinit var time: TextView
    private lateinit var bar: ProgressBar
    private lateinit var play: Button
    private lateinit var list: RecyclerView
    private var current = -1
    private var image = 0
    private var browsedAt = 0L
    private var touchedAt = 0L

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        window.statusBarColor = BG; window.navigationBarColor = BG
        fun text(size: Float, colour: Int) = TextView(this).apply { textSize = size; setTextColor(colour) }
        val root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setBackgroundColor(BG); fitsSystemWindows = true }
        root.addView(text(13f, DIM).apply { text = "${post.source}  ·  ${post.title}"; maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END; setPadding(dp(16), dp(8), dp(16), 0) })
        section = text(19f, Color.WHITE).apply { typeface = Typeface.DEFAULT_BOLD; setPadding(dp(16), dp(2), dp(16), dp(8)); setOnClickListener { chooseSection() } }
        root.addView(section)
        count = text(12f, Color.WHITE).apply { setBackgroundColor(0x99000000.toInt()); setPadding(dp(8), dp(3), dp(8), dp(3)); contentDescription = "Image number" }
        pictures = Pager(this, zoom = false, onTap = ::fullScreen, onBrowse = { browsedAt = System.currentTimeMillis() }, onShown = ::label)
        pane = FrameLayout(this).apply {
            visibility = View.GONE; setBackgroundColor(Color.BLACK)
            addView(pictures, FrameLayout.LayoutParams(-1, -1)); addView(count, FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM or Gravity.END))
        }
        root.addView(pane, LinearLayout.LayoutParams(-1, 0, 5f))
        list = RecyclerView(this).apply {
            layoutManager = LinearLayoutManager(this@MainActivity); adapter = Lines(); itemAnimator = null
            addOnScrollListener(object : RecyclerView.OnScrollListener() {
                override fun onScrollStateChanged(v: RecyclerView, s: Int) { if (s == RecyclerView.SCROLL_STATE_DRAGGING) touchedAt = System.currentTimeMillis() }
            })
        }
        root.addView(list, LinearLayout.LayoutParams(-1, 0, 5f))
        bar = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply { max = (post.durationMs / 1000).toInt() }
        root.addView(bar, LinearLayout.LayoutParams(-1, dp(6)))
        time = text(13f, DIM).apply { gravity = Gravity.CENTER; setPadding(0, dp(4), 0, 0) }
        root.addView(time)
        val row = LinearLayout(this).apply { setPadding(dp(6), 0, dp(6), 0) }
        fun button(label: String, name: String, weight: Float = 1f, tap: (MediaController) -> Unit) = Button(this).apply {
            text = label; contentDescription = name; textSize = 17f; isAllCaps = false; minWidth = 0; minimumWidth = 0
            setOnClickListener { player?.let(tap); refresh() }
            row.addView(this, LinearLayout.LayoutParams(0, dp(64), weight))
        }
        button("⏮", "Previous section") { it.seekToPrevious() }
        button("−15", "Back 15 seconds") { it.seekBack() }
        play = button("▶", "Play or pause", 1.5f) { if (it.isPlaying) it.pause() else { if (it.playbackState == Player.STATE_ENDED) it.seekTo(0); it.play() } }
        button("+30", "Forward 30 seconds") { it.seekForward() }
        button("⏭", "Next section") { it.seekToNext() }
        root.addView(row)
        val small = LinearLayout(this).apply { gravity = Gravity.CENTER; setPadding(0, 0, 0, dp(6)) }
        fun option(label: () -> String, tap: () -> Unit) = Button(this, null, android.R.attr.borderlessButtonStyle).apply {
            text = label(); textSize = 13f; isAllCaps = false; setTextColor(DIM); setOnClickListener { tap(); text = label() }; small.addView(this)
        }
        option({ "Speed ${Store.speed(this)}×" }) {
            val s = listOf(1f, 1.25f, 1.5f, 1.75f, 2f); val n = s[(s.indexOf(Store.speed(this)) + 1) % s.size]
            Store.speed(this, n); player?.setPlaybackSpeed(n)
        }
        option({ "Chime ${if (Store.chime(this)) "on" else "off"}" }) { Store.chime(this, !Store.chime(this)) }
        option({ "Send log" }) {
            startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, Store.readLog(this)), "Send walk log"))
        }
        root.addView(small)
        setContentView(root)
    }

    override fun onStart() {
        super.onStart()
        future = MediaController.Builder(this, SessionToken(this, ComponentName(this, PlaybackService::class.java))).buildAsync()
        main.post(tick)
    }

    override fun onStop() {
        main.removeCallbacks(tick); future?.let { MediaController.releaseFuture(it) }; future = null
        super.onStop()
    }

    private val tick = object : Runnable { override fun run() { refresh(); main.postDelayed(this, 250) } }

    private fun refresh() {
        val p = player ?: return
        val pos = p.currentPosition
        play.text = if (p.isPlaying) "⏸" else "▶"
        section.text = "${post.sectionAt(pos).text}  ▾"
        bar.progress = (pos / 1000).toInt()
        val left = ((post.durationMs - pos) / Store.speed(this)).toLong()
        time.text = "${clock(pos)} of ${clock(post.durationMs)}  ·  ${clock(left)} left at ${Store.speed(this)}×"
        val n = post.imageAt(pos)?.image ?: 0
        if (n != image) {
            image = n
            // A new image takes over, unless you're in the middle of swiping through earlier ones.
            if (n > 0 && System.currentTimeMillis() - browsedAt > 6000) pictures.show(index(n))
            if (n > 0) pane.visibility = View.VISIBLE
            label(pictures.shown)
        }
        val i = post.itemAt(pos)
        if (i != current) {
            val old = current; current = i
            list.adapter?.notifyItemChanged(old.coerceAtLeast(0)); list.adapter?.notifyItemChanged(i)
            // Leave the text alone for a while after a manual scroll.
            if (System.currentTimeMillis() - touchedAt > 8000) {
                if (old < 0 || kotlin.math.abs(i - old) > 8) (list.layoutManager as LinearLayoutManager).scrollToPositionWithOffset(i, dp(24))
                else list.layoutManager?.startSmoothScroll(object : LinearSmoothScroller(this) { override fun getVerticalSnapPreference() = SNAP_TO_START }.apply { targetPosition = i })
            }
        }
    }

    private fun chooseSection() {
        android.app.AlertDialog.Builder(this).setTitle("Sections")
            .setItems(post.sections.map { "${clock(it.t)}  ${it.text}" }.toTypedArray()) { _, i -> player?.seekTo(post.sections[i].t); touchedAt = 0 }.show()
    }

    private fun index(n: Int) = post.images.indexOfFirst { it.image == n }.coerceAtLeast(0)

    /** "7 of 19", and which one the audio has reached if you've swiped away from it. */
    private fun label(i: Int) {
        val now = if (image > 0) index(image) else i
        count.text = "${i + 1} of ${post.images.size}" + if (i != now) "  ·  audio is at ${now + 1}" else ""
    }

    /** Look at an image without moving the audio. */
    internal fun browse(i: Int) { browsedAt = System.currentTimeMillis(); pane.visibility = View.VISIBLE; pictures.show(i); label(i) }

    private fun fullScreen(i: Int) {
        val d = Dialog(this, android.R.style.Theme_Black_NoTitleBar_Fullscreen)
        d.setContentView(Pager(this, zoom = true, onTap = { d.dismiss() }, onBrowse = {}, onShown = ::browse).apply { show(i) }, ViewGroup.LayoutParams(-1, -1))
        d.show()
    }

    /** Swipe sideways through the post's images. */
    private inner class Pager(c: Context, zoom: Boolean, onTap: (Int) -> Unit, onBrowse: () -> Unit, onShown: (Int) -> Unit) : RecyclerView(c) {
        var shown = 0; private set
        init {
            layoutManager = LinearLayoutManager(c, HORIZONTAL, false); PagerSnapHelper().attachToRecyclerView(this)
            adapter = object : Adapter<ViewHolder>() {
                override fun getItemCount() = post.images.size
                override fun onCreateViewHolder(p: ViewGroup, type: Int) = object : ViewHolder(ZoomImageView(c, zoom).apply { layoutParams = LayoutParams(-1, -1) }) {}
                override fun onBindViewHolder(h: ViewHolder, i: Int) = (h.itemView as ZoomImageView).run { show(Post.bitmap(c, post.images[i].image)); this.onTap = { onTap(h.bindingAdapterPosition.coerceAtLeast(0)) } }
            }
            addOnScrollListener(object : OnScrollListener() {
                override fun onScrollStateChanged(v: RecyclerView, state: Int) {
                    if (state == SCROLL_STATE_DRAGGING) onBrowse()
                    if (state == SCROLL_STATE_IDLE) {
                        val i = (layoutManager as LinearLayoutManager).findFirstCompletelyVisibleItemPosition()
                        if (i >= 0 && i != shown) { shown = i; onShown(i) }
                    }
                }
            })
        }
        fun show(i: Int) { shown = i; stopScroll(); scrollToPosition(i) }
    }

    private inner class Lines : RecyclerView.Adapter<Lines.Holder>() {
        inner class Holder(val v: TextView) : RecyclerView.ViewHolder(v)
        override fun getItemCount() = post.items.size
        override fun onCreateViewHolder(p: ViewGroup, type: Int) = Holder(TextView(this@MainActivity).apply { layoutParams = RecyclerView.LayoutParams(-1, -2) })
        override fun onBindViewHolder(h: Holder, i: Int) {
            val it = post.items[i]; val now = i == current
            h.v.apply {
                text = if (it.kind == "image") "▣  Image ${it.image}" else it.text
                textSize = if (it.kind == "section") 19f else 16f
                typeface = if (it.kind == "section") Typeface.DEFAULT_BOLD else Typeface.DEFAULT
                setTextColor(if (now) Color.WHITE else if (it.kind == "image") ACCENT else DIM)
                setBackgroundColor(if (now) 0xFF26323A.toInt() else Color.TRANSPARENT)
                setPadding(dp(if (it.kind == "quote") 34 else 16), dp(8), dp(16), dp(8))
                setOnClickListener { _ -> if (it.kind == "image") browse(index(it.image)) else { touchedAt = 0; player?.seekTo(it.t); refresh() } }
            }
        }
    }

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    companion object { private const val BG = 0xFF12171A.toInt(); private const val DIM = 0xFFA9B4BA.toInt(); private const val ACCENT = 0xFF7CC4E8.toInt() }
}
