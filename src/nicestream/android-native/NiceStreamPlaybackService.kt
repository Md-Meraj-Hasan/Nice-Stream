package com.nicestream.audio

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.MediaSessionCompat
import android.support.v4.media.session.PlaybackStateCompat
import androidx.core.app.NotificationCompat
import androidx.media.app.NotificationCompat.MediaStyle
import java.net.URL
import java.util.concurrent.Executors

class NiceStreamPlaybackService : Service() {

    companion object {
        const val CHANNEL_ID = "nicestream_media_channel"
        const val NOTIFICATION_ID = 4107

        const val ACTION_UPDATE = "com.nicestream.audio.ACTION_UPDATE"
        const val ACTION_STATE = "com.nicestream.audio.ACTION_STATE"
        const val ACTION_PLAY = "com.nicestream.audio.ACTION_PLAY"
        const val ACTION_PAUSE = "com.nicestream.audio.ACTION_PAUSE"
        const val ACTION_PREV = "com.nicestream.audio.ACTION_PREV"
        const val ACTION_NEXT = "com.nicestream.audio.ACTION_NEXT"
        const val ACTION_STOP = "com.nicestream.audio.ACTION_STOP"

        var onMediaAction: ((action: String, seekMs: Long) -> Unit)? = null
    }

    private lateinit var mediaSession: MediaSessionCompat
    private var wakeLock: PowerManager.WakeLock? = null
    private val imageExecutor = Executors.newSingleThreadExecutor()

    private var title = "NiceStream"
    private var artist = "Ad-Free MP3"
    private var album = "NiceStream"
    private var artworkUrl = ""
    private var cachedArtworkUrl = ""
    private var cachedBitmap: Bitmap? = null
    private var durationMs = 0L
    private var positionMs = 0L
    private var isPlaying = false

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()

        val pm = getSystemService(POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "NiceStream::PlaybackLock").apply {
            setReferenceCounted(false)
        }

        mediaSession = MediaSessionCompat(this, "NiceStreamMediaSession").apply {
            setCallback(object : MediaSessionCompat.Callback() {
                override fun onPlay() {
                    onMediaAction?.invoke("play", -1L)
                }

                override fun onPause() {
                    onMediaAction?.invoke("pause", -1L)
                }

                override fun onSkipToPrevious() {
                    onMediaAction?.invoke("prev", -1L)
                }

                override fun onSkipToNext() {
                    onMediaAction?.invoke("next", -1L)
                }

                override fun onSeekTo(pos: Long) {
                    positionMs = pos.coerceAtLeast(0L)
                    updateSessionState()
                    onMediaAction?.invoke("seek", positionMs)
                }

                override fun onStop() {
                    onMediaAction?.invoke("stop", -1L)
                    stopForeground(STOP_FOREGROUND_REMOVE)
                    stopSelf()
                }
            })
            isActive = true
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_UPDATE -> {
                title = intent.getStringExtra("title") ?: title
                artist = intent.getStringExtra("artist") ?: artist
                album = intent.getStringExtra("album") ?: album
                val newArt = intent.getStringExtra("artworkUrl").orEmpty()
                durationMs = intent.getLongExtra("durationMs", durationMs).coerceAtLeast(0L)
                positionMs = intent.getLongExtra("positionMs", positionMs).coerceAtLeast(0L)
                isPlaying = intent.getBooleanExtra("isPlaying", isPlaying)
                if (newArt != artworkUrl) {
                    artworkUrl = newArt
                    loadArtworkAsync(newArt)
                }
                updateWakeLock()
                updateSessionMetadata()
                updateSessionState()
                startForeground(NOTIFICATION_ID, buildNotification())
            }
            ACTION_STATE -> {
                durationMs = intent.getLongExtra("durationMs", durationMs).coerceAtLeast(0L)
                positionMs = intent.getLongExtra("positionMs", positionMs).coerceAtLeast(0L)
                isPlaying = intent.getBooleanExtra("isPlaying", isPlaying)
                updateWakeLock()
                updateSessionMetadata()
                updateSessionState()
                val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
                nm.notify(NOTIFICATION_ID, buildNotification())
            }
            ACTION_PLAY -> onMediaAction?.invoke("play", -1L)
            ACTION_PAUSE -> onMediaAction?.invoke("pause", -1L)
            ACTION_PREV -> onMediaAction?.invoke("prev", -1L)
            ACTION_NEXT -> onMediaAction?.invoke("next", -1L)
            ACTION_STOP -> {
                onMediaAction?.invoke("stop", -1L)
                releaseWakeLock()
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
        }
        return START_STICKY
    }

