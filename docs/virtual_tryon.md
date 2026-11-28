# Live virtual try-on

For the current native **Decart + Vidu** customer screen, see
[runtime stability and validation](virtual_tryon_performance.md). The layers
and pose-guard details below describe the older WebRTC implementation.

## Layers

- `lib/features/virtual_tryon/domain/tryon_session.dart`: session boundary, garment input and exact requested prompt.
- `lib/features/virtual_tryon/data/`: capture, temporary session configuration and bounded reference-image loading.
- `lib/core/services/decart_realtime_service.dart`: implementation of the session boundary; serialized SDP/ICE, WS, acknowledgments, deadlines, cleanup and server-initiated TURN restart.
- `lib/features/customer/presentation/providers/decart_tryon_provider.dart`: Riverpod controller using the domain interface; coalesces rapid selections and serializes updates.
- `lib/features/customer/presentation/screens/decart_tryon_screen.dart`: full-screen RTC renderer, first-frame confirmation, carousel, retry, lifecycle handling.

Existing product-details navigation already opens the Decart screen.

## Server setup

1. Store `DECART_API_KEY` in **Supabase Edge Function secrets**, never Flutter's bundled `.env`, Dart source, or `--dart-define`.
2. Deploy `supabase/functions/decart-session/index.ts` as `decart-session` with JWT verification enabled. It authenticates users through Supabase Auth and requests a 60-second client token scoped to `lucy-vton-3.6`; a session lasts at most 120 seconds. Retry obtains a fresh token. No server deployment was performed by this change.
3. Optionally provide `DECART_ICE_SERVERS_JSON`, an array of RTC ICE servers with `urls`, `username`, `credential`. Use a TURN credential issuer with short-lived credentials in production. `DECART_RELAY_ONLY=true` requires a working TURN entry. STUN alone cannot traverse every network.
4. Before a public rollout, apply per-user quotas/rate limits at your gateway. The session duration bound is not a per-user spending quota.
5. Product `tryonReferenceImage` must be an HTTPS JPEG/PNG/WebP URL accessible by the device, at most 4 MiB. Prefer a dedicated front AR image; otherwise use a gallery image. Rear-labelled files and 3D assets are excluded. Browser builds also need image-server CORS. The initial implementation targets Android/iOS.

The requested product must exist in the eligible catalog; missing images/products produce an error instead of silently trying the first shirt. Prompts use the name, category and description, with different target regions for dresses, tops, bottoms and footwear. Region inference depends on product metadata and is not image understanding. Use descriptive, accurate metadata and a clean garment reference. These changes do not guarantee logo fidelity, visual accuracy, or physical sizing; validate real output against representative products before release.

## Capture and performance

The desired capture profile is 1280 x 720 at 30 FPS. Actual capture depends on hardware and negotiation; server output FPS depends on the chosen model/network and is not promised to equal 30.

The try-on screen requests portrait orientation. Mobile browsers request 720 x 1280 with no crop/scale and 1x zoom as ideal constraints; browsers may ignore unsupported constraints. Native capture retains landscape sensor dimensions and uses device rotation, resetting digital zoom to the capturer minimum after opening or switching cameras. The renderer uses `contain` to preserve the whole returned frame, and the garment carousel starts collapsed. Different camera/server aspect ratios can still produce black margins. Full-body visibility depends on the lens and distance; this does not select an ultrawide lens or generate missing body regions.

On Android/iOS, `camera.availableCameras()` discovers cameras and selects front/back direction. On web, WebRTC opens the camera directly once with standard ideal constraints; camera_web discovery itself opens each camera and is skipped. `flutter_webrtc.getUserMedia` owns native capture, encoding and transport. The public Dart APIs in these packages do **not** connect a `CameraController.startImageStream` to an RTC video track. Opening both captures on the same camera can fail. Feeding `CameraImage` specifically requires an Android/iOS native bridge (not included); this implementation deliberately uses native WebRTC capture for a working Dart-only path. The capture guard samples bounded snapshots locally; camera frames are not encoded into signaling messages.

