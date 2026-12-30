package org.ecafe.rsscast

import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.time.Instant

/** The server's app API (server/README.md). */
class Api(private val server: String, private val token: String, private val connect: (URL) -> HttpURLConnection) {
    class Refused(val code: Int, what: String) : IOException(what)

    fun queue() = JSONObject(text(open("/api/app/queue")))
    fun manifest(id: String) = text(open("/api/app/packages/$id/manifest"))

    /** Returns the ids of the events whose post the server no longer has. */
    fun send(events: List<Event>): List<String> {
        val c = open("/api/app/events")
        c.requestMethod = "POST"; c.doOutput = true
        c.setRequestProperty("Content-Type", "application/json")
        c.outputStream.use { it.write(JSONObject().put("events", JSONArray(events.map { Library.json(it) })).toString().toByteArray()) }
        val a = JSONObject(text(c)).optJSONArray("unknown") ?: return emptyList()
        return (0 until a.length()).map { a.getString(it) }
    }

    /** Fetches a file into [to], carrying on from what's already there. [progress] returns false to stop. */
    fun download(id: String, file: Remote, to: File, progress: (Long) -> Boolean) {
        if (to.length() > file.bytes) to.delete()
        if (to.length() < file.bytes) {
            val from = to.length()
            val c = open("/api/app/packages/$id/files/${file.name}")
            if (from > 0) c.setRequestProperty("Range", "bytes=$from-")
            try {
                val code = c.responseCode
                if (code == 416) to.delete()
                check(c, code)
                // Without this answer it's the whole file, from the beginning.
                val resumed = code == 206 && c.getHeaderField("Content-Range").orEmpty().startsWith("bytes $from-")
                if (code == 206 && !resumed) { to.delete(); throw IOException("the server sent the wrong part of a file") }
                var size = if (resumed) from else 0L
                java.io.FileOutputStream(to, resumed).use { out ->
                    c.inputStream.use { input ->
                        val buffer = ByteArray(64 * 1024)
                        while (true) {
                            if (!progress(size)) throw Stopped()
                            val n = input.read(buffer)
                            if (n < 0) break
                            size += n
                            if (size > file.bytes) break // the checksum will refuse it
                            out.write(buffer, 0, n)
                        }
                    }
                }
            } finally { c.disconnect() }
        }
        if (to.length() < file.bytes) throw IOException("the connection dropped")
        if (sha256(to) != file.sha256) { to.delete(); throw Corrupt() }
    }

    class Corrupt : IOException("a file arrived damaged")
    class Stopped : IOException("stopped")

    private fun open(path: String): HttpURLConnection {
        val url = URL(server + path)
        require(url.protocol == "https") { "https only" }
        return connect(url).apply {
            connectTimeout = 15_000; readTimeout = 60_000
            instanceFollowRedirects = false // the token goes to this server and no other
            setRequestProperty("Authorization", "Bearer $token")
            setRequestProperty("Accept-Encoding", "identity") // sizes and ranges mean what they say
        }
    }

    private fun text(c: HttpURLConnection): String = try { check(c, c.responseCode); c.inputStream.use { it.readBytes().decodeToString() } } finally { c.disconnect() }

    private fun check(c: HttpURLConnection, code: Int) {
        if (code !in 200..299) throw Refused(code, "the server answered $code")
    }

    companion object {
        fun sha256(f: File): String {
            val d = MessageDigest.getInstance("SHA-256")
            f.inputStream().use { i -> val b = ByteArray(64 * 1024); while (true) { val n = i.read(b); if (n < 0) break; d.update(b, 0, n) } }
            return d.digest().joinToString("") { "%02x".format(it) }
        }
    }
}

/** Tells the server what was heard, takes the new queue, downloads it in order and tidies up. */
class Sync(private val app: App, private val downloads: Boolean, private val stopped: () -> Boolean = { false }) {
    enum class Result { DONE, TRY_LATER, NEEDS_YOU }

    private val library = app.library

