import AliVCSDK_ARTC
import AudioToolbox
import AVFoundation
import Flutter
import UIKit
import UserNotifications
import MediaPipeTasksVision

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var bodyAnalysis: BodyAnalysisHandler?
  private var viduLiveRtc: ViduLiveRtcHandler?
  private var assistantAudioPlayer: AssistantAudioPlayer?
  private var apnsChannel: FlutterMethodChannel?
  private var apnsToken: String?
  private var savedScreenBrightness: CGFloat?
  private var hapticsChannel: FlutterMethodChannel?
  private let selectionFeedback = UISelectionFeedbackGenerator()
  private let notificationFeedback = UINotificationFeedbackGenerator()
  private let impacts: [UIImpactFeedbackGenerator.FeedbackStyle: UIImpactFeedbackGenerator] = [
    .soft: UIImpactFeedbackGenerator(style: .soft),
    .light: UIImpactFeedbackGenerator(style: .light),
    .medium: UIImpactFeedbackGenerator(style: .medium),
    .heavy: UIImpactFeedbackGenerator(style: .heavy),
    .rigid: UIImpactFeedbackGenerator(style: .rigid)
  ]

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    application.registerForRemoteNotifications()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let userInfo = notification.request.content.userInfo
    // Only defer to FirebaseMessaging plugin for actual FCM messages; local and
    // direct APNs notifications should always present banner, list, sound, badge.
    if userInfo["gcm.message_id"] != nil {
      super.userNotificationCenter(
        center,
        willPresent: notification,
        withCompletionHandler: completionHandler
      )
      return
    }
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .list, .sound, .badge])
    } else {
      completionHandler([.alert, .sound, .badge])
    }
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    let token = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
    apnsToken = token
    DispatchQueue.main.async { [weak self] in
      self?.apnsChannel?.invokeMethod("onToken", arguments: token)
    }
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    super.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
  }

  override func application(
    _ application: UIApplication,
    didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) {
    DispatchQueue.main.async { [weak self] in
      self?.apnsChannel?.invokeMethod("onMessage", arguments: userInfo)
    }
    super.application(application, didReceiveRemoteNotification: userInfo, fetchCompletionHandler: completionHandler)
  }

  private func triggerHaptic(_ type: String, level: String?) -> Bool {
    guard UIApplication.shared.applicationState == .active else { return true }
    let session = AVAudioSession.sharedInstance()
    if session.category == .record || session.category == .playAndRecord {
      try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
    }

    func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
      let adjusted: UIImpactFeedbackGenerator.FeedbackStyle
      switch level {
      case "light": adjusted = style == .heavy ? .medium : .light
      case "strong": adjusted = style == .light || style == .soft ? .medium : .heavy
      default: adjusted = style
      }
      impacts[adjusted]?.impactOccurred(intensity: level == "light" ? 0.6 : 1.0)
      impacts[adjusted]?.prepare()
    }

    switch type {
    case "selection" where level == "balanced":
      selectionFeedback.selectionChanged()
      selectionFeedback.prepare()
    case "selection", "soft": impact(.soft)
    case "tap": impact(.light)
    case "medium": impact(.medium)
    case "heavy": impact(.heavy)
    case "favorite": impact(.rigid)
    case "cart", "order", "reveal":
      impact(type == "order" ? .medium : .soft)
      let delay = type == "reveal" ? 0.11 : (type == "order" ? 0.08 : 0.055)
      DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
        guard UIApplication.shared.applicationState == .active else { return }
        impact(type == "order" ? .heavy : (type == "cart" ? .rigid : .medium))
      }
    case "success", "warning", "error":
      if level == "light" {
        impact(type == "success" ? .light : .heavy)
      } else {
        notificationFeedback.notificationOccurred(
          type == "success" ? .success : (type == "warning" ? .warning : .error))
        notificationFeedback.prepare()
      }
    default: return false
    }
    return true
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "FashionTryonPerformance") {
      let channel = FlutterMethodChannel(name: "fashion/tryon_performance", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { call, result in
        guard call.method == "budget" else {
          result(FlutterMethodNotImplemented)
          return
        }
        let thermal = ProcessInfo.processInfo.thermalState
        result([
          "constrained": thermal == .serious || thermal == .critical,
          "critical": thermal == .critical,
        ])
      }
    }

    if let apnsRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "FashionApnsBridge") {
      let channel = FlutterMethodChannel(name: "fashion/apns", binaryMessenger: apnsRegistrar.messenger())
      apnsChannel = channel
      channel.setMethodCallHandler { [weak self] call, result in
        switch call.method {
        case "getToken":
          result(self?.apnsToken)
        case "register":
          DispatchQueue.main.async {
            UIApplication.shared.registerForRemoteNotifications()
          }
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    if let soundRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "FashionTryonSound") {
      let soundChannel = FlutterMethodChannel(name: "fashion/tryon_sound", binaryMessenger: soundRegistrar.messenger())
      soundChannel.setMethodCallHandler { call, result in
        switch call.method {
        case "tick":
          AudioServicesPlaySystemSound(1104)
          result(nil)
        case "go":
          AudioServicesPlaySystemSound(1113)
          result(nil)
        case "release":
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    if let brightnessRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "FashionScreenBrightness") {
      let brightnessChannel = FlutterMethodChannel(
        name: "fashion/screen_brightness",
        binaryMessenger: brightnessRegistrar.messenger()
      )
      brightnessChannel.setMethodCallHandler { [weak self] call, result in
        DispatchQueue.main.async {
          switch call.method {
          case "setMax":
            if self?.savedScreenBrightness == nil {
              self?.savedScreenBrightness = UIScreen.main.brightness
            }
            UIScreen.main.brightness = 1.0
            result(nil)
          case "restore":
            if let prev = self?.savedScreenBrightness {
              UIScreen.main.brightness = prev
              self?.savedScreenBrightness = nil
            }
            result(nil)
          default:
            result(FlutterMethodNotImplemented)
          }
        }
      }
    }

    if let iconRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "FashionAppIcon") {
      let iconChannel = FlutterMethodChannel(
        name: "fashion/app_icon",
        binaryMessenger: iconRegistrar.messenger()
      )
      iconChannel.setMethodCallHandler { call, result in
        guard call.method == "setIcon" else {
          result(FlutterMethodNotImplemented)
          return
        }
        let args = call.arguments as? [String: Any]
        let iconKey = (args?["icon"] as? String)
          ?? (args?["style"] as? String)
          ?? "default"
        let iconMap: [String: String] = [
          "dark": "AppIconDark",
          "dark_satin": "AppIconDarkSatin",
          "dark_brushed": "AppIconDarkBrushed",
          "ramadan": "AppIconRamadan",
          "ramadan_mosque": "AppIconRamadanMosque",
          "ramadan_royal": "AppIconRamadanRoyal",
          "eid": "AppIconEid",
          "eid_crescent": "AppIconEidCrescent",
          "eid_gifts": "AppIconEidGifts",
          "black_friday": "AppIconBlackFriday",
          "white_friday": "AppIconWhiteFriday",
          "vip_sale": "AppIconVipSale",
          "flash_sale": "AppIconFlashSale",
          "white_sale": "AppIconWhiteSale",
          "white_sale_ribbon": "AppIconWhiteSaleRibbon",
          "winter": "AppIconWinter",
          "summer": "AppIconSummer",
          "spring": "AppIconSpring",
          "new_year": "AppIconNewYear",
          "back_to_school": "AppIconBackToSchool",
        ]
        let targetName: String? = iconMap[iconKey]
        DispatchQueue.main.async {
          guard UIApplication.shared.supportsAlternateIcons else {
            result(false)
            return
          }
          if UIApplication.shared.alternateIconName == targetName {
            result(true)
            return
          }
          UIApplication.shared.setAlternateIconName(targetName) { error in
            result(error == nil)
          }
        }
      }
    }

    if let hapticsRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "FashionHaptics") {
      hapticsChannel = FlutterMethodChannel(
        name: "fashion/haptics",
        binaryMessenger: hapticsRegistrar.messenger()
      )
      selectionFeedback.prepare()
      impacts[.light]?.prepare()
      hapticsChannel?.setMethodCallHandler { [weak self] call, result in
        // Flutter's default platform task queue runs on the main thread.
        result(self?.triggerHaptic(call.method, level: call.arguments as? String) ?? false)
      }
    }

    if let audioRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "FashionAssistantAudio") {
      let player = AssistantAudioPlayer()
      assistantAudioPlayer = player
      let audioChannel = FlutterMethodChannel(
        name: "fashion/assistant_audio",
        binaryMessenger: audioRegistrar.messenger()
      )
      audioChannel.setMethodCallHandler { call, result in
        switch call.method {
        case "play":
          let args = call.arguments as? [String: Any]
          let path = args?["path"] as? String ?? ""
          player.play(path: path, result: result)
        case "stop":
          player.stop()
          result(true)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    if let viduRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "FashionViduLiveRtc") {
      let viduHandler = ViduLiveRtcHandler()
      viduLiveRtc = viduHandler
      let viduMethods = FlutterMethodChannel(
        name: "fashion/vidu_rtc/methods",
        binaryMessenger: viduRegistrar.messenger()
      )
      viduMethods.setMethodCallHandler { call, result in
        viduHandler.handle(call, result: result)
      }
      let viduEvents = FlutterEventChannel(
        name: "fashion/vidu_rtc/events",
        binaryMessenger: viduRegistrar.messenger()
      )
      viduEvents.setStreamHandler(viduHandler)
      viduRegistrar.register(
        ViduRtcViewFactory(handler: viduHandler),
        withId: "fashion/vidu_rtc_view"
      )
    }

    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "FashionBodyAnalysis") else { return }
    let handler = BodyAnalysisHandler()
    bodyAnalysis = handler
    let channel = FlutterMethodChannel(name: "fashion/body_analysis", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in handler.handle(call, result: result) }
  }
}