Only product images are downloaded and encoded, using `compute` on mobile. RTCVideoView renders through a native texture in a RepaintBoundary. Rapid taps retain only the latest pending selection; one acknowledged update is allowed at a time because Decart's image acknowledgments do not include request IDs.

## Wire protocol

The service connects to `wss://api.decart.ai/v1/stream` with a short-lived `api_key` and the server-selected model. It exchanges `offer`, `answer`, and `ice-candidate` messages. The domain input contains the garment URL; the data adapter fetches it and sends the documented `set_image` JSON containing `image_data`, the exact prompt, and `enhance_prompt: false`. Raw `garment_url` / `update_garment` messages are not a supported Decart contract. Control uses WebSocket; no speculative DataChannel protocol is created.

The loader disappears only when the peer is connected, the initial garment is acknowledged, and the presentation binding confirms a first remote frame (native renderer callback or browser requestVideoFrameCallback, with HAVE_CURRENT_DATA fallback). An acknowledgment confirms acceptance, not a guarantee about visual fidelity. A local camera preview is never reported as processed video. Missing acknowledgments close the session to prevent late acknowledgments from confirming another product.

## Validation

Run `flutter pub get`, `flutter analyze lib/core/services/decart_realtime_service.dart lib/features/virtual_tryon lib/features/customer/presentation/providers/decart_tryon_provider.dart lib/features/customer/presentation/screens/decart_tryon_screen.dart`, and `flutter test test/virtual_tryon`.

On physical Android and iOS devices verify camera denial, first-frame timeout, foreground/background, navigation away during permission/token fetch, fast garment switching, rejected images, offline/retry, and a restricted network with TURN. Live video quality and server connectivity require a deployed token function, an active Decart account and physical-camera testing.

Protocol sources checked during implementation:
- https://docs.platform.decart.ai/integrations/signaling-proxy-ws
- https://docs.platform.decart.ai/getting-started/client-tokens
- https://docs.platform.decart.ai/models/realtime/virtual-try-on
- https://github.com/flutter-webrtc/flutter-webrtc/issues/1939

## Browser startup troubleshooting

The UI now distinguishes camera permission denial, missing devices, busy/unreadable cameras, unsupported constraints, timeouts, session HTTP failures, peer setup, signaling and reference-image loading. Raw errors are classified locally and never displayed, so session tokens and signed image URLs are not exposed. Supabase HTTP 404 reports a missing session function; 401/403 requests a fresh login; 502/503 identifies the server-side session configuration or availability problem.

After changing Dart code in an existing Flutter web development session, perform a hot restart or stop and run the app again. Refreshing a page served by an older build does not deploy the new code. Chrome's iPhone device emulation only changes the viewport/device behavior; it still uses the computer's webcam. A successful compile or mock test does not verify camera permissions, CORS, deployment, account credits, or a live Decart stream.

## Web first-frame handling

The installed flutter_webrtc 0.12.x web renderer declares `onFirstFrameRendered` without invoking it. `RemoteVideoBinding` uses the browser video element's first presented-frame callback, then stops observing. Older browsers fall back to an actual current frame with positive dimensions. Native platforms retain their renderer callback. Detach/retry/dispose cancel pending frame callbacks; generation checks ignore stale callbacks. The connection still requires the server garment acknowledgment and connected peer before the initial overlay disappears.

Regression: `flutter test --no-pub --platform chrome test/virtual_tryon/remote_video_web_test.dart` uses a synthetic canvas stream, not a camera or Decart session.

## Guided capture and protected preview

Both try-on routes now use the guided flow: preparation, local capture checks,
then the garment preview. Entering the room opens the camera and starts local
checks automatically (the OS/browser camera permission still applies). No start,
confirm, or retry button is needed. A session token and peer are created only
after fresh checks have passed continuously for two seconds. The scan explains
that passing it automatically begins transmitting camera video for processing.
Changing garments also revalidates automatically. Known transient capture and
connection failures retry after 2, 4, and 8 seconds, at most three times per room
visit; every retry starts a fresh validation. Permission denial, unsupported
analysis, configuration/authentication failures and unknown errors do not loop.
Leaving/backgrounding cancels pending recovery and capture; returning from the
background reopens capture and revalidates before sending video again.

