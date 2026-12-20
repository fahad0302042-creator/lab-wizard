package com.labwizard.lab_wizard

import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

class MainActivity : FlutterActivity() {
    // The action sounds live in res/raw and are played by a single SoundPool:
    // they are a few dozen milliseconds long and need to start with the
    // gesture, not after a media player has spun up.
    private var sounds: SoundPool? = null
    private val soundIds = HashMap<String, Int>()

    // The bundled sounds, keyed by the name Dart sends over.
    private val soundFiles = mapOf(
        "lw_tick" to R.raw.lw_tick,
        "lw_broke" to R.raw.lw_broke,
        "lw_backin" to R.raw.lw_backin,
        "lw_saved" to R.raw.lw_saved,
        "lw_undo" to R.raw.lw_undo,
        "lw_error" to R.raw.lw_error,
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lab_wizard/timezone")
            .setMethodCallHandler { call, result ->
                if (call.method == "localTimeZone") {
                    result.success(TimeZone.getDefault().id)
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lab_wizard/sound")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "init" -> {
                        ensureSounds()
                        result.success(null)
                    }
                    "play" -> {
                        val name = call.argument<String>("sound")
                        if (name != null) playSound(name)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun ensureSounds() {
        if (sounds != null) return
        val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val pool = SoundPool.Builder()
            .setMaxStreams(4)
            .setAudioAttributes(attributes)
            .build()
        for ((name, res) in soundFiles) {
            soundIds[name] = pool.load(this, res, 1)
        }
        sounds = pool
    }

    // Plays one sound, unless the phone is on silent or Do Not Disturb. A
    // silent phone stays silent — that is the user's own switch and the app
    // must not talk over it.
    private fun playSound(name: String) {
        ensureSounds()
        val pool = sounds ?: return
        val id = soundIds[name] ?: return
        val audio = getSystemService(AUDIO_SERVICE) as? AudioManager ?: return
        if (audio.ringerMode != AudioManager.RINGER_MODE_NORMAL) return
        val volume = audio.getStreamVolume(AudioManager.STREAM_NOTIFICATION).toFloat()
        if (volume <= 0f) return
        pool.play(id, 1f, 1f, 1, 0, 1f)
    }

    override fun onDestroy() {
        sounds?.release()
        sounds = null
        super.onDestroy()
    }
}
