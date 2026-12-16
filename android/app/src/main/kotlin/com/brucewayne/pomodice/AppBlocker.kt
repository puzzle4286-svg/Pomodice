package com.brucewayne.pomodice

import android.accessibilityservice.AccessibilityService
import android.app.ActivityManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityWindowInfo
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/**
 * App blocking: while a phase that blocks apps runs, opening one of them
 * sends the phone to the home screen and closes the app.
 *
 * Dart sends the packages blocked right now (lib/platform/app_blocker.dart);
 * [BlockerService], an accessibility service the user turns on, watches
 * which apps are on screen. The list lives only in memory, so if the app
 * (and with it the timer) is gone, nothing is blocked.
 */
object AppBlocker {
    /** Packages blocked right now. */
    @Volatile
    var blocked: Set<String> = emptySet()
        private set

    /** The running service, while the user has it turned on. */
    @Volatile
    var service: BlockerService? = null

    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    fun register(app: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "pomodice/blocker").setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(mapOf("enabled" to isEnabled(app)))
                "openSettings" -> {
                    app.startActivity(
                        Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                    )
                    result.success(null)
                }
                "apps" -> io.execute {
                    val apps = runCatching { launchableApps(app) }
                    main.post {
                        apps.fold(
                            { result.success(it) },
                            { result.error("apps", it.message, null) },
                        )
                    }
                }
                "setBlocked" -> {
                    val list = (call.arguments as? List<*>)?.filterIsInstance<String>() ?: emptyList()
                    // Never Pomodice itself.
                    blocked = list.toSet() - app.packageName
                    Log.i("Pomodice", "Blocking ${blocked.size} apps")
                    service?.check()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Whether the user has turned on Pomodice's accessibility service. */
    fun isEnabled(context: Context): Boolean {
        val enabled = Settings.Secure.getString(
            context.contentResolver,
            Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES,
        ) ?: return false
        val me = ComponentName(context, BlockerService::class.java)
        return enabled.split(':').any { ComponentName.unflattenFromString(it) == me }
    }

    /** Apps in the launcher, without Pomodice and the home screen. */
    private fun launchableApps(context: Context): List<Map<String, Any>> {
        val pm = context.packageManager
        val launcher = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val skip = setOf(context.packageName) + homeApps(pm)
        return pm.queryIntentActivities(launcher, 0)
            .map { it.activityInfo.packageName }
            .distinct()
            .filter { it !in skip }
            .mapNotNull { pkg ->
                runCatching {
                    val info = pm.getApplicationInfo(pkg, 0)
                    mapOf(
                        "id" to pkg,
                        "name" to pm.getApplicationLabel(info).toString(),
                        "icon" to iconPng(pm.getApplicationIcon(info)),
                        "system" to isSystemTool(pkg, info),
                    )
                }.getOrNull()
            }
    }

    private fun homeApps(pm: PackageManager): Set<String> {
        val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        return pm.queryIntentActivities(home, 0).map { it.activityInfo.packageName }.toSet()
    }

    /** Settings, the phone app and other preinstalled tools: listed last. */
    private fun isSystemTool(pkg: String, info: ApplicationInfo): Boolean {
        if (pkg == "com.android.settings") return true
        val system = info.flags and (ApplicationInfo.FLAG_SYSTEM or ApplicationInfo.FLAG_UPDATED_SYSTEM_APP) != 0
        return system && info.category in setOf(
            ApplicationInfo.CATEGORY_UNDEFINED,
            ApplicationInfo.CATEGORY_PRODUCTIVITY,
            ApplicationInfo.CATEGORY_ACCESSIBILITY,
        )
    }

    private fun iconPng(drawable: Drawable): ByteArray {
        val size = 96
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        drawable.setBounds(0, 0, size, size)
        drawable.draw(Canvas(bmp))
        return ByteArrayOutputStream().use {
            bmp.compress(Bitmap.CompressFormat.PNG, 100, it)
            it.toByteArray()
        }
    }
}

/**
 * Sees which apps are on screen and closes a blocked one: Home, then the
 * app's process is ended once it is in the background. Only reads which
 * app each window belongs to.
 */
class BlockerService : AccessibilityService() {
    private val main = Handler(Looper.getMainLooper())
    private val recheck = Runnable { check() }

    /** The last app sent away, and when, so one opening is handled once. */
    private var lastPkg: String? = null
    private var lastAt = 0L

    override fun onServiceConnected() {
        AppBlocker.service = this
        check()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        if (AppBlocker.blocked.isEmpty()) return
        check()
        // The window list can lag behind the event that announced it.
        main.removeCallbacks(recheck)
        main.postDelayed(recheck, 400)
    }

    override fun onInterrupt() {}

    override fun onUnbind(intent: Intent?): Boolean {
        if (AppBlocker.service === this) AppBlocker.service = null
        main.removeCallbacksAndMessages(null)
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        if (AppBlocker.service === this) AppBlocker.service = null
        main.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    /** Closes a blocked app if one is on screen. Safe from any thread. */
    fun check() {
        if (Looper.myLooper() != Looper.getMainLooper()) {
            main.post { check() }
            return
        }
        val blocked = AppBlocker.blocked
        if (blocked.isEmpty()) return
        val hit = visibleApps().firstOrNull { it in blocked } ?: return
        close(hit)
    }

    /** Packages of the app windows on screen (split screen too). */
    private fun visibleApps(): List<String> =
        runCatching { windows }.getOrDefault(emptyList())
            .filter { it.type == AccessibilityWindowInfo.TYPE_APPLICATION }
            .mapNotNull { w -> runCatching { w.root?.packageName?.toString() }.getOrNull() }

    private fun close(pkg: String) {
        val now = SystemClock.elapsedRealtime()
        if (pkg == lastPkg && now - lastAt < 700) return
        lastPkg = pkg
        lastAt = now
        Log.i("Pomodice", "Blocked app closed: $pkg")
        performGlobalAction(GLOBAL_ACTION_HOME)
        // Once it is off screen, end its process so it starts afresh.
        main.postDelayed({
            if (pkg in AppBlocker.blocked) {
                runCatching {
                    getSystemService(ActivityManager::class.java).killBackgroundProcesses(pkg)
                }
            }
        }, 1000)
    }
}