// MARK: - Native iOS AliRTC bridge for Vidu S2-Editing Real-Time Virtual Try-On

private final class ViduRtcContainerView: UIView {
  let localView = UIView()
  let remoteView = UIView()

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .black
    clipsToBounds = true
    localView.backgroundColor = .black
    remoteView.backgroundColor = .clear
    addSubview(remoteView)
    addSubview(localView)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    localView.frame = bounds
    remoteView.frame = bounds
  }
}

private final class ViduLiveRtcHandler: NSObject, FlutterStreamHandler, AliRtcEngineDelegate {
  private var engine: AliRtcEngine?
  private var eventSink: FlutterEventSink?

  private weak var containerView: ViduRtcContainerView?
  private weak var localRenderView: UIView?
  private weak var remoteRenderView: UIView?

  private var targetRenderUid: String = ""
  private var boundRemoteUid: String?
  private var hasRemoteFrame: Bool = false
  private var showOriginal: Bool = false
  private var isFrontCamera: Bool = true
  private var previewStarted: Bool = false
  private var joinedChannel: Bool = false
  private var remoteFallbackWorkItem: DispatchWorkItem?
  private var lastDestroyAt: Date = .distantPast

  func createPlatformView(frame: CGRect) -> FlutterPlatformView {
    let initialBounds = frame.isEmpty ? CGRect(x: 0, y: 0, width: 320, height: 480) : frame
    let root = ViduRtcContainerView(frame: initialBounds)
    root.remoteView.isHidden = false
    root.localView.isHidden = hasRemoteFrame && !showOriginal

    containerView = root
    localRenderView = root.localView
    remoteRenderView = root.remoteView
    rebindViewsIfNeeded()
    if previewStarted, let rtc = engine {
      rtc.startPreview()
    }

    return ViduRtcPlatformView(rootView: root, handler: self)
  }

