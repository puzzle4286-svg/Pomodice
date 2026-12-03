package com.brucewayne.pomodice

import android.app.Activity
import android.appwidget.AppWidgetHost
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.graphics.Color
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.SizeF
import android.util.TypedValue
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/**
 * Debug builds only: draws the home-screen widget's real views at the
 * common sizes, so layouts can be checked over adb without placing
 * widgets on the launcher:
 *   adb shell am start -n <app id>/com.brucewayne.pomodice.WidgetPreviewActivity
 * It shows the running timer (or the first one, idle) and redraws each
 * second.
 *
 * With `--ez host true` it also hosts one real widget (tappable, like on
 * the launcher). That needs, once:
 *   adb shell appwidget grantbind --package <app id>
 * and `--ez forget true` makes that widget's timer missing again.
 */
class WidgetPreviewActivity : Activity() {
    private val sizes = listOf(
        "Small 2 x 1" to SizeF(156f, 143f),
        "Narrow 2 x 2" to SizeF(156f, 286f),
        "Wide 3 x 2" to SizeF(234f, 286f),
        "Wide 4 x 2" to SizeF(312f, 286f),
    )
    private val handler = Handler(Looper.getMainLooper())
    private lateinit var boxes: List<FrameLayout>
    private var host: AppWidgetHost? = null

    private fun dp(v: Float) =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, resources.displayMetrics).toInt()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16f), dp(40f), dp(16f), dp(40f))
            setBackgroundColor(Color.rgb(90, 80, 75))
        }
        boxes = sizes.map { (label, size) ->
            column.addView(TextView(this).apply { text = label; setTextColor(Color.WHITE) })
            FrameLayout(this).also {
                column.addView(it, LinearLayout.LayoutParams(dp(size.width), dp(size.height)).apply {
                    bottomMargin = dp(12f)
                })
            }
        }
        if (intent.getBooleanExtra("host", false)) hostReal(column)
        setContentView(ScrollView(this).apply { addView(column) })
    }

    private fun hostReal(column: LinearLayout) {
        val manager = AppWidgetManager.getInstance(this)
        val h = AppWidgetHost(this, 4711).also { host = it }
        val prefs = getSharedPreferences("preview", MODE_PRIVATE)
        var id = prefs.getInt("hosted", -1)
        if (id < 0 || manager.getAppWidgetInfo(id) == null) {
            id = h.allocateAppWidgetId()
            val ok = manager.bindAppWidgetIdIfAllowed(id, ComponentName(this, StartWidgetProvider::class.java))
            if (!ok) {
                column.addView(TextView(this).apply { text = "Run appwidget grantbind first"; setTextColor(Color.WHITE) })
                return
            }
            prefs.edit().putInt("hosted", id).commit()
        }
        if (intent.getBooleanExtra("forget", false)) {
            StartWidget.prefs(this).edit().putString(StartWidget.key(id), "deleted-timer").commit()
        }
        val size = SizeF(312f, 286f)
        manager.updateAppWidgetOptions(id, android.os.Bundle().apply {
            putParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES, arrayListOf(size))
        })
        column.addView(TextView(this).apply { text = "Real widget $id"; setTextColor(Color.WHITE) })
        val view = h.createView(this, id, manager.getAppWidgetInfo(id))
        column.addView(view, LinearLayout.LayoutParams(dp(size.width), dp(size.height)))
        StartWidget.update(this, manager, id)
    }

    override fun onStart() {
        super.onStart()
        host?.startListening()
    }

    override fun onStop() {
        super.onStop()
        host?.stopListening()
    }

    override fun onResume() {
        super.onResume()
        draw()
    }

    override fun onPause() {
        super.onPause()
        handler.removeCallbacksAndMessages(null)
    }

    private fun draw() {
        val presetId = StartWidget.run(this)?.presetId
            ?: StartWidget.presets(this).firstOrNull()?.id
        val fakeId = 990001
        StartWidget.prefs(this).edit().putString(StartWidget.key(fakeId), presetId).commit()
        for ((i, box) in boxes.withIndex()) {
            box.removeAllViews()
            box.addView(StartWidget.build(this, fakeId, sizes[i].second).apply(this, box))
        }
        handler.postDelayed({ draw() }, 1000)
    }
}
