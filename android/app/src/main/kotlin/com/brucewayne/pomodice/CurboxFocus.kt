package com.brucewayne.pomodice

import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import neth.iecal.curbox.api.ICurboxApi
import org.json.JSONObject
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Curbox macros: starts and stops Curbox focus sessions and sets its
 * switches (blocker groups, grayscale, reel blocker…) through Curbox's
 * public API (a bound service, see CURBOX_API.md in Curbox's repository).
 * Each call binds, runs and unbinds on one worker thread, so a start and a
 * stop always arrive in order.
 */
object CurboxFocus {
    private const val BIND = "neth.iecal.curbox.api.BIND"
    private const val REQUEST_PERMISSION = "neth.iecal.curbox.api.REQUEST_PERMISSION"
    private const val RELEASE_PACKAGE = "neth.iecal.curbox"
    const val REQUEST_ACCESS = 42

    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    /** Waiting for Curbox's approval screen to close. */
    private var pendingAccess: MethodChannel.Result? = null

    fun register(app: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "pomodice/curbox").setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> run(app, result) { api ->
                    if (api == null) mapOf("installed" to (curboxPackage(app) != null), "version" to 0, "granted" to false)
                    else mapOf("installed" to true, "version" to api.apiVersion(), "granted" to api.isGranted)
                }
                // Groups of one list (FOCUS_GROUPS, APP_BLOCKER_GROUPS…).
                "groups" -> {
                    val kind = call.argument<String>("kind") ?: "FOCUS_GROUPS"
                    run(app, result) { api -> api?.list(kind) }
                }
                // A switch: reads its state (a group's isActive in [listKind],
                // or [statusKey] in STATUS), then runs [command] with [enable].
                // Answers {answer, was} so the caller can put it back.
                "setSwitch" -> {
                    val command = call.argument<String>("command") ?: ""
                    val target = call.argument<String>("target") ?: ""
                    val enable = call.argument<Boolean>("enable") ?: true
                    val listKind = call.argument<String>("listKind")
                    val statusKey = call.argument<String>("statusKey")
                    run(app, result) { api ->
                        api ?: return@run mapOf("answer" to "UNAVAILABLE")
                        val was: Boolean? = try {
                            when {
                                listKind != null -> {
                                    val groups = org.json.JSONArray(api.list(listKind) ?: "[]")
                                    (0 until groups.length()).map { groups.getJSONObject(it) }
                                        .firstOrNull { it.optString("id") == target }
                                        ?.takeIf { it.has("isActive") }?.getBoolean("isActive")
                                }
                                statusKey != null -> JSONObject(api.list("STATUS") ?: "{}")
                                    .takeIf { it.has(statusKey) }?.getBoolean(statusKey)
                                else -> null
                            }
                        } catch (e: Exception) {
                            null
                        }
                        val answer = api.execute(command, Bundle().apply {
                            if (target.isNotEmpty()) putString("target", target)
                            putBoolean("enable", enable)
                        })
                        android.util.Log.i("Pomodice", "Curbox $command $target enable=$enable was=$was: $answer")
                        mapOf("answer" to answer, "was" to was)
                    }
                }
                // Focus with [group] until [endsAt] (epoch ms).
                "start" -> {
                    val group = call.argument<String>("group") ?: ""
                    val endsAt = call.argument<Number>("endsAt")?.toLong() ?: 0L
                    run(app, result) { api ->
                        api ?: return@run "UNAVAILABLE"
                        val minutes = ((endsAt - System.currentTimeMillis()) / 60000L).toInt().coerceAtLeast(1)
                        api.execute("START_FOCUS", Bundle().apply {
                            putString("target", group)
                            putInt("minutes", minutes)
                            putLong("ends_at", endsAt)
                        })
                    }
                }
                // Stops focus, but only a session of [group]: one the user
                // started with another group is left alone.
                "stop" -> {
                    val group = call.argument<String>("group") ?: ""
                    run(app, result) { api ->
                        api ?: return@run "UNAVAILABLE"
                        val state = api.query("FOCUS_ACTIVE")?.let(::JSONObject)
                        val active = state?.optString("active") == "true"
                        val runningGroup = state?.optString("focus_group_id").orEmpty()
                        if (!active || (runningGroup.isNotEmpty() && runningGroup != group)) "SKIPPED"
                        else api.execute("STOP_FOCUS", Bundle())
                    }
                }
                "requestAccess" -> requestAccess(app, result)
                else -> result.notImplemented()
            }
        }
    }

    /** Opens Curbox's approval screen; answers whether access is now granted. */
    private fun requestAccess(app: Context, result: MethodChannel.Result) {
        val activity = PomodiceEngine.activity
        val pkg = curboxPackage(app)
        if (activity == null || pkg == null) {
            result.success(false)
            return
        }
        pendingAccess?.success(false)
        pendingAccess = result
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(Intent(REQUEST_PERMISSION).setPackage(pkg), REQUEST_ACCESS)
        } catch (e: Exception) {
            pendingAccess = null
            result.success(false)
        }
    }

    /** From MainActivity.onActivityResult. */
    fun onAccessResult(app: Context, resultCode: Int) {
        val result = pendingAccess ?: return
        pendingAccess = null
        if (resultCode != Activity.RESULT_OK) {
            result.success(false)
            return
        }
        run(app, result) { api -> api?.isGranted == true }
    }

    /** The release Curbox if installed, else any app offering its API. */
    private fun curboxPackage(context: Context): String? {
        val found = context.packageManager.queryIntentServices(Intent(BIND), 0)
            .map { it.serviceInfo.packageName }.distinct()
        return found.firstOrNull { it == RELEASE_PACKAGE } ?: found.firstOrNull()
    }

    /** Binds to Curbox on the worker, runs [block] (api null if Curbox can't be reached), answers on main. */
    private fun run(app: Context, result: MethodChannel.Result, block: (ICurboxApi?) -> Any?) {
        worker.execute {
            val answer = try {
                withApi(app, block)
            } catch (e: Exception) {
                android.util.Log.w("Pomodice", "Curbox call failed", e)
                null
            }
            main.post { result.success(answer) }
        }
    }

    private fun withApi(app: Context, block: (ICurboxApi?) -> Any?): Any? {
        val pkg = curboxPackage(app) ?: return block(null)
        var api: ICurboxApi? = null
        val ready = CountDownLatch(1)
        val connection = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName, service: IBinder) {
                api = ICurboxApi.Stub.asInterface(service)
                ready.countDown()
            }
            override fun onServiceDisconnected(name: ComponentName) { api = null }
            override fun onNullBinding(name: ComponentName) { ready.countDown() }
            override fun onBindingDied(name: ComponentName) { ready.countDown() }
        }
        val bound = try {
            app.bindService(Intent(BIND).setPackage(pkg), connection, Context.BIND_AUTO_CREATE)
        } catch (e: SecurityException) {
            false
        }
        try {
            if (bound) ready.await(5, TimeUnit.SECONDS)
            return block(api)
        } finally {
            if (bound) app.unbindService(connection)
        }
    }
}
