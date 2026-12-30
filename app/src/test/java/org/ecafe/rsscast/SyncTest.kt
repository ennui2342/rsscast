package org.ecafe.rsscast

import android.content.Context
import androidx.work.NetworkType
import androidx.work.ListenableWorker
import androidx.work.testing.TestWorkerBuilder
import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.util.concurrent.Executors

class SyncTest : AppTest() {
    private fun file(id: String, name: String) = File(library.directory(id), name)

    @Test fun fetchesTheQueueAndItsFiles() {
        val a = server.add(1); val b = server.add(2)
        assertEquals(Sync.Result.DONE, sync())
        assertEquals(listOf(a.id, b.id), library.entries.map { it.id })
        assertEquals("2026-01-02T03:04:05Z", library.madeAt.toString())
        for (p in listOf(a, b)) {
            assertTrue(library.isReady(p.id))
            p.files.forEach { (n, bytes) -> assertArrayEquals(bytes, file(p.id, n).readBytes()) }
        }
        val before = requests("/files/").size
        assertEquals(Sync.Result.DONE, sync())
        assertEquals("nothing is fetched twice", before, requests("/files/").size)
    }

    @Test fun offWifiOnlyTheQueueIsFetched() {
        val a = server.add(1)
        assertEquals(Sync.Result.DONE, sync(downloads = false))
        assertEquals(listOf(a.id), library.entries.map { it.id })
        assertFalse(library.isReady(a.id)); assertTrue(requests("/files/").isEmpty())
    }

    @Test fun carriesOnAfterADroppedConnection() {
        val a = server.add(1); val all = a.files.getValue("audio.ogg")
        server.onFile = { x, n, _ -> (n == "audio.ogg").also { if (it) x.send(200, all.copyOf(20_000), claims = all.size) } }
        assertEquals(Sync.Result.TRY_LATER, sync())
        assertFalse(library.isReady(a.id)); assertNotNull(library.failed[a.id])
        val got = file(a.id, "audio.ogg.part").length()
        assertTrue("kept what arrived", got in 1..20_000)

        server.onFile = { _, _, _ -> false }
        assertEquals(Sync.Result.DONE, sync())
        assertEquals("GET /api/app/packages/${a.id}/files/audio.ogg bytes=$got-", requests("audio.ogg").last())
        assertArrayEquals(all, file(a.id, "audio.ogg").readBytes())
        assertNull(library.failed[a.id])
    }

    @Test fun startsAgainIfTheServerIgnoresTheRange() {
        val a = server.add(1); val all = a.files.getValue("audio.ogg")
        file(a.id, "audio.ogg.part").apply { parentFile!!.mkdirs(); writeBytes(all.copyOf(5000)) }
        server.onFile = { x, _, bytes -> x.send(200, bytes); true }
        assertEquals(Sync.Result.DONE, sync())
        assertArrayEquals(all, file(a.id, "audio.ogg").readBytes())
    }

    @Test fun aDamagedFileIsFetchedAfresh() {
        val a = server.add(1); var times = 0
        server.onFile = { x, n, bytes -> (n == "audio.ogg" && times++ == 0).also { if (it) x.send(200, ByteArray(bytes.size)) } }
        assertEquals(Sync.Result.DONE, sync())
        assertEquals(2, times)
        assertArrayEquals(a.files.getValue("audio.ogg"), file(a.id, "audio.ogg").readBytes())
    }

    @Test fun aFileThatStaysDamagedIsNeverPlayable() {
        val a = server.add(1); val b = server.add(2)
        server.onFile = { x, n, bytes -> (a.id in x.path && n == "a.png").also { if (it) x.send(200, ByteArray(bytes.size)) } }
        assertEquals(Sync.Result.TRY_LATER, sync())
        assertFalse(library.isReady(a.id)); assertNull(library.open(a.id))
        assertFalse(file(a.id, "a.png").exists())
        assertTrue("the others still come", library.isReady(b.id))
        assertEquals(b.id, library.next(null)?.id)
    }

