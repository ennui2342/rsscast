package org.ecafe.rsscast

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.view.View
import android.view.ViewGroup
import android.webkit.WebView
import android.widget.EditText
import android.widget.TextView
import androidx.media3.common.Player
import androidx.media3.session.MediaSession
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.robolectric.Robolectric
import org.robolectric.Shadows.shadowOf
import org.robolectric.android.controller.ServiceController
import org.robolectric.shadows.ShadowAlertDialog
import org.robolectric.shadows.ShadowLooper
import java.util.concurrent.TimeUnit

/** The real screens and the real service, talking to each other and to the fake server. */
class ScreenTest : AppTest() {
    private lateinit var service: ServiceController<PlaybackService>
    private val player: Player get() = service.get().onGetSession(MediaSession.ControllerInfo.createTestOnlyControllerInfo("test", 0, 0, 0, 0, true, android.os.Bundle.EMPTY)).player

    private fun startService() {
        service = Robolectric.buildService(PlaybackService::class.java).create()
        val name = ComponentName(app, PlaybackService::class.java)
        shadowOf(app).setComponentNameAndServiceForBindService(name, service.get().onBind(Intent("androidx.media3.session.MediaSessionService").setComponent(name)))
    }

    @Before fun start() = startService()
    @After fun stop() { service.destroy() }

    private fun settle() = repeat(8) { ShadowLooper.idleMainLooper(300, TimeUnit.MILLISECONDS); Thread.sleep(30) }
    private fun views(v: View): List<View> = listOf(v) + ((v as? ViewGroup)?.let { g -> (0 until g.childCount).flatMap { views(g.getChildAt(it)) } } ?: emptyList())
    private fun Activity.all() = views(window.decorView)
    private fun Activity.shows(t: String) = all().any { it is TextView && it.isShown && t in it.text }
    private fun Activity.named(d: String) = all().first { it.contentDescription == d }
    private fun play(id: String) = Robolectric.buildActivity(PlayerActivity::class.java, PlayerActivity.open(app, id)).setup().also { settle() }

    @Test fun fromSyncToFinished() {
        val a = server.add(1); val b = server.add(2)
        sync()
        val queue = Robolectric.buildActivity(QueueActivity::class.java).setup(); settle()
        assertTrue(asked > 0)
        assertTrue(queue.get().shows(a.title) && queue.get().shows("What some winters") && queue.get().shows("7 min at 1.5×"))

        // Tapping it opens the player, which starts it.
        views(queue.get().window.decorView).first { it is TextView && it.text == a.title }.let { (it.parent as View).performClick() }
        val opened = shadowOf(queue.get()).nextStartedActivity
        assertEquals(PlayerActivity::class.java.name, opened.component!!.className)
        val screen = Robolectric.buildActivity(PlayerActivity::class.java, opened).setup(); settle()
        assertTrue(screen.get().shows("Opening 1"))
        assertEquals(a.id, library.current); assertTrue(player.playWhenReady)
        assertEquals(1.5f, player.playbackParameters.speed)

        // Up to the last minute it isn't finished; then it is, once, while it goes on playing.
        val s = service.get(); asked = 0
        s.at(a.durationMs - 61_000, true); assertTrue(library.events.isEmpty())
        s.at(a.durationMs - 59_000, false); assertTrue("not while paused", library.events.isEmpty())
        s.at(a.durationMs - 59_000, true); s.at(a.durationMs - 1000, true)
        assertEquals("finished", library.events.single().kind); assertEquals(1, asked)
        assertEquals(a.id, library.current)
        sync()
        assertTrue("still playing, so still here", library.isReady(a.id))
        assertEquals(a.id, server.events.single().getString("package_id"))

        // At the end there's a pause with a sound, and then the next, and the screen with it.
        s.ended(); ShadowLooper.idleMainLooper()
        assertEquals(PlaybackService.BETWEEN, player.currentMediaItem!!.mediaId); assertTrue(player.playWhenReady)
        assertEquals("Next: ${b.title}", player.mediaMetadata.title.toString())
        settle()
        assertEquals(b.id, library.current); assertEquals(b.id, player.currentMediaItem!!.mediaId); assertTrue(player.playWhenReady)
        assertTrue(screen.get().shows("Opening 2"))
        sync()
        assertFalse(library.directory(a.id).exists())
        settle()
        assertFalse(queue.get().shows(a.title)); assertTrue(queue.get().shows("in the player"))

        s.ended(); settle()
        assertNull(library.current); assertEquals(0, player.mediaItemCount)
        ShadowLooper.idleMainLooper(4, TimeUnit.SECONDS)
        assertEquals(2, library.events.size + server.events.size)
        screen.pause().stop().destroy(); queue.pause().stop().destroy()
    }

