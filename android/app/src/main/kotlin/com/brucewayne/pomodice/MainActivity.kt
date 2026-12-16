package com.brucewayne.pomodice

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    /** Waiting for the answer to the notification permission dialog. */
    private var pendingPermission: MethodChannel.Result? = null

    /** True while another app's screen (e.g. the file picker) is open for us. */
    private var awaitingResult = false

    override fun provideFlutterEngine(context: Context): FlutterEngine =
        PomodiceEngine.get(context)

    /** The engine (and a running timer) outlives this screen. */
    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        PomodiceEngine.activity = this
        super.onCreate(savedInstanceState)
    }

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
        if (requestCode == CurboxFocus.REQUEST_ACCESS) {
            CurboxFocus.onAccessResult(applicationContext, resultCode)
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onStop() {
        super.onStop()
        // Switching the launcher entry closes this screen, so a new icon is
        // only applied once the user has left the app: not while a picker we
        // opened is in front (it would lose its result), and not while a
        // timer runs (closing the screen would stop it).
        if (!awaitingResult && !PomodiceEngine.timerRunning && !isChangingConfigurations) {
            AppIcon.applyPending(this)
        }
    }

    /** Channel calls that need this screen (permission dialogs, settings pages). */
    fun onAlertsCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "permissions" -> result.success(permissionStatus())
            "requestNotifications" -> requestNotifications(result)
            "requestBattery" -> {
                requestBattery()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    override fun onDestroy() {
        if (PomodiceEngine.activity === this) PomodiceEngine.activity = null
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
        "appBlocking" to AppBlocker.isEnabled(this),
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
    fun askForNotifications() {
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
}