  func detachPlatformViewIfCurrent(_ view: UIView) {
    if containerView === view {
      containerView = nil
      localRenderView = nil
      remoteRenderView = nil
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "startPreview":
      let preferFront = (args?["useFrontCamera"] as? Bool) ?? true
      let dataSaver = (args?["dataSaver"] as? Bool) ?? true
      DispatchQueue.main.async { [weak self] in
        guard let self = self else {
          result(false)
          return
        }
        let auth = AVCaptureDevice.authorizationStatus(for: .video)
        if auth == .denied || auth == .restricted {
          result(FlutterError(code: "camera_denied", message: "Camera access denied", details: nil))
          return
        }
        self.startCameraPreviewWithRetry(
          preferFront: preferFront,
          dataSaver: dataSaver,
          attempt: 0,
          result: result
        )
      }

    case "join":
      let token = (args?["token"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      let channelId = (args?["channelId"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      let userId = (args?["userId"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      let renderUid = (args?["renderUid"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      let dataSaver = (args?["dataSaver"] as? Bool) ?? true
      let preferFront = (args?["useFrontCamera"] as? Bool) ?? true
      guard !token.isEmpty else {
        result(FlutterError(code: "invalid_args", message: "Missing AliRTC token", details: nil))
        return
      }
      DispatchQueue.main.async { [weak self] in
        guard let self = self else {
          result(FlutterError(code: "disposed", message: "Handler disposed", details: nil))
          return
        }
        do {
          try self.joinChannel(
            token: token,
            channelId: channelId,
            userId: userId,
            renderUid: renderUid,
            dataSaver: dataSaver,
            preferFront: preferFront
          )
          result(true)
        } catch {
          result(FlutterError(code: "join_failed", message: error.localizedDescription, details: nil))
        }
      }

    case "switchCamera":
      DispatchQueue.main.async { [weak self] in
        guard let self = self else {
          result(true)
          return
        }
        if let rtc = self.engine {
          rtc.switchCamera()
          self.isFrontCamera = rtc.getCurrentCameraDirection() != .back
        } else {
          self.isFrontCamera.toggle()
        }
        result(self.isFrontCamera)
      }

    case "setShowOriginal":
      let original = (args?["showOriginal"] as? Bool) ?? false
      DispatchQueue.main.async { [weak self] in
        self?.showOriginal = original
        self?.updateLayerVisibility()
        result(nil)
      }

    case "setBandwidthMode":
      let dataSaver = (args?["dataSaver"] as? Bool) ?? true
      DispatchQueue.main.async { [weak self] in
        self?.applyVideoEncoderProfile(dataSaver: dataSaver)
        result(nil)
      }

    case "leave":
      DispatchQueue.main.async { [weak self] in
        self?.teardownEngine()
        result(nil)
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func emit(_ type: String, extras: [String: Any] = [:]) {
    DispatchQueue.main.async { [weak self] in
      var payload: [String: Any] = ["type": type]
      for (k, v) in extras {
        payload[k] = v
      }
      self?.eventSink?(payload)
    }
  }

  private func updateLayerVisibility() {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, let remoteView = self.remoteRenderView else { return }
      remoteView.isHidden = false
      self.localRenderView?.isHidden = self.hasRemoteFrame && !self.showOriginal
    }
  }

  private func rebindViewsIfNeeded() {
    guard let rtc = engine else { return }
    if let localView = localRenderView {
      let localCanvas = AliVideoCanvas()
      localCanvas.view = localView
      localCanvas.renderMode = .auto
      localCanvas.mirrorMode = .onlyFrontCameraPreviewEnabled
      localCanvas.rotationMode = ._0
      rtc.setLocalViewConfig(localCanvas, for: .camera)
    }
    if let uid = boundRemoteUid, let remoteView = remoteRenderView {
      let remoteCanvas = AliVideoCanvas()
      remoteCanvas.view = remoteView
      remoteCanvas.renderMode = .auto
      remoteCanvas.mirrorMode = .allDisabled
      remoteCanvas.rotationMode = ._0
      rtc.setRemoteViewConfig(remoteCanvas, uid: uid, for: .camera)
    }
    updateLayerVisibility()
  }

  private func applyVideoEncoderProfile(dataSaver: Bool) {
    guard let rtc = engine else { return }
    let cfg = AliRtcVideoEncoderConfiguration()
    if dataSaver {
      cfg.dimensions = CGSize(width: 544, height: 952)
      cfg.frameRate = 15
      cfg.bitrate = 650
    } else {
      cfg.dimensions = CGSize(width: 720, height: 1280)
      cfg.frameRate = 20
      cfg.bitrate = 1200
    }
    cfg.orientationMode = .adaptive
    rtc.setVideoEncoderConfiguration(cfg)
  }

  private func ensureEngine() throws -> AliRtcEngine {
    if let existing = engine {
      return existing
    }
    let maybeEngine: AliRtcEngine? = AliRtcEngine.sharedInstance(self, extras: nil)
    guard let rtc = maybeEngine else {
      throw NSError(
        domain: "ViduLiveRtc",
        code: -1,
        userInfo: [NSLocalizedDescriptionKey: "AliRtcEngine unavailable"]
      )
    }
    engine = rtc
    rtc.setChannelProfile(.interactivelive)
    rtc.setClientRole(.roleInteractive)
    rtc.setDefaultSubscribeAllRemoteAudioStreams(false)
    rtc.setDefaultSubscribeAllRemoteVideoStreams(true)
    rtc.subscribeAllRemoteVideoStreams(true)
    return rtc
  }

  /// AliRTC's process-wide engine is released asynchronously by `destroy()`.
  /// Creating it again on the next run-loop tick (retry / new session right
  /// after leave) makes `sharedInstance` return nil on iOS, so wait for the
  /// previous teardown to settle and retry a few times before failing.
  private func startCameraPreviewWithRetry(
    preferFront: Bool,
    dataSaver: Bool,
    attempt: Int,
    result: @escaping FlutterResult
  ) {
    let settleDelay = max(0, 0.8 - Date().timeIntervalSince(lastDestroyAt))
    let delay = attempt == 0 ? settleDelay : max(settleDelay, 0.35 * Double(attempt))
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
      guard let self = self else {
        result(false)
        return
      }
      do {
        try self.startCameraPreview(preferFront: preferFront, dataSaver: dataSaver)
        result(true)
      } catch {
        if attempt < 3 {
          self.startCameraPreviewWithRetry(
            preferFront: preferFront,
            dataSaver: dataSaver,
            attempt: attempt + 1,
            result: result
          )
        } else {
          result(FlutterError(code: "preview_failed", message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  private func startCameraPreview(preferFront: Bool, dataSaver: Bool) throws {
    if joinedChannel {
      teardownEngine()
    }
    isFrontCamera = preferFront
    hasRemoteFrame = false
    showOriginal = false
    let rtc = try ensureEngine()
    applyVideoEncoderProfile(dataSaver: dataSaver)
    rebindViewsIfNeeded()
    rtc.startPreview()
    previewStarted = true
    if !preferFront && rtc.getCurrentCameraDirection() == .front {
      rtc.switchCamera()
    } else if preferFront && rtc.getCurrentCameraDirection() == .back {
      rtc.switchCamera()
    }
    updateLayerVisibility()
  }

  private func joinChannel(
    token: String,
    channelId: String,
    userId: String,
    renderUid: String,
    dataSaver: Bool,
    preferFront: Bool
  ) throws {
    if joinedChannel {
      teardownEngine()
    }
    targetRenderUid = renderUid
    boundRemoteUid = nil
    hasRemoteFrame = false
    showOriginal = false
    isFrontCamera = preferFront

    let rtc = try ensureEngine()
    applyVideoEncoderProfile(dataSaver: dataSaver)
    rebindViewsIfNeeded()

    if !previewStarted {
      rtc.startPreview()
      previewStarted = true
    }
    if !preferFront && rtc.getCurrentCameraDirection() == .front {
      rtc.switchCamera()
    } else if preferFront && rtc.getCurrentCameraDirection() == .back {
      rtc.switchCamera()
    }
    rtc.publishLocalVideoStream(true)
    rtc.publishLocalAudioStream(false)
    joinedChannel = true

    // Single-parameter Base64 V2 token from Vidu already encapsulates appId,
    // channelId, userId, timestamp, and signature; pass nil for channelId/userId.
    let displayName = userId.isEmpty ? "customer" : userId
    let joinCode = rtc.joinChannel(token, channelId: nil, userId: nil, name: displayName) {
      [weak self] errCode, _, _, _ in
      guard let self = self else { return }
      if errCode == 0 {
        self.emit("joined", extras: ["channel": channelId])
      } else {
        self.emit("error", extras: [
          "code": Int(errCode),
          "message": "AliRTC join failed (\(errCode))",
        ])
      }
    }
    if joinCode != 0 {
      joinedChannel = false
      throw NSError(
        domain: "ViduLiveRtc",
        code: Int(joinCode),
        userInfo: [NSLocalizedDescriptionKey: "AliRTC joinChannel returned error code \(joinCode)"]
      )
    }
  }

  private func attachRemoteStream(uid: String) {
    guard let rtc = engine else { return }
    boundRemoteUid = uid
    if let remoteView = remoteRenderView {
      let remoteCanvas = AliVideoCanvas()
      remoteCanvas.view = remoteView
      remoteCanvas.renderMode = .auto
      remoteCanvas.mirrorMode = .allDisabled
      remoteCanvas.rotationMode = ._0
      rtc.setRemoteViewConfig(remoteCanvas, uid: uid, for: .camera)
    }
    // Readiness comes from onFirstRemoteVideoFrameDrawn, never from a timer.
  }

  private func markRemoteFrameReady(uid: String, width: Int, height: Int) {
    cancelRemoteFallback()
    let wasReady = hasRemoteFrame
    hasRemoteFrame = true
    updateLayerVisibility()
    if !wasReady {
      emit("remoteFirstFrame", extras: ["uid": uid, "width": width, "height": height])
    }
  }

  private func cancelRemoteFallback() {
    remoteFallbackWorkItem?.cancel()
    remoteFallbackWorkItem = nil
  }

  private func teardownEngine() {
    cancelRemoteFallback()
    previewStarted = false
    joinedChannel = false
    guard let rtc = engine else { return }
    engine = nil
    boundRemoteUid = nil
    hasRemoteFrame = false
    rtc.stopPreview()
    rtc.leaveChannel()
    AliRtcEngine.destroy()
    lastDestroyAt = Date()
    updateLayerVisibility()
  }

  // MARK: - AliRtcEngineDelegate

  func onRemoteUser(onLineNotify uid: String, elapsed: Int32) {
    emit("remoteOnline", extras: ["uid": uid])
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      let isTarget =
        self.targetRenderUid.isEmpty ||
        uid == self.targetRenderUid ||
        uid == self.boundRemoteUid
      if isTarget {
        self.attachRemoteStream(uid: uid)
      }
    }
  }

  func onRemoteUserOffLineNotify(_ uid: String, offlineReason reason: AliRtcUserOfflineReason) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, uid == self.boundRemoteUid else { return }
      self.hasRemoteFrame = false
      self.boundRemoteUid = nil
      self.cancelRemoteFallback()
      self.updateLayerVisibility()
      self.emit("remoteOffline", extras: ["uid": uid])
    }
  }

  func onRemoteTrackAvailableNotify(
    _ uid: String,
    audioTrack: AliRtcAudioTrack,
    videoTrack: AliRtcVideoTrack
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      let isTarget =
        self.targetRenderUid.isEmpty ||
        uid == self.targetRenderUid ||
        uid == self.boundRemoteUid
      guard isTarget else { return }
      if videoTrack == .camera || videoTrack == .both {
        self.attachRemoteStream(uid: uid)
      } else if uid == self.boundRemoteUid {
        self.engine?.setRemoteViewConfig(nil, uid: uid, for: .camera)
        self.hasRemoteFrame = false
        self.cancelRemoteFallback()
        self.updateLayerVisibility()
      }
    }
  }

  func onFirstRemoteVideoFrameDrawn(
    _ uid: String,
    videoTrack: AliRtcVideoTrack,
    width: Int32,
    height: Int32,
    elapsed: Int32
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      let isTarget =
        self.targetRenderUid.isEmpty ||
        uid == self.targetRenderUid ||
        uid == self.boundRemoteUid
      guard isTarget else { return }
      self.markRemoteFrameReady(uid: uid, width: Int(width), height: Int(height))
    }
  }

  func onOccurError(_ error: Int32, message: String) {
    if error == 0 || error == 16974852 || message.lowercased().contains("subscribe failed") || hasRemoteFrame {
      return
    }
    emit("error", extras: [
      "code": Int(error),
      "message": message.isEmpty ? "RTC error \(error)" : message,
    ])
  }
}

private final class ViduRtcPlatformView: NSObject, FlutterPlatformView {
  private let rootView: UIView
  private weak var handler: ViduLiveRtcHandler?

  init(rootView: UIView, handler: ViduLiveRtcHandler) {
    self.rootView = rootView
    self.handler = handler
    super.init()
  }

  func view() -> UIView {
    return rootView
  }

  deinit {
    let viewToDetach = rootView
    let h = handler
    DispatchQueue.main.async {
      h?.detachPlatformViewIfCurrent(viewToDetach)
    }
  }
}

private final class ViduRtcViewFactory: NSObject, FlutterPlatformViewFactory {
  private unowned let handler: ViduLiveRtcHandler

  init(handler: ViduLiveRtcHandler) {
    self.handler = handler
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return handler.createPlatformView(frame: frame)
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

// Uses the same camera snapshot and bundled model as Android; no second camera.
private final class BodyAnalysisHandler {
  private let queue = DispatchQueue(label: "fashion.body-analysis", qos: .userInitiated)
  private var detector: PoseLandmarker?

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "analyze" || call.method == "close" else {
      result(FlutterMethodNotImplemented)
      return
    }
    queue.async {
      let temporaryFrame = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("captureFrame.png")
      defer { try? FileManager.default.removeItem(at: temporaryFrame) }
      if call.method == "close" {
        self.detector = nil
        DispatchQueue.main.async { result(nil) }
        return
      }
      do {
        guard let bytes = call.arguments as? FlutterStandardTypedData,
              bytes.data.count <= 12 * 1024 * 1024,
              let source = UIImage(data: bytes.data) else {
          throw NSError(domain: "BodyAnalysis", code: 1)
        }
        if self.detector == nil {
          let key = FlutterDartProject.lookupKey(forAsset: "assets/models/pose_landmarker_lite.task")
          guard let model = Bundle.main.path(forResource: key, ofType: nil) else {
            throw NSError(domain: "BodyAnalysis", code: 2)
          }
          let options = PoseLandmarkerOptions()
          options.baseOptions.modelAssetPath = model
          options.runningMode = .image
          options.numPoses = 3
          options.minPoseDetectionConfidence = 0.5
          options.minPosePresenceConfidence = 0.5
          self.detector = try PoseLandmarker(options: options)
        }
        let scale = min(1, 640 / max(source.size.width, source.size.height))
        let size = CGSize(width: source.size.width * scale, height: source.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
          source.draw(in: CGRect(origin: .zero, size: size))
        }
        let output = try self.detector!.detect(image: MPImage(uiImage: image))
        let poses = output.landmarks.map { pose in pose.map { p in
          ["x": Double(p.x), "y": Double(p.y), "z": Double(p.z),
           "visibility": min(p.visibility?.doubleValue ?? 0, p.presence?.doubleValue ?? 0)]
        }}
        DispatchQueue.main.async { result(poses) }
      } catch {
        DispatchQueue.main.async { result(FlutterError(code: "analysis_failed", message: "Body analysis unavailable", details: nil)) }
      }
    }
  }
}

private final class AssistantAudioPlayer: NSObject, AVAudioPlayerDelegate {
  private var player: AVAudioPlayer?
  private var pendingResult: FlutterResult?

  func play(path: String, result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      self.finish(completed: false)
      guard !path.isEmpty else {
        result(false)
        return
      }
      let url = URL(fileURLWithPath: path)
      do {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
        let audio = try AVAudioPlayer(contentsOf: url)
        audio.delegate = self
        audio.prepareToPlay()
        self.player = audio
        self.pendingResult = result
        if !audio.play() {
          self.finish(completed: false)
        }
      } catch {
        self.finish(completed: false)
        result(false)
      }
    }
  }

  func stop() {
    DispatchQueue.main.async {
      self.finish(completed: false)
    }
  }

  private func finish(completed: Bool) {
    if let current = player {
      current.delegate = nil
      current.stop()
      player = nil
    }
    if let pending = pendingResult {
      pendingResult = nil
      pending(completed)
    }
  }

  func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    DispatchQueue.main.async {
      self.finish(completed: flag)
    }
  }

  func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
    DispatchQueue.main.async {
      self.finish(completed: false)
    }
  }
}
