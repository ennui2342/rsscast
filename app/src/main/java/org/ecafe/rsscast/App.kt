package org.ecafe.rsscast

import android.app.Application
import android.content.Context
import android.net.Uri
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/** Holds what the screens, the player and the background sync share. */
class App : Application() {
    val settings by lazy { Settings(this) }
    val library by lazy { Library(File(filesDir, "library")) }
    val log by lazy { WalkLog(File(filesDir, "walk.log")) }

    // Replaced in tests.
    internal var connect: (URL) -> HttpURLConnection = { it.openConnection() as HttpURLConnection }
    internal var schedule: Schedule = WorkSchedule(this)
}

val Context.app get() = applicationContext as App

/** Where the server is and how to play. Kept in the app's private storage and never backed up. */
class Settings(c: Context) {
    private val p = c.getSharedPreferences("settings", Context.MODE_PRIVATE)

    val server: String? get() = p.getString("server", null)
    val token: String? get() = p.getString("token", null)
    val ready get() = server != null && token != null
    var speed: Float get() = p.getFloat("speed", 1.5f); set(v) = p.edit().putFloat("speed", v).apply()
    var chime: Boolean get() = p.getBoolean("chime", true); set(v) = p.edit().putBoolean("chime", v).apply()
    var mobileData: Boolean get() = p.getBoolean("mobile_data", false); set(v) = p.edit().putBoolean("mobile_data", v).apply()

    /** Returns what's wrong, or null once saved. */
    fun connectTo(address: String, token: String): String? {
        val server = address(address) ?: return "That isn't an https:// address."
        // Anything else can't go in a header, and is probably a slip in the copying.
        if (!token.trim().matches(Regex("[!-~]{32,200}"))) return "That doesn't look like a whole token."
        p.edit().putString("server", server).putString("token", token.trim()).apply()
        return null
    }

    companion object {
        /** The address as it will be used, or null if it isn't one that can be. */
        fun address(typed: String): String? {
            val a = typed.trim().trimEnd('/')
            val url = runCatching { URL(if ("://" in a) a else "https://$a") }.getOrNull() ?: return null
            return url.toString().takeIf { url.protocol == "https" && !url.host.isNullOrEmpty() && url.userInfo == null && url.query == null && url.ref == null }
        }

        /** Address and token from a setup link: rsscast://setup?url=…&token=…. Null if it isn't one. */
        fun link(text: String): Pair<String, String>? {
            val u = Uri.parse(text.trim())
            if (u.scheme != "rsscast" || u.host != "setup") return null
            // A bare + means a space in a query, and no token has spaces.
            return u.getQueryParameter("url").orEmpty() to u.getQueryParameter("token").orEmpty().replace(' ', '+')
        }
    }
}

/** What happened on a walk, to check afterwards. It names posts by id only. */
class WalkLog(private val file: File) {
    @Synchronized fun add(what: String) {
        if (file.length() > 500_000) file.writeText(file.readText().takeLast(250_000).substringAfter('\n'))
        file.parentFile?.mkdirs()
        file.appendText("${STAMP.format(Instant.now().atZone(ZoneId.systemDefault()))} $what\n")
    }
    @Synchronized fun read() = if (file.exists()) file.readText() else ""

    private companion object { val STAMP: DateTimeFormatter = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss") }
}

fun clock(ms: Long): String = (ms / 1000).let { if (it >= 3600) "%d:%02d:%02d".format(it / 3600, it / 60 % 60, it % 60) else "%d:%02d".format(it / 60, it % 60) }
fun minutes(ms: Long): String = ((ms + 30_000) / 60_000).let { if (it >= 60) "${it / 60} h ${it % 60} min" else "${it.coerceAtLeast(1)} min" }
