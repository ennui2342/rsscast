package org.ecafe.rsscast

import org.junit.After
import org.junit.Before
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.ConscryptMode
import org.robolectric.annotation.GraphicsMode
import org.robolectric.annotation.SQLiteMode

/**
 * The app set up against a fake server. The modes are the ones that also work on Arm Linux.
 *
 * The player also asks Java for the time, and Robolectric only simulates that in the packages named
 * here. Without it, audio sometimes plays in real time, and a test that runs its clock fast gets stuck.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], instrumentedPackages = ["androidx.media3.common.util"])
@GraphicsMode(GraphicsMode.Mode.LEGACY)
@ConscryptMode(ConscryptMode.Mode.OFF)
@SQLiteMode(SQLiteMode.Mode.LEGACY)
abstract class AppTest {
    protected val app get() = RuntimeEnvironment.getApplication() as App
    protected val library get() = app.library
    protected lateinit var server: FakeServer
    /** How often the app asked for a sync. */
    protected var asked = 0

    @Before fun connect() {
        server = FakeServer()
        app.connect = server::connect
        app.schedule = object : Schedule { override fun regularly() {}; override fun now() { asked++ } }
        check(app.settings.connectTo("https://rsscast.test", TOKEN) == null)
    }

    @After fun disconnect() = server.close()

    protected fun sync(downloads: Boolean = true, stopped: () -> Boolean = { false }) = Sync(app, downloads, stopped).run()
    protected fun requests(part: String) = server.seen.filter { part in it }
}
