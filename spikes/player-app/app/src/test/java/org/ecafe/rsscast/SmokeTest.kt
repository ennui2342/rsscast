package org.ecafe.rsscast

import android.content.ComponentName
import android.content.Intent
import android.view.View
import android.view.ViewGroup
import android.widget.TextView
import androidx.media3.session.MediaSession
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.shadows.ShadowLooper
import java.util.concurrent.TimeUnit
import org.robolectric.annotation.Config
import org.robolectric.annotation.ConscryptMode
import org.robolectric.annotation.GraphicsMode
import org.robolectric.annotation.SQLiteMode

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
@GraphicsMode(GraphicsMode.Mode.LEGACY)
@ConscryptMode(ConscryptMode.Mode.OFF) // no arm64 Linux build of it
@SQLiteMode(SQLiteMode.Mode.LEGACY)
class SmokeTest {
    private val app get() = RuntimeEnvironment.getApplication()

    @Test fun timelineIsUsable() {
        val p = Post.load(app)
        assertTrue(p.items.isNotEmpty() && p.sections.size > 1 && p.images.isNotEmpty())
        assertEquals(p.items.map { it.t }.sorted(), p.items.map { it.t })
        assertTrue(p.items.last().t < p.durationMs)
        p.images.forEach { app.assets.open("post/${it.image}.jpg").close() }
        val second = p.sections[1].t
        assertEquals(second, p.nextSection(0))
        assertEquals(second, p.previousSection(second + 5000))
        assertEquals(0L, p.previousSection(second + 1000))
        assertEquals(p.durationMs, p.nextSection(p.durationMs))
        assertNull(p.imageAt(p.images.first().t - 1))
    }

    /** The real screen talking to the real service: it connects, shows the section, and the skip buttons move. */
    @Test fun screenControlsPlayer() {
        val service = Robolectric.buildService(PlaybackService::class.java).create()
        val name = ComponentName(app, PlaybackService::class.java)
        val binder = service.get().onBind(Intent("androidx.media3.session.MediaSessionService").setComponent(name))
        shadowOf(app).setComponentNameAndServiceForBindService(name, binder)
        val c = Robolectric.buildActivity(MainActivity::class.java).setup()
        fun settle() = repeat(10) { ShadowLooper.idleMainLooper(300, TimeUnit.MILLISECONDS); Thread.sleep(50) }
        settle()
        val p = Post.load(app)
        fun views(v: View): List<View> = listOf(v) + ((v as? ViewGroup)?.let { g -> (0 until g.childCount).flatMap { views(g.getChildAt(it)) } } ?: emptyList())
        fun shows(t: String) = views(c.get().window.decorView).any { it is TextView && it.text.startsWith(t) }
        assertTrue("connected", shows(p.sections[0].text + "  "))
        views(c.get().window.decorView).first { it.contentDescription == "Next section" }.performClick(); settle()
        assertTrue("next section", shows(p.sections[1].text + "  "))
        views(c.get().window.decorView).first { it.contentDescription == "Previous section" }.performClick(); settle()
        assertTrue("previous section", shows(p.sections[0].text + "  "))

        // Images: the audio brings up the current one; looking at another doesn't move the audio or snap back.
        val player = service.get().onGetSession(MediaSession.ControllerInfo.createTestOnlyControllerInfo("test", 0, 0, 0, 0, true, android.os.Bundle.EMPTY)).player
        fun number() = (views(c.get().window.decorView).first { it.contentDescription == "Image number" } as TextView).text.toString()
        val n = p.images.size
        player.seekTo(p.images[2].t + 100); settle()
        assertEquals("3 of $n", number())
        val at = player.currentPosition
        c.get().browse(0); settle()
        assertEquals("1 of $n  ·  audio is at 3", number())
        assertEquals(at, player.currentPosition)
        c.pause().stop().destroy(); service.destroy()
    }

    @Test fun serviceStartsAndStops() {
        val s = Robolectric.buildService(PlaybackService::class.java).create()
        ShadowLooper.idleMainLooper(2, TimeUnit.SECONDS)
        s.destroy()
        assertTrue(Store.readLog(app).contains("service ended"))
    }
}