- Tops require **only two clearly visible shoulders**. Seated, tilted and cropped
  portraits are accepted; face, hips, hands and legs are not prerequisites. There
  are no upright-body, equal-shoulder-height or uncrossed-arms restrictions.
- Bottoms require hips, knees and ankles; footwear requires ankles and feet;
  dresses/outfits need shoulders through ankles. Other garment metadata defaults
  to shoulder framing, so it does not accidentally impose full-body capture.
- MediaPipe Pose Landmarker Lite detects up to three poses in IMAGE mode on
  Android/iOS and in a browser worker. More than one detected person blocks the
  session. A hidden, tiny or heavily occluded person can still escape detection;
  this is not a guarantee of person counting in every scene.
- Local exposure, clipped shadows/highlights, backlight, Laplacian sharpness,
  visible landmarks, image scale, freshness and stability gate capture. Exposure
  prefers visible face detail to avoid rejecting dark clothing. Thresholds are
  conservative heuristics, not measured accuracy claims or device calibration.
- One snapshot analysis runs at a time, on a 450 ms timer, with deadlines and
  generation checks. Output is also sampled after its first frame. Movement
  temporarily hides the overlay and allows recovery; unsafe input stops the
  session. A sustained output/body mismatch, multiple output people, detector
  failure or a stale sample hides the result and requests a new check.
- The original camera renders underneath a conservative clothing-region mask.
  Generated pixels above the shoulder line are excluded for tops; visible head
  and hand regions are subtracted. Missing hips in a portrait use an estimated
  torso extent, **not a measurement**. The mask follows shoulder tilt. Browser
  and native previews use the same unmirrored contained frame; the guide uses
  actual renderer dimensions, including landscape webcams with black margins.
  Aspect mismatches hide the garment. Source and remote video are asynchronous:
  seams, latency and between-sample motion still require real-device QA. This is
  not pixel-perfect garment segmentation or a biometric face comparison.
- No centimeter measurements, body-shape classifications or S/M/L recommendations
  are derived from landmarks. Real sizing needs product size charts and calibrated
  measurements; the UI labels the result as an approximate appearance preview.

Android uses a worker executor and a bundled model; iOS uses a serial queue and
requires `pod install` for MediaPipeTasksVision 0.10.21. Native WebRTC snapshots
are removed from the application's cache after analysis. No photos or landmark
profiles are persisted by this feature. The browser requires Workers,
OffscreenCanvas, WebAssembly and access to the pinned jsDelivr JS/WASM runtime.
Unsupported or failed analysis does not silently fall back to unchecked try-on.
The full camera stream, including the face, goes to Decart after capture approval;
the display mask does not remove the face from transmitted frames.

Unit/widget coverage includes seated shoulder-only portraits, tilt, hidden
shoulders, regional visibility, exposure, multiple people, movement, stale samples,
output alignment, face exclusion, RTL layout at large text size, and cancellation
before signaling. Physical-device tests must still cover a range of skin tones,
body shapes, clothing, lighting, multiple/partial people, movement and network
latency. iOS integration cannot be built on the Windows development host.

Implementation references:
- https://developers.google.com/edge/mediapipe/solutions/vision/pose_landmarker
- https://github.com/google-ai-edge/mediapipe/tree/master/mediapipe/tasks/ios/vision/pose_landmarker

## Browser analyzer startup regression

The original module worker failed before inference with `Module scripts don't
support importScripts()`: MediaPipe Tasks Vision 0.10.21 loads its WASM runtime
with `importScripts`. The worker must remain **classic**. It dynamically imports
the pinned ESM API inside initialization; do not set `type: 'module'` on `Worker`.

