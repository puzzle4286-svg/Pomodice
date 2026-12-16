package com.brucewayne.pomodice

import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * The one Flutter engine, shared by the screen and the background. The
 * running timer lives in Dart (lib/engine/run_controller.dart), so the engine
 * must outlive the screen: a home-screen widget can start a timer without
 * opening the app, and closing the screen doesn't stop it.
 *
 * Channels that work without a screen (sounds, vibration, the background
 * service, the widget, the app icon) are registered here; the few that
 * need one (permission dialogs) go to [activity].
 */
object PomodiceEngine {
    private const val ID = "main"

    /** The screen, while it exists. */
    var activity: MainActivity? = null

    /** A timer is running (its background service is on). */
    var timerRunning = false
        private set

    private var widgetChannel: MethodChannel? = null

    /** Widget commands sent before Dart was listening. */
    private val pending = mutableListOf<Map<String, Any?>>()
    private var dartReady = false

    /** Whether Dart runs in this process; if not, no timer can be running. */
    val alive: Boolean get() = FlutterEngineCache.getInstance().get(ID) != null

    fun get(context: Context): FlutterEngine {
        FlutterEngineCache.getInstance().get(ID)?.let { return it }
        val app = context.applicationContext
        val engine = FlutterEngine(app)
        register(app, engine)
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        FlutterEngineCache.getInstance().put(ID, engine)
        return engine
    }

    /** Sends a widget button press to Dart, starting the engine if needed. */
    fun command(context: Context, command: Map<String, Any?>) {
        get(context)
        if (dartReady) widgetChannel?.invokeMethod("command", command) else pending += command
    }

    private fun register(app: Context, engine: FlutterEngine) {
        val messenger = engine.dartExecutor.binaryMessenger
        AppIcon.register(app, messenger)
        CurboxFocus.register(app, messenger)
        AppBlocker.register(app, messenger)
        widgetChannel = MethodChannel(messenger, "pomodice/widget").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "takeCommands" -> {
                        dartReady = true
                        result.success(pending.toList())
                        pending.clear()
                    }
                    "setPresets" -> {
                        StartWidget.setPresets(app, call.arguments as? String ?: "[]")
                        result.success(null)
                    }
                    "setRun" -> {
                        StartWidget.setRun(app, call.arguments as? String)
                        result.success(null)
                    }
                    "setTheme" -> {
                        StartWidget.setTheme(app, call.arguments as? String ?: "{}")
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        MethodChannel(messenger, "pomodice/alerts").setMethodCallHandler { call, result ->
            when (call.method) {
                // Real vibrator: Flutter's HapticFeedback is touch feedback,
                // a tiny tick that is skipped when touch haptics are off.
                "vibrate" -> {
                    val pattern = call.argument<List<Number>>("pattern")
                        ?.map { it.toLong() }?.toLongArray()
                        ?: longArrayOf(0, 300, 150, 300)
                    vibrate(app, pattern)
                    result.success(null)
                }
                "stopVibration" -> {
                    vibrator(app)?.cancel()
                    result.success(null)
                }
                "playSound" -> {
                    AlertSounds.play(
                        app,
                        call.argument<String>("name") ?: "chime",
                        call.argument<String>("path"),
                    )
                    result.success(null)
                }
                "startRun" -> {
                    timerRunning = true
                    activity?.askForNotifications()
                    if (call.argument<String>("mode") == "phase" && call.argument<Boolean>("newPhase") == true) {
                        TimerService.showPhase(
                            app,
                            call.argument<String>("title") ?: "Pomodice",
                            call.argument<String>("phaseTitle") ?: "",
                            call.argument<String>("phaseText") ?: "",
                        )
                    }
                    val intent = Intent(app, TimerService::class.java).apply {
                        putExtra(TimerService.EXTRA_TITLE, call.argument<String>("title"))
                        putExtra(TimerService.EXTRA_TEXT, call.argument<String>("text"))
                        putExtra(TimerService.EXTRA_ENDS_AT, call.argument<Number>("endsAt")?.toLong() ?: 0L)
                        putExtra(TimerService.EXTRA_MODE, call.argument<String>("mode"))
                        putExtra(TimerService.EXTRA_PROGRESS, call.argument<Number>("progress")?.toInt() ?: -1)
                    }
                    try {
                        app.startForegroundService(intent)
                        result.success(null)
                    } catch (e: Exception) {
                        // Android can refuse to start it from the background.
                        result.error("service", e.message, null)
                    }
                }
                // A macro: a broadcast for automation apps (MacroDroid's
                // "Intent received" trigger and the like). Implicit, so any
                // app can listen; they register for it at runtime.
                "sendMacro" -> {
                    val intent = Intent(call.argument<String>("action") ?: "").apply {
                        addFlags(Intent.FLAG_INCLUDE_STOPPED_PACKAGES)
                        call.argument<Map<String, String>>("extras")?.forEach { (k, v) -> putExtra(k, v) }
                    }
                    app.sendBroadcast(intent)
                    android.util.Log.i("Pomodice", "Macro sent: ${intent.action} ${intent.extras?.getString("macro")} ${intent.extras?.getString("event")} ${intent.extras?.getString("phase")}")
                    result.success(null)
                }
                "stopRun" -> {
                    timerRunning = false
                    TimerService.clearPhases(app)
                    app.stopService(Intent(app, TimerService::class.java))
                    result.success(null)
                }
                else -> {
                    val screen = activity
                    if (screen == null) result.error("no_screen", "Needs the app on screen", null)
                    else screen.onAlertsCall(call, result)
                }
            }
        }
    }

    private fun vibrator(context: Context): Vibrator? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            context.getSystemService(VibratorManager::class.java)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }

    /** Plays [pattern] (off/on milliseconds), marked as an alarm vibration. */
    private fun vibrate(context: Context, pattern: LongArray) {
        val v = vibrator(context) ?: return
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
