package org.ecafe.rsscast

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import org.json.JSONObject

/** One thing on the timeline: a section heading, a paragraph, a quote or an image. */
data class Item(val kind: String, val t: Long, val text: String, val name: String?, val image: Int)

class Post(val title: String, val source: String, val durationMs: Long, val items: List<Item>) {
    val sections = items.filter { it.kind == "section" }
    val images = items.filter { it.kind == "image" }

    fun itemAt(ms: Long) = items.indexOfLast { it.t <= ms }.coerceAtLeast(0)
    fun sectionAt(ms: Long) = sections.lastOrNull { it.t <= ms } ?: sections.first()
    fun imageAt(ms: Long) = images.lastOrNull { it.t <= ms }
    fun nextSection(ms: Long) = sections.firstOrNull { it.t > ms }?.t ?: durationMs
    /** Back to the start of this section, or to the previous one if this one has only just begun. */
    fun previousSection(ms: Long) = sections.lastOrNull { it.t <= ms - 4000 }?.t ?: 0L

    companion object {
        const val AUDIO = "asset:///post/post.ogg"
        @Volatile private var cached: Post? = null

        fun load(c: Context): Post = cached ?: synchronized(this) {
            cached ?: parse(c.assets.open("post/post.json").bufferedReader().use { it.readText() }).also { cached = it }
        }

        private fun parse(s: String): Post {
            val j = JSONObject(s)
            val a = j.getJSONArray("items")
            val items = (0 until a.length()).map { i ->
                val o = a.getJSONObject(i)
                Item(o.getString("kind"), o.getLong("t"), if (o.isNull("text")) "" else o.getString("text"),
                    if (o.isNull("name")) null else o.getString("name"), o.optInt("image", 0))
            }
            return Post(j.getString("title"), j.getString("source"), j.getLong("durationMs"), items)
        }

        fun bitmap(c: Context, n: Int): Bitmap = c.assets.open("post/$n.jpg").use { BitmapFactory.decodeStream(it) }
    }
}

/** Settings, the saved position, and a log of what happened, so a walk can be checked afterwards. */
object Store {
    private fun p(c: Context) = c.getSharedPreferences("spike", Context.MODE_PRIVATE)
    fun position(c: Context) = p(c).getLong("position", 0)
    fun position(c: Context, v: Long) = p(c).edit().putLong("position", v).apply()
    fun speed(c: Context) = p(c).getFloat("speed", 1.5f)
    fun speed(c: Context, v: Float) = p(c).edit().putFloat("speed", v).apply()
    fun chime(c: Context) = p(c).getBoolean("chime", true)
    fun chime(c: Context, v: Boolean) = p(c).edit().putBoolean("chime", v).apply()

    private fun file(c: Context) = java.io.File(c.filesDir, "walk.log")
    @Synchronized fun log(c: Context, what: String) {
        val now = java.text.SimpleDateFormat("yyyy-MM-dd HH:mm:ss", java.util.Locale.UK).format(java.util.Date())
        file(c).appendText("$now $what\n")
    }
    fun readLog(c: Context) = file(c).takeIf { it.exists() }?.readText().orEmpty()
}

fun clock(ms: Long): String = (ms / 1000).let { "%d:%02d".format(it / 60, it % 60) }