First startup has a 60-second JS deadline (65 seconds in Dart) for downloading
and compiling the runtime. Warm frame requests have an 8-second JS deadline.
The first frame is still discarded if it became stale during initialization;
longer startup budgets never relax the freshness or person/shoulder checks.
Errors now distinguish runtime/model/worker loading, unreadable camera frames,
unsupported platforms, stale-page bridges, timeouts and inference failures.
Only known error codes become user messages; raw engine errors are not displayed.

After changing `web/body_analysis.js` or its worker, fully refresh the page.
Flutter hot reload alone does not replace the JS bridge installed by `index.html`.

Regression checks:
- `node test/virtual_tryon/browser_body_analysis_smoke.mjs` starts an isolated
  headless Chrome profile and serves the actual app JS and bundled model under a
  subpath. It tests actual inference on synthetic blank images, repeated calls,
  teardown/retry, a missing model, pending cancellation, malformed input, and
  recovery. It also compiles the actual Dart adapter into a small browser probe
  and verifies that JS promise rejections preserve their error classification
  across Dart interop and that zero poses are a successful result. It uses no
  camera and sends no private photos. Runtime JS/WASM assets still require
  network access. Set `CHROME_EXECUTABLE` and/or `DART_EXECUTABLE` if their
  installations differ from the Windows development paths.
- `flutter test --no-pub test/virtual_tryon` retains policy/session regressions.

The output capture gate now distinguishes an announced remote stream from a
rendered first frame. Local guard updates previously copied `renderer.srcObject`
into the analyzer too early, bypassing the renderer's readiness callback. Only
the confirmed stream can now be sampled or reused after garment revalidation;
replacement, detach, and stale callbacks cannot unlock an unready stream.
Remote capture/decoding failures have separate messages from local camera errors.
The browser smoke test also negotiates a real local WebRTC loopback with a
synthetic canvas track and verifies frame capture after video readiness. This
does not establish connectivity or timing for a live Decart session.

## Face/background preservation regression (2026-11-15)

The interactive body-zone screen had bypassed the protected preview: it painted
the full generated stream with `cover`, mirrored only the local stream, and used
a lighting-only guard that stopped sampling after approval (or skipped failed
capture). The active route now requires continuous pose/quality checks and uses
`ProtectedTryonPreview`. Both videos are unmirrored and contained. Generated
pixels are restricted to the intersection of source/output garment masks; head
and hand exclusions apply to both. The torso follows visible hips instead of
extending a shoulder-width rectangle into the surrounding scene.

The overlay disappears without a fade when tracking, output alignment, selection,
frame aspect ratios or sample freshness are invalid. Output samples older than
900 ms cannot unlock it. Distance/scale drift and visible head/hand movement are
checked as well as clothing anchors. Ordinary framing/light/motion changes show
the original camera and recover after stability returns, without reconnecting.
Camera switches invalidate the previous landmarks and revalidate. Garment
updates remain hidden until acknowledged, and replaced/detached output streams
cannot reuse an earlier alignment result. There is no manual lighting bypass.

Regression tests include pixel-level compositing (face/background preservation,
immediate hiding, aspect mismatches), stepping away, moving the head, losing a
shoulder, delayed/detached output, and camera revalidation. The remote view stays
mounted while clipped so first-frame detection can still complete.

This is a conservative landmark mask, not garment/person pixel segmentation.
Garment edges can be clipped and areas inside the mask can still include scene
pixels; asynchronous streams and movement between samples can cause seams. It
does not promise perfect background preservation at moving garment boundaries.
Physical iPhone/Android testing with the live service remains necessary; Windows
cannot validate the iOS camera integration. Rebuild/redeploy the client for these
changes to reach an installed app or hosted web build.

Validation for this fix: all 65 host try-on tests passed. Static analysis of the
changed feature completed without errors or warnings (existing style infos
remain); the protected preview, current screen and browser integration test
also passed a focused analysis with no issues. The additional
`protected_tryon_web_test.dart` exercises first-frame readiness with the real
WebRTC HTML view clipped away and a synthetic canvas stream. Its Chrome run
could not start because Flutter's required Web SDK download stalled at zero
bytes; no live camera/service or physical iPhone run was performed.
