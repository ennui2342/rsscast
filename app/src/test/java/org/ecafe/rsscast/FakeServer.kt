package org.ecafe.rsscast

import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URL
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import java.util.zip.CRC32
import java.util.zip.DeflaterOutputStream
import kotlin.concurrent.thread

const val TOKEN = "an-invented-token-that-is-long-enough"

/** The server's app API as server/README.md describes it, with invented posts. */
class FakeServer : AutoCloseable {
    class Package(val id: String, val title: String, val manifest: String, val files: Map<String, ByteArray>, val durationMs: Long)

    val queue = mutableListOf<Package>()
    val events = mutableListOf<JSONObject>()
    /** Every request: method, path and range. */
    val seen = java.util.concurrent.CopyOnWriteArrayList<String>()
    val unknown = mutableSetOf<String>()
    /** Posts whose events are refused as malformed. */
    val refuses = mutableSetOf<String>()

    /** Set to misbehave: gets the file asked for and its real contents, and answers itself if it returns true. */
    var onFile: (Exchange, String, ByteArray) -> Boolean = { _, _, _ -> false }
    var token = TOKEN

    // Android's own classes leave out the JDK's web server, so this is just enough of one.
    private val socket = ServerSocket(0, 50, InetAddress.getLoopbackAddress())
    init { thread(isDaemon = true) { while (!socket.isClosed) { val c = runCatching { socket.accept() }.getOrNull() ?: break; thread(isDaemon = true) { c.use { runCatching { answer(Exchange(it)) } } } } } }

    class Exchange(private val c: Socket) {
        private val input = c.getInputStream().buffered()
        private fun line() = buildString { while (true) { val b = input.read(); if (b < 0 || b == 10) break; if (b != 13) append(b.toChar()) } }
        private val first = line().split(" ")
        val method = first[0]; val path = first[1]
        val headers = generateSequence { line().ifEmpty { null } }.associate { it.substringBefore(":").lowercase() to it.substringAfter(":").trim() }
        val body = ByteArray(headers["content-length"]?.toInt() ?: 0).also { java.io.DataInputStream(input).readFully(it) }.decodeToString()

        /** [claims] is the length it says it's sending; sending less looks like a dropped connection. */
        fun send(code: Int, body: ByteArray, range: String? = null, claims: Int = body.size) {
            val o = c.getOutputStream()
            o.write("HTTP/1.1 $code X\r\nContent-Length: $claims\r\nConnection: close\r\n${range?.let { "Content-Range: $it\r\n" }.orEmpty()}\r\n".toByteArray())
            o.write(body); o.flush()
        }
        fun send(code: Int, body: String) = send(code, body.toByteArray())
    }

    /** The app only speaks https; this takes its connections here instead. */
    fun connect(u: URL): HttpURLConnection {
        check(u.protocol == "https" && u.host == "rsscast.test") { "strayed to $u" }
        return URL("http://127.0.0.1:${socket.localPort}${u.file}").openConnection() as HttpURLConnection
    }

    fun add(n: Int, minutes: Int = 10, extra: String = "", plays: Boolean = false): Package {
        val id = "00000000-0000-4000-8000-%012d".format(n)
        val ms = minutes * 60_000L
        val items = """[
            {"kind":"section","t":0,"text":"Opening $n"},
            {"kind":"text","t":100,"text":"The lighthouse keeper counted the gulls again."},
            {"kind":"image","t":${ms / 5},"file":"a.png"},
            {"kind":"quote","t":${ms / 4},"text":"There were nine yesterday.","speaker":"The keeper"},
            {"kind":"section","t":${ms / 3},"text":"Middle $n"},
            {"kind":"show","t":${ms / 2},"html":"<table><tr><th>Gulls</th><td>9</td></tr></table><script>document.title='ran'</script>"},
            {"kind":"hologram","t":${ms / 2 + 1},"shape":"cube"},
            {"kind":"image","t":${ms * 2 / 3},"file":"b.png"}$extra,
            {"kind":"section","t":${ms * 3 / 4},"text":"Closing $n"},
            {"kind":"text","t":${ms * 3 / 4 + 100},"text":"By morning there were ten."}]"""
        val manifest = """{"schema":1,"id":"$id","title":"Counting gulls, part $n","author":null,"feed":"An Invented Feed","description":"What $n winters taught one keeper.","duration_ms":$ms,"items":$items}"""
        return Package(id, "Counting gulls, part $n", manifest, mapOf("audio.ogg" to wav(ms, if (plays) 4000 else 100), "a.png" to PNG, "b.png" to PNG), ms).also { queue += it }
    }

