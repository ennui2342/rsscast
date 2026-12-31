package org.ecafe.rsscast

import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.time.Instant
import java.util.UUID

data class Remote(val name: String, val bytes: Long, val sha256: String)

/** A post in the queue, downloaded or not. */
data class Entry(val id: String, val title: String, val author: String?, val feed: String, val description: String, val durationMs: Long, val files: List<Remote>) {
    val bytes get() = files.sumOf { it.bytes }
}

data class Event(val id: String, val kind: String, val post: String, val at: String, val positionMs: Long)

/**
 * The queue on this phone: the posts, how far each has been heard, and events the server hasn't
 * had yet. Everything but the downloads is in one file, written whole, so it can't disagree with
 * itself. Safe to use from any thread.
 */
class Library(private val root: File) {
    private val file = AtomicFile(File(root, "library.json"))
    private val posts = File(root, "posts")

    private var list = listOf<Entry>()
    private val positions = mutableMapOf<String, Long>()
    private val heard = mutableSetOf<String>()
    private val outbox = mutableListOf<Event>()
    private var playing: String? = null
    private var opened: Post? = null

    /** When the server last made the queue, and when this phone last fetched it. */
    var madeAt: Instant? = null; private set
    var syncedAt: Instant? = null; private set

    /** What the last sync ran into, and how far each download has got. Not kept. */
    @Volatile var trouble: String? = null
    @Volatile var syncing = false
    val downloaded = java.util.concurrent.ConcurrentHashMap<String, Long>()
    val failed = java.util.concurrent.ConcurrentHashMap<String, String>()

    /** Told, on the thread that did it, when a post is skipped or removed. */
    var onSkipped: ((String) -> Unit)? = null

    init { root.mkdirs(); posts.mkdirs(); load() }

    /** What's left to hear, in order. */
    val entries: List<Entry> @Synchronized get() = list.filter { it.id !in heard }
    val events: List<Event> @Synchronized get() = outbox.toList()

    /** The post in the player, playing or not. Its files are never touched. */
    var current: String?
        @Synchronized get() = playing
        @Synchronized set(v) { if (v != playing) { playing = v; save() } }

    @Synchronized fun entry(id: String) = list.find { it.id == id }
    @Synchronized fun isHeard(id: String) = id in heard
    @Synchronized fun position(id: String) = positions[id] ?: 0L

    @Synchronized fun setPosition(id: String, ms: Long) {
        if (id in heard || entry(id) == null || positions[id] == ms) return
        if (ms > 0) positions[id] = ms else positions.remove(id)
        save()
    }

    fun directory(id: String) = File(posts, id)
    fun isReady(id: String) = File(directory(id), MANIFEST).exists()

    /** A downloaded post, or null if it isn't here or can't be read. */
    @Synchronized fun open(id: String): Post? {
        opened?.takeIf { it.id == id }?.let { return it }
        if (!isReady(id)) return null
        return runCatching { Post.parse(File(directory(id), MANIFEST).readText()) }.getOrNull()?.also { opened = it }
    }

    /** What to play after [id]: the next one down that's here, or else the first from the top. */
    @Synchronized fun next(id: String?): Entry? {
        val at = list.indexOfFirst { it.id == id }
        return (list.drop(at + 1) + list.take(at.coerceAtLeast(0))).firstOrNull { it.id !in heard && isReady(it.id) }
    }

    fun finished(id: String, positionMs: Long) = hear("finished", id, positionMs)
    fun skipped(id: String) = drop("skipped", id)
    /** Like skipping, but it says nothing about taste. */
    fun removed(id: String) = drop("removed", id)

    private fun drop(kind: String, id: String) {
        if (!hear(kind, id, position(id))) return
        val player = onSkipped
        if (player != null) player(id) else if (current == id) current = null
    }

    @Synchronized private fun hear(kind: String, id: String, positionMs: Long): Boolean {
        if (entry(id) == null || !heard.add(id)) return false
        positions.remove(id)
        outbox += Event(UUID.randomUUID().toString(), kind, id, Instant.now().toString(), positionMs.coerceIn(0, Int.MAX_VALUE.toLong()))
        save()
        return true
    }

