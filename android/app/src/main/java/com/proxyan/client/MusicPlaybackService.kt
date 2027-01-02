package com.proxyan.client

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import java.util.concurrent.CopyOnWriteArraySet

object MusicController {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val listeners = CopyOnWriteArraySet<() -> Unit>()

    var selectedCategory: String = "radio"
    var searchQuery: String = ""
    var tracks: List<MusicTrack> = SharedStore.defaultAdFreeRadioStations
    var queue: List<MusicTrack> = SharedStore.defaultAdFreeRadioStations
    var currentTrack: MusicTrack? = null
    var isPlaying: Boolean = false
    var isLoading: Boolean = false
    var errorMessage: String = ""
    var repeatOne: Boolean = false
    var shuffleEnabled: Boolean = false
    var autoplayRelated: Boolean = true
    var stopAfterCurrentTrack: Boolean = false
    var playbackSpeed: Double = 1.0
    var currentTimeSec: Double = 0.0
    var durationSec: Double = 0.0

    var lyricsResult: LyricsResult? = null
    var isLoadingLyrics: Boolean = false
    var lyricsError: String = ""
    var showLyricsPanel: Boolean = false
    var isImportingPlaylist: Boolean = false

    // Custom sleep timer (supports both minutes and hours)
    var sleepRemainingSeconds: Int = 0
    var customSleepAmount: String = "30"
    var customSleepUnitHours: Boolean = false
    private var sleepRunnable: Runnable? = null

    var webPlayCallback: ((String) -> Unit)? = null
    var webPauseCallback: (() -> Unit)? = null
    var webResumeCallback: (() -> Unit)? = null
    var webStopCallback: (() -> Unit)? = null
    var webSeekCallback: ((Double) -> Unit)? = null
    var webSpeedCallback: ((Double) -> Unit)? = null

    fun addListener(l: () -> Unit) { listeners.add(l) }
    fun removeListener(l: () -> Unit) { listeners.remove(l) }

