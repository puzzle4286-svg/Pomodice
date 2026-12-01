package com.brucewayne.pomodice

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    /** Waiting for the answer to the notification permission dialog. */
    private var pendingPermission: MethodChannel.Result? = null

    /** True while another app's screen (e.g. the file picker) is open for us. */
    private var awaitingResult = false

    /** A timer is running (its background service is on). */
    private var timerRunning = false

    @Deprecated("Still used by plugins such as file_picker")
    @Suppress("DEPRECATION")
    override fun startActivityForResult(intent: Intent, requestCode: Int, options: Bundle?) {
        awaitingResult = true
        super.startActivityForResult(intent, requestCode, options)
    }

    @Deprecated("Still used by plugins such as file_picker")
    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        awaitingResult = false
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onStop() {
        super.onStop()
        // Switching the launcher entry closes this screen, so a new icon is
        // only applied once the user has left the app: not while a picker we
        // opened is in front (it would lose its result), and not while a
        // timer runs (closing the screen would stop it).
        if (!awaitingResult && !timerRunning && !isChangingConfigurations) {
            AppIcon.applyPending(this)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AppIcon.register(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pomodice/alerts")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Real vibrator: Flutter's HapticFeedback is touch feedback,
                    // a tiny tick that is skipped when touch haptics are off.
                    "vibrate" -> {
                        val pattern = call.argument<List<Number>>("pattern")
                            ?.map { it.toLong() }?.toLongArray()
                            ?: longArrayOf(0, 300, 150, 300)
                        vibrate(pattern)
                        result.success(null)
                    }
                    "stopVibration" -> {
                        vibrator()?.cancel()
                        result.success(null)
                    }
                    "playSound" -> {
                        AlertSounds.play(
                            this,
                            call.argument<String>("name") ?: "chime",
                            call.argument<String>("path"),
                        )
                        result.success(null)
                    }
                    "startRun" -> {
                        timerRunning = true
                        askForNotifications()
                        val intent = Intent(this, TimerService::class.java).apply {
                            putExtra(TimerService.EXTRA_TITLE, call.argument<String>("title"))
                            putExtra(TimerService.EXTRA_TEXT, call.argument<String>("text"))
                            putExtra(TimerService.EXTRA_ENDS_AT, call.argument<Number>("endsAt")?.toLong() ?: 0L)
                            putExtra(TimerService.EXTRA_MODE, call.argument<String>("mode"))
                            putExtra(TimerService.EXTRA_PROGRESS, call.argument<Number>("progress")?.toInt() ?: -1)
                            putExtra(TimerService.EXTRA_NEW_PHASE, call.argument<Boolean>("newPhase") ?: false)
                            putExtra(TimerService.EXTRA_PHASE_TITLE, call.argument<String>("phaseTitle"))
                            putExtra(TimerService.EXTRA_PHASE_TEXT, call.argument<String>("phaseText"))
                        }
                        startForegroundService(intent)
                        result.success(null)
                    }
                    "permissions" -> result.success(permissionStatus())
                    "requestNotifications" -> requestNotifications(result)
                    "requestBattery" -> {
                        requestBattery()
                        result.success(null)
                    }
                    "stopRun" -> {
                        timerRunning = false
                        stopService(Intent(this, TimerService::class.java))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        // The Dart timer dies with the activity, so the service goes too.
        if (isFinishing) stopService(Intent(this, TimerService::class.java))
        super.onDestroy()
    }

    private fun notificationsGranted(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    private fun batteryUnrestricted(): Boolean =
        getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName)

    private fun permissionStatus(): Map<String, Boolean> = mapOf(
        "notifications" to notificationsGranted(),
        "battery" to batteryUnrestricted(),
        // Normal permissions: granted at install, listed for completeness.
        "vibrate" to (checkSelfPermission(Manifest.permission.VIBRATE) == PackageManager.PERMISSION_GRANTED),
        "background" to true,
        "wakeLock" to (checkSelfPermission(Manifest.permission.WAKE_LOCK) == PackageManager.PERMISSION_GRANTED),
    )

    private fun openNotificationSettings() {
        startActivity(
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName),
        )
    }

    /**
     * Not allowed: shows the system dialog, or the app's notification
     * settings once Android stops showing it (denied twice). Allowed: opens
     * those settings, where it can be turned off again.
     */
    private fun requestNotifications(result: MethodChannel.Result) {
        if (notificationsGranted()) {
            openNotificationSettings()
            result.success(true)
            return
        }
        val prefs = getSharedPreferences("pomodice_native", MODE_PRIVATE)
        val asked = prefs.getBoolean("askedNotifications", false)
        if (asked && !shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)) {
            openNotificationSettings()
            result.success(false)
            return
        }
        prefs.edit().putBoolean("askedNotifications", true).apply()
        pendingPermission?.success(false)
        pendingPermission = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_NOTIFICATIONS)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_NOTIFICATIONS) {
            pendingPermission?.success(notificationsGranted())
            pendingPermission = null
        }
    }

    /**
     * Not allowed: asks to run without battery limits. Allowed: opens the
     * app's info page, where App battery usage can be set back to Optimized.
     */
    private fun requestBattery() {
        val intent = if (batteryUnrestricted()) {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
        } else {
            Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName"))
        }
        startActivity(intent)
    }

    /** Android 13+: the running-timer notification needs permission (asked once). */
    private fun askForNotifications() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return
        val prefs = getSharedPreferences("pomodice_native", MODE_PRIVATE)
        if (prefs.getBoolean("askedNotifications", false)) return
        prefs.edit().putBoolean("askedNotifications", true).apply()
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_NOTIFICATIONS)
    }

    companion object {
        private const val REQUEST_NOTIFICATIONS = 1
    }

    private fun vibrator(): Vibrator? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            getSystemService(VibratorManager::class.java)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(VIBRATOR_SERVICE) as? Vibrator
        }

    /** Plays [pattern] (off/on milliseconds), marked as an alarm vibration. */
    private fun vibrate(pattern: LongArray) {
        val v = vibrator() ?: return
        if (!v.hasVibrator()) return
        val effect = VibrationEffect.createWaveform(pattern, -1)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            v.vibrate(effect, VibrationAttributes.createForUsage(VibrationAttributes.USAGE_ALARM))
        } else {
            @Suppress("DEPRECATION")
            v.vibrate(effect, AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build())
        }
    }
}
