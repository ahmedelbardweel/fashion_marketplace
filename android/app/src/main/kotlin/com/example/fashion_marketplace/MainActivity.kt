package com.example.fashion_marketplace

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.app.ActivityManager
import android.os.PowerManager
import android.media.ToneGenerator
import android.os.Build
import android.os.Bundle
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private var bodyAnalysis: BodyAnalysisHandler? = null
    private var viduLiveRtc: ViduLiveRtcHandler? = null
    private var toneGenerator: ToneGenerator? = null
    private var soundExecutor: ExecutorService? = null
    private var assistantPlayer: MediaPlayer? = null
    private var assistantPlayResult: MethodChannel.Result? = null

    private fun stopAssistantAudio(completed: Boolean) {
        val player = assistantPlayer
        assistantPlayer = null
        if (player != null) {
            try {
                player.setOnCompletionListener(null)
                player.setOnErrorListener(null)
                if (player.isPlaying) player.stop()
            } catch (_: Throwable) {}
            try {
                player.release()
            } catch (_: Throwable) {}
        }
        val pending = assistantPlayResult
        assistantPlayResult = null
        if (pending != null) {
            try {
                pending.success(completed)
            } catch (_: Throwable) {}
        }
    }

    private fun ensureSoundExecutor(): ExecutorService {
        val current = soundExecutor
        if (current != null && !current.isShutdown) return current
        return Executors.newSingleThreadExecutor { runnable ->
            Thread(runnable, "fashion-tryon-sound").apply { isDaemon = true }
        }.also { soundExecutor = it }
    }

    private fun getToneGeneratorOnSoundThread(): ToneGenerator? {
        if (toneGenerator == null) {
            toneGenerator = try {
                ToneGenerator(AudioManager.STREAM_MUSIC, 65)
            } catch (_: Throwable) {
                null
            }
        }
        return toneGenerator
    }

    private fun releaseToneGeneratorOnSoundThread() {
        try {
            toneGenerator?.release()
        } catch (_: Throwable) {}
        toneGenerator = null
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // Allow drawing into camera cutout area on devices with notches/hole punch
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes.layoutInDisplayCutoutMode =
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fashion/tryon_performance")
            .setMethodCallHandler { call, result ->
                if (call.method != "budget") {
                    result.notImplemented()
                } else {
                    val memory = ActivityManager.MemoryInfo()
                    val manager = getSystemService(ACTIVITY_SERVICE) as ActivityManager
                    manager.getMemoryInfo(memory)
                    val thermal = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        (getSystemService(POWER_SERVICE) as PowerManager).currentThermalStatus
                    } else 0
                    result.success(mapOf(
                        "constrained" to (manager.isLowRamDevice || memory.lowMemory || thermal >= 3),
                        "critical" to (thermal >= 4),
                    ))
                }
            }
        bodyAnalysis = BodyAnalysisHandler(applicationContext)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fashion/body_analysis")
            .setMethodCallHandler(bodyAnalysis)

        val viduHandler = ViduLiveRtcHandler(applicationContext)
        viduLiveRtc = viduHandler
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fashion/vidu_rtc/methods")
            .setMethodCallHandler(viduHandler)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "fashion/vidu_rtc/events")
            .setStreamHandler(viduHandler)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "fashion/vidu_rtc_view",
            ViduRtcViewFactory(viduHandler),
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fashion/tryon_sound")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "tick" -> {
                        // Reply immediately and play off the UI thread so ToneGenerator
                        // never stalls or contends with LiveKit AudioManager switches.
                        result.success(null)
                        try {
                            ensureSoundExecutor().execute {
                                try {
                                    getToneGeneratorOnSoundThread()
                                        ?.startTone(ToneGenerator.TONE_PROP_BEEP, 55)
                                } catch (_: Throwable) {}
                            }
                        } catch (_: Throwable) {}
                    }
                    "go" -> {
                        result.success(null)
                        try {
                            ensureSoundExecutor().execute {
                                try {
                                    getToneGeneratorOnSoundThread()
                                        ?.startTone(ToneGenerator.TONE_PROP_ACK, 130)
                                } catch (_: Throwable) {}
                            }
                        } catch (_: Throwable) {}
                    }
                    "release" -> {
                        result.success(null)
                        try {
                            ensureSoundExecutor().execute {
                                releaseToneGeneratorOnSoundThread()
                            }
                        } catch (_: Throwable) {}
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fashion/screen_brightness")
            .setMethodCallHandler { call, result ->
                runOnUiThread {
                    try {
                        val attrs = window.attributes
                        when (call.method) {
                            "setMax" -> {
                                attrs.screenBrightness = 1.0f
                                window.attributes = attrs
                                result.success(null)
                            }
                            "restore" -> {
                                attrs.screenBrightness =
                                    WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                                window.attributes = attrs
                                result.success(null)
                            }
                            else -> result.notImplemented()
                        }
                    } catch (_: Throwable) {
                        result.success(null)
                    }
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fashion/app_icon")
            .setMethodCallHandler { call, result ->
                if (call.method != "setIcon") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val iconKey =
                    call.argument<String>("icon")
                        ?: call.argument<String>("style")
                        ?: "default"
                try {
                    applyLauncherIcon(iconKey)
                    result.success(true)
                } catch (_: Throwable) {
                    result.success(false)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fashion/haptics")
            .setMethodCallHandler { call, result ->
                val handled = when (call.method) {
                    "testVibration" -> {
                        result.success(testVibration(call.arguments as? String))
                        return@setMethodCallHandler
                    }
                    "openSoundSettings" -> try {
                        startActivity(android.content.Intent(android.provider.Settings.ACTION_SOUND_SETTINGS))
                        true
                    } catch (_: Exception) {
                        false
                    }
                    "tap", "selection", "soft", "medium", "heavy", "favorite", "success", "cart", "order", "reveal", "warning", "error" -> triggerHaptic(call.method, call.arguments as? String)
                    else -> {
                        result.notImplemented()
                        return@setMethodCallHandler
                    }
                }
                result.success(handled)
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fashion/assistant_audio")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "play" -> {
                        stopAssistantAudio(false)
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val mp = MediaPlayer()
                            mp.setAudioAttributes(
                                AudioAttributes.Builder()
                                    .setUsage(AudioAttributes.USAGE_ASSISTANT)
                                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                                    .build()
                            )
                            mp.setDataSource(path)
                            mp.setOnCompletionListener {
                                runOnUiThread { stopAssistantAudio(true) }
                            }
                            mp.setOnErrorListener { _, _, _ ->
                                runOnUiThread { stopAssistantAudio(false) }
                                true
                            }
                            mp.prepare()
                            mp.start()
                            assistantPlayer = mp
                            assistantPlayResult = result
                        } catch (_: Throwable) {
                            stopAssistantAudio(false)
                            result.success(false)
                        }
                    }
                    "stop" -> {
                        stopAssistantAudio(false)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun getDeviceVibrator(): Vibrator? {
        val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val manager = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
            manager?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
        return if (vibrator != null && vibrator.hasVibrator()) vibrator else null
    }

    @Suppress("DEPRECATION")
    private fun legacyTouchDisabled(): Boolean = android.provider.Settings.System.getInt(
        contentResolver, android.provider.Settings.System.HAPTIC_FEEDBACK_ENABLED, 1
    ) == 0

    // Android can acknowledge a request without moving the motor. Report
    // observable conditions only, and never promise that the pulse was felt.
    private fun testVibration(level: String?): String = try {
        when {
            getDeviceVibrator() == null -> "noMotor"
            Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU && legacyTouchDisabled() -> "disabled"
            !triggerHaptic("preview", level) -> "failed"
            legacyTouchDisabled() -> "checkSettings"
            else -> "requested"
        }
    } catch (_: Exception) {
        "failed"
    }

    private fun triggerHaptic(type: String, level: String?): Boolean {
        return try {
            // On Android 13+ let USAGE_TOUCH apply the device's actual touch
            // intensity. The legacy on/off flag can disagree with it.
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU && legacyTouchDisabled()) {
                return false
            }

            val vibrator = getDeviceVibrator() ?: return false
            // Full-power starts help slower motors reach perceptible speed.
            // Only scale the active portions, never the gaps between pulses.
            val durationScale = when (level) {
                "light" -> 0.65
                "strong" -> 1.45
                else -> 1.0
            }
            val amplitude = when (level) {
                "light" -> 165
                "strong" -> 255
                else -> 225
            }
            val pattern = when (type) {
                "preview" -> intArrayOf(70, 140, 90)
                "soft" -> intArrayOf(22)
                "selection" -> intArrayOf(26)
                "medium" -> intArrayOf(40)
                "heavy" -> intArrayOf(52)
                "favorite" -> intArrayOf(34, 62, 25)
                "cart" -> intArrayOf(25, 55, 38)
                "order" -> intArrayOf(35, 85, 56)
                "reveal" -> intArrayOf(26, 105, 48)
                "success" -> intArrayOf(28, 72, 38)
                "warning" -> intArrayOf(44, 85, 44)
                "error" -> intArrayOf(36, 58, 36, 58, 36)
                else -> intArrayOf(32)
            }
            val timings = LongArray(pattern.size + 1)
            val amplitudes = IntArray(timings.size)
            for ((i, ms) in pattern.withIndex()) {
                if (i % 2 == 0) {
                    timings[i + 1] = (ms * durationScale).toLong()
                    amplitudes[i + 1] = amplitude
                } else timings[i + 1] = ms.toLong()
            }
            @Suppress("DEPRECATION")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val effect = if (pattern.size == 1) {
                    VibrationEffect.createOneShot(timings[1], amplitude)
                } else {
                    VibrationEffect.createWaveform(timings, amplitudes, -1)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    vibrator.vibrate(effect, android.os.VibrationAttributes.createForUsage(
                        android.os.VibrationAttributes.USAGE_TOUCH))
                } else {
                    vibrator.vibrate(effect, AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION).build())
                }
            } else {
                vibrator.vibrate(timings, -1)
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun applyLauncherIcon(iconKey: String) {
        val pm = applicationContext.packageManager
        val pkg = applicationContext.packageName
        val classPrefix = MainActivity::class.java.`package`?.name ?: pkg

        val aliasMap = mapOf(
            "default" to "MainActivityMen",
            "dark" to "MainActivityDark",
            "dark_satin" to "MainActivityDarkSatin",
            "dark_brushed" to "MainActivityDarkBrushed",
            "ramadan" to "MainActivityRamadan",
            "ramadan_mosque" to "MainActivityRamadanMosque",
            "ramadan_royal" to "MainActivityRamadanRoyal",
            "eid" to "MainActivityEid",
            "eid_crescent" to "MainActivityEidCrescent",
            "eid_gifts" to "MainActivityEidGifts",
            "black_friday" to "MainActivityBlackFriday",
            "white_friday" to "MainActivityWhiteFriday",
            "vip_sale" to "MainActivityVipSale",
            "flash_sale" to "MainActivityFlashSale",
            "white_sale" to "MainActivityWhiteSale",
            "white_sale_ribbon" to "MainActivityWhiteSaleRibbon",
            "winter" to "MainActivityWinter",
            "summer" to "MainActivitySummer",
            "spring" to "MainActivitySpring",
            "new_year" to "MainActivityNewYear",
            "back_to_school" to "MainActivityBackToSchool",
        )
        val allAliases = aliasMap.values.toList() + "MainActivityWomen"
        val normalizedKey = if (aliasMap.containsKey(iconKey)) iconKey else "default"
        val targetAlias = aliasMap[normalizedKey] ?: "MainActivityMen"
        val targetComponent = ComponentName(pkg, "$classPrefix.$targetAlias")

        fun isAliasEnabled(aliasName: String, state: Int): Boolean {
            return when (state) {
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED -> false
                else -> aliasName == "MainActivityMen"
            }
        }

        val targetEnabled = isAliasEnabled(
            targetAlias,
            pm.getComponentEnabledSetting(targetComponent),
        )
        val othersDisabled = allAliases
            .filter { it != targetAlias }
            .all { alias ->
                val comp = ComponentName(pkg, "$classPrefix.$alias")
                !isAliasEnabled(alias, pm.getComponentEnabledSetting(comp))
            }

        if (targetEnabled && othersDisabled) return

        // Always enable the new launcher alias BEFORE disabling previous ones.
        if (!targetEnabled) {
            pm.setComponentEnabledSetting(
                targetComponent,
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP,
            )
        }
        for (alias in allAliases) {
            if (alias == targetAlias) continue
            val comp = ComponentName(pkg, "$classPrefix.$alias")
            if (isAliasEnabled(alias, pm.getComponentEnabledSetting(comp))) {
                pm.setComponentEnabledSetting(
                    comp,
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP,
                )
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fashion/tryon_performance")
            .setMethodCallHandler(null)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fashion/body_analysis")
            .setMethodCallHandler(null)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fashion/vidu_rtc/methods")
            .setMethodCallHandler(null)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "fashion/vidu_rtc/events")
            .setStreamHandler(null)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fashion/tryon_sound")
            .setMethodCallHandler(null)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fashion/screen_brightness")
            .setMethodCallHandler(null)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fashion/app_icon")
            .setMethodCallHandler(null)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fashion/haptics")
            .setMethodCallHandler(null)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fashion/assistant_audio")
            .setMethodCallHandler(null)
        stopAssistantAudio(false)
        viduLiveRtc?.dispose()
        viduLiveRtc = null
        val exec = soundExecutor
        soundExecutor = null
        if (exec != null && !exec.isShutdown) {
            try {
                exec.execute { releaseToneGeneratorOnSoundThread() }
            } catch (_: Throwable) {}
            exec.shutdown()
        } else {
            releaseToneGeneratorOnSoundThread()
        }
        bodyAnalysis?.dispose()
        bodyAnalysis = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