    fun notifyChanged() {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            listeners.forEach { try { it() } catch (_: Throwable) {} }
        } else {
            mainHandler.post {
                listeners.forEach { try { it() } catch (_: Throwable) {} }
            }
        }
    }

    fun formatCountdown(seconds: Int): String {
        val s = maxOf(0, seconds)
        val h = s / 3600
        val m = (s % 3600) / 60
        val sec = s % 60
        return if (h > 0) String.format(java.util.Locale.US, "%02d:%02d:%02d", h, m, sec)
        else String.format(java.util.Locale.US, "%02d:%02d", m, sec)
    }

    fun playTrack(context: Context, track: MusicTrack, list: List<MusicTrack>? = null) {
        if (!list.isNullOrEmpty()) {
            queue = list
        } else if (queue.none { it.id == track.id }) {
            queue = queue + track
        }
        currentTrack = track
        isPlaying = true
        currentTimeSec = 0.0
        durationSec = 0.0
        errorMessage = ""
        try { SharedStore.recordMusicRecent(track) } catch (_: Throwable) {}

        if (track.isLiveRadio) {
            webStopCallback?.invoke()
            MusicPlaybackService.startRadio(context, track.title, track.channel, track.streamUrl)
        } else {
            MusicPlaybackService.startWebKeepAlive(context, track.title, track.channel)
            webPlayCallback?.invoke(track.videoId)
        }
        if (showLyricsPanel) loadLyricsForCurrent() else { lyricsResult = null; lyricsError = "" }
        notifyChanged()
    }

    fun togglePlayPause(context: Context) {
        if (isPlaying) pause(context) else resume(context)
    }

    fun pause(context: Context) {
        isPlaying = false
        if (currentTrack?.isLiveRadio == true) {
            MusicPlaybackService.pauseRadio(context)
        } else {
            webPauseCallback?.invoke()
            MusicPlaybackService.updateMeta(context, currentTrack?.title ?: "Proxyan Music", "Đã tạm dừng")
        }
        notifyChanged()
    }

    fun resume(context: Context) {
        val cur = currentTrack ?: queue.firstOrNull() ?: tracks.firstOrNull() ?: return
        if (currentTrack == null) {
            playTrack(context, cur)
            return
        }
        isPlaying = true
        if (cur.isLiveRadio) {
            MusicPlaybackService.resumeRadio(context)
        } else {
            webResumeCallback?.invoke()
            MusicPlaybackService.startWebKeepAlive(context, cur.title, cur.channel)
        }
        notifyChanged()
    }

    fun stopAll(context: Context) {
        isPlaying = false
        stopAfterCurrentTrack = false
        webStopCallback?.invoke()
        cancelSleepTimer()
        MusicPlaybackService.stop(context)
        notifyChanged()
    }

    fun seekTo(sec: Double) {
        val clamped = maxOf(0.0, sec)
        currentTimeSec = clamped
        webSeekCallback?.invoke(clamped)
        notifyChanged()
    }

    fun applyPlaybackSpeed(speed: Double) {
        playbackSpeed = speed
        webSpeedCallback?.invoke(speed)
        notifyChanged()
    }

    fun addToPlayNext(track: MusicTrack) {
        val mutable = queue.filter { it.id != track.id }.toMutableList()
        val cur = currentTrack
        val idx = if (cur != null) mutable.indexOfFirst { it.id == cur.id } else -1
        if (idx >= 0) mutable.add(minOf(idx + 1, mutable.size), track) else mutable.add(0, track)
        queue = mutable
        notifyChanged()
    }

    fun loadLyricsForCurrent() {
        val cur = currentTrack ?: return
        isLoadingLyrics = true
        lyricsError = ""
        lyricsResult = null
        notifyChanged()
        NetworkChecker.fetchLyrics(cur.title, cur.channel) { res ->
            isLoadingLyrics = false
            res.onSuccess { lyricsResult = it }.onFailure { lyricsError = it.localizedMessage ?: "Không tìm thấy lời" }
            notifyChanged()
        }
    }

    fun playNext(context: Context, fromEnded: Boolean = false) {
        if (fromEnded && stopAfterCurrentTrack) {
            stopAfterCurrentTrack = false
            stopAll(context)
            return
        }
        if (queue.isEmpty()) return
        val cur = currentTrack
        if (repeatOne && cur != null) {
            playTrack(context, cur)
            return
        }
        if (shuffleEnabled && queue.size > 1) {
            val cands = queue.filter { it.id != cur?.id }
            if (cands.isNotEmpty()) {
                playTrack(context, cands.random())
                return
            }
        }
        val idx = if (cur != null) queue.indexOfFirst { it.id == cur.id } else -1
        val isLast = (idx == queue.size - 1)
        val apiKey = SharedStore.youtubeApiKey
        if (fromEnded && isLast && cur != null && autoplayRelated && !cur.isLiveRadio && apiKey.isNotBlank()) {
            val q = "${cur.title} ${cur.channel}"
            NetworkChecker.fetchYoutubeMusic(apiKey, q) { res ->
                res.onSuccess { related ->
                    val existingIds = queue.map { it.id }.toSet()
                    val fresh = related.filter { !existingIds.contains(it.id) }
                    if (fresh.isNotEmpty()) {
                        queue = queue + fresh.take(8)
                        playTrack(context, fresh[0])
                        return@fetchYoutubeMusic
                    }
                    playTrack(context, queue[0])
                }.onFailure {
                    playTrack(context, queue[0])
                }
            }
            return
        }
        val next = queue[(idx + 1).mod(queue.size)]
        playTrack(context, next)
    }

    fun playPrevious(context: Context) {
        if (queue.isEmpty()) return
        val cur = currentTrack
        val idx = if (cur != null) queue.indexOfFirst { it.id == cur.id } else 0
        val prev = queue[(idx - 1).mod(queue.size)]
        playTrack(context, prev)
    }

    fun startSleepTimer(context: Context, minutes: Int) {
        val app = context.applicationContext
        val secs = (minutes * 60).coerceIn(60, 24 * 3600)
        sleepRunnable?.let { mainHandler.removeCallbacks(it) }
        sleepRemainingSeconds = secs
        val r = object : Runnable {
            override fun run() {
                if (sleepRemainingSeconds <= 1) {
                    sleepRemainingSeconds = 0
                    sleepRunnable = null
                    stopAll(app)
                    return
                }
                sleepRemainingSeconds--
                notifyChanged()
                mainHandler.postDelayed(this, 1000L)
            }
        }
        sleepRunnable = r
        mainHandler.postDelayed(r, 1000L)
        notifyChanged()
    }

    fun startCustomSleepTimer(context: Context) {
        val raw = customSleepAmount.trim().replace(",", ".")
        val v = raw.toDoubleOrNull()
        if (v == null || v <= 0.0) {
            errorMessage = "Nhập số phút hoặc giờ hợp lệ (> 0)."
            notifyChanged()
            return
        }
        val mins = if (customSleepUnitHours) kotlin.math.round(v * 60.0).toInt() else kotlin.math.round(v).toInt()
        errorMessage = ""
        startSleepTimer(context, maxOf(1, mins))
    }

    fun cancelSleepTimer() {
        sleepRunnable?.let { mainHandler.removeCallbacks(it) }
        sleepRunnable = null
        sleepRemainingSeconds = 0
        notifyChanged()
    }
}

