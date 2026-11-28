# Decart and Vidu runtime stability

The active customer screen is shared by Decart's native VTON SDK and Vidu's
AliRTC integration. This describes the dual-provider implementation from
`1fdfcfa` plus the runtime stability changes in the working tree. The older
WebRTC/pose-guard flow in `virtual_tryon.md` is not the current native screen.

## Behavior

- A room holds its selected provider while a session is starting or running.
  Quota refreshes cannot destroy the active engine. The admin selection is
  refreshed while the room is idle, for a subsequent session.
- Start waits for pending stop. Repeated stop/camera-switch requests coalesce;
  every pause invalidates pending resume and garment updates. Native video
  surfaces leave the widget tree before shutdown, with a bounded frame wait
  for backgrounded apps. The code does not assume that a fixed sleep proves
  native renderer teardown has completed.
- Zoom preserves the platform-view element path even when crossing 1x. Only
  the transform responds to zoom; timer updates remain isolated. Controls,
  colors, body-map flow, garment dock, comparison and optional ring light remain.
- Vidu native calls are serialized, with an owning service. An old service
  cannot close another room's engine. Cancellation is checked after permission,
  server creation and signaling. Late server sessions are ended; local camera
  shutdown does not wait for socket closure. Setup failures release the preview.
- Vidu reports connected only after a remote rendered frame. A 25-second
  first-frame deadline releases a stalled stream. Remote rendering stays mounted
  behind the camera until ready; no timer pretends a frame has arrived.
- Android ignores callbacks from released AliRTC engines and subscribes to the
  expected render UID. iOS retains its existing subscription policy.
- Decart reference downloads are limited to 5 MiB while streaming. Concurrent
  requests for one reference share work. Native temporary files are scoped to
  the service, and late writes after disposal are removed. The existing bounded
  reference cache is retained. Owned HTTP clients close during stop/dispose.
- Try-on image metadata is checked before pixel decode: at most 12 Mi pixels
  and one frame. Rejected/failed try-on compression is never retried on the UI
  isolate. Other upload/compression presets keep their existing fallback.

## Device pressure and quality

Both providers start in Data Saver; a latency-only HTTP probe no longer upgrades
video quality. The existing quality control remains available. Requested native
profiles are 15 fps / 650 kbps for Data Saver and 20 fps / 1200 kbps for quality.
Vidu retains 544x952 and 720x1280 encoder dimensions respectively; Decart retains
its model's 720p configuration. These are requested encoder limits, not measured
CPU, battery savings, output frame rates or server guarantees.

The room checks OS pressure before starting capture and every 10 seconds while
active. Android reads low-RAM/low-memory and thermal status (thermal monitoring
requires API 29); iOS reads `ProcessInfo.thermalState`. Serious pressure latches
Data Saver for the room visit, clears unused Flutter image-cache entries and
restores ring-light brightness. Critical thermal status, or two Flutter memory
warnings within 15 seconds, returns to the body map and stops capture. Checks
stop when the room closes, backgrounds or times out.

Vidu applies the budget during the session. The installed Decart Flutter SDK
only exposes encoder configuration at connect time: a lower budget applies on
the next connection; critical pressure still ends the current session. Decart
is not automatically reconnected for a quality change, avoiding extra sessions
and visual interruption. No unsupported SDK setters or thermal guarantees are
assumed. The Vidu connection-quality indicator remains unknown until actual
network telemetry is available, rather than reporting a fabricated good signal.

OS references: [Android PowerManager](https://developer.android.com/reference/android/os/PowerManager),
[Apple thermal state](https://developer.apple.com/documentation/foundation/processinfo/thermalstate-swift.enum).

## Verification

Use the SDK matching `.dart_tool/package_config.json` and `android/local.properties`.
On this host that is `C:/src/flutter` (Dart 3.12.2), not the other Flutter SDK on
PATH. Mixing the two can produce incompatible native-hook kernel cache errors.

```
flutter --no-version-check test --no-pub test/virtual_tryon test/admin/vidu_tryon_provider_test.dart
flutter --no-version-check build apk --debug --no-pub --target-platform android-arm64
```

`tryon_runtime_stability_test.dart` covers cancellation during permission and
server creation, failed-start cleanup, obsolete-room ownership, first-frame
readiness, pressure monitoring, stable zoom, bounded downloads, shared prewarm
work and pixel-budget rejection. Controller/Decart tests also cover pending
shutdown, repeated camera taps and late garment updates after stop.

Automated tests use fake sessions/platform channels and do not spend provider
credits. They do not establish real video quality, CPU/thermal improvements,
camera-driver stability or physical-device crash freedom. iOS needs Xcode,
Pods and physical-device validation; it cannot be built on this Windows host.

Before release, run each provider separately on a low-memory Android phone,
a mid-range Android phone and an iPhone in profile/release mode. Record first
frame latency, frame timings, memory before/after repeated sessions and OS
thermal status. Exercise fast garment/camera/zoom taps, comparison, background,
network loss, permission cancellation, admin changes during a session and
returning immediately after exit. Check that camera indicators switch off,
memory reaches a plateau and ring-light brightness is restored. Respect the
configured session quota/duration; do not bypass billing or capture permissions.