    @Synchronized fun sent(ids: Collection<String>) { if (outbox.removeAll { it.id in ids }) save() }

    /** Takes the server's queue. A post that's in the player or part-heard stays, even if it's gone from there. */
    @Synchronized fun replace(queue: List<Entry>, madeAt: Instant?) {
        val ids = queue.map { it.id }.toSet()
        val kept = list.filter { it.id !in ids && (it.id == playing || (it.id !in heard && it.id in positions)) }
        list = kept + queue
        val known = list.map { it.id }.toSet()
        positions.keys.retainAll(known)
        heard.retainAll(known + outbox.map { it.post })
        this.madeAt = madeAt; syncedAt = Instant.now()
        save()
    }

    /** Deletes downloads that are no longer wanted. */
    @Synchronized fun tidy() {
        val wanted = entries.map { it.id } + listOfNotNull(playing)
        posts.listFiles()?.filter { it.name !in wanted }?.forEach { it.deleteRecursively() }
        (downloaded.keys + failed.keys).filter { it !in wanted }.forEach { downloaded.remove(it); failed.remove(it) }
    }

    private fun save() {
        val j = JSONObject()
            .put("entries", JSONArray(list.map { e ->
                JSONObject().put("id", e.id).put("title", e.title).put("author", e.author).put("feed", e.feed).put("description", e.description)
                    .put("duration_ms", e.durationMs).put("files", JSONArray(e.files.map { JSONObject().put("name", it.name).put("bytes", it.bytes).put("sha256", it.sha256) }))
            }))
            .put("positions", JSONObject(positions as Map<*, *>)).put("heard", JSONArray(heard)).put("current", playing)
            .put("events", JSONArray(outbox.map { json(it) })).put("made_at", madeAt?.toString()).put("synced_at", syncedAt?.toString())
        val out = file.startWrite()
        try { out.write(j.toString().toByteArray()); file.finishWrite(out) } catch (e: java.io.IOException) { file.failWrite(out); throw e }
    }

    private fun load() {
        // A damaged file costs the positions, not the app: the queue comes back with the next sync.
        val j = runCatching { JSONObject(file.readFully().decodeToString()) }.getOrNull() ?: return
        runCatching {
            list = j.getJSONArray("entries").objects().map { entry(it) }
            j.getJSONObject("positions").let { p -> p.keys().forEach { positions[it] = p.getLong(it) } }
            j.getJSONArray("heard").let { a -> (0 until a.length()).forEach { heard += a.getString(it) } }
            outbox += j.getJSONArray("events").objects().map { Event(it.getString("id"), it.getString("kind"), it.getString("package_id"), it.getString("at"), it.getLong("position_ms")) }
            playing = j.text("current")
            madeAt = j.text("made_at")?.let(Instant::parse); syncedAt = j.text("synced_at")?.let(Instant::parse)
        }
    }

    companion object {
        const val MANIFEST = "manifest.json"
        private val ID = Regex("[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}")
        val NAME = Regex("[A-Za-z0-9][A-Za-z0-9_-]{0,63}\\.(ogg|jpg|png|webp)")
        private val SHA = Regex("[0-9a-f]{64}")

        /** One entry of the queue. Ids and names become paths, so they're checked. */
        fun entry(o: JSONObject): Entry {
            val files = o.getJSONArray("files").objects().map { Remote(it.getString("name"), it.getLong("bytes"), it.getString("sha256")) }
            val e = Entry(o.getString("id"), o.getString("title"), o.text("author"), o.getString("feed"), o.text("description").orEmpty(), o.getLong("duration_ms"), files)
            require(e.id.matches(ID) && files.any { it.name == AUDIO } && files.all { it.name.matches(NAME) && it.sha256.matches(SHA) && it.bytes >= 0 }) { "not a usable entry" }
            return e
        }

        const val AUDIO = "audio.ogg"
        fun json(e: Event): JSONObject = JSONObject().put("id", e.id).put("kind", e.kind).put("package_id", e.post).put("at", e.at).put("position_ms", e.positionMs)
    }
}

internal fun JSONArray.objects() = (0 until length()).map { getJSONObject(it) }
internal fun JSONObject.text(name: String) = if (isNull(name)) null else getString(name)