    private fun updateWakeLock() {
        val lock = wakeLock ?: return
        if (isPlaying) {
            if (!lock.isHeld) lock.acquire(4 * 60 * 60 * 1000L)
        } else {
            if (lock.isHeld) lock.release()
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Exception) {}
    }

    private fun loadArtworkAsync(url: String) {
        if (url.isBlank() || !url.startsWith("https://")) {
            cachedArtworkUrl = ""
            cachedBitmap = null
            return
        }
        imageExecutor.execute {
            try {
                val bmp = URL(url).openStream().use { BitmapFactory.decodeStream(it) }
                if (bmp != null && url == artworkUrl) {
                    cachedArtworkUrl = url
                    cachedBitmap = bmp
                    updateSessionMetadata()
                    val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
                    nm.notify(NOTIFICATION_ID, buildNotification())
                }
            } catch (_: Exception) {}
        }
    }

    private fun updateSessionMetadata() {
        val builder = MediaMetadataCompat.Builder()
            .putString(MediaMetadataCompat.METADATA_KEY_TITLE, title)
            .putString(MediaMetadataCompat.METADATA_KEY_ARTIST, artist)
            .putString(MediaMetadataCompat.METADATA_KEY_ALBUM, album)
            .putLong(MediaMetadataCompat.METADATA_KEY_DURATION, durationMs)
        if (cachedArtworkUrl == artworkUrl && cachedBitmap != null) {
            builder.putBitmap(MediaMetadataCompat.METADATA_KEY_ALBUM_ART, cachedBitmap)
        }
        mediaSession.setMetadata(builder.build())
    }

    private fun updateSessionState() {
        val actions =
            PlaybackStateCompat.ACTION_PLAY or
            PlaybackStateCompat.ACTION_PAUSE or
            PlaybackStateCompat.ACTION_PLAY_PAUSE or
            PlaybackStateCompat.ACTION_SKIP_TO_PREVIOUS or
            PlaybackStateCompat.ACTION_SKIP_TO_NEXT or
            PlaybackStateCompat.ACTION_SEEK_TO or
            PlaybackStateCompat.ACTION_STOP

        val state = if (isPlaying) PlaybackStateCompat.STATE_PLAYING else PlaybackStateCompat.STATE_PAUSED
        val speed = if (isPlaying) 1.0f else 0.0f
        mediaSession.setPlaybackState(
            PlaybackStateCompat.Builder()
                .setActions(actions)
                .setState(state, positionMs, speed)
                .build()
        )
    }

    private fun servicePendingIntent(action: String, code: Int): PendingIntent {
        val intent = Intent(this, NiceStreamPlaybackService::class.java).apply { this.action = action }
        return PendingIntent.getService(
            this,
            code,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun buildNotification(): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val contentIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val playPauseAction = if (isPlaying) {
            NotificationCompat.Action(
                android.R.drawable.ic_media_pause,
                "Pause",
                servicePendingIntent(ACTION_PAUSE, 2)
            )
        } else {
            NotificationCompat.Action(
                android.R.drawable.ic_media_play,
                "Play",
                servicePendingIntent(ACTION_PLAY, 2)
            )
        }

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(title)
            .setContentText(artist)
            .setSubText(album)
            .setContentIntent(contentIntent)
            .setOnlyAlertOnce(true)
            .setOngoing(isPlaying)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .addAction(
                android.R.drawable.ic_media_previous,
                "Previous",
                servicePendingIntent(ACTION_PREV, 1)
            )
            .addAction(playPauseAction)
            .addAction(
                android.R.drawable.ic_media_next,
                "Next",
                servicePendingIntent(ACTION_NEXT, 3)
            )
            .setStyle(
                MediaStyle()
                    .setMediaSession(mediaSession.sessionToken)
                    .setShowActionsInCompactView(0, 1, 2)
            )

        if (cachedArtworkUrl == artworkUrl && cachedBitmap != null) {
            builder.setLargeIcon(cachedBitmap)
        }
        return builder.build()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "NiceStream Audio Playback",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Shows current song, play/pause, next/previous, and seek bar"
                setShowBadge(false)
            }
            val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
            nm.createNotificationChannel(channel)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        releaseWakeLock()
        mediaSession.isActive = false
        mediaSession.release()
        imageExecutor.shutdownNow()
        super.onDestroy()
    }
}
