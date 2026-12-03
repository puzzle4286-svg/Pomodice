package com.brucewayne.pomodice

import android.app.Activity
import android.app.AlertDialog
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.graphics.Bitmap
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PathMeasure
import android.graphics.RectF
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.text.format.DateUtils
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject

/** A timer as the widget shows it; [phase] is its first phase's name. */
data class WidgetPreset(val id: String, val name: String, val color: Int, val phase: String)

/** The running timer, as Dart last sent it. */
data class WidgetRun(
    val presetId: String,
    val phase: String,
    /** The current group's name, or empty at the timer's top level. */
    val group: String,
    /** "Phase 2 of 4". */
    val count: String,
    /** "Round 3", or empty for a list that runs once. */
    val round: String,
    /** The names of the next few phases. */
    val next: List<String>,
    val paused: Boolean,
    /** Epoch ms when the phase ends (while running). */
    val endsAt: Long,
    /** Ms left (while paused). */
    val remaining: Long,
    /** The phase's whole length in ms. */
    val total: Long,
) {
    /** Share of the phase done, 0–1. */
    fun progress(): Float {
        if (total <= 0) return 0f
        val left = if (paused) remaining else endsAt - System.currentTimeMillis()
        return (1f - left.toFloat() / total).coerceIn(0f, 1f)
    }
}

/** The app's look, as Dart last sent it: Style plus the theme's colours. */
data class WidgetTheme(
    /** "flat", "neon" or "grayscale". */
    val style: String,
    val background: Int,
    /** The progress ring's track. */
    val track: Int,
    /** The theme's primary colour, used for Grayscale (timers have no colour there). */
    val primary: Int,
    val text: Int,
    val muted: Int,
)

/**
 * Home-screen widget for one chosen timer. Its buttons start, stop, pause
 * and skip without opening the app: they go to Dart through
 * [PomodiceEngine], which runs the timer in the background (see
 * lib/platform/home_widget.dart). The layout depends on the widget's size.
 */
class StartWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) StartWidget.update(context, manager, id)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        options: Bundle,
    ) = StartWidget.update(context, manager, id)

    override fun onDeleted(context: Context, ids: IntArray) {
        val edit = StartWidget.prefs(context).edit()
        for (id in ids) edit.remove(StartWidget.key(id))
        edit.apply()
    }

    override fun onReceive(context: Context, intent: Intent) {
        val widgetId = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, -1)
        when (intent.action) {
            StartWidget.ACTION_TOGGLE -> {
                val presetId = StartWidget.prefs(context).getString(StartWidget.key(widgetId), null) ?: return
                val running = StartWidget.run(context)?.presetId == presetId
                PomodiceEngine.command(
                    context,
                    if (running) mapOf("action" to "stop") else mapOf("action" to "start", "presetId" to presetId),
                )
            }
            StartWidget.ACTION_PAUSE -> PomodiceEngine.command(context, mapOf("action" to "pause"))
            StartWidget.ACTION_SKIP -> PomodiceEngine.command(context, mapOf("action" to "skip"))
            else -> super.onReceive(context, intent)
        }
    }
}

object StartWidget {
    const val ACTION_TOGGLE = "com.brucewayne.pomodice.WIDGET_TOGGLE"
    const val ACTION_PAUSE = "com.brucewayne.pomodice.WIDGET_PAUSE"
    const val ACTION_SKIP = "com.brucewayne.pomodice.WIDGET_SKIP"
    private const val PREFS = "start_widget"
    private const val PRESETS = "presets"
    private const val RUN = "run"
    private const val THEME = "theme"

    fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    fun key(widgetId: Int) = "preset_$widgetId"

    /** Saves the timers sent by Dart (id, name, color, phase) and redraws. */
    fun setPresets(context: Context, json: String) {
        prefs(context).edit().putString(PRESETS, json).apply()
        updateAll(context)
    }

    /** Saves the running timer sent by Dart (null: none) and redraws. */
    fun setRun(context: Context, json: String?) {
        prefs(context).edit().putString(RUN, json).apply()
        updateAll(context)
        tick(context.applicationContext)
    }

    // ------------------------------------------------------------ ticking

