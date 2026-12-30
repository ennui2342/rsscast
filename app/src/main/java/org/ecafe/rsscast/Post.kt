package org.ecafe.rsscast

import org.json.JSONObject

/** One thing on the timeline. [t] is milliseconds from the start at normal speed. */
data class Item(val kind: String, val t: Long, val text: String = "", val speaker: String? = null, val file: String? = null, val html: String? = null)

/** An article ready to play: "The package" in docs/design.md. */
class Post(val id: String, val title: String, val feed: String, val durationMs: Long, val items: List<Item>) {
    val sections = items.filter { it.kind == "section" }.ifEmpty { listOf(Item("section", 0, title)) }
    /** What appears above the text: images, and tables and code. */
    val visuals = items.filter { it.kind == "image" || it.kind == "show" }

    fun itemAt(ms: Long) = items.indexOfLast { it.t <= ms }.coerceAtLeast(0)
    fun sectionAt(ms: Long) = sections.lastOrNull { it.t <= ms } ?: sections.first()
    /** Position in [visuals], or -1 before the first. */
    fun visualAt(ms: Long) = visuals.indexOfLast { it.t <= ms }
    fun nextSection(ms: Long) = sections.firstOrNull { it.t > ms }?.t ?: durationMs
    /** Back to the start of this section, or to the previous one if this one has only just begun. */
    fun previousSection(ms: Long) = sections.lastOrNull { it.t <= ms - 4000 }?.t ?: 0L

    /** From here on it counts as finished: the last minute, or the last tenth of something very short. */
    val finishLine = if (durationMs > 120_000) durationMs - 60_000 else durationMs * 9 / 10

    companion object {
        const val SCHEMA = 1

        class Unreadable(why: String) : Exception(why)

        fun parse(json: String): Post = try {
            val j = JSONObject(json)
            if (j.getInt("schema") != SCHEMA) throw Unreadable("it needs a newer version of the app")
            val a = j.getJSONArray("items")
            val items = (0 until a.length()).mapNotNull { i ->
                val o = a.getJSONObject(i)
                fun text(name: String) = if (o.isNull(name)) null else o.getString(name)
                val t = o.getLong("t")
                when (val kind = o.getString("kind")) {
                    "section", "text" -> Item(kind, t, o.getString("text"))
                    "quote" -> Item(kind, t, o.getString("text"), speaker = text("speaker"))
                    "image" -> o.getString("file").takeIf { it.matches(Library.NAME) }?.let { Item(kind, t, file = it) } // the name becomes a path
                    "show" -> Item(kind, t, html = o.getString("html"))
                    else -> null // newer than this app: left out
                }
            }.sortedBy { it.t }
            val duration = j.getLong("duration_ms")
            if (items.isEmpty() || duration <= 0) throw Unreadable("it's empty")
            Post(j.getString("id"), j.getString("title"), j.getString("feed"), duration, items)
        } catch (e: org.json.JSONException) { throw Unreadable("its contents don't make sense") }
    }
}