class MusicPlaybackService : Service() {
    companion object {
        const val CHANNEL_ID = "proxyan_music_channel"
        const val NOTIF_ID = 2002
        const val ACTION_PLAY_RADIO = "com.proxyan.music.PLAY_RADIO"
        const val ACTION_WEB_KEEPALIVE = "com.proxyan.music.WEB_KEEPALIVE"
        const val ACTION_TOGGLE = "com.proxyan.music.TOGGLE"
        const val ACTION_PAUSE_RADIO = "com.proxyan.music.PAUSE_RADIO"
        const val ACTION_RESUME_RADIO = "com.proxyan.music.RESUME_RADIO"
        const val ACTION_NEXT = "com.proxyan.music.NEXT"
        const val ACTION_STOP = "com.proxyan.music.STOP"
        const val ACTION_UPDATE_META = "com.proxyan.music.UPDATE_META"

        fun startRadio(ctx: Context, title: String, subtitle: String, url: String) {
            val i = Intent(ctx, MusicPlaybackService::class.java).apply {
                action = ACTION_PLAY_RADIO
                putExtra("title", title)
                putExtra("subtitle", subtitle)
                putExtra("url", url)
            }
            ContextCompat.startForegroundService(ctx, i)
        }

        fun startWebKeepAlive(ctx: Context, title: String, subtitle: String) {
            val i = Intent(ctx, MusicPlaybackService::class.java).apply {
                action = ACTION_WEB_KEEPALIVE
                putExtra("title", title)
                putExtra("subtitle", subtitle)
            }
            ContextCompat.startForegroundService(ctx, i)
        }

        fun pauseRadio(ctx: Context) {
            ctx.startService(Intent(ctx, MusicPlaybackService::class.java).setAction(ACTION_PAUSE_RADIO))
        }

        fun resumeRadio(ctx: Context) {
            ctx.startService(Intent(ctx, MusicPlaybackService::class.java).setAction(ACTION_RESUME_RADIO))
        }

        fun updateMeta(ctx: Context, title: String, subtitle: String) {
            try {
                ctx.startService(Intent(ctx, MusicPlaybackService::class.java).apply {
                    action = ACTION_UPDATE_META
                    putExtra("title", title)
                    putExtra("subtitle", subtitle)
                })
            } catch (_: Throwable) {}
        }

        fun stop(ctx: Context) {
            try { ctx.stopService(Intent(ctx, MusicPlaybackService::class.java)) } catch (_: Throwable) {}
        }
    }

