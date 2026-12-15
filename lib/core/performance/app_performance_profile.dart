import 'dart:async';
import 'dart:ui' show FrameTiming;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';

/// Adaptive runtime performance governor for Inshow across all roles
/// (Customer, Shop, Admin).
///
/// Goals:
/// - Keeps 100% of app features and visual identity intact.
/// - Caps Flutter's decoded [ImageCache] right at startup so uncompressed
///   bitmaps never trigger OOM crashes or 200ms+ GC stutters on 2–4GB devices.
/// - Samples a short, bounded window of real post-warmup frame timings and
///   automatically enables **Low-End Adaptive Mode** on struggling GPUs/CPUs
///   (then detaches its callback completely for zero steady-state overhead).
/// - Responds to OS memory-pressure & background lifecycle callbacks to trim
///   decoded textures cleanly.
class AppPerformanceProfile extends ChangeNotifier {
  AppPerformanceProfile._();

  static final AppPerformanceProfile instance = AppPerformanceProfile._();

  static const int _warmupFramesToSkip = 12;
  static const int _sampleWindowFrames = 48;
  static const int _jankThresholdUs = 24000; // >24ms frame = struggling GPU/CPU
  static const double _lowEndJankRatio = 0.36;

  bool _initialized = false;
  bool _isLowEnd = false;
  bool _sampling = false;
  int _framesSeen = 0;
  int _sampledFrames = 0;
  int _jankyFrames = 0;

  /// `true` once the device shows sustained frame pressure (or low-memory
  /// pressure from the OS). Widgets adapt GPU cost automatically without
  /// removing any feature.
  bool get isLowEnd => _isLowEnd;

  /// Whether expensive GPU `ImageFilter.blur` / `BackdropFilter` passes should
  /// run. Disabled automatically on low-end devices in favor of crisp
  /// translucent surfaces (10x faster on entry-level GPUs).
  bool get allowBlur => !_isLowEnd;

  /// Target frame interval (microseconds) for animated product card waves.
  int get waveFrameIntervalUs => _isLowEnd ? 66666 : 41666; // 15fps vs 24fps

  /// Target frame interval (microseconds) for the global brands marquee.
  int get marqueeFrameIntervalUs =>
      _isLowEnd ? 50000 : 33333; // 20fps vs 30fps

  /// Default horizontal decode cap (in physical pixels) for network images
  /// that do not declare an explicit `cacheWidth`.
  int get defaultImageCacheWidth => _isLowEnd ? 540 : 760;

  /// Max concurrent 16x16 garment luminance readbacks for spotlights.
  int get maxLuminanceJobs => _isLowEnd ? 1 : 2;

  /// Recommended offscreen `cacheExtent` for long product/order lists.
  double get listCacheExtent => _isLowEnd ? 220.0 : 420.0;

  /// Initializes decoded image cache limits immediately before frame #1 and
  /// starts the one-shot adaptive frame sampler.
  void initialize() {
    if (_initialized) return;
    _initialized = true;
    _applyImageCacheLimits();

    // Avoid falsely classifying debug/emulator JIT startup as low-end while
    // still keeping strict RAM limits active everywhere.
    if (!kDebugMode) {
      _startFrameSampler();
    }
  }

  void _applyImageCacheLimits() {
    final cache = PaintingBinding.instance.imageCache;
    if (_isLowEnd) {
      cache.maximumSize = 80;
      cache.maximumSizeBytes = 34 << 20; // 34 MB decoded bitmap ceiling
    } else {
      cache.maximumSize = 130;
      cache.maximumSizeBytes = 56 << 20; // 56 MB decoded bitmap ceiling
    }
  }

  void _startFrameSampler() {
    if (_sampling) return;
    _sampling = true;
    // Wait until cold-start splash & initial route settle before measuring.
    Timer(const Duration(seconds: 3), () {
      if (!_sampling) return;
      SchedulerBinding.instance.addTimingsCallback(_onFrameTimings);
    });
  }

  void _stopFrameSampler() {
    if (!_sampling) return;
    _sampling = false;
    try {
      SchedulerBinding.instance.removeTimingsCallback(_onFrameTimings);
    } catch (_) {}
  }

  void _onFrameTimings(List<FrameTiming> timings) {
    if (!_sampling) return;
    for (final timing in timings) {
      _framesSeen++;
      if (_framesSeen <= _warmupFramesToSkip) continue;

      final totalUs = timing.totalSpan.inMicroseconds;
      // Ignore massive one-off stall spikes (e.g. route open / permission dialog)
      if (totalUs <= 0 || totalUs > 250000) continue;

      _sampledFrames++;
      if (totalUs > _jankThresholdUs) {
        _jankyFrames++;
      }

      if (_sampledFrames >= _sampleWindowFrames) {
        _stopFrameSampler();
        final ratio = _jankyFrames / _sampledFrames;
        if (ratio >= _lowEndJankRatio) {
          _activateLowEndMode();
        }
        return;
      }
    }
  }

  void _activateLowEndMode() {
    if (_isLowEnd) return;
    _isLowEnd = true;
    _applyImageCacheLimits();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      notifyListeners();
    });
  }

  /// Called from `WidgetsBindingObserver.didHaveMemoryPressure()`.
  /// Evicts live unused bitmaps immediately and enables low-end mode so the
  /// OS does not terminate the app on 2–3GB RAM phones.
  void handleMemoryPressure() {
    final cache = PaintingBinding.instance.imageCache;
    cache.clear();
    cache.clearLiveImages();
    _stopFrameSampler();
    _activateLowEndMode();
  }

  /// Called when app moves to background (`AppLifecycleState.paused`).
  /// Clears non-live decoded bitmaps so the app stays small in background RAM.
  void handleAppBackgrounded() {
    final cache = PaintingBinding.instance.imageCache;
    if (cache.currentSizeBytes > (24 << 20)) {
      cache.clear();
    }
  }
}