    @Test fun aWrongRangeIsNotGluedOn() {
        val a = server.add(1); val all = a.files.getValue("audio.ogg")
        file(a.id, "audio.ogg.part").apply { parentFile!!.mkdirs(); writeBytes(all.copyOf(5000)) }
        server.onFile = { x, n, bytes -> (n == "audio.ogg").also { if (it) x.send(206, bytes.copyOf(100), "bytes 0-99/${bytes.size}") } }
        assertEquals(Sync.Result.TRY_LATER, sync())
        server.onFile = { _, _, _ -> false }
        assertEquals(Sync.Result.DONE, sync())
        assertArrayEquals(all, file(a.id, "audio.ogg").readBytes())
    }

    @Test fun stopsWhenToldAndCarriesOnLater() {
        val a = server.add(1); var calls = 0
        assertEquals(Sync.Result.TRY_LATER, sync(stopped = { ++calls > 1 }))
        assertFalse(library.isReady(a.id)); assertFalse(library.syncing)
        assertEquals(Sync.Result.DONE, sync())
        assertTrue(library.isReady(a.id))
    }

    @Test fun eventsWaitForTheServer() {
        val a = server.add(1); server.add(2); sync()
        app.connect = { throw java.net.ConnectException("no signal") }
        library.finished(a.id, 541_000)
        assertEquals(Sync.Result.TRY_LATER, sync())
        val kept = library.events.single()
        assertEquals("still there after a restart", kept, Library(File(app.filesDir, "library")).events.single())
        assertEquals("Couldn't reach the server.", library.trouble)

        app.connect = server::connect
        assertEquals(Sync.Result.DONE, sync())
        assertTrue(library.events.isEmpty()); assertNull(library.trouble)
        server.events.single().let {
            assertEquals(kept.id, it.getString("id")); assertEquals("finished", it.getString("kind"))
            assertEquals(a.id, it.getString("package_id")); assertEquals(541_000, it.getInt("position_ms")); java.time.Instant.parse(it.getString("at"))
        }
        assertFalse("its download is gone", library.directory(a.id).exists())
        assertEquals(1, library.entries.size)
    }

    @Test fun eventsTheServerCannotUseAreDropped() {
        val a = server.add(1); val b = server.add(2); val c = server.add(3); sync()
        server.unknown += a.id; server.refuses += b.id
        library.skipped(a.id); library.skipped(b.id); library.skipped(c.id)
        assertEquals(Sync.Result.DONE, sync())
        assertTrue(library.events.isEmpty())
        assertEquals("the good one got through", setOf(a.id, c.id), server.events.map { it.getString("package_id") }.toSet())
    }

    @Test fun aPostIsReportedOnce() {
        val a = server.add(1); sync()
        library.finished(a.id, 1); library.finished(a.id, 2); library.skipped(a.id)
        assertEquals(1, library.events.size)
    }

    @Test fun keepsWhatIsPlayingOrPartHeard() {
        val playing = server.add(1); val partHeard = server.add(2); val untouched = server.add(3); sync()
        library.current = playing.id; library.setPosition(partHeard.id, 60_000)
        server.queue.clear(); val fresh = server.add(4); sync()
        assertEquals(listOf(playing.id, partHeard.id, fresh.id), library.entries.map { it.id })
        assertNotNull(library.open(partHeard.id)); assertTrue(library.isReady(playing.id))
        assertFalse(library.directory(untouched.id).exists())
        assertEquals(60_000, library.position(partHeard.id))
    }

    @Test fun aRefusedTokenAsksForYou() {
        val a = server.add(1); sync(); server.token = "changed"
        assertEquals(Sync.Result.NEEDS_YOU, sync())
        assertTrue(library.trouble!!.contains("token"))
        assertTrue("what's here still plays", library.isReady(a.id))
        assertFalse(app.log.read().contains(TOKEN))
    }