    private var mediaPlayer: MediaPlayer? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var currentTitle: String = "Proxyan Music"
    private var currentSubtitle: String = "Đang phát nhạc nền"
    private var noisyReceiverRegistered: Boolean = false
    private val noisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY && MusicController.isPlaying) {
                MusicController.togglePlayPause(this@MusicPlaybackService)
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createChannel()
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
            wakeLock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Proxyan::MusicWakeLock")?.apply {
                setReferenceCounted(false)
            }
        } catch (_: Throwable) {}
        try {
            ContextCompat.registerReceiver(
                this,
                noisyReceiver,
                IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY),
                ContextCompat.RECEIVER_NOT_EXPORTED
            )
            noisyReceiverRegistered = true
        } catch (_: Throwable) {}
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_PLAY_RADIO -> {
                currentTitle = intent.getStringExtra("title") ?: "Radio Không QC"
                currentSubtitle = intent.getStringExtra("subtitle") ?: "Đang phát nền"
                val url = intent.getStringExtra("url") ?: ""
                acquireWakeLock()
                startForegroundCompat(buildNotif(currentTitle, currentSubtitle))
                playStream(url)
            }
            ACTION_WEB_KEEPALIVE -> {
                releasePlayer()
                currentTitle = intent.getStringExtra("title") ?: "YouTube Music"
                currentSubtitle = intent.getStringExtra("subtitle") ?: "Đang phát nền"
                acquireWakeLock()
                startForegroundCompat(buildNotif(currentTitle, currentSubtitle))
            }
            ACTION_PAUSE_RADIO -> {
                try { mediaPlayer?.pause() } catch (_: Throwable) {}
                updateNotif(currentTitle, "Đã tạm dừng")
            }
            ACTION_RESUME_RADIO -> {
                try { mediaPlayer?.start() } catch (_: Throwable) {}
                updateNotif(currentTitle, currentSubtitle)
            }
            ACTION_TOGGLE -> {
                MusicController.togglePlayPause(this)
            }
            ACTION_NEXT -> {
                MusicController.playNext(this)
            }
            ACTION_UPDATE_META -> {
                currentTitle = intent.getStringExtra("title") ?: currentTitle
                currentSubtitle = intent.getStringExtra("subtitle") ?: currentSubtitle
                updateNotif(currentTitle, currentSubtitle)
            }
            ACTION_STOP -> {
                MusicController.isPlaying = false
                MusicController.webStopCallback?.invoke()
                MusicController.notifyChanged()
                releasePlayer()
                releaseWakeLock()
                try { stopForeground(true) } catch (_: Throwable) {}
                stopSelf()
                return START_NOT_STICKY
            }
        }
        return START_STICKY
    }

    private fun playStream(url: String) {
        releasePlayer()
        if (url.isBlank()) return
        try {
            val mp = MediaPlayer().apply {
                setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build()
                )
                setDataSource(url)
                setOnPreparedListener {
                    try { it.start() } catch (_: Throwable) {}
                    MusicController.isPlaying = true
                    MusicController.notifyChanged()
                }
                setOnErrorListener { _, _, _ ->
                    MusicController.errorMessage = "Không phát được luồng Radio này (kiểm tra mạng)."
                    MusicController.isPlaying = false
                    MusicController.notifyChanged()
                    true
                }
                prepareAsync()
            }
            mediaPlayer = mp
        } catch (t: Throwable) {
            MusicController.errorMessage = "Lỗi phát Radio: ${t.localizedMessage}"
            MusicController.isPlaying = false
            MusicController.notifyChanged()
        }
    }

    private fun releasePlayer() {
        try { mediaPlayer?.stop() } catch (_: Throwable) {}
        try { mediaPlayer?.release() } catch (_: Throwable) {}
        mediaPlayer = null
    }

    private fun acquireWakeLock() {
        try {
            if (wakeLock?.isHeld == false) wakeLock?.acquire(4 * 60 * 60 * 1000L)
        } catch (_: Throwable) {}
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Throwable) {}
    }

    override fun onDestroy() {
        if (noisyReceiverRegistered) {
            try { unregisterReceiver(noisyReceiver) } catch (_: Throwable) {}
            noisyReceiverRegistered = false
        }
        releasePlayer()
        releaseWakeLock()
        super.onDestroy()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= 26) {
            val mgr = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (mgr.getNotificationChannel(CHANNEL_ID) == null) {
                val ch = NotificationChannel(CHANNEL_ID, "Proxyan Music", NotificationManager.IMPORTANCE_LOW).apply {
                    description = "Phát nhạc nền khi tắt màn hình"
                    setShowBadge(false)
                }
                mgr.createNotificationChannel(ch)
            }
        }
    }

    private fun buildNotif(title: String, subtitle: String): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("open_tab", 3)
        }
        val openPi = PendingIntent.getActivity(this, 21, openIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val togglePi = PendingIntent.getService(this, 22, Intent(this, MusicPlaybackService::class.java).setAction(ACTION_TOGGLE), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val nextPi = PendingIntent.getService(this, 23, Intent(this, MusicPlaybackService::class.java).setAction(ACTION_NEXT), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val stopPi = PendingIntent.getService(this, 24, Intent(this, MusicPlaybackService::class.java).setAction(ACTION_STOP), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notif)
            .setContentTitle("🎵 $title")
            .setContentText(subtitle)
            .setContentIntent(openPi)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .addAction(0, if (MusicController.isPlaying) "Tạm dừng" else "Phát", togglePi)
            .addAction(0, "Tiếp", nextPi)
            .addAction(0, "Dừng", stopPi)
            .build()
    }

    private fun updateNotif(title: String, subtitle: String) {
        try {
            val mgr = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            mgr.notify(NOTIF_ID, buildNotif(title, subtitle))
        } catch (_: Throwable) {}
    }

    private fun startForegroundCompat(notif: Notification) {
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        } else {
            startForeground(NOTIF_ID, notif)
        }
    }
}