    /**
     * A widget can't run code, so this process (where the timer runs)
     * rewrites every widget of the running timer in one pass: the time
     * left each second, the blink while paused, and the progress ring
     * every 5 seconds. All widgets get the same values at the same moment,
     * so however many there are, they change together. Nothing is sent
     * while the screen is off.
     */
    private val ticker = Handler(Looper.getMainLooper())
    private var tickContext: Context? = null
    private val tickRunnable = Runnable { tickContext?.let { tick(it) } }

    /** Paused time shows for one half and hides for the other. */
    private const val BLINK_MS = 600L

    private fun msLeft(run: WidgetRun, now: Long) =
        if (run.paused) run.remaining else (run.endsAt - now).coerceAtLeast(0)

    /** The time left as the app shows it, rounded up to whole seconds. */
    private fun clockText(run: WidgetRun, now: Long) =
        DateUtils.formatElapsedTime((msLeft(run, now) + 999) / 1000)

    /** Running: the timer's colour. Paused: muted, blinking on the wall clock. */
    private fun clockColor(run: WidgetRun, theme: WidgetTheme, primary: Int, now: Long) = when {
        !run.paused -> primary
        (now / BLINK_MS) % 2 == 0L -> theme.muted
        else -> Color.TRANSPARENT
    }

    private fun tick(context: Context) {
        ticker.removeCallbacks(tickRunnable)
        val run = run(context) ?: return
        val theme = theme(context)
        val preset = presets(context).firstOrNull { it.id == run.presetId } ?: return
        val now = System.currentTimeMillis()
        val left = msLeft(run, now)
        val screenOn = context.getSystemService(PowerManager::class.java)?.isInteractive != false
        if (screenOn) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, StartWidgetProvider::class.java))
            val presetIds = prefs(context)
            val primary = primary(theme, preset)
            val text = clockText(run, now)
            val color = clockColor(run, theme, primary, now)
            val ring = !run.paused && ((left + 999) / 1000) % 5 == 0L
            val mine = ids.filter { presetIds.getString(key(it), null) == run.presetId }
            // Everything is drawn first, then sent at once, so no widget
            // waits for another's image.
            val rings = if (!ring) emptyList() else mine.map { id ->
                val size = size(manager, id)
                id to RemoteViews(context.packageName, layoutFor(size)).apply {
                    setImageViewBitmap(R.id.widget_bg, background(context, size, theme, primary, run.progress(), theme.style == "neon"))
                }
            }
            val clock = RemoteViews(context.packageName, R.layout.start_widget_small).apply {
                setTextViewText(R.id.widget_clock, text)
                setTextColor(R.id.widget_clock, color)
            }
            for ((id, views) in rings) manager.partiallyUpdateAppWidget(id, views)
            // One call for all of them: they change together.
            if (mine.isNotEmpty()) manager.partiallyUpdateAppWidget(mine.toIntArray(), clock)
        }
        // Next: when the blink turns, or just after the shown second changes.
        val delay = when {
            run.paused -> BLINK_MS - now % BLINK_MS
            left <= 0 -> 1000L // waiting for the app's next phase
            else -> (left - 1) % 1000 + 1
        }
        tickContext = context
        ticker.postDelayed(tickRunnable, delay + 5)
    }

    /** Saves the app's look sent by Dart and redraws. */
    fun setTheme(context: Context, json: String) {
        prefs(context).edit().putString(THEME, json).apply()
        updateAll(context)
    }

    fun run(context: Context): WidgetRun? {
        // Saved by a process that has since ended (app updated or killed):
        // that timer is gone.
        if (!PomodiceEngine.alive) return null
        val raw = prefs(context).getString(RUN, null) ?: return null
        return try {
            val o = JSONObject(raw)
            val next = o.optJSONArray("next")
            WidgetRun(
                o.getString("presetId"),
                o.optString("phase"),
                o.optString("group"),
                o.optString("count"),
                o.optString("round"),
                if (next == null) emptyList() else (0 until next.length()).map { next.getString(it) },
                o.optBoolean("paused"),
                o.optLong("endsAt"),
                o.optLong("remaining"),
                o.optLong("total"),
            )
        } catch (e: Exception) {
            null
        }
    }

    /** The look Dart last sent; before that, the app's defaults (Dark, Flat). */
    private fun theme(context: Context): WidgetTheme {
        val fallback = WidgetTheme(
            "flat",
            0xFF211F1F.toInt(),
            0xFF373434.toInt(),
            0xFFC6C6C6.toInt(),
            0xFFE6E1E1.toInt(),
            0xFFB3ABAB.toInt(),
        )
        val raw = prefs(context).getString(THEME, null) ?: return fallback
        return try {
            val o = JSONObject(raw)
            WidgetTheme(
                o.optString("style", "flat"),
                o.optLong("background", 0xFF211F1F).toInt(),
                o.optLong("track", 0xFF373434).toInt(),
                o.optLong("primary", 0xFFC6C6C6).toInt(),
                o.optLong("text", 0xFFE6E1E1).toInt(),
                o.optLong("muted", 0xFFB3ABAB).toInt(),
            )
        } catch (e: Exception) {
            fallback
        }
    }

    /**
     * The app's timers: the copy Dart last sent, or, before the app has
     * run since this version, its own saved list.
     */
    fun presets(context: Context): List<WidgetPreset> {
        val raw = prefs(context).getString(PRESETS, null)
            ?: context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .getString("flutter.presets", null)
            ?: return emptyList()
        return try {
            val arr = JSONArray(raw)
            (0 until arr.length()).map {
                val o = arr.getJSONObject(it)
                WidgetPreset(
                    o.getString("id"),
                    o.optString("name", "Timer"),
                    o.optLong("color", 0xFF00897B).toInt(),
                    o.optString("phase", ""),
                )
            }
        } catch (e: Exception) {
            emptyList()
        }
    }

    fun choose(context: Context, widgetId: Int, presetId: String) {
        prefs(context).edit().putString(key(widgetId), presetId).apply()
        update(context, AppWidgetManager.getInstance(context), widgetId)
    }

    fun updateAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(ComponentName(context, StartWidgetProvider::class.java))
        // Built first, then sent together, so they change at once.
        ids.map { it to build(context, it, size(manager, it)) }
            .forEach { (id, views) -> manager.updateAppWidget(id, views) }
    }

    /**
     * The widget's size in dp, as the launcher last reported it (portrait
     * first). Drawn for that exact size, so the ring isn't stretched.
     */
    @Suppress("DEPRECATION")
    private fun size(manager: AppWidgetManager, widgetId: Int): SizeF {
        val o = manager.getAppWidgetOptions(widgetId)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            o.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
                ?.firstOrNull()?.takeIf { it.width > 0 && it.height > 0 }?.let { return it }
        }
        val w = o.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
        val h = o.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
        return if (w > 0 && h > 0) SizeF(w.toFloat(), h.toFloat()) else SizeF(160f, 280f)
    }

    /**
     * Square (less than about 200 dp high): phase, time and controls.
     * Taller: 2 columns add what was rolled and the counters; from about
     * 3 columns (220 dp) also up next.
     */
    private fun layoutFor(size: SizeF) = when {
        size.height < 200f -> R.layout.start_widget_small
        size.width >= 220f -> R.layout.start_widget_wide
        else -> R.layout.start_widget_narrow
    }

    /** The timer's colour, as on the app's timer; Grayscale has none. */
    private fun primary(theme: WidgetTheme, preset: WidgetPreset?) = when {
        preset == null -> theme.muted
        theme.style == "grayscale" -> theme.primary
        else -> preset.color
    }

    fun update(context: Context, manager: AppWidgetManager, widgetId: Int) {
        manager.updateAppWidget(widgetId, build(context, widgetId, size(manager, widgetId)))
    }

    private fun broadcast(context: Context, action: String, widgetId: Int): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            widgetId * 4 + listOf(ACTION_TOGGLE, ACTION_PAUSE, ACTION_SKIP).indexOf(action),
            Intent(context, StartWidgetProvider::class.java)
                .setAction(action)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    private val nextIds = listOf(R.id.widget_next1, R.id.widget_next2, R.id.widget_next3)
    private val mutedIds = listOf(R.id.widget_brand, R.id.widget_group, R.id.widget_count, R.id.widget_next_title)
    private val textIds = listOf(R.id.widget_phase, R.id.widget_round) + nextIds

    internal fun build(context: Context, widgetId: Int, size: SizeF): RemoteViews {
        val layout = layoutFor(size)
        val views = RemoteViews(context.packageName, layout)
        val theme = theme(context)
        val chosen = prefs(context).getString(key(widgetId), null)
        val preset = presets(context).firstOrNull { it.id == chosen }
        val neon = theme.style == "neon"
        val primary = primary(theme, preset)
        val run = preset?.let { p -> run(context)?.takeIf { it.presetId == p.id } }

        views.setImageViewBitmap(
            R.id.widget_bg,
            background(context, size, theme, if (run?.paused == true) withAlpha(primary, 0.5f) else primary, run?.progress() ?: 0f, neon),
        )
        for (id in mutedIds) views.setTextColor(id, theme.muted)
        for (id in textIds) views.setTextColor(id, theme.text)
        views.setTextColor(R.id.widget_name, primary)

        if (preset == null) {
            // Never chosen, or the timer was deleted: tapping picks another.
            views.setViewVisibility(R.id.widget_running, View.GONE)
            views.setViewVisibility(R.id.widget_idle, View.VISIBLE)
            views.setTextViewText(R.id.widget_name, context.getString(R.string.start_widget_missing))
            views.setViewVisibility(R.id.widget_start, View.GONE)
            val pick = Intent(context, StartWidgetConfigure::class.java)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            views.setOnClickPendingIntent(
                R.id.widget_root,
                PendingIntent.getActivity(
                    context,
                    widgetId,
                    pick,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                ),
            )
            return views
        }

        // The launcher reapplies these views onto the old ones when the
        // layout stays the same, so undo what the missing-timer state set:
        // its tap-to-choose and the hidden Start button.
        views.setOnClickPendingIntent(R.id.widget_root, null)
        views.setViewVisibility(R.id.widget_start, View.VISIBLE)

        val toggle = broadcast(context, ACTION_TOGGLE, widgetId)
        views.setViewVisibility(R.id.widget_running, if (run == null) View.GONE else View.VISIBLE)
        views.setViewVisibility(R.id.widget_idle, if (run == null) View.VISIBLE else View.GONE)

        if (run == null) {
            views.setTextViewText(R.id.widget_name, preset.name)
            views.setImageViewBitmap(R.id.widget_start_bg, pill(context, primary, neon))
            views.setViewPadding(R.id.widget_start_bg, 0, 0, 0, 0) // the bitmap has its own margin
            views.setTextColor(R.id.widget_start_text, onColor(primary))
            views.setContentDescription(R.id.widget_start, "Start ${preset.name}")
            views.setOnClickPendingIntent(R.id.widget_start, toggle)
            return views
        }

        views.setTextViewText(R.id.widget_phase, run.phase)
        views.setTextViewText(R.id.widget_count, run.count)
        // The small layout has no group line, so its round line carries it.
        val round = if (layout == R.layout.start_widget_small) {
            listOf(run.round, run.group).filter { it.isNotEmpty() }.joinToString(" · ")
        } else {
            run.round
        }
        views.setTextViewText(R.id.widget_round, round)
        views.setViewVisibility(R.id.widget_round, if (round.isEmpty()) View.GONE else View.VISIBLE)
        views.setTextViewText(R.id.widget_group, run.group)
        views.setViewVisibility(R.id.widget_group, if (run.group.isEmpty()) View.GONE else View.VISIBLE)
        views.setViewVisibility(R.id.widget_next_title, if (run.next.isEmpty()) View.INVISIBLE else View.VISIBLE)
        for ((i, id) in nextIds.withIndex()) {
            views.setTextViewText(id, run.next.getOrNull(i) ?: "")
            views.setViewVisibility(id, if (i < run.next.size) View.VISIBLE else View.GONE)
        }

        // Running: the time left in the timer's colour. Paused: muted and
        // blinking, as in the app. [tick] keeps it current.
        val now = System.currentTimeMillis()
        views.setTextViewText(R.id.widget_clock, clockText(run, now))
        views.setTextColor(R.id.widget_clock, clockColor(run, theme, primary, now))

        val icon = theme.text
        views.setImageViewBitmap(R.id.widget_stop, button(context, Icon.STOP, icon, icon, 40, neon))
        views.setImageViewBitmap(
            R.id.widget_pause,
            button(context, if (run.paused) Icon.PLAY else Icon.PAUSE, primary, primary, 48, neon),
        )
        views.setImageViewBitmap(R.id.widget_skip, button(context, Icon.SKIP, icon, icon, 40, neon))
        views.setContentDescription(R.id.widget_stop, "Stop ${preset.name}")
        views.setContentDescription(R.id.widget_pause, if (run.paused) "Resume" else "Pause")
        views.setContentDescription(R.id.widget_skip, "Skip phase")
        views.setOnClickPendingIntent(R.id.widget_stop, toggle)
        views.setOnClickPendingIntent(R.id.widget_pause, broadcast(context, ACTION_PAUSE, widgetId))
        views.setOnClickPendingIntent(R.id.widget_skip, broadcast(context, ACTION_SKIP, widgetId))
        return views
    }

    // ------------------------------------------------------------ colours

    private fun withAlpha(color: Int, alpha: Float) =
        Color.argb((Color.alpha(color) * alpha).toInt(), Color.red(color), Color.green(color), Color.blue(color))

    /** Black or white text on [color], as Flutter's estimateBrightnessForColor picks. */
    private fun onColor(color: Int): Int {
        fun lin(c: Int): Double {
            val x = c / 255.0
            return if (x <= 0.03928) x / 12.92 else Math.pow((x + 0.055) / 1.055, 2.4)
        }
        val l = 0.2126 * lin(Color.red(color)) + 0.7152 * lin(Color.green(color)) + 0.0722 * lin(Color.blue(color))
        return if ((l + 0.05) * (l + 0.05) > 0.15) Color.BLACK else Color.WHITE
    }

    /**
     * Neon's glow, as in the app: blurred copies under a coloured mark, a
     * tight bright one and a wide soft one ([wide]).
     */
    private fun glowFilter(d: Float, wide: Boolean = false) =
        BlurMaskFilter((if (wide) 12 else 5) * d, BlurMaskFilter.Blur.NORMAL)

    // ------------------------------------------------------------ background

    /**
     * The widget's rounded background with the timer's progress ring along
     * its edge: a track all the way round and the part done in [color],
     * clockwise from the top centre like the app's rounded timer. Neon
     * adds a glow under the filled part.
     */
    private fun background(context: Context, size: SizeF, theme: WidgetTheme, color: Int, progress: Float, neon: Boolean): Bitmap {
        // At most 2 px per dp: sharp enough, and small enough to resend
        // every few seconds while the ring fills.
        val d = minOf(context.resources.displayMetrics.density, 2f)
        val w = (size.width * d).toInt().coerceAtLeast(1)
        val h = (size.height * d).toInt().coerceAtLeast(1)
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val corner = 24 * d
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = theme.background }
        canvas.drawRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), corner, corner, paint)

        val stroke = 5 * d
        val inset = 6 * d + stroke / 2
        val r = RectF(inset, inset, w - inset, h - inset)
        val c = corner - inset + stroke / 2
        val outline = Path().apply {
            moveTo(r.centerX(), r.top)
            lineTo(r.right - c, r.top)
            arcTo(RectF(r.right - 2 * c, r.top, r.right, r.top + 2 * c), -90f, 90f)
            lineTo(r.right, r.bottom - c)
            arcTo(RectF(r.right - 2 * c, r.bottom - 2 * c, r.right, r.bottom), 0f, 90f)
            lineTo(r.left + c, r.bottom)
            arcTo(RectF(r.left, r.bottom - 2 * c, r.left + 2 * c, r.bottom), 90f, 90f)
            lineTo(r.left, r.top + c)
            arcTo(RectF(r.left, r.top, r.left + 2 * c, r.top + 2 * c), 180f, 90f)
            lineTo(r.centerX(), r.top)
        }
        val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        canvas.drawPath(outline, Paint(line).apply { this.color = theme.track })
        if (progress > 0f) {
            val measure = PathMeasure(outline, false)
            val done = Path()
            measure.getSegment(0f, measure.length * progress, done, true)
            if (neon) {
                canvas.drawPath(done, Paint(line).apply {
                    this.color = withAlpha(color, 0.45f)
                    strokeWidth = stroke * 2.5f
                    maskFilter = glowFilter(d, wide = true)
                })
                canvas.drawPath(done, Paint(line).apply {
                    this.color = withAlpha(color, 0.75f)
                    strokeWidth = stroke * 1.5f
                    maskFilter = glowFilter(d)
                })
            }
            canvas.drawPath(done, Paint(line).apply { this.color = color })
        }
        return bmp
    }

    // ------------------------------------------------------------ buttons

    private enum class Icon { STOP, PAUSE, PLAY, SKIP }

    /**
     * A round button [dp] across: a ring and an icon, with a glow in their
     * colour for Neon. Drawn here so it can take any colour and glow.
     */
    private fun button(context: Context, icon: Icon, ring: Int, fill: Int, dp: Int, glow: Boolean): Bitmap {
        val d = context.resources.displayMetrics.density
        val px = (dp * d).toInt()
        val bmp = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val c = px / 2f
        val r = c - 7 * d // room for the glow
        val ringWidth = (if (icon == Icon.PAUSE || icon == Icon.PLAY) 2.5f else 2f) * d

        fun draw(paint: Paint.() -> Unit) {
            val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = ringWidth
                color = ring
                paint()
            }
            canvas.drawCircle(c, c, r - ringWidth / 2, stroke)
            val solid = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = fill
                paint()
            }
            val s = r * 0.42f
            when (icon) {
                Icon.STOP -> canvas.drawRoundRect(RectF(c - s * 0.75f, c - s * 0.75f, c + s * 0.75f, c + s * 0.75f), 2 * d, 2 * d, solid)
                Icon.PAUSE -> {
                    val w = s * 0.42f
                    val gap = s * 0.36f
                    canvas.drawRoundRect(RectF(c - gap - w, c - s, c - gap, c + s), w / 2, w / 2, solid)
                    canvas.drawRoundRect(RectF(c + gap, c - s, c + gap + w, c + s), w / 2, w / 2, solid)
                }
                Icon.PLAY -> canvas.drawPath(triangle(c - s * 0.7f, c, s), solid)
                Icon.SKIP -> {
                    canvas.drawPath(triangle(c - s * 0.95f, c, s * 0.9f), solid)
                    val w = s * 0.3f
                    canvas.drawRoundRect(RectF(c + s * 0.6f, c - s * 0.9f, c + s * 0.6f + w, c + s * 0.9f), w / 2, w / 2, solid)
                }
            }
        }

        if (glow) {
            draw {
                maskFilter = glowFilter(d)
                alpha = 220
            }
        }
        draw {}
        return bmp
    }

    /** A right-pointing triangle from [left], [s] tall either side of [cy]. */
    private fun triangle(left: Float, cy: Float, s: Float) = Path().apply {
        moveTo(left, cy - s)
        lineTo(left + s * 1.7f, cy)
        lineTo(left, cy + s)
        close()
    }

    /** The Start button's shape (104 × 48 dp, with room for the glow). */
    private fun pill(context: Context, color: Int, glow: Boolean): Bitmap {
        val d = context.resources.displayMetrics.density
        val bmp = Bitmap.createBitmap((104 * d).toInt(), (48 * d).toInt(), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val box = RectF(5 * d, 5 * d, bmp.width - 5 * d, bmp.height - 5 * d)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color }
        if (glow) {
            val halo = Paint(paint).apply {
                maskFilter = glowFilter(d)
                alpha = 190
            }
            canvas.drawRoundRect(box, box.height() / 2, box.height() / 2, halo)
        }
        canvas.drawRoundRect(box, box.height() / 2, box.height() / 2, paint)
        return bmp
    }
}

/** Asks which timer a new (or reconfigured) widget starts. */
class StartWidgetConfigure : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val widgetId = intent?.extras?.getInt(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        // Backing out cancels placing the widget.
        setResult(RESULT_CANCELED, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId))
        if (widgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish()
            return
        }
        val presets = StartWidget.presets(this)
        val dialog = AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog_Alert)
            .setTitle(R.string.start_widget_choose)
            .setOnCancelListener { finish() }
        if (presets.isEmpty()) {
            dialog.setMessage(R.string.start_widget_none)
                .setPositiveButton(android.R.string.ok) { _, _ -> finish() }
        } else {
            dialog.setItems(presets.map { it.name }.toTypedArray()) { _, which ->
                StartWidget.choose(this, widgetId, presets[which].id)
                setResult(
                    RESULT_OK,
                    Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId),
                )
                finish()
            }
        }
        dialog.show()
    }
}
