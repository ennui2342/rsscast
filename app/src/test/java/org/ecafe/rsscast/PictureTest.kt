package org.ecafe.rsscast

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test
import org.robolectric.Robolectric
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowLooper
import java.io.File
import java.util.concurrent.TimeUnit

/** Draws each screen, light and dark, into build/screens to look at. Robolectric can't draw on Arm Linux, so this runs in CI. */
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class PictureTest : AppTest() {
    @Before fun canDraw() = assumeTrue(System.getProperty("os.arch") == "amd64")

    @Test @Config(qualifiers = "w411dp-h914dp-xhdpi") fun light() = draw("light")
    @Test @Config(qualifiers = "w411dp-h914dp-night-xhdpi") fun dark() = draw("dark")

    private fun draw(mode: String) {
        val a = server.add(1, minutes = 47); server.add(2, minutes = 95); sync(); server.add(3, minutes = 22); sync(downloads = false)
        library.setPosition(server.queue[1].id, 600_000)
        val service = Robolectric.buildService(PlaybackService::class.java).create()
        val name = ComponentName(app, PlaybackService::class.java)
        shadowOf(app).setComponentNameAndServiceForBindService(name, service.get().onBind(Intent("androidx.media3.session.MediaSessionService").setComponent(name)))
        library.setPosition(a.id, a.durationMs / 5 + 5000)
        save(PlayerActivity::class.java, PlayerActivity.open(app, a.id), "$mode-player")
        save(QueueActivity::class.java, null, "$mode-queue")
        save(SettingsActivity::class.java, null, "$mode-settings")
        service.destroy()
    }

    private fun <T : Activity> save(k: Class<T>, i: Intent?, name: String) {
        val c = Robolectric.buildActivity(k, i).setup()
        repeat(12) { ShadowLooper.idleMainLooper(300, TimeUnit.MILLISECONDS); Thread.sleep(50) }
        val v = c.get().window.decorView
        val b = Bitmap.createBitmap(v.width, v.height, Bitmap.Config.ARGB_8888); v.draw(Canvas(b))
        val f = File("build/screens/$name.png").apply { parentFile!!.mkdirs() }
        f.outputStream().use { b.compress(Bitmap.CompressFormat.PNG, 100, it) }
        assertTrue(f.length() > 5000)
        c.pause().stop().destroy()
    }
}
