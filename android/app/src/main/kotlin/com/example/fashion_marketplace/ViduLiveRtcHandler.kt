package com.example.fashion_marketplace

import android.content.Context
import android.graphics.Color
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.TextureView
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import com.alivc.rtc.AliRtcEngine
import com.alivc.rtc.AliRtcEngineEventListener
import com.alivc.rtc.AliRtcEngineNotify
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * Native Android bridge for Vidu S2-Editing Real-Time Virtual Try-On (AliRTC).
 *
 * Renders both local camera preview and remote AI-edited video stream inside a
 * single Flutter PlatformView (`fashion/vidu_rtc_view`) using TextureViews so
 * Flutter overlays, animations, and instant before/after comparison work smoothly.
 */
class ViduLiveRtcHandler(private val appContext: Context) :
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {

    private val mainHandler = Handler(Looper.getMainLooper())
    private var engine: AliRtcEngine? = null
    private var eventSink: EventChannel.EventSink? = null

    private var containerView: FrameLayout? = null
    private var localTextureView: TextureView? = null
    private var remoteTextureView: TextureView? = null

    private var targetRenderUid: String = ""
    private var boundRemoteUid: String? = null
    private var hasRemoteFrame: Boolean = false
    private var showOriginal: Boolean = false
    private var isFrontCamera: Boolean = true
    private var activeCameraFront: Boolean = true
    private var previewStarted: Boolean = false
    private var joinedChannel: Boolean = false
    private var lastDestroyAtMs: Long = 0L

    fun createPlatformView(context: Context): PlatformView {
        val root = FrameLayout(context).apply {
            setBackgroundColor(Color.BLACK)
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
        }
        containerView = root
        ensureTextureViews(context)
        rebindViewsIfNeeded()
        if (previewStarted) {
            try {
                engine?.startPreview()
            } catch (_: Throwable) {}
        }

        return object : PlatformView {
            override fun getView(): View = root
            override fun dispose() {
                if (containerView === root) {
                    containerView = null
                    localTextureView = null
                    remoteTextureView = null
                }
            }
        }
    }

    private fun ensureTextureViews(context: Context) {
        val root = containerView ?: return
        val rtc = engine ?: return
        if (localTextureView != null && remoteTextureView != null) return

        root.removeAllViews()
        val matchParent = FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.MATCH_PARENT,
        )

        // AliRTC's native C++ renderer invokes JNI `setNative(long)` on the view,
        // so the TextureViews MUST be created via `rtc.createRenderTextureView(context)`
        // rather than a plain `android.view.TextureView(context)`.
        val localTv = (rtc.createRenderTextureView(context) ?: TextureView(context)).apply {
            layoutParams = matchParent
            visibility = View.VISIBLE
        }
        val remoteTv = (rtc.createRenderTextureView(context) ?: TextureView(context)).apply {
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
            // Keep the remote renderer drawable behind the local preview until
            // the SDK reports an actual first frame.
            visibility = View.VISIBLE
        }

        root.addView(remoteTv)
        root.addView(localTv)
        localTextureView = localTv
        remoteTextureView = remoteTv
    }

    private fun rebindViewsIfNeeded() {
        val rtc = engine ?: return
        val localTv = localTextureView
        if (localTv != null) {
            val localCanvas = AliRtcEngine.AliRtcVideoCanvas().apply {
                view = localTv
                renderMode = AliRtcEngine.AliRtcRenderMode.AliRtcRenderModeClip
                mirrorMode = AliRtcEngine.AliRtcRenderMirrorMode.AliRtcRenderMirrorModeOnlyFront
            }
            rtc.setLocalViewConfig(localCanvas, AliRtcEngine.AliRtcVideoTrack.AliRtcVideoTrackCamera)
        }
        val uid = boundRemoteUid
        val remoteTv = remoteTextureView
        if (uid != null && remoteTv != null) {
            val remoteCanvas = AliRtcEngine.AliRtcVideoCanvas().apply {
                view = remoteTv
                renderMode = AliRtcEngine.AliRtcRenderMode.AliRtcRenderModeClip
                mirrorMode = AliRtcEngine.AliRtcRenderMirrorMode.AliRtcRenderMirrorModeAllDisable
            }
            rtc.setRemoteViewConfig(remoteCanvas, uid, AliRtcEngine.AliRtcVideoTrack.AliRtcVideoTrackCamera)
        }
        updateLayerVisibility()
    }

    private fun updateLayerVisibility() {
        mainHandler.post {
            val remoteTv = remoteTextureView ?: return@post
            remoteTv.visibility = View.VISIBLE
            localTextureView?.visibility =
                if (hasRemoteFrame && !showOriginal) View.INVISIBLE else View.VISIBLE
        }
    }

    private fun emit(type: String, extras: Map<String, Any?> = emptyMap()) {
        val sourceEngine = engine
        mainHandler.post {
            if (engine !== sourceEngine) return@post
            val payload = HashMap<String, Any?>()
            payload["type"] = type
            payload.putAll(extras)
            eventSink?.success(payload)
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startPreview" -> {
                val preferFront = call.argument<Boolean>("useFrontCamera") ?: true
                val dataSaver = call.argument<Boolean>("dataSaver") ?: true
                val elapsedSinceDestroy = SystemClock.elapsedRealtime() - lastDestroyAtMs
                val settleDelayMs = if (lastDestroyAtMs > 0L && elapsedSinceDestroy < 650L) {
                    650L - elapsedSinceDestroy
                } else {
                    0L
                }
                mainHandler.postDelayed({
                    try {
                        startCameraPreview(preferFront, dataSaver)
                        result.success(true)
                    } catch (e: UnsupportedOperationException) {
                        result.error("abi_unsupported", e.message ?: "Unsupported emulator ABI", null)
                    } catch (e: Throwable) {
                        result.error("preview_failed", e.message ?: "AliRTC preview failed", null)
                    }
                }, settleDelayMs)
            }

            "join" -> {
                val token = call.argument<String>("token")?.trim().orEmpty()
                val channelId = call.argument<String>("channelId")?.trim().orEmpty()
                val userId = call.argument<String>("userId")?.trim().orEmpty()
                val renderUid = call.argument<String>("renderUid")?.trim().orEmpty()
                val dataSaver = call.argument<Boolean>("dataSaver") ?: true
                val preferFront = call.argument<Boolean>("useFrontCamera") ?: true
                if (token.isEmpty()) {
                    result.error("invalid_args", "Missing AliRTC token", null)
                    return
                }
                mainHandler.post {
                    try {
                        joinChannel(
                            token = token,
                            channelId = channelId,
                            userId = userId,
                            renderUid = renderUid,
                            dataSaver = dataSaver,
                            preferFront = preferFront,
                        )
                        result.success(true)
                    } catch (e: UnsupportedOperationException) {
                        result.error("abi_unsupported", e.message ?: "Unsupported emulator ABI", null)
                    } catch (e: Throwable) {
                        result.error("join_failed", e.message ?: "AliRTC join failed", null)
                    }
                }
            }

            "switchCamera" -> {
                mainHandler.post {
                    try {
                        val rtc = engine
                        if (rtc != null) {
                            rtc.switchCamera()
                            activeCameraFront = !activeCameraFront
                            isFrontCamera = activeCameraFront
                        } else {
                            isFrontCamera = !isFrontCamera
                            activeCameraFront = isFrontCamera
                        }
                        result.success(isFrontCamera)
                    } catch (e: Throwable) {
                        result.error("switch_camera_failed", e.message, null)
                    }
                }
            }

            "setShowOriginal" -> {
                val original = call.argument<Boolean>("showOriginal") ?: false
                showOriginal = original
                updateLayerVisibility()
                result.success(null)
            }

            "setBandwidthMode" -> {
                val dataSaver = call.argument<Boolean>("dataSaver") ?: true
                mainHandler.post {
                    try {
                        applyVideoEncoderProfile(dataSaver)
                        result.success(null)
                    } catch (e: Throwable) {
                        result.error("encoder_failed", e.message, null)
                    }
                }
            }

            "leave" -> {
                mainHandler.post {
                    teardownEngine()
                    result.success(null)
                }
            }

            else -> result.notImplemented()
        }
    }

    private fun applyVideoEncoderProfile(dataSaver: Boolean) {
        val rtc = engine ?: return
        val cfg = AliRtcEngine.AliRtcVideoEncoderConfiguration().apply {
            if (dataSaver) {
                dimensions = AliRtcEngine.AliRtcVideoDimensions(544, 952)
                frameRate = 15
                bitrate = 650
                minBitrate = 250
            } else {
                dimensions = AliRtcEngine.AliRtcVideoDimensions(720, 1280)
                frameRate = 20
                bitrate = 1200
                minBitrate = 500
            }
        }
        rtc.setVideoEncoderConfiguration(cfg)
    }

    private fun ensureEngine(): AliRtcEngine {
        val existing = engine
        if (existing != null) return existing
        val primaryAbi = Build.SUPPORTED_ABIS.firstOrNull().orEmpty()
        val rtc = try {
            AliRtcEngine.getInstance(appContext)
        } catch (e: UnsatisfiedLinkError) {
            null
        }
        if (rtc == null) {
            if (primaryAbi.startsWith("x86")) {
                throw UnsupportedOperationException(
                    "AliRTC native library (liball_in_one.so) only supports ARM64/ARMv7 physical Android devices, not $primaryAbi emulators.",
                )
            }
            throw IllegalStateException("AliRtcEngine unavailable (ABI=$primaryAbi)")
        }
        engine = rtc

        rtc.setRtcEngineEventListener(object : AliRtcEngineEventListener() {
            override fun onJoinChannelResult(
                result: Int,
                channel: String?,
                userIdCb: String?,
                elapsed: Int,
            ) {
                if (engine !== rtc) return
                if (result == 0) {
                    emit("joined", mapOf("channel" to (channel ?: "")))
                } else {
                    emit(
                        "error",
                        mapOf("code" to result, "message" to "AliRTC join failed ($result)"),
                    )
                }
            }

            override fun onOccurError(error: Int, message: String?) {
                if (engine !== rtc) return
                val msg = message ?: "RTC error $error"
                android.util.Log.w("ViduLiveRtc", "onOccurError code=$error message=$msg")
                // Ignore benign zero/status callbacks and transient subscribe errors
                // (`16974852` / "Subscribe failed due to error state") which fire when
                // `onRemoteUserOnLineNotify` races ahead of `onRemoteTrackAvailableNotify`.
                if (error == 0 ||
                    error == 16974852 ||
                    msg.contains("Subscribe failed", ignoreCase = true) ||
                    hasRemoteFrame
                ) {
                    return
                }
                emit("error", mapOf("code" to error, "message" to msg))
            }

            override fun onConnectionStatusChange(
                status: AliRtcEngine.AliRtcConnectionStatus?,
                reason: AliRtcEngine.AliRtcConnectionStatusChangeReason?,
            ) {
                if (engine !== rtc) return
                emit(
                    "connectionStatus",
                    mapOf(
                        "status" to (status?.name ?: "unknown"),
                        "reason" to (reason?.name ?: "unknown"),
                    ),
                )
            }
        })

        rtc.setRtcEngineNotify(object : AliRtcEngineNotify() {
            override fun onRemoteUserOnLineNotify(uid: String?, elapsed: Int) {
                if (engine !== rtc) return
                if (uid != null) {
                    emit("remoteOnline", mapOf("uid" to uid))
                    mainHandler.post {
                        if (engine !== rtc || !joinedChannel) return@post
                        val isTarget =
                            targetRenderUid.isEmpty() ||
                                uid == targetRenderUid ||
                                uid == boundRemoteUid ||
                                boundRemoteUid == null
                        if (isTarget) {
                            // Bind the render canvas only; wait for onRemoteTrackAvailableNotify
                            // before calling subscribeRemoteVideoStream so AliRTC never throws
                            // error 16974852 ("Subscribe failed due to error state").
                            attachRemoteCanvasOnly(uid)
                        }
                    }
                }
            }

            override fun onRemoteUserOffLineNotify(
                uid: String?,
                reason: AliRtcEngine.AliRtcUserOfflineReason?,
            ) {
                mainHandler.post {
                if (engine !== rtc) return@post
                if (uid != null && uid == boundRemoteUid) {
                    hasRemoteFrame = false
                    boundRemoteUid = null
                    updateLayerVisibility()
                    emit("remoteOffline", mapOf("uid" to uid))
                }
                }
            }

            override fun onRemoteTrackAvailableNotify(
                uid: String?,
                audioTrack: AliRtcEngine.AliRtcAudioTrack?,
                videoTrack: AliRtcEngine.AliRtcVideoTrack?,
            ) {
                if (uid == null || engine !== rtc) return
                val hasCamera =
                    videoTrack == AliRtcEngine.AliRtcVideoTrack.AliRtcVideoTrackCamera ||
                        videoTrack == AliRtcEngine.AliRtcVideoTrack.AliRtcVideoTrackBoth ||
                        videoTrack == AliRtcEngine.AliRtcVideoTrack.AliRtcVideoTrackScreen
                if (hasCamera) {
                    mainHandler.post {
                        if (engine !== rtc || !joinedChannel) return@post
                        val isTarget =
                            targetRenderUid.isEmpty() ||
                                uid == targetRenderUid ||
                                uid == boundRemoteUid ||
                                boundRemoteUid == null
                        if (isTarget) {
                            attachRemoteStream(uid)
                        }
                    }
                }
            }

            override fun onFirstRemoteVideoFrameDrawn(
                uid: String?,
                videoTrack: AliRtcEngine.AliRtcVideoTrack?,
                width: Int,
                height: Int,
                elapsed: Int,
            ) {
                if (uid == null) return
                mainHandler.post {
                    if (engine !== rtc || !joinedChannel) return@post
                    if (boundRemoteUid == null) {
                        boundRemoteUid = uid
                    }
                    hasRemoteFrame = true
                    updateLayerVisibility()
                    emit(
                        "remoteFirstFrame",
                        mapOf("uid" to uid, "width" to width, "height" to height),
                    )
                }
            }
        })

        rtc.setChannelProfile(AliRtcEngine.AliRTCSdkChannelProfile.AliRTCSdkInteractiveLive)
        rtc.setClientRole(AliRtcEngine.AliRTCSdkClientRole.AliRTCSdkInteractive)
        rtc.setAudioOnlyMode(false)
        rtc.setDefaultSubscribeAllRemoteAudioStreams(false)
        rtc.setDefaultSubscribeAllRemoteVideoStreams(true)
        return rtc
    }

    private fun configureCameraDirectionBeforePreview(rtc: AliRtcEngine, preferFront: Boolean) {
        try {
            val capturerCfg = AliRtcEngine.AliEngineCameraCapturerConfiguration().apply {
                cameraDirection = if (preferFront) {
                    AliRtcEngine.AliRtcCameraDirection.CAMERA_FRONT
                } else {
                    AliRtcEngine.AliRtcCameraDirection.CAMERA_REAR
                }
            }
            rtc.setCameraCapturerConfiguration(capturerCfg)
            activeCameraFront = preferFront
        } catch (_: Throwable) {}
    }

    private fun startCameraPreview(preferFront: Boolean, dataSaver: Boolean) {
        if (joinedChannel) {
            teardownEngine()
        }
        isFrontCamera = preferFront
        hasRemoteFrame = false
        showOriginal = false
        val wasPreviewStarted = previewStarted
        val rtc = ensureEngine()
        applyVideoEncoderProfile(dataSaver)
        val root = containerView
        if (root != null) {
            ensureTextureViews(root.context)
            rebindViewsIfNeeded()
        }
        if (!wasPreviewStarted) {
            configureCameraDirectionBeforePreview(rtc, preferFront)
            rtc.startPreview()
            previewStarted = true
        } else if (activeCameraFront != preferFront) {
            rtc.switchCamera()
            activeCameraFront = preferFront
        }
        updateLayerVisibility()
    }

    private fun joinChannel(
        token: String,
        channelId: String,
        userId: String,
        renderUid: String,
        dataSaver: Boolean,
        preferFront: Boolean,
    ) {
        if (joinedChannel) {
            teardownEngine()
        }
        targetRenderUid = renderUid
        boundRemoteUid = null
        hasRemoteFrame = false
        showOriginal = false
        isFrontCamera = preferFront

        val rtc = ensureEngine()
        applyVideoEncoderProfile(dataSaver)

        val root = containerView
        if (root != null) {
            ensureTextureViews(root.context)
            rebindViewsIfNeeded()
        }

        if (!previewStarted) {
            configureCameraDirectionBeforePreview(rtc, preferFront)
            rtc.startPreview()
            previewStarted = true
        } else if (activeCameraFront != preferFront) {
            rtc.switchCamera()
            activeCameraFront = preferFront
        }
        rtc.publishLocalVideoStream(true)
        rtc.publishLocalAudioStream(false)
        joinedChannel = true

        // Single-parameter Base64 V2 token from Vidu already encapsulates appId,
        // channelId, userId, timestamp, and signature; pass null for channelId/userId.
        val joinCode = rtc.joinChannel(
            token,
            null,
            null,
            userId.ifEmpty { "customer" },
        )
        if (joinCode != 0) {
            joinedChannel = false
            throw IllegalStateException("AliRTC joinChannel returned error code $joinCode")
        }
    }

    private fun attachRemoteCanvasOnly(uid: String) {
        val rtc = engine ?: return
        val root = containerView
        if (root != null) {
            ensureTextureViews(root.context)
        }
        val remoteTv = remoteTextureView ?: return
        boundRemoteUid = uid
        val remoteCanvas = AliRtcEngine.AliRtcVideoCanvas().apply {
            view = remoteTv
            renderMode = AliRtcEngine.AliRtcRenderMode.AliRtcRenderModeClip
            mirrorMode = AliRtcEngine.AliRtcRenderMirrorMode.AliRtcRenderMirrorModeAllDisable
        }
        rtc.setRemoteViewConfig(remoteCanvas, uid, AliRtcEngine.AliRtcVideoTrack.AliRtcVideoTrackCamera)
    }

    private fun attachRemoteStream(uid: String) {
        attachRemoteCanvasOnly(uid)
    }

    private fun teardownEngine() {
        previewStarted = false
        joinedChannel = false
        val rtc = engine ?: return
        val prevRemoteUid = boundRemoteUid
        engine = null
        boundRemoteUid = null
        hasRemoteFrame = false
        localTextureView = null
        remoteTextureView = null
        try {
            containerView?.removeAllViews()
        } catch (_: Throwable) {}
        try {
            rtc.setLocalViewConfig(null, AliRtcEngine.AliRtcVideoTrack.AliRtcVideoTrackCamera)
        } catch (_: Throwable) {}
        if (prevRemoteUid != null) {
            try {
                rtc.setRemoteViewConfig(null, prevRemoteUid, AliRtcEngine.AliRtcVideoTrack.AliRtcVideoTrackCamera)
            } catch (_: Throwable) {}
        }
        try {
            rtc.stopPreview()
        } catch (_: Throwable) {}
        try {
            rtc.leaveChannel()
        } catch (_: Throwable) {}
        try {
            rtc.destroy()
        } catch (_: Throwable) {}
        lastDestroyAtMs = SystemClock.elapsedRealtime()
        updateLayerVisibility()
    }

    fun dispose() {
        mainHandler.post {
            teardownEngine()
            eventSink = null
        }
    }
}

class ViduRtcViewFactory(
    private val handler: ViduLiveRtcHandler,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        return handler.createPlatformView(context)
    }
}
