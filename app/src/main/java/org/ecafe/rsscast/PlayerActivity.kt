package org.ecafe.rsscast

import android.app.Activity
import android.app.AlertDialog
import android.app.Dialog
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.LinearLayout
import android.widget.SeekBar
import android.widget.TextView
import androidx.media3.common.MediaItem
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.LinearSmoothScroller
import androidx.recyclerview.widget.PagerSnapHelper
import androidx.recyclerview.widget.RecyclerView
import com.google.common.util.concurrent.ListenableFuture
import java.io.File

/** The post being played, also shown over the lock screen: the current picture, the text and the controls. */
class PlayerActivity : Activity() {
    private var post: Post? = null
    private val main = Handler(Looper.getMainLooper())
    private var future: ListenableFuture<MediaController>? = null
    private val player: MediaController? get() = future?.takeIf { it.isDone && !it.isCancelled }?.let { runCatching { it.get() }.getOrNull() }

    private lateinit var title: TextView
    private lateinit var section: TextView
    private lateinit var pane: FrameLayout
    private lateinit var pictures: Pager
    private lateinit var count: TextView
    private lateinit var list: RecyclerView
    private lateinit var bar: SeekBar
    private lateinit var time: TextView
    private lateinit var play: ImageButton
    private var current = -1
    private var visual = -1
    private var browsedAt = 0L
    private var touchedAt = 0L
    private var dragging = false
    private var connectedAt = 0L

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        title = label(13f, R.color.dim).apply { maxLines = 1; ellipsize = TextUtils.TruncateAt.END; setPadding(dp(20), dp(12), dp(20), 0) }
        section = label(20f, bold = true).apply { maxLines = 2; ellipsize = TextUtils.TruncateAt.END; setPadding(dp(20), dp(2), dp(20), dp(10)); setOnClickListener { chooseSection() } }
        count = label(12f).apply { setTextColor(Color.WHITE); background = android.graphics.drawable.GradientDrawable().apply { setColor(0x99000000.toInt()); cornerRadius = dp(10).toFloat() }; setPadding(dp(8), dp(3), dp(8), dp(3)); contentDescription = "Picture number" }
        pictures = Pager(this, zoom = false, onTap = ::fullScreen, onBrowse = { browsedAt = System.currentTimeMillis() }, onShown = ::number)
        pane = FrameLayout(this).apply {
            visibility = View.GONE; background = rounded(R.color.card); clipToOutline = true
            addView(pictures, FrameLayout.LayoutParams(-1, -1))
            addView(count, FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM or Gravity.END).apply { setMargins(dp(8), dp(8), dp(8), dp(8)) })
        }
        list = RecyclerView(this).apply {
            layoutManager = LinearLayoutManager(this@PlayerActivity); adapter = Lines(); itemAnimator = null
            addOnScrollListener(object : RecyclerView.OnScrollListener() {
                override fun onScrollStateChanged(v: RecyclerView, s: Int) { if (s == RecyclerView.SCROLL_STATE_DRAGGING) touchedAt = System.currentTimeMillis() }
            })
        }
        bar = SeekBar(this).apply {
            contentDescription = "Place in the post"
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(b: SeekBar, v: Int, user: Boolean) { if (user) post?.let { times(v * 1000L, it) } }
                override fun onStartTrackingTouch(b: SeekBar) { dragging = true }
                override fun onStopTrackingTouch(b: SeekBar) { dragging = false; touchedAt = 0; player?.seekTo(b.progress * 1000L) }
            })
        }
        time = label(13f, R.color.dim).apply { gravity = Gravity.CENTER }

        val controls = LinearLayout(this).apply { gravity = Gravity.CENTER; setPadding(dp(8), dp(8), dp(8), dp(4)) }
        fun control(v: View, size: Int) = controls.addView(v, LinearLayout.LayoutParams(dp(size), dp(size)).apply { setMargins(dp(4), 0, dp(4), 0) })
        fun jump(words: String, name: String, tap: () -> Unit) = button(words) { tap(); refresh() }.apply { setTextColor(getColor(R.color.text)); contentDescription = name; setPadding(0, 0, 0, 0) }
        control(iconButton(R.drawable.previous, "Previous section") { player?.seekToPrevious(); refresh() }, 56)
        control(jump("−15", "Back 15 seconds") { player?.seekBack() }, 56)
        play = iconButton(R.drawable.play, "Play or pause", main = true) { player?.let { if (it.playWhenReady) it.pause() else { it.prepare(); it.play() } }; refresh() }
        control(play, 72)
        control(jump("+30", "Forward 30 seconds") { player?.seekForward() }, 56)
        control(iconButton(R.drawable.next, "Next section") { player?.seekToNext(); refresh() }, 56)

        val small = LinearLayout(this).apply { gravity = Gravity.CENTER; setPadding(0, 0, 0, dp(8)) }
        fun option(words: () -> String, tap: () -> Unit) { small.addView(button(words()) {}.apply { textSize = 13f; setTextColor(getColor(R.color.dim)); setOnClickListener { tap(); text = words() } }) }
        option({ "Speed ${app.settings.speed}×" }) {
            val s = listOf(1f, 1.25f, 1.5f, 1.75f, 2f); val n = s[(s.indexOf(app.settings.speed) + 1) % s.size]
            app.settings.speed = n; player?.setPlaybackSpeed(n)
        }
        option({ "Chime ${if (app.settings.chime) "on" else "off"}" }) { app.settings.chime = !app.settings.chime }
        option({ "Skip post" }) { post?.let { skipPost(it.id, it.title) } }

        setContentView(column {
            addView(title); addView(section)
            addView(pane, LinearLayout.LayoutParams(-1, 0, 5f).apply { setMargins(dp(12), 0, dp(12), dp(8)) })
            addView(list, LinearLayout.LayoutParams(-1, 0, 5f))
            addView(bar, LinearLayout.LayoutParams(-1, dp(36)).apply { setMargins(dp(4), 0, dp(4), 0) })
            addView(time); addView(controls); addView(small)
        })
    }

    override fun onNewIntent(i: Intent) { super.onNewIntent(i); setIntent(i); openAsked() }

    override fun onStart() {
        super.onStart()
        connectedAt = 0
        future = MediaController.Builder(this, SessionToken(this, ComponentName(this, PlaybackService::class.java))).buildAsync().also { f ->
            f.addListener({ connectedAt = System.currentTimeMillis(); openAsked(); refresh() }, mainExecutor)
        }
        main.post(tick)
    }

    override fun onStop() {
        main.removeCallbacks(tick); future?.let { MediaController.releaseFuture(it) }; future = null
        super.onStop()
    }

    /** Plays the post that was tapped in the queue, unless it's already the one in the player. */
    private fun openAsked() {
        val p = player ?: return
        val id = intent.getStringExtra(POST) ?: return
        intent.removeExtra(POST)
        if (p.currentMediaItem?.mediaId != id) { p.setMediaItem(MediaItem.Builder().setMediaId(id).build()); p.prepare() }
        p.setPlaybackSpeed(app.settings.speed)
        p.play()
    }

    private val tick = object : Runnable { override fun run() { refresh(); main.postDelayed(this, 250) } }

    private fun refresh() {
        val p = player ?: return
        val id = p.currentMediaItem?.mediaId
        if (id == null) {
            // The end of the queue. Give a post that was just asked for a moment to arrive.
            if (connectedAt > 0 && System.currentTimeMillis() - connectedAt > 3000 && !isFinishing) finish()
            return
        }
        play.setImageResource(if (p.playWhenReady) R.drawable.pause else R.drawable.play)
        if (id == PlaybackService.BETWEEN) return // the last post stays on screen until the next begins
        if (id != post?.id) take(app.library.open(id) ?: return)
        val post = post ?: return
        val pos = p.currentPosition
        section.text = "${post.sectionAt(pos).text}  ▾"
        if (!dragging) { bar.progress = (pos / 1000).toInt(); times(pos, post) }
        val n = post.visualAt(pos)
        if (n != visual) {
            visual = n
            // A new picture takes over, unless you're in the middle of swiping through the others.
            if (n >= 0 && System.currentTimeMillis() - browsedAt > HOLD) pictures.show(n)
            if (n >= 0) pane.visibility = View.VISIBLE
            number(pictures.shown)
        }
        val i = post.itemAt(pos)
        if (i != current) {
            val old = current; current = i
            if (old >= 0) list.adapter?.notifyItemChanged(old)
            list.adapter?.notifyItemChanged(i)
            // Leave the text alone for a while after a manual scroll.
            if (System.currentTimeMillis() - touchedAt > 8000) {
                if (old < 0 || kotlin.math.abs(i - old) > 8) (list.layoutManager as LinearLayoutManager).scrollToPositionWithOffset(i, dp(24))
                else list.layoutManager?.startSmoothScroll(object : LinearSmoothScroller(this) { override fun getVerticalSnapPreference() = SNAP_TO_START }.apply { targetPosition = i })
            }
        }
    }

    private fun take(p: Post) {
        post = p; current = -1; visual = -1; browsedAt = 0; touchedAt = 0
        title.text = "${p.feed}  ·  ${p.title}"
        bar.max = (p.durationMs / 1000).toInt()
        pane.visibility = View.GONE
        pictures.reset(); @Suppress("NotifyDataSetChanged") list.adapter?.notifyDataSetChanged()
    }

    private fun times(pos: Long, p: Post) {
        val s = app.settings.speed
        time.text = "${clock(pos)} of ${clock(p.durationMs)}  ·  ${clock(((p.durationMs - pos) / s).toLong())} left at $s×"
    }

    private fun chooseSection() {
        val p = post ?: return
        AlertDialog.Builder(this).setTitle("Sections").setItems(p.sections.map { "${clock(it.t)}  ${it.text}" }.toTypedArray()) { _, i -> player?.seekTo(p.sections[i].t); touchedAt = 0 }.show()
    }

    /** "7 of 19", and which one the audio has reached if you've swiped away from it. */
    private fun number(i: Int) {
        count.text = "${i + 1} of ${post?.visuals?.size ?: 0}" + if (visual >= 0 && i != visual) "  ·  audio is at ${visual + 1}" else ""
    }

    /** Look at a picture without moving the audio. */
    internal fun browse(i: Int) { browsedAt = System.currentTimeMillis(); pane.visibility = View.VISIBLE; pictures.show(i); number(i) }

    private fun fullScreen(i: Int) {
        val p = post ?: return
        val d = Dialog(this, android.R.style.Theme_Black_NoTitleBar_Fullscreen)
        val html = p.visuals.getOrNull(i)?.html
        // A table needs sideways scrolling for itself, so it gets no swiping to the next picture.
        d.setContentView(if (html != null) FrameLayout(this).apply {
            addView(ShowView(this@PlayerActivity).apply { show(html) }, FrameLayout.LayoutParams(-1, -1))
            addView(button("Close", main = true) { d.dismiss() }, FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL).apply { bottomMargin = dp(24) })
        } else Pager(this, zoom = true, onTap = { d.dismiss() }, onBrowse = {}, onShown = ::browse).apply { show(i) }, ViewGroup.LayoutParams(-1, -1))
        d.show()
    }

    /** Swipe sideways through the post's pictures and tables. */
    private inner class Pager(c: Context, zoom: Boolean, onTap: (Int) -> Unit, onBrowse: () -> Unit, onShown: (Int) -> Unit) : RecyclerView(c) {
        var shown = 0; private set
        init {
            layoutManager = LinearLayoutManager(c, HORIZONTAL, false); PagerSnapHelper().attachToRecyclerView(this)
            adapter = object : Adapter<ViewHolder>() {
                override fun getItemCount() = post?.visuals?.size ?: 0
                override fun getItemViewType(i: Int) = if (post?.visuals?.get(i)?.html != null) 1 else 0
                override fun onCreateViewHolder(p: ViewGroup, type: Int): ViewHolder {
                    val v = if (type == 0) ZoomImageView(c, zoom) else FrameLayout(c).apply {
                        addView(ShowView(c), FrameLayout.LayoutParams(-1, -1))
                        addView(View(c), FrameLayout.LayoutParams(-1, -1)) // takes the taps and swipes
                    }
                    return object : ViewHolder(v.apply { layoutParams = LayoutParams(-1, -1) }) {}
                }
                override fun onBindViewHolder(h: ViewHolder, i: Int) {
                    val p = post ?: return
                    val tap = { onTap(h.bindingAdapterPosition.coerceAtLeast(0)) }
                    when (val v = h.itemView) {
                        is ZoomImageView -> { v.show(Pictures.load(File(app.library.directory(p.id), p.visuals[i].file.orEmpty()), 1600)); v.onTap = tap; v.contentDescription = "Picture ${i + 1}" }
                        is FrameLayout -> { (v.getChildAt(0) as ShowView).show(p.visuals[i].html.orEmpty()); v.getChildAt(1).apply { contentDescription = "Table or code ${i + 1}"; setOnClickListener { tap() } } }
                    }
                }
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
        @Suppress("NotifyDataSetChanged") fun reset() { show(0); adapter?.notifyDataSetChanged() }
    }

    private inner class Lines : RecyclerView.Adapter<Lines.Holder>() {
        inner class Holder(val v: TextView) : RecyclerView.ViewHolder(v)
        override fun getItemCount() = post?.items?.size ?: 0
        override fun onCreateViewHolder(p: ViewGroup, type: Int) = Holder(label(17f).apply { layoutParams = RecyclerView.LayoutParams(-1, -2).apply { setMargins(dp(12), 0, dp(12), 0) } })
        override fun onBindViewHolder(h: Holder, i: Int) {
            val p = post ?: return
            val it = p.items[i]; val now = i == current; val heading = it.kind == "section"
            val seen = p.visuals.indexOf(it)
            h.v.apply {
                text = when { seen < 0 -> it.text; it.html != null -> "▣  Table or code"; else -> "▣  Picture ${seen + 1}" }
                textSize = if (heading) 20f else 17f
                typeface = if (heading) Typeface.create(Typeface.DEFAULT, 600, false) else Typeface.DEFAULT
                setLineSpacing(0f, 1.15f)
                setTextColor(getColor(if (seen >= 0) R.color.accent else if (now || heading) R.color.text else R.color.dim))
                background = if (now) rounded(R.color.card, 12) else null
                setPadding(dp(if (it.kind == "quote") 28 else 12), dp(if (heading) 18 else 8), dp(12), dp(8))
                setOnClickListener { _ -> if (seen >= 0) browse(seen) else { touchedAt = 0; player?.seekTo(it.t); refresh() } }
            }
        }
    }

    companion object {
        const val POST = "post"
        /** How long a picture you've swiped to stays before the audio's own takes over again. */
        private const val HOLD = 6000L
        fun open(c: Context, id: String) = Intent(c, PlayerActivity::class.java).putExtra(POST, id)
    }
}

/** Asks first, because the server drops a skipped post for good. */
fun Activity.skipPost(id: String, title: String, then: () -> Unit = {}) {
    AlertDialog.Builder(this).setTitle("Skip this post?").setMessage("“$title” leaves your queue for good. Skipping tells rsscast you didn't want it; removing doesn't.")
        .setPositiveButton("Skip") { _, _ -> app.log.add("skipped $id"); app.library.skipped(id); app.schedule.now(); then() }
        .setNeutralButton("Remove, don't count it") { _, _ -> app.log.add("removed $id"); app.library.removed(id); app.schedule.now(); then() }
        .setNegativeButton("Keep", null).show()
}
