package org.ecafe.rsscast

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.media.SoundPool
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.ForwardingSimpleBasePlayer
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import java.io.ByteArrayOutputStream
import java.io.File
import android.media.AudioAttributes as SystemAudioAttributes

/** Plays one post at a time, remembers the place in each, and goes on to the next. */
@OptIn(UnstableApi::class)
class PlaybackService : MediaSessionService() {
    private lateinit var player: ExoPlayer
    private lateinit var session: MediaSession
    private lateinit var sounds: SoundPool
    private val library get() = app.library
    private val main = Handler(Looper.getMainLooper())
    private var post: Post? = null
    private var chime = 0
    private var shownVisual = -1
    private var lastPosition = -1L
    private var savedAt = 0L

    /**
     * Next and previous (headphones, lock screen) move by section. The commands are part of the
     * player's state because it would otherwise stop offering them whenever the post changes.
     */
    private inner class SectionPlayer(private val p: Player) : ForwardingSimpleBasePlayer(p) {
        override fun getState(): State = super.getState().let { s ->
            s.buildUpon().setAvailableCommands(s.availableCommands.buildUpon().addAll(COMMAND_SEEK_TO_NEXT, COMMAND_SEEK_TO_PREVIOUS).build()).build()
        }
        override fun handleSeek(index: Int, position: Long, command: Int): ListenableFuture<*> {
            if (between && command == COMMAND_SEEK_TO_NEXT) { onward(play = p.playWhenReady); return Futures.immediateVoidFuture() }
            if (between) return super.handleSeek(index, if (command == COMMAND_SEEK_TO_PREVIOUS) 0 else position, command)
            val now = p.currentPosition
            val to = when (command) {
                COMMAND_SEEK_TO_NEXT -> post?.let { it.nextSection(now).coerceAtMost(it.durationMs - 1) }
                COMMAND_SEEK_TO_PREVIOUS -> post?.previousSection(now)
                else -> return super.handleSeek(index, position, command)
            }
            if (to != null) { app.log.add("section: ${clock(now)} to ${clock(to)}"); p.seekTo(to) }
            return Futures.immediateVoidFuture()
        }
    }

    /** The app names a post by its id; only one that's downloaded can be played. */
    private val callback = object : MediaSession.Callback {
        override fun onSetMediaItems(s: MediaSession, c: MediaSession.ControllerInfo, items: MutableList<MediaItem>, index: Int, position: Long): ListenableFuture<MediaSession.MediaItemsWithStartPosition> =
            items.firstOrNull()?.let { take(it.mediaId) } ?: Futures.immediateFailedFuture(IllegalArgumentException("no such post"))

        override fun onPlaybackResumption(s: MediaSession, c: MediaSession.ControllerInfo): ListenableFuture<MediaSession.MediaItemsWithStartPosition> =
            (library.current?.takeIf { !library.isHeard(it) } ?: library.next(null)?.id)?.let { take(it) } ?: Futures.immediateFailedFuture(IllegalStateException("nothing to play"))

        private fun take(id: String) = prepare(id)?.let { (item, at) -> Futures.immediateFuture(MediaSession.MediaItemsWithStartPosition(listOf(item), 0, at)) }
    }