    fun run(): Result = synchronized(lock) {
        val server = app.settings.server; val token = app.settings.token
        if (server == null || token == null) return Result.NEEDS_YOU
        val api = Api(server, token, app.connect)
        library.syncing = true
        try {
            send(api)
            val q = api.queue()
            library.replace(q.getJSONArray("entries").objects().map { Library.entry(it) }, q.text("made_at")?.let(Instant::parse))
            library.tidy()
            library.trouble = null
            val complete = !downloads || library.entries.map { fetch(api, it) }.all { it }
            send(api) // anything finished meanwhile
            if (complete) Result.DONE else Result.TRY_LATER
        } catch (e: Api.Stopped) {
            Result.TRY_LATER
        } catch (e: Api.Refused) {
            val token401 = e.code == 401 || e.code == 403
            library.trouble = if (token401) "The server refused the token. Check it in settings." else "Couldn't update: ${e.message}."
            if (token401) Result.NEEDS_YOU else Result.TRY_LATER
        } catch (e: IOException) {
            library.trouble = "Couldn't reach the server."
            Result.TRY_LATER
        } catch (e: Exception) {
            if (e !is JSONException && e !is IllegalArgumentException && e !is java.time.DateTimeException) throw e
            library.trouble = "The server's answer didn't make sense. The app may need updating."
            Result.TRY_LATER
        } finally { library.syncing = false }.also { app.log.add("sync: $it${library.trouble?.let { t -> " ($t)" } ?: ""}") }
    }

    private fun send(api: Api) = library.events.chunked(500).forEach { batch ->
        try { api.send(batch) } catch (e: Api.Refused) {
            if (e.code != 422) throw e
            // The server takes all or none, so one it can't accept mustn't hold up the rest.
            batch.forEach { one ->
                try { api.send(listOf(one)) } catch (e: Api.Refused) { if (e.code != 422) throw e; app.log.add("event refused: ${one.kind} ${one.post}") }
                library.sent(listOf(one.id))
            }
        }
        library.sent(batch.map { it.id }) // recorded, or unknown there: either way there's nothing more to do
    }

    /** False if it should be tried again. The manifest is written last, so its presence means all is there. */
    private fun fetch(api: Api, e: Entry): Boolean {
        if (library.isReady(e.id)) return true
        val d = library.directory(e.id).apply { mkdirs() }
        if (d.usableSpace < e.bytes + SPARE) { library.failed[e.id] = "Not enough space"; return true }
        return try {
            var done = 0L
            for (f in e.files) {
                val to = File(d, f.name)
                if (to.length() != f.bytes || !to.exists()) {
                    val part = File(d, "${f.name}.part")
                    val progress = { n: Long -> library.downloaded[e.id] = done + n; !stopped() }
                    try { api.download(e.id, f, part, progress) } catch (_: Api.Corrupt) { api.download(e.id, f, part, progress) } // once more, afresh
                    if (!part.renameTo(to)) throw IOException("couldn't save a file")
                }
                done += f.bytes
                library.downloaded[e.id] = done
            }
            val text = api.manifest(e.id)
            val post = Post.parse(text)
            if (post.id != e.id) throw Post.Companion.Unreadable("its contents belong to another post")
            val part = File(d, "manifest.part").apply { writeText(text) }
            if (!part.renameTo(File(d, Library.MANIFEST))) throw IOException("couldn't save a file")
            library.failed.remove(e.id)
            true
        } catch (x: Api.Stopped) { throw x
        } catch (x: Post.Companion.Unreadable) {
            library.failed[e.id] = "Can't be played: ${x.message}"; true
        } catch (x: Api.Refused) {
            if (x.code == 401 || x.code == 403) throw x
            library.failed[e.id] = "Couldn't download: ${x.message}"
            x.code == 404 // gone, so there's no point in trying again
        } catch (x: IOException) {
            library.failed[e.id] = "Couldn't download: ${x.message}"; false
        }
    }

    companion object {
        private val lock = Any()
        private const val SPARE = 200_000_000L
    }
}