    private fun answer(x: Exchange) {
        val path = x.path
        seen += "${x.method} $path ${x.headers["range"].orEmpty()}".trim()
        if (x.headers["authorization"] != "Bearer $token") return x.send(401, "{}")
        val parts = path.removePrefix("/api/app/").split("/")
        when {
            path == "/api/app/queue" -> x.send(200, JSONObject().put("made_at", "2026-01-02T03:04:05Z").put("entries", JSONArray(queue.map(::entry))).toString())
            path == "/api/app/events" -> {
                val a = JSONObject(x.body).getJSONArray("events").objects()
                if (a.any { it.getString("package_id") in refuses }) return x.send(422, """{"error":"no"}""")
                events += a
                val heard = a.map { it.getString("package_id") }
                queue.removeAll { it.id in heard }
                x.send(200, JSONObject().put("unknown", JSONArray(a.filter { it.getString("package_id") in unknown }.map { it.getString("id") })).toString())
            }
            parts.size == 3 && parts[2] == "manifest" -> queue.find { it.id == parts[1] }?.let { x.send(200, it.manifest) } ?: x.send(404, "{}")
            parts.size == 4 && parts[2] == "files" -> {
                val all = queue.find { it.id == parts[1] }?.files?.get(parts[3]) ?: return x.send(404, "{}")
                if (onFile(x, parts[3], all)) return
                val from = x.headers["range"]?.let { Regex("bytes=(\\d+)-").matchEntire(it)!!.groupValues[1].toInt() }
                x.send(if (from == null) 200 else 206, all.copyOfRange(from ?: 0, all.size), from?.let { "bytes $it-${all.size - 1}/${all.size}" })
            }
            else -> x.send(404, "{}")
        }
    }


    private fun entry(p: Package) = JSONObject().put("id", p.id).put("title", p.title).put("author", JSONObject.NULL).put("feed", "An Invented Feed").put("url", JSONObject.NULL)
        .put("description", "What some winters taught one keeper.").put("duration_ms", p.durationMs).put("bytes", p.files.values.sumOf { it.size })
        .put("files", JSONArray(p.files.map { (n, b) -> JSONObject().put("name", n).put("type", "x/y").put("bytes", b.size).put("sha256", MessageDigest.getInstance("SHA-256").digest(b).joinToString("") { "%02x".format(it) }) }))

    override fun close() = socket.close()

    companion object {
        
        fun wav(ms: Long, rate: Int): ByteArray {
            val data = (ms * rate / 1000).toInt()
            return ByteBuffer.allocate(44 + data).order(ByteOrder.LITTLE_ENDIAN).put("RIFF".toByteArray()).putInt(36 + data).put("WAVEfmt ".toByteArray()).putInt(16).putShort(1).putShort(1)
                .putInt(rate).putInt(rate).putShort(1).putShort(8).put("data".toByteArray()).putInt(data).apply { while (hasRemaining()) put(128.toByte()) }.array()
        }
        /** A picture made here: a pale disc on blue-green. */
        val PNG: ByteArray = run {
            val w = 640; val h = 400
            val pixels = ByteArrayOutputStream().also { out -> DeflaterOutputStream(out).use { z ->
                for (y in 0 until h) { z.write(0); for (x in 0 until w) { val d = (x - 320) * (x - 320) + (y - 200) * (y - 200) < 10_000; z.write(if (d) 0xEE else 0x55); z.write(if (d) 0xEE else 0x88); z.write(if (d) 0xDD else 0x99) } }
            } }.toByteArray()
            fun chunk(type: String, data: ByteArray): ByteArray { val t = type.toByteArray() + data; return ByteBuffer.allocate(8 + t.size).putInt(data.size).put(t).putInt(CRC32().apply { update(t) }.value.toInt()).array() }
            byteArrayOf(0x89.toByte(), 80, 78, 71, 13, 10, 26, 10) + chunk("IHDR", ByteBuffer.allocate(13).putInt(w).putInt(h).put(byteArrayOf(8, 2, 0, 0, 0)).array()) + chunk("IDAT", pixels) + chunk("IEND", ByteArray(0))
        }
    }
}