    @Test fun anAnswerThatMakesNoSenseChangesNothing() {
        val a = server.add(1); sync()
        server.queue += FakeServer.Package("../../escape", "Bad", "{}", mapOf("audio.ogg" to ByteArray(1)), 1)
        assertEquals(Sync.Result.TRY_LATER, sync())
        assertEquals(listOf(a.id), library.entries.map { it.id })
        server.queue.removeAt(1)
        server.queue += FakeServer.Package(a.id, "Bad", "{}", mapOf("audio.ogg" to ByteArray(1), "../x.png" to ByteArray(1)), 1)
        assertEquals(Sync.Result.TRY_LATER, sync())
    }

    @Test fun ignoresKindsItDoesNotKnowAndNamesThatEscape() {
        val p = Post.parse(server.add(1, extra = ",{\"kind\":\"image\",\"t\":7,\"file\":\"../../x.png\"}").manifest)
        assertEquals(setOf("section", "text", "quote", "image", "show"), p.items.map { it.kind }.toSet())
        assertEquals(listOf("a.png", null, "b.png"), p.visuals.map { it.file })
    }

    @Test fun aNewerSchemaIsLeftAlone() {
        val a = server.add(1)
        server.queue[0] = FakeServer.Package(a.id, a.title, a.manifest.replace("\"schema\":1", "\"schema\":2"), a.files, a.durationMs)
        assertEquals(Sync.Result.DONE, sync())
        assertFalse(library.isReady(a.id)); assertTrue(library.failed.getValue(a.id).contains("newer version"))
    }

    @Test fun settingsTakeOnlyHttpsAndAWholeToken() {
        val s = app.settings
        assertNotNull(s.connectTo("http://rsscast.test", TOKEN))
        assertNotNull(s.connectTo("https://rsscast.test", "short"))
        assertNotNull(s.connectTo("https://rsscast.test", TOKEN + "\nX: y"))
        assertNotNull(s.connectTo("", TOKEN))
        assertNull(s.connectTo(" other.test/ ", " $TOKEN\n"))
        assertEquals("https://other.test", s.server); assertEquals(TOKEN, s.token)
    }

    @Test fun theWorkerRunsASync() {
        val a = server.add(1)
        app.settings.mobileData = true
        fun work() = TestWorkerBuilder.from<SyncWorker>(app as Context, SyncWorker::class.java, Executors.newSingleThreadExecutor()).build().doWork()
        assertEquals(ListenableWorker.Result.success(), work())
        assertTrue(library.isReady(a.id))
        server.token = "changed"
        assertEquals(ListenableWorker.Result.failure(), work())
        app.connect = { throw java.net.ConnectException("no signal") }
        assertEquals(ListenableWorker.Result.retry(), work())
    }

    @Test fun backgroundWorkWaitsForWifi() {
        assertEquals(NetworkType.UNMETERED, WorkSchedule.periodic(mobileData = false).workSpec.constraints.requiredNetworkType)
        assertEquals(NetworkType.CONNECTED, WorkSchedule.periodic(mobileData = true).workSpec.constraints.requiredNetworkType)
        assertEquals(NetworkType.CONNECTED, WorkSchedule.once().workSpec.constraints.requiredNetworkType)
    }

    /** The real scheduler, whose database Robolectric can't open on Arm Linux, so this runs in CI. */
    @Test fun syncsAreScheduledOnce() {
        org.junit.Assume.assumeTrue(System.getProperty("os.arch") == "amd64")
        androidx.work.testing.WorkManagerTestInitHelper.initializeTestWorkManager(app)
        val s = WorkSchedule(app); repeat(3) { s.regularly(); s.now() }
        val m = androidx.work.WorkManager.getInstance(app)
        for (name in listOf("regular", "now")) assertEquals(name, 1, m.getWorkInfosForUniqueWork(name).get().count { !it.state.isFinished })
    }
}