    /** With audio that plays: nothing here tells the service where it is. */
    @Test fun playsOnePostAfterAnother() {
        val a = server.add(1, minutes = 3, plays = true); val b = server.add(2, minutes = 3, plays = true); sync()
        val c = Robolectric.buildActivity(PlayerActivity::class.java, PlayerActivity.open(app, a.id)).setup()
        // If the session ever said "ended" between posts, Android would drop the service from the
        // foreground, and wouldn't let it back with the screen off.
        val gaps = mutableListOf<String>(); val played = mutableListOf<String>()
        player.addListener(object : Player.Listener {
            override fun onMediaItemTransition(item: androidx.media3.common.MediaItem?, reason: Int) { item?.let { played += it.mediaId } }
            override fun onPlaybackStateChanged(state: Int) { if (state == Player.STATE_ENDED || state == Player.STATE_IDLE) library.current?.let { gaps += "$state during $it" } }
        })
        val until = System.currentTimeMillis() + 60_000
        while (library.entries.isNotEmpty() || library.current != null) {
            assertTrue("stuck: ${app.log.read()}", System.currentTimeMillis() < until)
            ShadowLooper.idleMainLooper(1, TimeUnit.SECONDS); Thread.sleep(5)
        }
        assertEquals(listOf("finished" to a.id, "finished" to b.id), library.events.map { it.kind to it.post })
        assertEquals(emptyList<String>(), gaps)
        assertEquals("a break after each", listOf(PlaybackService.BETWEEN, b.id, PlaybackService.BETWEEN), played.dropWhile { it == a.id })
        assertFalse(app.log.read(), "ERROR" in app.log.read())
        c.pause().stop().destroy()
    }

    @Test fun theBreakBetweenPostsCanBePausedAndSkipped() {
        val a = server.add(1); val b = server.add(2); sync()
        val c = play(a.id)
        service.get().ended(); ShadowLooper.idleMainLooper()
        player.pause(); settle()
        assertEquals("waits while paused", PlaybackService.BETWEEN, player.currentMediaItem!!.mediaId)
        assertTrue("the last post stays on screen", c.get().shows("Opening 1"))
        player.play(); player.seekToNext(); settle()
        assertEquals(b.id, player.currentMediaItem!!.mediaId); assertTrue(player.playWhenReady)
        c.pause().stop().destroy()
    }

    @Test fun controlsMoveTheAudioAndPicturesDoNot() {
        val a = server.add(1); sync()
        val c = play(a.id); val p = library.open(a.id)!!
        player.pause(); player.seekTo(0); settle()
        c.get().named("Next section").performClick(); settle()
        assertTrue(c.get().shows("Middle 1")); assertEquals(p.sections[1].t, player.currentPosition)
        c.get().named("Previous section").performClick(); settle()
        assertTrue(c.get().shows("Opening 1"))
        c.get().named("Forward 30 seconds").performClick(); settle(); assertEquals(30_000, player.currentPosition)
        c.get().named("Back 15 seconds").performClick(); settle(); assertEquals(15_000, player.currentPosition)

        fun number() = (c.get().named("Picture number") as TextView).text.toString()
        player.seekTo(p.visuals[2].t + 100); settle()
        assertEquals("3 of 3", number())
        c.get().browse(0); settle()
        assertEquals("1 of 3  ·  audio is at 3", number())
        assertEquals(p.visuals[2].t + 100, player.currentPosition)
        c.pause().stop().destroy()
    }

    @Test fun remembersThePlaceInEachPost() {
        val a = server.add(1); val b = server.add(2); sync()
        val c = play(a.id)
        player.pause(); player.seekTo(200_000); settle()
        c.newIntent(PlayerActivity.open(app, b.id)); settle()
        assertEquals(b.id, library.current); assertTrue(c.get().shows("Opening 2"))
        assertEquals(200_000, library.position(a.id))
        c.newIntent(PlayerActivity.open(app, a.id)); settle()
        assertEquals(200_000L, player.currentPosition)
        player.pause(); c.pause().stop().destroy()

        // And after the app has gone and come back: ready where it was, not playing.
        service.destroy(); startService(); settle()
        assertEquals(a.id, player.currentMediaItem!!.mediaId)
        assertEquals(200_000L, player.currentPosition); assertFalse(player.playWhenReady)
    }

    @Test fun skippingAsksThenMovesOn() {
        val a = server.add(1); val b = server.add(2); sync()
        val c = play(a.id)
        c.get().all().first { it is TextView && it.text == "Skip post" }.performClick(); settle()
        assertTrue("asks first", library.events.isEmpty())
        ShadowAlertDialog.getLatestAlertDialog().getButton(android.app.AlertDialog.BUTTON_POSITIVE).performClick(); settle()
        assertEquals("skipped", library.events.single().kind); assertEquals(a.id, library.events.single().post)
        assertEquals(b.id, library.current); assertTrue(c.get().shows("Opening 2"))
        c.pause().stop().destroy()
    }

    @Test fun removingIsNotSkipping() {
        val a = server.add(1); val b = server.add(2); sync()
        val c = play(a.id)
        c.get().all().first { it is TextView && it.text == "Skip post" }.performClick(); settle()
        ShadowAlertDialog.getLatestAlertDialog().getButton(android.app.AlertDialog.BUTTON_NEUTRAL).performClick(); settle()
        assertEquals("removed", library.events.single().kind); assertEquals(a.id, library.events.single().post)
        assertEquals(b.id, library.current); assertTrue(c.get().shows("Opening 2"))
        c.pause().stop().destroy()
    }

