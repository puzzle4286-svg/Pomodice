package com.brucewayne.pomodice

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Keeps Pomodice running while a timer runs and the app is in the
 * background or the screen is off: a foreground service (with its
 * ongoing notification) stops Android from freezing or killing the
 * process, and a partial wake lock keeps the CPU awake so the Dart timer
 * keeps ticking, rolling, chiming and vibrating.
 */
class TimerService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: "Pomodice"
        val text = intent?.getStringExtra(EXTRA_TEXT) ?: ""
        val endsAt = intent?.getLongExtra(EXTRA_ENDS_AT, 0L) ?: 0L
        val mode = intent?.getStringExtra(EXTRA_MODE) ?: "progress"
        val progress = intent?.getIntExtra(EXTRA_PROGRESS, -1) ?: -1
        createChannels()
        val notification = if (mode == "progress") {
            build(CHANNEL_ID, title, text, endsAt, progress)
        } else {
            // Android needs a notification for the service; keep it out of
            // the way (collapsed, no status bar icon).
            build(QUIET_CHANNEL_ID, title, "Timer running", 0L, -1)
        }
        if (mode == "phase" && intent?.getBooleanExtra(EXTRA_NEW_PHASE, false) == true) {
            showPhase(
                intent.getStringExtra(EXTRA_PHASE_TITLE) ?: title,
                intent.getStringExtra(EXTRA_PHASE_TEXT) ?: "",
            )
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        if (wakeLock == null) {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Pomodice:timer").apply {
                setReferenceCounted(false)
                acquire(24 * 60 * 60 * 1000L) // safety cap: one day
            }
        }
        return START_NOT_STICKY
    }

    /** Swiping the app away from Recents stops the timer, as before. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        PomodiceEngine.command(this, mapOf("action" to "stop"))
        stopSelf()
    }

    override fun onDestroy() {
        getSystemService(NotificationManager::class.java).cancel(PHASE_NOTIFICATION_ID)
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        super.onDestroy()
    }

    /** One channel per look; a channel's importance can't change later. */
    private fun createChannels() {
        val nm = getSystemService(NotificationManager::class.java)
        if (nm.getNotificationChannel(CHANNEL_ID) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Running timer", NotificationManager.IMPORTANCE_LOW).apply {
                    description = "The current phase, its countdown and progress."
                    setShowBadge(false)
                },
            )
        }
        if (nm.getNotificationChannel(QUIET_CHANNEL_ID) == null) {
            nm.createNotificationChannel(
                NotificationChannel(QUIET_CHANNEL_ID, "Running in the background", NotificationManager.IMPORTANCE_MIN).apply {
                    description = "Required by Android so the timer keeps going in the background."
                    setShowBadge(false)
                },
            )
        }
        if (nm.getNotificationChannel(PHASE_CHANNEL_ID) == null) {
            nm.createNotificationChannel(
                NotificationChannel(PHASE_CHANNEL_ID, "New phase", NotificationManager.IMPORTANCE_HIGH).apply {
                    description = "Pops up when a new phase starts. Pomodice plays its own sound."
                    setSound(null, null)
                    enableVibration(false)
                    setShowBadge(false)
                },
            )
        }
    }

    private fun openApp(): PendingIntent = PendingIntent.getActivity(
        this,
        0,
        packageManager.getLaunchIntentForPackage(packageName)!!.apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
        },
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    /** Heads-up for a phase that just started; replaces the previous one. */
    private fun showPhase(title: String, text: String) {
        val n = Notification.Builder(this, PHASE_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_timer)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(openApp())
            .setAutoCancel(true)
            .setCategory(Notification.CATEGORY_REMINDER)
            .build()
        getSystemService(NotificationManager::class.java).notify(PHASE_NOTIFICATION_ID, n)
    }

    private fun build(channel: String, title: String, text: String, endsAt: Long, progress: Int): Notification {
        val open = openApp()
        return Notification.Builder(this, channel)
            .setSmallIcon(R.drawable.ic_stat_timer)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_STOPWATCH)
            .apply {
                if (endsAt > 0) {
                    // Live countdown to the end of the phase, drawn by the system.
                    setWhen(endsAt)
                    setShowWhen(true)
                    setUsesChronometer(true)
                    setChronometerCountDown(true)
                }
                if (progress >= 0) setProgress(1000, progress, false)
            }
            .build()
    }

    companion object {
        private const val CHANNEL_ID = "running_timer"
        private const val QUIET_CHANNEL_ID = "running_quiet"
        private const val PHASE_CHANNEL_ID = "new_phase"
        private const val NOTIFICATION_ID = 1
        private const val PHASE_NOTIFICATION_ID = 2
        const val EXTRA_MODE = "mode"
        const val EXTRA_PROGRESS = "progress"
        const val EXTRA_NEW_PHASE = "newPhase"
        const val EXTRA_PHASE_TITLE = "phaseTitle"
        const val EXTRA_PHASE_TEXT = "phaseText"
        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"
        const val EXTRA_ENDS_AT = "endsAt"
    }
}