    private val screen = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) =
            app.log.add((if (i.action == Intent.ACTION_SCREEN_ON) "screen on" else "screen off") + " at ${clock(player.currentPosition)}, playing=${player.isPlaying}")
    }

    override fun onCreate() {
        super.onCreate()
        player = ExoPlayer.Builder(this)
            .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_SPEECH).build(), true)
            .setHandleAudioBecomingNoisy(true)
            .setWakeMode(C.WAKE_MODE_LOCAL)
            .setSeekBackIncrementMs(15_000).setSeekForwardIncrementMs(30_000)
            .build()
        player.setPlaybackSpeed(app.settings.speed)
        player.addListener(object : Player.Listener {
            override fun onIsPlayingChanged(playing: Boolean) {
                app.log.add((if (playing) "playing" else "stopped (state=${player.playbackState}, wanted=${player.playWhenReady}, suppressed=${player.playbackSuppressionReason})") + " at ${clock(player.currentPosition)}")
                save()
            }
            override fun onPlaybackStateChanged(state: Int) { if (state == Player.STATE_ENDED && post != null) ended() }
            override fun onPositionDiscontinuity(old: Player.PositionInfo, new: Player.PositionInfo, reason: Int) {
                // Opening another post: keep the place in the one being left.
                val left = old.mediaItem?.mediaId ?: return
                if (left != new.mediaItem?.mediaId) library.setPosition(left, old.positionMs)
            }
            override fun onPlayerError(e: PlaybackException) = app.log.add("ERROR ${e.errorCodeName}: ${e.cause ?: e.message}")
        })
        library.current?.takeIf { !library.isHeard(it) }?.let { load(it, play = false) }
        library.onSkipped = { id -> main.post { if (id == post?.id) onward(play = player.playWhenReady) } }

        sounds = SoundPool.Builder().setMaxStreams(1).setAudioAttributes(
            SystemAudioAttributes.Builder().setUsage(SystemAudioAttributes.USAGE_MEDIA).setContentType(SystemAudioAttributes.CONTENT_TYPE_SONIFICATION).build()).build()
        chime = sounds.load(this, R.raw.chime, 1)
        val open = PendingIntent.getActivity(this, 0, Intent(this, PlayerActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE)
        session = MediaSession.Builder(this, SectionPlayer(player)).setCallback(callback).setSessionActivity(open).build()
        registerReceiver(screen, IntentFilter(Intent.ACTION_SCREEN_ON).apply { addAction(Intent.ACTION_SCREEN_OFF) })
        main.post(tick)
    }

    /** Makes a post the current one and says where to start. */
    private fun prepare(id: String): Pair<MediaItem, Long>? {
        val p = library.open(id) ?: return null
        save()
        post = p
        library.current = id
        lastPosition = -1; shownVisual = -1
        app.log.add("opened $id at ${clock(library.position(id))}")
        return item(p, null) to library.position(id).let { if (it >= p.durationMs - 5000) 0 else it }
    }

    private fun load(id: String, play: Boolean): Boolean {
        val (item, at) = prepare(id) ?: return false
        player.setMediaItem(item, at)
        player.prepare()
        player.playWhenReady = play
        return true
    }

    private val between get() = player.currentMediaItem?.mediaId == BETWEEN

    /**
     * A post is followed by a closing sound with silence around it, so that the next one doesn't
     * seem to be its next paragraph. The player plays it like a post: were it to stop and wait
     * instead, Android could end the service while the screen is off.
     */
    internal fun ended() {
        if (between) return onward(play = true)
        val p = post ?: return
        if (!library.isHeard(p.id)) { library.finished(p.id, p.durationMs); app.schedule.now() }
        val next = library.next(p.id)
        val about = MediaMetadata.Builder().setTitle(next?.let { "Next: ${it.title}" } ?: "That was the last post").setArtist(next?.feed ?: p.feed).build()
        player.setMediaItem(MediaItem.Builder().setMediaId(BETWEEN).setUri("android.resource://$packageName/${R.raw.between}").setMediaMetadata(about).build())
        player.prepare()
        player.playWhenReady = true
    }

    private fun onward(play: Boolean) {
        val next = library.next(post?.id)
        if (next != null && load(next.id, play)) return
        app.log.add("nothing left to play")
        post = null
        library.current = null
        player.clearMediaItems()
    }

    private val tick = object : Runnable { override fun run() { if (player.currentMediaItem?.mediaId == post?.id) at(player.currentPosition, player.isPlaying); main.postDelayed(this, 200) } }

    /** Called five times a second with where the audio is. */
    internal fun at(position: Long, playing: Boolean) {
        val p = post ?: return
        val visual = p.visualAt(position)
        if (playing) {
            // Chime only when playback runs into something, not when a skip lands beyond it.
            if (visual >= 0 && lastPosition in 0 until p.visuals[visual].t && position - lastPosition < 2000 && app.settings.chime) sounds.play(chime, 1f, 1f, 1, 0, 1f)
            if (position >= p.finishLine && !library.isHeard(p.id)) { app.log.add("finished ${p.id}"); library.finished(p.id, position); app.schedule.now() }
            if (System.currentTimeMillis() - savedAt > 5000) save()
        }
        lastPosition = position
        if (visual != shownVisual) {
            shownVisual = visual
            // Same audio, new picture: the player keeps going and the lock screen's artwork changes.
            if (player.mediaItemCount > 0) player.replaceMediaItem(0, item(p, p.visuals.take(visual + 1).lastOrNull { it.kind == "image" }?.file))
        }
    }

    private fun item(p: Post, image: String?): MediaItem {
        val m = MediaMetadata.Builder().setTitle(p.title).setArtist(p.feed)
        image?.let { Pictures.load(File(library.directory(p.id), it), 640) }?.let { b ->
            m.setArtworkData(ByteArrayOutputStream().also { b.compress(Bitmap.CompressFormat.JPEG, 85, it) }.toByteArray(), MediaMetadata.PICTURE_TYPE_FRONT_COVER)
        }
        return MediaItem.Builder().setMediaId(p.id).setUri(Uri.fromFile(File(library.directory(p.id), Library.AUDIO))).setMediaMetadata(m.build()).build()
    }

    private fun save() {
        savedAt = System.currentTimeMillis()
        val p = post ?: return
        if (player.currentMediaItem?.mediaId == p.id) library.setPosition(p.id, player.currentPosition)
    }

    override fun onGetSession(info: MediaSession.ControllerInfo) = session

    override fun onTaskRemoved(rootIntent: Intent?) { if (!player.isPlaying) stopSelf() }

    override fun onDestroy() {
        save(); app.log.add("service ended")
        library.onSkipped = null
        main.removeCallbacks(tick); unregisterReceiver(screen)
        session.release(); player.release(); sounds.release()
        super.onDestroy()
    }

    internal companion object { const val BETWEEN = "between" }
}
