package org.ecafe.rsscast

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.TextUtils
import android.text.format.DateUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView

/** What's waiting to be heard. */
class QueueActivity : Activity() {
    private val main = Handler(Looper.getMainLooper())
    private val posts = Posts()
    private lateinit var status: TextView
    private lateinit var trouble: TextView
    private lateinit var empty: TextView
    private var shown = listOf<Row>()

    /** All that a row shows, so that only rows that changed are drawn again. */
    private data class Row(val entry: Entry, val length: String, val state: String, val percent: Int, val current: Boolean, val ready: Boolean)

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        status = label(13f, R.color.dim)
        trouble = label(14f, R.color.text).apply { visibility = View.GONE; background = rounded(R.color.card, 12); setPadding(dp(14), dp(10), dp(14), dp(10)) }
        empty = label(16f, R.color.dim).apply { gravity = Gravity.CENTER; setPadding(dp(32), dp(64), dp(32), 0) }
        setContentView(column {
            addView(LinearLayout(context).apply {
                gravity = Gravity.CENTER_VERTICAL; setPadding(dp(20), dp(12), dp(8), dp(4))
                addView(LinearLayout(context).apply { orientation = LinearLayout.VERTICAL; addView(label(26f, bold = true).apply { text = "Queue" }); addView(status) }, LinearLayout.LayoutParams(0, -2, 1f))
                addView(button("Update") { app.schedule.now(); refresh() })
                addView(button("Settings") { startActivity(Intent(this@QueueActivity, SettingsActivity::class.java)) })
            })
            addView(trouble, LinearLayout.LayoutParams(-1, -2).apply { setMargins(dp(12), dp(4), dp(12), dp(4)) })
            addView(empty)
            addView(RecyclerView(context).apply { layoutManager = LinearLayoutManager(context); adapter = posts; itemAnimator = null; clipToPadding = false; setPadding(0, dp(4), 0, dp(16)) }, LinearLayout.LayoutParams(-1, 0, 1f))
        })
        if (state == null && !app.settings.ready) startActivity(Intent(this, SettingsActivity::class.java))
    }

    override fun onStart() {
        super.onStart()
        if (app.settings.ready) { app.schedule.regularly(); app.schedule.now() }
        main.post(tick)
    }

    override fun onStop() { main.removeCallbacks(tick); super.onStop() }

    private val tick = object : Runnable { override fun run() { refresh(); main.postDelayed(this, 1000) } }

    internal fun refresh() {
        val library = app.library
        val rows = library.entries.map { row(it) }
        val total = rows.sumOf { ((it.entry.durationMs - library.position(it.entry.id)) / app.settings.speed).toLong() }
        // When the queue was made matters more than when it was fetched: it shows a night that didn't run.
        status.text = listOfNotNull(
            if (rows.isNotEmpty()) minutes(total) else null,
            if (library.syncing) "updating…" else library.madeAt?.let { "made ${ago(it.toEpochMilli())}" },
            if (library.syncing) null else library.syncedAt?.let { "checked ${ago(it.toEpochMilli())}" },
        ).joinToString("  ·  ")
        trouble.text = library.trouble; trouble.visibility = if (library.trouble == null) View.GONE else View.VISIBLE
        empty.text = if (!app.settings.ready) "Add the server's address in settings to get your queue." else if (library.syncedAt == null) "Fetching your queue…" else "Nothing waiting. New posts arrive overnight."
        empty.visibility = if (rows.isEmpty()) View.VISIBLE else View.GONE
        if (rows != shown) {
            val old = shown; shown = rows
            if (old.map { it.entry.id } == rows.map { it.entry.id }) rows.indices.filter { rows[it] != old[it] }.forEach { posts.notifyItemChanged(it) }
            else @Suppress("NotifyDataSetChanged") posts.notifyDataSetChanged()
        }
    }

    private fun ago(ms: Long) = System.currentTimeMillis().let { if (it - ms < 60_000) "just now" else DateUtils.getRelativeTimeSpanString(ms, it, DateUtils.MINUTE_IN_MILLIS).toString() }

    private fun row(e: Entry): Row {
        val library = app.library
        val at = library.position(e.id); val speed = app.settings.speed
        val length = if (at > 0) "${minutes(((e.durationMs - at) / speed).toLong())} left" else minutes((e.durationMs / speed).toLong())
        val ready = library.isReady(e.id)
        val done = library.downloaded[e.id] ?: 0L
        val percent = if (ready || e.bytes == 0L) 100 else (done * 100 / e.bytes).toInt().coerceIn(0, 100)
        val state = when {
            ready -> ""
            library.failed[e.id] != null -> library.failed.getValue(e.id)
            library.syncing && done > 0 -> "Downloading, $percent%"
            else -> if (app.settings.mobileData) "Waiting to download" else "Waiting for Wi-Fi to download"
        }
        return Row(e, "$length at $speed×", state, percent, e.id == library.current, ready)
    }

    private inner class Posts : RecyclerView.Adapter<Posts.Holder>() {
        inner class Holder(card: LinearLayout) : RecyclerView.ViewHolder(card) {
            val feed = label(13f, R.color.accent, bold = true).also { card.addView(it) }
            val title = label(18f, bold = true).apply { setPadding(0, dp(2), 0, dp(4)) }.also { card.addView(it) }
            val description = label(15f, R.color.dim).apply { maxLines = 4; ellipsize = TextUtils.TruncateAt.END }.also { card.addView(it) }
            val bar = ProgressBar(card.context, null, android.R.attr.progressBarStyleHorizontal).also { card.addView(it, LinearLayout.LayoutParams(-1, dp(12))) }
            val state = label(13f, R.color.dim)
            val skip = button("Skip") {}.apply { textSize = 13f; background = rounded(R.color.card, 24, tap = true) }
            init {
                card.addView(LinearLayout(card.context).apply { gravity = Gravity.CENTER_VERTICAL; addView(state, LinearLayout.LayoutParams(0, -2, 1f)); addView(skip) })
            }
        }

        override fun getItemCount() = shown.size
        override fun onCreateViewHolder(p: ViewGroup, type: Int) = Holder(LinearLayout(p.context).apply {
            orientation = LinearLayout.VERTICAL; background = rounded(R.color.card, tap = true); setPadding(dp(16), dp(14), dp(8), dp(4))
            layoutParams = RecyclerView.LayoutParams(-1, -2).apply { setMargins(dp(12), dp(6), dp(12), dp(6)) }
        })

        override fun onBindViewHolder(h: Holder, i: Int) {
            val r = shown[i]; val e = r.entry
            h.feed.text = if (r.current) "${e.feed}  ·  in the player" else e.feed
            h.title.text = e.title
            h.description.text = e.description; h.description.visibility = if (e.description.isEmpty()) View.GONE else View.VISIBLE
            h.bar.visibility = if (r.percent in 1..99) View.VISIBLE else View.GONE; h.bar.progress = r.percent
            h.state.text = listOf(r.length, r.state).filter { it.isNotEmpty() }.joinToString("  ·  ")
            h.skip.contentDescription = "Skip ${e.title}"
            h.skip.setOnClickListener { skipPost(e.id, e.title) { refresh() } }
            h.itemView.alpha = if (r.ready) 1f else 0.75f
            h.itemView.setOnClickListener { if (r.ready) startActivity(PlayerActivity.open(this@QueueActivity, e.id)) }
        }
    }
}
