package com.brucewayne.pomodice

import android.content.Context
import android.media.AudioAttributes
import android.media.SoundPool
import io.flutter.FlutterInjector
import java.io.File

/**
 * Plays the alert sounds on Android with a SoundPool on the alarm stream,
 * so they keep playing while the app is in the background or the screen
 * is off (and use the alarm volume, like a clock app).
 */
object AlertSounds {
    private var pool: SoundPool? = null
    private val ids = mutableMapOf<String, Int>()
    private val loaded = mutableSetOf<Int>()
    private val pending = mutableSetOf<Int>()

    /** The stream playing now; a new sound stops it first. */
    private var current = 0

    private fun start(p: SoundPool, id: Int) {
        if (current != 0) p.stop(current)
        current = p.play(id, 1f, 1f, 1, 0, 1f)
    }

    /** [path] is a custom sound's file; built-in sounds come by [name]. */
    fun play(context: Context, name: String, path: String? = null) {
        val p = pool ?: SoundPool.Builder()
            .setMaxStreams(2)
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
            .build()
            .also { sp ->
                pool = sp
                sp.setOnLoadCompleteListener { pool, id, status ->
                    if (status == 0) {
                        loaded += id
                        if (pending.remove(id)) start(pool, id)
                    }
                }
            }
        val id = ids.getOrPut(path ?: name) { p.load(path ?: file(context, name).path, 1) }
        // Only the newest sound plays: drop any still waiting to load.
        pending.clear()
        if (current != 0) {
            p.stop(current)
            current = 0
        }
        if (id in loaded) start(p, id) else pending += id
    }

    /** Flutter assets live inside the APK; copy each one to a file once. */
    private fun file(context: Context, name: String): File {
        val out = File(context.cacheDir, "sound_$name.wav")
        if (!out.exists()) {
            val key = FlutterInjector.instance().flutterLoader()
                .getLookupKeyForAsset("assets/sounds/$name.wav")
            context.assets.open(key).use { input -> out.outputStream().use { input.copyTo(it) } }
        }
        return out
    }
}
