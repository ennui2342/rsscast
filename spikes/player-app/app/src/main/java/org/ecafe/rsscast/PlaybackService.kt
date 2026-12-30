package org.ecafe.rsscast

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.media.AudioAttributes as SysAudioAttributes
import android.media.SoundPool
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import java.io.ByteArrayOutputStream

@OptIn(UnstableApi::class)
class PlaybackService : MediaSessionService() {
    private lateinit var post: Post
    private lateinit var player: ExoPlayer
    private lateinit var session: MediaSession
    private lateinit var sounds: SoundPool
    private var chime = 0
    private var shownImage = 0
    private var lastPos = -1L
    private var lastSave = 0L
    private val main = Handler(Looper.getMainLooper())

    /** Next and previous (headphones, lock screen) move by section. */
    private inner class SectionPlayer(p: Player) : ForwardingPlayer(p) {
        private val extra = intArrayOf(COMMAND_SEEK_TO_NEXT, COMMAND_SEEK_TO_PREVIOUS)
        override fun getAvailableCommands(): Player.Commands = super.getAvailableCommands().buildUpon().addAll(*extra).build()
        override fun isCommandAvailable(command: Int) = command in extra || super.isCommandAvailable(command)
        override fun seekToNext() { Store.log(this@PlaybackService, "next section from ${clock(currentPosition)}"); seekTo(post.nextSection(currentPosition).coerceAtMost(post.durationMs - 1)) }
        override fun seekToPrevious() { Store.log(this@PlaybackService, "previous section from ${clock(currentPosition)}"); seekTo(post.previousSection(currentPosition)) }
    }

    private val screen = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            Store.log(c, (if (i.action == Intent.ACTION_SCREEN_ON) "screen on" else "screen off") + " at ${clock(player.currentPosition)}, playing=${player.isPlaying}, image=$shownImage")
        }
    }

    override fun onCreate() {
        super.onCreate()
        post = Post.load(this)
        player = ExoPlayer.Builder(this)
            .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_SPEECH).build(), true)
            .setHandleAudioBecomingNoisy(true)
            .setWakeMode(C.WAKE_MODE_LOCAL)
            .setSeekBackIncrementMs(15_000).setSeekForwardIncrementMs(30_000)
            .build()
        player.setMediaItem(item(null), Store.position(this).let { if (it >= post.durationMs - 5000) 0 else it })
        player.setPlaybackSpeed(Store.speed(this))
        player.addListener(object : Player.Listener {
            override fun onIsPlayingChanged(playing: Boolean) {
                Store.log(this@PlaybackService, (if (playing) "playing" else "stopped (state=${player.playbackState}, wanted=${player.playWhenReady}, suppressed=${player.playbackSuppressionReason})") + " at ${clock(player.currentPosition)}")
                save()
            }
            override fun onPlayerError(e: PlaybackException) = Store.log(this@PlaybackService, "ERROR ${e.errorCodeName}: ${e.message}")
        })
        player.prepare()
        sounds = SoundPool.Builder().setMaxStreams(1).setAudioAttributes(
            SysAudioAttributes.Builder().setUsage(SysAudioAttributes.USAGE_MEDIA).setContentType(SysAudioAttributes.CONTENT_TYPE_SONIFICATION).build()).build()
        chime = sounds.load(this, R.raw.chime, 1)
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        session = MediaSession.Builder(this, SectionPlayer(player)).setSessionActivity(open).build()
        registerReceiver(screen, IntentFilter(Intent.ACTION_SCREEN_ON).apply { addAction(Intent.ACTION_SCREEN_OFF) })
        main.post(tick)
    }

    private val tick = object : Runnable {
        override fun run() {
            val pos = player.currentPosition
            val image = post.imageAt(pos)
            if (player.isPlaying) {
                // Chime only when playback runs into an image, not when a skip lands beyond one.
                if (image != null && lastPos in 0 until image.t && pos - lastPos < 2000 && Store.chime(this@PlaybackService)) sounds.play(chime, 1f, 1f, 1, 0, 1f)
                if (System.currentTimeMillis() - lastSave > 5000) save()
            }
            lastPos = pos
            if ((image?.image ?: 0) != shownImage) {
                shownImage = image?.image ?: 0
                // Same audio, new picture: the player keeps going and the lock screen's artwork changes.
                player.replaceMediaItem(0, item(shownImage.takeIf { it > 0 }))
            }
            main.postDelayed(this, 200)
        }
    }

    private fun item(image: Int?): MediaItem {
        val m = MediaMetadata.Builder().setTitle(post.title).setArtist(post.source)
        if (image != null) {
            val b = Post.bitmap(this, image)
            val s = 640f / maxOf(b.width, b.height)
            val small = Bitmap.createScaledBitmap(b, (b.width * s).toInt().coerceAtLeast(1), (b.height * s).toInt().coerceAtLeast(1), true)
            m.setArtworkData(ByteArrayOutputStream().also { small.compress(Bitmap.CompressFormat.JPEG, 85, it) }.toByteArray(), MediaMetadata.PICTURE_TYPE_FRONT_COVER)
        }
        return MediaItem.Builder().setMediaId("post").setUri(Post.AUDIO).setMediaMetadata(m.build()).build()
    }

    private fun save() { lastSave = System.currentTimeMillis(); Store.position(this, player.currentPosition) }

    override fun onGetSession(info: MediaSession.ControllerInfo) = session

    override fun onTaskRemoved(rootIntent: Intent?) { if (!player.isPlaying) stopSelf() }

    override fun onDestroy() {
        save(); Store.log(this, "service ended at ${clock(player.currentPosition)}")
        main.removeCallbacks(tick); unregisterReceiver(screen)
        session.release(); player.release(); sounds.release()
        super.onDestroy()
    }
}