    @Test fun skippingAnotherPostLeavesThePlayerAlone() {
        val a = server.add(1); val b = server.add(2); sync()
        val c = play(a.id)
        library.skipped(b.id); settle()
        assertEquals(a.id, player.currentMediaItem!!.mediaId)
        c.pause().stop().destroy()
    }

    @Test fun aPostThatIsNotHereCannotBePlayed() {
        val a = server.add(1); sync(downloads = false)
        val c = play(a.id)
        assertNull(library.current); assertEquals(0, player.mediaItemCount)
        c.pause().stop().destroy()
    }

    @Test fun articleHtmlGetsNoScriptsNetworkOrFiles() {
        val v = ShowView(Robolectric.buildActivity(Activity::class.java).setup().get())
        v.show("<table></table>")
        v.settings.apply { assertFalse(javaScriptEnabled); assertTrue(blockNetworkLoads); assertFalse(allowFileAccess); assertFalse(allowContentAccess); assertFalse(domStorageEnabled) }
        val page = shadowOf(v as WebView).lastLoadDataWithBaseURL
        assertNull(page.baseUrl); assertTrue("default-src 'none'" in page.data)
        assertTrue("links go nowhere", v.webViewClient.shouldOverrideUrlLoading(v, null as android.webkit.WebResourceRequest?))
    }

    @Test fun settingsNeverShowTheToken() {
        val c = Robolectric.buildActivity(SettingsActivity::class.java).setup()
        val fields = c.get().all().filterIsInstance<EditText>()
        assertEquals(listOf("https://rsscast.test", ""), fields.map { it.text.toString() })
        fields[0].setText("https://moved.test")
        c.get().all().first { it is TextView && it.text == "Save" }.performClick()
        assertEquals("https://moved.test", app.settings.server); assertEquals("kept", TOKEN, app.settings.token)
        assertTrue(c.get().isFinishing)
    }

    private fun link(url: String, token: String = OTHER) = "rsscast://setup?url=${android.net.Uri.encode(url)}&token=$token"
    private fun press(button: Int) { ShadowAlertDialog.getLatestAlertDialog().getButton(button).performClick(); settle() }
    private fun asks() = shadowOf(ShadowAlertDialog.getLatestAlertDialog()).message.toString()

    @Test fun aSetupLinkSavesOnlyOnceConfirmed() {
        val open = Intent(Intent.ACTION_VIEW, android.net.Uri.parse(link("https://moved.test:8443"))).setPackage(app.packageName)
        assertEquals("the phone sends the link here", SettingsActivity::class.java.name, app.packageManager.resolveActivity(open, 0)!!.activityInfo.name)
        var c = Robolectric.buildActivity(SettingsActivity::class.java, Intent(open)).setup()
        assertTrue(asks(), "https://moved.test:8443" in asks() && "replaces https://rsscast.test" in asks()); assertFalse(OTHER in asks())
        assertEquals("nothing yet", "https://rsscast.test", app.settings.server)
        press(android.app.AlertDialog.BUTTON_NEGATIVE)
        assertEquals("https://rsscast.test", app.settings.server); assertEquals(TOKEN, app.settings.token)

        c = Robolectric.buildActivity(SettingsActivity::class.java, Intent(open)).setup()
        press(android.app.AlertDialog.BUTTON_POSITIVE)
        assertEquals("https://moved.test:8443", app.settings.server); assertEquals(OTHER, app.settings.token)
        assertEquals(QueueActivity::class.java.name, shadowOf(c.get()).nextStartedActivity.component!!.className); assertTrue(c.get().isFinishing)
        assertFalse(OTHER in app.log.read())
    }

    @Test fun aSetupLinkCanBePasted() {
        val c = Robolectric.buildActivity(SettingsActivity::class.java).setup()
        c.get().all().filterIsInstance<EditText>()[0].setText(link("https://moved.test:8443") + "\n")
        assertEquals("https://rsscast.test", app.settings.server)
        press(android.app.AlertDialog.BUTTON_POSITIVE)
        assertEquals("https://moved.test:8443", app.settings.server); assertEquals(OTHER, app.settings.token)
    }

    @Test fun aBadSetupLinkChangesNothing() {
        for (l in listOf(link("http://moved.test"), link("https://a@moved.test"), link("https://moved.test", "short"), "rsscast://setup")) {
            ShadowAlertDialog.reset()
            val c = Robolectric.buildActivity(SettingsActivity::class.java, Intent(Intent.ACTION_VIEW, android.net.Uri.parse(l))).setup()
            if (ShadowAlertDialog.getLatestAlertDialog() != null) press(android.app.AlertDialog.BUTTON_POSITIVE)
            assertEquals(l, "https://rsscast.test", app.settings.server); assertEquals(TOKEN, app.settings.token); assertFalse(c.get().isFinishing)
        }
    }

    private companion object { const val OTHER = "another-invented-token/with+signs-in-it" }
}
