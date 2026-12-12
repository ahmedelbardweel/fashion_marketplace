import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../offline/offline_image_cache_service.dart';
import '../theme/app_design.dart';
import '../utils/app_haptics.dart';

class _PendingLuminanceJob {
  _PendingLuminanceJob({
    required this.url,
    required this.completer,
    bool Function()? isStillNeeded,
  }) : checks = isStillNeeded != null ? <bool Function()>[isStillNeeded] : [];

  final String url;
  final Completer<bool> completer;
  final List<bool Function()> checks;

  bool get anyStillNeeded {
    if (checks.isEmpty) return true;
    for (final check in checks) {
      if (check()) return true;
    }
    return false;
  }
}

/// Ultra-lightweight, LRU-cached, concurrency-throttled analyzer that samples a
/// 16x16 thumbnail of a product image (skipping transparent PNG pixels) to
/// determine whether the garment is dark so the dark-mode studio spotlight
/// turns on automatically without ever causing scroll jank.
class GarmentLuminanceAnalyzer {
  GarmentLuminanceAnalyzer._();

  static const int _maxCacheEntries = 500;
  static const int _maxConcurrentJobs = 2;
  static const double _darkLuminanceThreshold = 0.34;

  static final LinkedHashMap<String, bool> _cache =
      LinkedHashMap<String, bool>();
  static final Map<String, _PendingLuminanceJob> _inFlight =
      <String, _PendingLuminanceJob>{};
  static final List<_PendingLuminanceJob> _queue = <_PendingLuminanceJob>[];
  static int _activeJobs = 0;

  /// Synchronous cache lookup so scrolled cards render their spotlight state
  /// immediately on frame 0 without flickering.
  static bool? peekIsDark(String? url) {
    final clean = url?.trim() ?? '';
    if (clean.isEmpty) return null;
    final hit = _cache.remove(clean);
    if (hit != null) {
      _cache[clean] = hit;
    }
    return hit;
  }

  /// Resolves whether the garment in [url] is dark-toned (true) or light-toned
  /// (false). Deduplicates concurrent calls, limits GPU texture readbacks to
  /// [_maxConcurrentJobs] LIFO workers, and skips cards scrolled off-screen.
  static Future<bool> isDarkGarment(
    String? url, {
    bool Function()? isStillNeeded,
  }) {
    final clean = url?.trim() ?? '';
    if (clean.isEmpty) return Future<bool>.value(false);

    final cached = peekIsDark(clean);
    if (cached != null) return Future<bool>.value(cached);

    final existing = _inFlight[clean];
    if (existing != null) {
      if (isStillNeeded != null) {
        existing.checks.add(isStillNeeded);
      }
      return existing.completer.future;
    }

    final job = _PendingLuminanceJob(
      url: clean,
      completer: Completer<bool>(),
      isStillNeeded: isStillNeeded,
    );
    _inFlight[clean] = job;
    _queue.add(job);
    _drainQueue();
    return job.completer.future;
  }

  static void _drainQueue() {
    while (_activeJobs < _maxConcurrentJobs && _queue.isNotEmpty) {
      // LIFO: prioritize the most recently visible cards on screen.
      final job = _queue.removeLast();
      if (!job.anyStillNeeded) {
        _inFlight.remove(job.url);
        if (!job.completer.isCompleted) {
          job.completer.complete(false);
        }
        continue;
      }

      _activeJobs++;
      unawaited(_runJob(job));
    }
  }

  static Future<void> _runJob(_PendingLuminanceJob job) async {
    try {
      final result = await _computeIsDark(job.url);
      _cache[job.url] = result;
      if (_cache.length > _maxCacheEntries) {
        _cache.remove(_cache.keys.first);
      }
      if (!job.completer.isCompleted) {
        job.completer.complete(result);
      }
    } catch (_) {
      if (!job.completer.isCompleted) {
        job.completer.complete(false);
      }
    } finally {
      _inFlight.remove(job.url);
      _activeJobs = math.max(0, _activeJobs - 1);
      _drainQueue();
    }
  }

  static Future<bool> _computeIsDark(String url) async {
    ImageProvider provider;
    final cachedFile = OfflineImageCacheService.instance.getCachedFileSync(url);
    if (cachedFile != null) {
      provider = ResizeImage(FileImage(cachedFile), width: 16, height: 16);
    } else if (url.startsWith('http://') || url.startsWith('https://')) {
      provider = ResizeImage(NetworkImage(url), width: 16, height: 16);
    } else {
      return false;
    }

    final completer = Completer<ui.Image?>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo info, bool _) {
        if (!completer.isCompleted) {
          completer.complete(info.image.clone());
        }
        stream.removeListener(listener);
      },
      onError: (_, _) {
        if (!completer.isCompleted) completer.complete(null);
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);

    final image = await completer.future.timeout(
      const Duration(seconds: 4),
      onTimeout: () {
        stream.removeListener(listener);
        return null;
      },
    );
    if (image == null) return false;

    try {
      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (byteData == null) return false;

      final bytes = byteData.buffer.asUint8List();
      final w = image.width;
      final h = image.height;
      double weightedLuma = 0.0;
      double totalWeight = 0.0;
      int opaquePixels = 0;

      for (var y = 0; y < h; y++) {
        final dy = (y + 0.5) / h - 0.5;
        for (var x = 0; x < w; x++) {
          final dx = (x + 0.5) / w - 0.5;
          final idx = (y * w + x) * 4;
          if (idx + 3 >= bytes.length) continue;
          final a = bytes[idx + 3];
          if (a < 48) continue; // Ignore transparent PNG background

          opaquePixels++;
          final r = bytes[idx];
          final g = bytes[idx + 1];
          final b = bytes[idx + 2];
          final luma = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0;

          final distSq = dx * dx + dy * dy;
          final centerWeight = distSq < 0.14 ? 1.8 : 0.9;
          final alphaWeight = a / 255.0;
          final weight = centerWeight * alphaWeight;

          weightedLuma += luma * weight;
          totalWeight += weight;
        }
      }

      if (opaquePixels < 4 || totalWeight <= 0) return false;
      final meanLuma = weightedLuma / totalWeight;
      return meanLuma < _darkLuminanceThreshold;
    } finally {
      image.dispose();
    }
  }
}

/// Real 7-node Verlet rope simulation for the hanging spotlight pull-cord.
/// - Supports real compression slack (cord bends & buckles into S-curves on
///   snap-back release and upward scroll instead of staying rigid)
/// - Supports subtle elastic tension while pulling
/// - Reacts proportionally to both slow and fast vertical & horizontal scroll
/// - Auto-sleeps rapidly when kinetic energy settles (0% CPU at rest)
class _VerletCordSimulation extends ChangeNotifier {
  _VerletCordSimulation() {
    resetToRest();
  }

  static const int nodeCount = 7;
  static const double totalRestLength = 64.0;
  static const double restSegLen = totalRestLength / (nodeCount - 1);
  static const double _gravity = 1350.0;
  static const double _damping = 0.968;
  static const double _maxHorizontalOffset = 16.5;

  Offset anchor = const Offset(15.5, 20.0);

  final List<Offset> nodes = List<Offset>.filled(nodeCount, Offset.zero);
  final List<Offset> prevNodes = List<Offset>.filled(nodeCount, Offset.zero);

  bool isDragging = false;
  Offset _dragTarget = const Offset(15.5, 84.0);
  int _idleFrames = 0;
  double _whipSide = 1.0;

  double get currentPullExtension =>
      (nodes.last.dy - (anchor.dy + totalRestLength)).clamp(0.0, 40.0);

  void resetToRest() {
    for (var i = 0; i < nodeCount; i++) {
      final pt = Offset(anchor.dx, anchor.dy + restSegLen * i);
      nodes[i] = pt;
      prevNodes[i] = pt;
    }
    _dragTarget = nodes.last;
    _idleFrames = 999;
  }

  /// Updates the top anchor dynamically as the user rotates the spotlight head
  /// and injects a tiny realistic pendulum nudge.
  void setAnchor(Offset nextAnchor, {double impulseX = 0.0}) {
    anchor = nextAnchor;
    nodes[0] = nextAnchor;
    if (impulseX.abs() > 0.01) {
      _idleFrames = 0;
      for (var i = 1; i < nodeCount; i++) {
        final t = i / (nodeCount - 1);
        prevNodes[i] = Offset(prevNodes[i].dx - impulseX * t, prevNodes[i].dy);
      }
    }
    notifyListeners();
  }

  void beginDrag(Offset localPoint) {
    isDragging = true;
    _idleFrames = 0;
    updateDrag(localPoint);
  }

  void updateDrag(Offset localPoint) {
    final dx = (localPoint.dx - anchor.dx).clamp(-14.0, 18.0);
    final dy = (localPoint.dy - anchor.dy).clamp(
      totalRestLength * 0.55,
      totalRestLength + 28.0,
    );
    _dragTarget = Offset(anchor.dx + dx, anchor.dy + dy);
    _idleFrames = 0;
  }

  /// Releases the cord with realistic elastic snap-back + sideways whip impulse
  /// so the slack middle nodes physically buckle & wave before settling.
  void releaseFromDrag({double velocityY = 0.0, double velocityX = 0.0}) {
    final extension = currentPullExtension;
    isDragging = false;
    _idleFrames = 0;
    _whipSide = -_whipSide;

    final reboundUp = -(4.8 + extension * 0.42).clamp(4.0, 16.5);
    final whipX = velocityX.abs() > 15
        ? (velocityX * 0.008).clamp(-5.0, 5.0)
        : _whipSide * (2.6 + extension * 0.14);

    final last = nodeCount - 1;
    prevNodes[last] = Offset(
      nodes[last].dx - whipX,
      nodes[last].dy - reboundUp - (velocityY * 0.002).clamp(-2.5, 2.5),
    );
    for (var i = 2; i < last; i++) {
      final t = i / last;
      final wave = math.sin(t * math.pi) * _whipSide * (1.8 + extension * 0.09);
      prevNodes[i] = Offset(
        nodes[i].dx + wave,
        nodes[i].dy - reboundUp * t * 0.45,
      );
    }
    notifyListeners();
  }

  void triggerTapWhip() {
    _idleFrames = 0;
    _whipSide = -_whipSide;
    final last = nodeCount - 1;
    nodes[last] = Offset(
      anchor.dx + _whipSide * 2.5,
      anchor.dy + totalRestLength + 15.0,
    );
    prevNodes[last] = Offset(
      nodes[last].dx - _whipSide * 4.4,
      nodes[last].dy + 11.5,
    );
    for (var i = 2; i < last; i++) {
      final frac = i / last;
      prevNodes[i] = Offset(
        nodes[i].dx + _whipSide * math.sin(frac * math.pi) * 2.8,
        nodes[i].dy + 4.5 * frac,
      );
    }
    notifyListeners();
  }

  void applyScrollDelta({
    required double delta,
    required bool isHorizontal,
  }) {
    if (isDragging || delta.abs() < 0.08) return;
    _idleFrames = 0;

    final sign = delta >= 0 ? 1.0 : -1.0;
    final mag = delta.abs();
    final scaled = sign * (math.pow(mag, 0.78).toDouble());

    if (isHorizontal) {
      final fx = (-scaled * 0.62).clamp(-6.5, 6.5);
      for (var i = 1; i < nodeCount; i++) {
        final weight = i / (nodeCount - 1);
        prevNodes[i] = Offset(
          prevNodes[i].dx - fx * weight * weight,
          prevNodes[i].dy,
        );
      }
    } else {
      final fy = (scaled * 0.42).clamp(-7.5, 6.5);
      final swayBoost = (scaled * 0.24).clamp(-4.2, 4.2);

      for (var i = 1; i < nodeCount; i++) {
        final t = i / (nodeCount - 1);
        final midCurve = math.sin(t * math.pi);
        final dxImpulse =
            (swayBoost * (t * 0.85 - midCurve * 0.35)) * _whipSide;
        final dyImpulse = fy * (0.35 + 0.65 * t);
        prevNodes[i] = Offset(
          prevNodes[i].dx - dxImpulse,
          prevNodes[i].dy - dyImpulse,
        );
      }
      if (mag > 14.0) {
        _whipSide = sign;
      }
    }
  }

  bool step(double dt) {
    final clampedDt = dt.clamp(0.004, 0.022);
    final dtSq = clampedDt * clampedDt;

    double maxSpeedSq = 0.0;
    for (var i = 1; i < nodeCount; i++) {
      final cur = nodes[i];
      final prev = prevNodes[i];
      final vx = (cur.dx - prev.dx) * _damping;
      final vy = (cur.dy - prev.dy) * _damping;
      final speedSq = vx * vx + vy * vy;
      if (speedSq > maxSpeedSq) maxSpeedSq = speedSq;

      prevNodes[i] = cur;
      final g = i == nodeCount - 1 ? _gravity * 1.25 : _gravity * 0.92;
      nodes[i] = Offset(cur.dx + vx, cur.dy + vy + g * dtSq);
    }

    nodes[0] = anchor;
    if (isDragging) {
      nodes[nodeCount - 1] = _dragTarget;
    }

    final stretchLen = isDragging
        ? math.max(
            restSegLen,
            (_dragTarget - anchor).distance / (nodeCount - 1),
          )
        : restSegLen;

    const iterations = 5;
    for (var iter = 0; iter < iterations; iter++) {
      nodes[0] = anchor;
      if (isDragging) {
        nodes[nodeCount - 1] = _dragTarget;
      }

      for (var i = 0; i < nodeCount - 1; i++) {
        final a = nodes[i];
        final b = nodes[i + 1];
        final dx = b.dx - a.dx;
        final dy = b.dy - a.dy;
        final dist = math.sqrt(dx * dx + dy * dy);
        if (dist <= 0.0001) continue;

        final minLen = restSegLen * 0.35;
        double targetDist = dist;
        if (dist > stretchLen) {
          targetDist = stretchLen;
        } else if (dist < minLen) {
          targetDist = minLen;
        } else {
          continue;
        }

        final diff = (dist - targetDist) / dist;
        final corrX = dx * diff;
        final corrY = dy * diff;

        final aPinned = i == 0;
        final bPinned = isDragging && (i + 1 == nodeCount - 1);

        if (aPinned && !bPinned) {
          nodes[i + 1] = Offset(b.dx - corrX, b.dy - corrY);
        } else if (bPinned && !aPinned) {
          nodes[i] = Offset(a.dx + corrX, a.dy + corrY);
        } else if (!aPinned && !bPinned) {
          nodes[i] = Offset(a.dx + corrX * 0.5, a.dy + corrY * 0.5);
          nodes[i + 1] = Offset(b.dx - corrX * 0.5, b.dy - corrY * 0.5);
        }
      }

      for (var i = 1; i < nodeCount; i++) {
        final clampedX = (nodes[i].dx - anchor.dx).clamp(
          -_maxHorizontalOffset,
          _maxHorizontalOffset,
        );
        final clampedY = math.max(anchor.dy + 2.0, nodes[i].dy);
        nodes[i] = Offset(anchor.dx + clampedX, clampedY);
      }
    }

    notifyListeners();

    final bead = nodes.last;
    final restY = anchor.dy + totalRestLength;
    final nearRest =
        !isDragging &&
        maxSpeedSq < 0.0045 &&
        (bead.dx - anchor.dx).abs() < 0.30 &&
        (bead.dy - restY).abs() < 0.40;

    if (nearRest) {
      _idleFrames++;
      if (_idleFrames >= 6) {
        resetToRest();
        notifyListeners();
        return false;
      }
    } else {
      _idleFrames = 0;
    }
    return true;
  }
}

enum _SpotlightTouchTarget { none, lampHead, pullCord }

/// How the spotlight bracket is anchored to its container edge.
enum SpotlightMountStyle {
  /// Seated flush into a rounded top-left card corner (45° diagonal bracket).
  corner,

  /// Bolted flush to a straight left screen/gallery wall (`x = 0`).
  leftWall,
}

/// Performance-engineered interactive dark-mode studio spotlight stage:
/// - **Zero widget rebuilds** during 120fps cord physics, aim rotation, or light fade
/// - **Strict `RepaintBoundary` isolation**: static lighting & blurred garment shadow
///   are GPU-cached and never re-rasterized while the pull-cord swings during scroll
/// - **Single-pass silhouette blur**: garment shadow blur runs once and is moved/faded
///   purely on the GPU compositor (even during gallery scroll parallax!)
/// - **Zero-cost Light Mode & viewport culling**: off-screen cached cards run 0% CPU/GPU
class ProductSpotlightStage extends StatefulWidget {
  const ProductSpotlightStage({
    super.key,
    required this.imageUrl,
    required this.child,
    this.shadowChild,
    this.shadowBuilder,
    this.fixtureTopOffset = 0,
    this.fixtureLeftOffset = 0,
    this.fixtureScale = 1.0,
    this.fixtureOpacity = 1.0,
    this.contentTranslateY = 0.0,
    this.contentScale = 1.0,
    this.contentOpacity = 1.0,
    this.mountStyle = SpotlightMountStyle.corner,
    this.showFixture = true,
  });

  final String? imageUrl;
  final Widget child;

  /// Optional pre-built shadow widget (kept for backward compatibility).
  final Widget? shadowChild;

  /// Preferred lazy builder for the silhouette shadow — invoked only in Dark Mode
  /// when the spotlight actually turns on, avoiding unused image decodes.
  final WidgetBuilder? shadowBuilder;

  final double fixtureTopOffset;
  final double fixtureLeftOffset;
  final double fixtureScale;
  final double fixtureOpacity;

  /// Optional GPU-composited scroll parallax applied to garment & shadow while
  /// keeping the spotlight lighting 100% full-width without re-blurring shadow.
  final double contentTranslateY;
  final double contentScale;
  final double contentOpacity;

  final SpotlightMountStyle mountStyle;
  final bool showFixture;

  @override
  State<ProductSpotlightStage> createState() => _ProductSpotlightStageState();
}

class _ProductSpotlightStageState extends State<ProductSpotlightStage>
    with TickerProviderStateMixin {
  static const double _triggerPullExtension = 11.0;

  // Gimbal spotlight hinge & angle range (radians from +X axis)
  static const Offset _hingePivot = Offset(12.8, 12.8);
  static const double _minAimAngle = 0.16; // ~9° (aimed UP across top)
  static const double _centerAimAngle = 0.74; // ~42° (aimed CENTER at garment)
  static const double _maxAimAngle = 1.32; // ~76° (aimed DOWN at bottom/floor)
  static const List<double> _aimPresets = [
    _centerAimAngle,
    0.26, // Up
    1.22, // Down
  ];

  late final AnimationController _lightController;
  late final Animation<double> _lightCurve;
  late final AnimationController _aimController;
  late final _VerletCordSimulation _cordSim;
  late final Listenable _lightAndAimRepaint;
  late final Listenable _fixtureRepaint;
  late final Ticker _physicsTicker;
  Duration _lastTickElapsed = Duration.zero;
  Timer? _analysisDebounce;

  bool _isLightOn = false;
  bool _shadowMounted = false;
  bool _userOverridden = false;
  bool _dragTriggeredToggle = false;
  bool _hasMoved = false;
  bool _disableAnimations = false;
  double _viewportHeight = 900.0;
  _SpotlightTouchTarget _activeTarget = _SpotlightTouchTarget.none;
  Offset _dragStartLocal = Offset.zero;
  double _maxDragTravel = 0.0;
  double _dragStartAim = _centerAimAngle;
  int _lastDetentIndex = 1; // 0=Up, 1=Center, 2=Down
  int _presetCycleIndex = 0;
  int _analysisGen = 0;
  bool _resolvedInDarkMode = false;

  final List<ScrollPosition> _scrollPositions = <ScrollPosition>[];
  final Map<ScrollPosition, double> _lastPixels = <ScrollPosition, double>{};
  final Map<ScrollPosition, VoidCallback> _scrollListeners =
      <ScrollPosition, VoidCallback>{};

  double get _aimAngle =>
      _aimController.value.clamp(_minAimAngle, _maxAimAngle);

  static Offset _cordAnchorForAngle(double angle) => Offset(
    _hingePivot.dx + math.cos(angle + 1.05) * 6.0,
    _hingePivot.dy + math.sin(angle + 1.05) * 6.0 + 3.0,
  );

  static Offset _lensTipLocalForAngle(double angle) => Offset(
    _hingePivot.dx + math.cos(angle) * 18.2,
    _hingePivot.dy + math.sin(angle) * 18.2,
  );

  @override
  void initState() {
    super.initState();
    _lightController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
      reverseDuration: const Duration(milliseconds: 280),
      value: 0.0,
    )..addListener(_onLightValueChanged);
    _lightCurve = CurvedAnimation(
      parent: _lightController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _aimController = AnimationController.unbounded(
      vsync: this,
      value: _centerAimAngle,
    )..addListener(_onAimAngleChanged);

    _cordSim = _VerletCordSimulation()
      ..anchor = _cordAnchorForAngle(_centerAimAngle)
      ..resetToRest();

    _lightAndAimRepaint = Listenable.merge([_lightCurve, _aimController]);
    _fixtureRepaint = Listenable.merge([_lightCurve, _aimController, _cordSim]);
    _physicsTicker = createTicker(_onPhysicsTick);

    if (AppColors.isDark) {
      _resolvedInDarkMode = true;
      _resolveAutoSpotlight(initial: true);
    }
  }

  void _onLightValueChanged() {
    final shouldMount = _lightController.value > 0.01;
    if (shouldMount && !_shadowMounted && mounted) {
      setState(() => _shadowMounted = true);
    }
  }

  double _prevAimForCord = _centerAimAngle;
  void _onAimAngleChanged() {
    final current = _aimAngle;
    final deltaAngle = current - _prevAimForCord;
    _prevAimForCord = current;
    _cordSim.setAnchor(
      _cordAnchorForAngle(current),
      impulseX: deltaAngle * 4.5,
    );
    if (deltaAngle.abs() > 0.004) {
      _wakePhysics();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = MediaQuery.disableAnimationsOf(context);
    _viewportHeight = MediaQuery.sizeOf(context).height;

    if (!AppColors.isDark) {
      _detachScrollListeners();
      if (_physicsTicker.isActive) {
        _physicsTicker.stop();
      }
      _analysisDebounce?.cancel();
      return;
    }

    _attachAncestorScrollListeners();
    if (!_resolvedInDarkMode) {
      _resolvedInDarkMode = true;
      _resolveAutoSpotlight(initial: true);
    }
  }

  void _detachScrollListeners() {
    if (_scrollListeners.isEmpty) return;
    for (final entry in _scrollListeners.entries) {
      entry.key.removeListener(entry.value);
    }
    _scrollListeners.clear();
    _scrollPositions.clear();
    _lastPixels.clear();
  }

  void _attachAncestorScrollListeners() {
    final discovered = <ScrollPosition>[];
    context.visitAncestorElements((element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        final pos = (element.state as ScrollableState).position;
        if (!discovered.contains(pos)) {
          discovered.add(pos);
        }
      }
      return true;
    });

    for (final old in List<ScrollPosition>.from(_scrollPositions)) {
      if (!discovered.contains(old)) {
        final listener = _scrollListeners.remove(old);
        if (listener != null) old.removeListener(listener);
        _lastPixels.remove(old);
        _scrollPositions.remove(old);
      }
    }

    for (final pos in discovered) {
      if (_scrollPositions.contains(pos)) continue;
      _scrollPositions.add(pos);
      _lastPixels[pos] = pos.hasPixels ? pos.pixels : 0.0;
      void listener() => _onScrollPositionChanged(pos);
      _scrollListeners[pos] = listener;
      pos.addListener(listener);
    }
  }

  bool _isVisibleOnScreen() {
    if (!mounted) return false;
    final renderObj = context.findRenderObject();
    if (renderObj is! RenderBox || !renderObj.attached || !renderObj.hasSize) {
      return false;
    }
    final topLeft = renderObj.localToGlobal(Offset.zero);
    final bottom = topLeft.dy + renderObj.size.height;
    return bottom >= -32.0 && topLeft.dy <= _viewportHeight + 32.0;
  }

  void _onScrollPositionChanged(ScrollPosition pos) {
    if (!pos.hasPixels || !AppColors.isDark || _disableAnimations) return;
    final current = pos.pixels;
    final prev = _lastPixels[pos] ?? current;
    final delta = current - prev;
    _lastPixels[pos] = current;

    if (delta.abs() < 0.08) return;
    // Viewport culling: never spend CPU/GPU simulating off-screen cached cards.
    if (!_isVisibleOnScreen()) {
      if (_physicsTicker.isActive) {
        _physicsTicker.stop();
        _cordSim.resetToRest();
      }
      return;
    }

    _cordSim.applyScrollDelta(
      delta: delta,
      isHorizontal: pos.axis == Axis.horizontal,
    );
    _wakePhysics();
  }

  void _wakePhysics() {
    if (!mounted || _disableAnimations || !AppColors.isDark) return;
    if (!_physicsTicker.isActive) {
      _lastTickElapsed = Duration.zero;
      _physicsTicker.start();
    }
  }

  void _onPhysicsTick(Duration elapsed) {
    final dtMicros = _lastTickElapsed == Duration.zero
        ? 16667
        : (elapsed - _lastTickElapsed).inMicroseconds;
    _lastTickElapsed = elapsed;
    if (dtMicros <= 0) return;

    final keepRunning = _cordSim.step(dtMicros / 1000000.0);
    if (!keepRunning && _physicsTicker.isActive) {
      _physicsTicker.stop();
    }
  }

  @override
  void didUpdateWidget(covariant ProductSpotlightStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _userOverridden = false;
      _aimController.value = _centerAimAngle;
      if (AppColors.isDark) {
        _resolvedInDarkMode = true;
        _resolveAutoSpotlight(initial: false);
      } else {
        _resolvedInDarkMode = false;
      }
    }
  }

  void _resolveAutoSpotlight({required bool initial}) {
    _analysisDebounce?.cancel();
    final url = widget.imageUrl?.trim();
    if (url == null || url.isEmpty) {
      _applyLightState(false, instant: initial);
      return;
    }

    final cached = GarmentLuminanceAnalyzer.peekIsDark(url);
    if (cached != null) {
      _applyLightState(cached, instant: initial);
      return;
    }

    if (initial) {
      _isLightOn = false;
      _lightController.value = 0.0;
    }

    final gen = ++_analysisGen;
    // Brief settle debounce so cards flying past during a fast fling never
    // trigger unnecessary 16x16 GPU texture readbacks.
    _analysisDebounce = Timer(const Duration(milliseconds: 90), () {
      if (!mounted || gen != _analysisGen || _userOverridden || !AppColors.isDark) {
        return;
      }
      unawaited(
        GarmentLuminanceAnalyzer.isDarkGarment(
          url,
          isStillNeeded: () =>
              mounted &&
              gen == _analysisGen &&
              !_userOverridden &&
              AppColors.isDark,
        ).then((isDark) {
          if (!mounted || gen != _analysisGen || _userOverridden) return;
          _applyLightState(isDark, instant: false);
        }),
      );
    });
  }

  void _applyLightState(bool on, {bool instant = false}) {
    _isLightOn = on;
    if (on && !_shadowMounted) {
      if (instant) {
        _shadowMounted = true;
      } else if (mounted) {
        setState(() => _shadowMounted = true);
      }
    }
    if (instant) {
      _lightController.value = on ? 1.0 : 0.0;
    } else if (on) {
      _lightController.forward();
    } else {
      _lightController.reverse();
    }
  }

  void _toggleSpotlight() {
    _userOverridden = true;
    AppHaptics.selection();
    _applyLightState(!_isLightOn);
  }

  void _handleCordTap() {
    _toggleSpotlight();
    _cordSim.triggerTapWhip();
    _wakePhysics();
  }

  void _handleLampHeadTap() {
    if (!_isLightOn) {
      _userOverridden = true;
      _applyLightState(true);
    }
    AppHaptics.selection();
    _presetCycleIndex = (_presetCycleIndex + 1) % _aimPresets.length;
    final target = _aimPresets[_presetCycleIndex];
    _aimController.animateTo(
      target,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutBack,
    );
  }

  int _detentForAngle(double angle) {
    if (angle < 0.48) return 0; // Up
    if (angle > 1.00) return 2; // Down
    return 1; // Center
  }

  _SpotlightTouchTarget _classifyTouch(Offset scaledLocal) {
    final lensCenter = _lensTipLocalForAngle(_aimAngle);
    final lampMid = Offset(
      (_hingePivot.dx + lensCenter.dx) * 0.5,
      (_hingePivot.dy + lensCenter.dy) * 0.5,
    );
    final distToLamp = (scaledLocal - lampMid).distance;
    if (scaledLocal.dy < 35.0 || distToLamp < 20.0) {
      return _SpotlightTouchTarget.lampHead;
    }
    return _SpotlightTouchTarget.pullCord;
  }

  void _handlePanDown(DragDownDetails details) {
    _dragTriggeredToggle = false;
    _hasMoved = false;
    _dragStartLocal = details.localPosition;
    _maxDragTravel = 0.0;
    final scaledLocal = details.localPosition / widget.fixtureScale;
    _activeTarget = _classifyTouch(scaledLocal);

    if (_activeTarget == _SpotlightTouchTarget.lampHead) {
      _aimController.stop();
      _dragStartAim = _aimAngle;
      _lastDetentIndex = _detentForAngle(_dragStartAim);
    } else {
      _cordSim.beginDrag(scaledLocal);
      _wakePhysics();
    }
  }

  void _handlePanStart(DragStartDetails details) {
    _dragStartLocal = details.localPosition;
    final scaledLocal = details.localPosition / widget.fixtureScale;
    if (_activeTarget == _SpotlightTouchTarget.none) {
      _activeTarget = _classifyTouch(scaledLocal);
    }
    if (_activeTarget == _SpotlightTouchTarget.pullCord) {
      _cordSim.beginDrag(scaledLocal);
      _wakePhysics();
    }
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    _hasMoved = true;
    final travel = (details.localPosition - _dragStartLocal).distance;
    if (travel > _maxDragTravel) _maxDragTravel = travel;
    final scaledLocal = details.localPosition / widget.fixtureScale;

    if (_activeTarget == _SpotlightTouchTarget.lampHead) {
      if (!_isLightOn && travel > 5.0) {
        _userOverridden = true;
        _applyLightState(true);
      }

      final delta =
          (details.localPosition - _dragStartLocal) / widget.fixtureScale;
      final nextAngle = (_dragStartAim + (delta.dy * 0.022) - (delta.dx * 0.012))
          .clamp(_minAimAngle, _maxAimAngle);
      _aimController.value = nextAngle;

      final detent = _detentForAngle(nextAngle);
      if (detent != _lastDetentIndex) {
        _lastDetentIndex = detent;
        AppHaptics.selection();
      }
      return;
    }

    _cordSim.updateDrag(scaledLocal);
    _wakePhysics();

    if (!_dragTriggeredToggle &&
        _cordSim.currentPullExtension >= _triggerPullExtension) {
      _dragTriggeredToggle = true;
      _toggleSpotlight();
    }
  }

  void _handlePanEnd(DragEndDetails details) {
    final target = _activeTarget;
    _activeTarget = _SpotlightTouchTarget.none;

    if (target == _SpotlightTouchTarget.lampHead) {
      if (!_hasMoved || _maxDragTravel < 7.0) {
        _handleLampHeadTap();
      }
      return;
    }

    final wasQuickTap =
        (!_hasMoved || _maxDragTravel < 7.0) && !_dragTriggeredToggle;
    if (wasQuickTap) {
      _cordSim.isDragging = false;
      _handleCordTap();
      return;
    }
    if (!_dragTriggeredToggle && _cordSim.currentPullExtension >= 3.5) {
      _toggleSpotlight();
    }
    _cordSim.releaseFromDrag(
      velocityX: details.velocity.pixelsPerSecond.dx,
      velocityY: details.velocity.pixelsPerSecond.dy,
    );
    _wakePhysics();
  }

  void _handlePanCancel() {
    final target = _activeTarget;
    _activeTarget = _SpotlightTouchTarget.none;

    if (target == _SpotlightTouchTarget.lampHead) {
      if (!_hasMoved) {
        _handleLampHeadTap();
      }
      return;
    }

    if (!_hasMoved && !_dragTriggeredToggle) {
      _cordSim.isDragging = false;
      _handleCordTap();
      return;
    }
    _cordSim.releaseFromDrag();
    _wakePhysics();
  }

  @override
  void dispose() {
    _analysisDebounce?.cancel();
    _detachScrollListeners();
    _physicsTicker.dispose();
    _cordSim.dispose();
    _aimController.dispose();
    _lightController.dispose();
    super.dispose();
  }

  Widget _applyContentParallax(Widget content) {
    final hasParallax =
        widget.contentTranslateY != 0.0 ||
        widget.contentScale != 1.0 ||
        widget.contentOpacity != 1.0;
    if (!hasParallax) return content;

    Widget result = content;
    if (widget.contentOpacity < 1.0) {
      result = Opacity(
        opacity: widget.contentOpacity.clamp(0.0, 1.0),
        child: result,
      );
    }
    if (widget.contentScale != 1.0) {
      result = Transform.scale(
        scale: widget.contentScale,
        alignment: Alignment.center,
        child: result,
      );
    }
    if (widget.contentTranslateY != 0.0) {
      result = Transform.translate(
        offset: Offset(0, widget.contentTranslateY),
        child: result,
      );
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    if (!AppColors.isDark) {
      return _applyContentParallax(widget.child);
    }

    final scale = widget.fixtureScale;
    final hitWidth = 72.0 * scale;
    final hitHeight = 152.0 * scale;
    final hasShadowSource =
        widget.shadowBuilder != null || widget.shadowChild != null;

    return Stack(
      fit: StackFit.expand,
      children: [
        // 1) GPU-cached Volumetric Spotlight Backdrop (isolated from cord ticks!)
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _SpotlightBackdropPainter(
                  repaint: _lightAndAimRepaint,
                  lightAnimation: _lightCurve,
                  aimController: _aimController,
                  fixtureLeftOffset: widget.fixtureLeftOffset,
                  fixtureTopOffset: widget.fixtureTopOffset,
                  scale: scale,
                ),
              ),
            ),
          ),
        ),

        // 2) Single-Pass GPU-Cached Directional Silhouette Shadow:
        //    ImageFiltered blur lives INSIDE its own RepaintBoundary, while
        //    scroll parallax, aim offset & light fade happen OUTSIDE on the GPU!
        if (_shadowMounted && hasShadowSource)
          Positioned.fill(
            child: IgnorePointer(
              child: _applyContentParallax(
                FadeTransition(
                  opacity: _lightCurve,
                  child: AnimatedBuilder(
                    animation: _lightAndAimRepaint,
                    builder: (context, cachedBlurShadow) {
                      final intensity = _lightCurve.value.clamp(0.0, 1.0);
                      final aim = _aimAngle;
                      return Transform.translate(
                        offset: Offset(
                          math.cos(aim) * 9.5 * scale * intensity,
                          math.sin(aim) * 10.5 * scale * intensity,
                        ),
                        child: cachedBlurShadow,
                      );
                    },
                    child: RepaintBoundary(
                      child: ImageFiltered(
                        imageFilter: ui.ImageFilter.blur(
                          sigmaX: 6.0 * scale,
                          sigmaY: 6.0 * scale,
                        ),
                        child: ColorFiltered(
                          colorFilter: const ColorFilter.mode(
                            Color(0x94000000), // Colors.black @ 0.58 alpha
                            BlendMode.srcIn,
                          ),
                          child:
                              widget.shadowBuilder?.call(context) ??
                              widget.shadowChild!,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

        // 3) Actual Product Garment Image (untouched by 120fps cord repaints!)
        _applyContentParallax(widget.child),

        // 4) Dynamic Specular Rim Highlight (repaint-driven, zero widget rebuilds)
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _SpotlightSheenPainter(
                repaint: _lightAndAimRepaint,
                lightAnimation: _lightCurve,
                aimController: _aimController,
                fixtureLeftOffset: widget.fixtureLeftOffset,
                fixtureTopOffset: widget.fixtureTopOffset,
                scale: scale,
              ),
            ),
          ),
        ),

        // 5) Tiny Isolated RepaintBoundary for Gimbal Fixture + Verlet Pull-Cord
        //    (Zero widget rebuilds & zero blur passes during 120fps scrolling!)
        if (widget.showFixture && widget.fixtureOpacity > 0.02)
          Positioned(
            top: widget.fixtureTopOffset,
            left: widget.fixtureLeftOffset,
            width: hitWidth,
            height: hitHeight,
            child: IgnorePointer(
              ignoring: widget.fixtureOpacity < 0.35,
              child: Opacity(
                opacity: widget.fixtureOpacity.clamp(0.0, 1.0),
                child: RepaintBoundary(
                  child: RawGestureDetector(
                    behavior: HitTestBehavior.opaque,
                    gestures: <Type, GestureRecognizerFactory>{
                      _EagerCordPanRecognizer:
                          GestureRecognizerFactoryWithHandlers<
                            _EagerCordPanRecognizer
                          >(
                            () => _EagerCordPanRecognizer(),
                            (_EagerCordPanRecognizer instance) {
                              instance
                                ..onDown = _handlePanDown
                                ..onStart = _handlePanStart
                                ..onUpdate = _handlePanUpdate
                                ..onEnd = _handlePanEnd
                                ..onCancel = _handlePanCancel;
                            },
                          ),
                    },
                    child: CustomPaint(
                      painter: _SpotlightFixtureAndCordPainter(
                        repaint: _fixtureRepaint,
                        lightAnimation: _lightCurve,
                        aimController: _aimController,
                        cordSim: _cordSim,
                        scale: scale,
                        accentColor: AppColors.primary,
                        mountStyle: widget.mountStyle,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Paints the physical studio wall lighting rotated live to [aimController],
/// driven directly via [CustomPainter.repaint] with zero widget rebuilds.
class _SpotlightBackdropPainter extends CustomPainter {
  _SpotlightBackdropPainter({
    required super.repaint,
    required this.lightAnimation,
    required this.aimController,
    required this.fixtureLeftOffset,
    required this.fixtureTopOffset,
    required this.scale,
  });

  final Animation<double> lightAnimation;
  final AnimationController aimController;
  final double fixtureLeftOffset;
  final double fixtureTopOffset;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final intensity = lightAnimation.value.clamp(0.0, 1.0);
    if (intensity <= 0.005) return;

    final aimAngle = aimController.value.clamp(
      _ProductSpotlightStageState._minAimAngle,
      _ProductSpotlightStageState._maxAimAngle,
    );
    final lensLocal = _ProductSpotlightStageState._lensTipLocalForAngle(
      aimAngle,
    );
    final origin = Offset(
      fixtureLeftOffset + lensLocal.dx * scale,
      fixtureTopOffset + lensLocal.dy * scale,
    );

    final w = size.width;
    final h = size.height;
    final diag = math.sqrt(w * w + h * h);
    final dirX = math.cos(aimAngle);
    final dirY = math.sin(aimAngle);
    final perpX = -dirY;
    final perpY = dirX;

    // A) Elevated studio backlight pool shifting dynamically with aimAngle
    final poolDist = diag * 0.46;
    final haloCenter = Offset(
      (origin.dx + dirX * poolDist).clamp(w * 0.24, w * 0.78),
      (origin.dy + dirY * poolDist).clamp(h * 0.16, h * 0.80),
    );
    final haloRadius = math.max(w, h) * 0.78;
    final haloPaint = Paint()
      ..shader = ui.Gradient.radial(
        haloCenter,
        haloRadius,
        [
          Color.fromRGBO(250, 248, 244, 0.45 * intensity),
          Color.fromRGBO(224, 226, 236, 0.26 * intensity),
          Color.fromRGBO(178, 183, 196, 0.10 * intensity),
          const Color(0x00000000),
        ],
        const [0.0, 0.45, 0.78, 1.0],
      );
    canvas.drawRect(Offset.zero & size, haloPaint);

    // B) Wide Volumetric Outer Light Cone — broad studio flood opening
    final outerLen = diag * 1.22;
    final outerHalfStart = 18.0 * scale;
    final outerHalfEnd = outerLen * 0.72;
    final outerEndCenter = Offset(
      origin.dx + dirX * outerLen,
      origin.dy + dirY * outerLen,
    );
    final outerCone = Path()
      ..moveTo(
        origin.dx + perpX * outerHalfStart,
        origin.dy + perpY * outerHalfStart,
      )
      ..lineTo(
        origin.dx - perpX * outerHalfStart,
        origin.dy - perpY * outerHalfStart,
      )
      ..lineTo(
        outerEndCenter.dx - perpX * outerHalfEnd,
        outerEndCenter.dy - perpY * outerHalfEnd,
      )
      ..lineTo(
        outerEndCenter.dx + perpX * outerHalfEnd,
        outerEndCenter.dy + perpY * outerHalfEnd,
      )
      ..close();

    final outerConePaint = Paint()
      ..shader = ui.Gradient.linear(
        origin,
        outerEndCenter,
        [
          Color.fromRGBO(255, 253, 247, 0.56 * intensity),
          Color.fromRGBO(255, 252, 244, 0.30 * intensity),
          Color.fromRGBO(255, 251, 242, 0.11 * intensity),
          const Color(0x00000000),
        ],
        const [0.0, 0.38, 0.74, 1.0],
      )
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 20.0 * scale);
    canvas.drawPath(outerCone, outerConePaint);

    // C) Wider Inner Volumetric Core Beam directly from the lens
    final innerLen = diag * 0.98;
    final innerHalfStart = 11.0 * scale;
    final innerHalfEnd = innerLen * 0.44;
    final innerEndCenter = Offset(
      origin.dx + dirX * innerLen,
      origin.dy + dirY * innerLen,
    );
    final innerCone = Path()
      ..moveTo(
        origin.dx + perpX * innerHalfStart,
        origin.dy + perpY * innerHalfStart,
      )
      ..lineTo(
        origin.dx - perpX * innerHalfStart,
        origin.dy - perpY * innerHalfStart,
      )
      ..lineTo(
        innerEndCenter.dx - perpX * innerHalfEnd,
        innerEndCenter.dy - perpY * innerHalfEnd,
      )
      ..lineTo(
        innerEndCenter.dx + perpX * innerHalfEnd,
        innerEndCenter.dy + perpY * innerHalfEnd,
      )
      ..close();

    final innerConePaint = Paint()
      ..shader = ui.Gradient.linear(
        origin,
        innerEndCenter,
        [
          Color.fromRGBO(255, 254, 250, 0.60 * intensity),
          Color.fromRGBO(255, 253, 246, 0.25 * intensity),
          const Color(0x00000000),
        ],
        const [0.0, 0.48, 1.0],
      )
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 11.0 * scale);
    canvas.drawPath(innerCone, innerConePaint);

    // D) Zero-Blur Elliptical Radial Ground Shadow shifting with aimAngle
    final floorCenter = Offset(w * (0.48 + dirX * 0.12), h * 0.87);
    final floorRx = w * 0.34;
    final floorRy = math.max(1.0, h * 0.068);
    canvas.save();
    canvas.translate(floorCenter.dx, floorCenter.dy);
    canvas.scale(1.0, floorRy / floorRx);
    canvas.drawCircle(
      Offset.zero,
      floorRx,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          floorRx,
          [
            Colors.black.withValues(alpha: 0.46 * intensity),
            Colors.black.withValues(alpha: 0.20 * intensity),
            const Color(0x00000000),
          ],
          const [0.0, 0.55, 1.0],
        ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SpotlightBackdropPainter oldDelegate) =>
      oldDelegate.fixtureLeftOffset != fixtureLeftOffset ||
      oldDelegate.fixtureTopOffset != fixtureTopOffset ||
      oldDelegate.scale != scale;
}

/// Paints an ultra-subtle directional specular sheen over the garment aligned
/// with the live spotlight aim angle (repaint-driven, zero widget rebuilds).
class _SpotlightSheenPainter extends CustomPainter {
  _SpotlightSheenPainter({
    required super.repaint,
    required this.lightAnimation,
    required this.aimController,
    required this.fixtureLeftOffset,
    required this.fixtureTopOffset,
    required this.scale,
  });

  final Animation<double> lightAnimation;
  final AnimationController aimController;
  final double fixtureLeftOffset;
  final double fixtureTopOffset;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final intensity = lightAnimation.value.clamp(0.0, 1.0);
    if (intensity <= 0.005) return;

    final aimAngle = aimController.value.clamp(
      _ProductSpotlightStageState._minAimAngle,
      _ProductSpotlightStageState._maxAimAngle,
    );
    final lensLocal = _ProductSpotlightStageState._lensTipLocalForAngle(
      aimAngle,
    );
    final origin = Offset(
      fixtureLeftOffset + lensLocal.dx * scale,
      fixtureTopOffset + lensLocal.dy * scale,
    );

    final dirX = math.cos(aimAngle);
    final dirY = math.sin(aimAngle);
    final diag = math.max(size.width, size.height);
    final end = Offset(
      origin.dx + dirX * diag * 0.78,
      origin.dy + dirY * diag * 0.78,
    );
    final paint = Paint()
      ..shader = ui.Gradient.linear(
        origin,
        end,
        [
          Color.fromRGBO(255, 253, 248, 0.20 * intensity),
          Color.fromRGBO(255, 252, 244, 0.08 * intensity),
          const Color(0x00000000),
        ],
        const [0.0, 0.46, 1.0],
      );
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _SpotlightSheenPainter oldDelegate) =>
      oldDelegate.fixtureLeftOffset != fixtureLeftOffset ||
      oldDelegate.fixtureTopOffset != fixtureTopOffset ||
      oldDelegate.scale != scale;
}

/// Paints the miniature anodized theme-colored gimbal spotlight + Verlet pull-cord.
/// Completely blur-free (`0 MaskFilter.blur` passes!) and driven directly via
/// [CustomPainter.repaint] so 120fps scrolling costs < 0.08ms per card.
class _SpotlightFixtureAndCordPainter extends CustomPainter {
  _SpotlightFixtureAndCordPainter({
    required super.repaint,
    required this.lightAnimation,
    required this.aimController,
    required this.cordSim,
    required this.scale,
    required this.accentColor,
    required this.mountStyle,
  });

  final Animation<double> lightAnimation;
  final AnimationController aimController;
  final _VerletCordSimulation cordSim;
  final double scale;
  final Color accentColor;
  final SpotlightMountStyle mountStyle;

  Path _buildSmoothCordPath(List<Offset> pts) {
    final path = Path();
    if (pts.isEmpty) return path;
    path.moveTo(pts.first.dx, pts.first.dy);
    if (pts.length == 2) {
      path.lineTo(pts[1].dx, pts[1].dy);
      return path;
    }
    for (var i = 1; i < pts.length - 1; i++) {
      final mid = Offset(
        (pts[i].dx + pts[i + 1].dx) * 0.5,
        (pts[i].dy + pts[i + 1].dy) * 0.5,
      );
      path.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(pts.last.dx, pts.last.dy);
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final intensity = lightAnimation.value.clamp(0.0, 1.0);
    final aimAngle = aimController.value.clamp(
      _ProductSpotlightStageState._minAimAngle,
      _ProductSpotlightStageState._maxAimAngle,
    );
    final cordNodes = cordSim.nodes;

    canvas.save();
    canvas.scale(scale, scale);

    final metalLight = Color.lerp(accentColor, Colors.white, 0.42)!;
    final metalMid = Color.lerp(accentColor, Colors.black, 0.10)!;
    final metalDark = Color.lerp(accentColor, Colors.black, 0.52)!;
    final metalBracket = Color.lerp(accentColor, Colors.black, 0.32)!;
    final cordRest = Color.lerp(accentColor, Colors.white, 0.25)!;
    final cordLit = Color.lerp(accentColor, Colors.white, 0.65)!;

    // 1) Smooth Curved Verlet Pull-Cord + Tangent-Rotated Teardrop Bead
    if (cordNodes.length >= 2) {
      final cordPath = _buildSmoothCordPath(cordNodes);

      canvas.drawPath(
        cordPath.shift(const Offset(1.5, 1.5)),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.44)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );

      canvas.drawPath(
        cordPath,
        Paint()
          ..color = Color.lerp(cordRest, cordLit, intensity)!
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.35
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..isAntiAlias = true,
      );

      final tip = cordNodes.last;
      final prev = cordNodes[cordNodes.length - 2];
      final tangentAngle =
          math.atan2(tip.dy - prev.dy, tip.dx - prev.dx) - math.pi / 2;

      canvas.save();
      canvas.translate(tip.dx, tip.dy);
      canvas.rotate(tangentAngle);

      final beadRect = Rect.fromCenter(
        center: const Offset(0, 3.6),
        width: 7.4,
        height: 8.8,
      );
      // Zero-blur soft radial drop shadow under bead
      canvas.drawCircle(
        Offset(beadRect.center.dx + 1.2, beadRect.center.dy + 1.6),
        5.8,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(beadRect.center.dx + 1.2, beadRect.center.dy + 1.6),
            5.8,
            [
              Colors.black.withValues(alpha: 0.42),
              const Color(0x00000000),
            ],
          ),
      );
      canvas.drawOval(
        beadRect,
        Paint()
          ..shader = ui.Gradient.linear(
            beadRect.topLeft,
            beadRect.bottomRight,
            [
              Color.lerp(metalLight, Colors.white, 0.22 * intensity)!,
              Color.lerp(metalDark, metalMid, 0.45 * intensity)!,
            ],
          )
          ..isAntiAlias = true,
      );
      canvas.drawCircle(
        Offset(beadRect.center.dx - 1.2, beadRect.center.dy - 1.5),
        1.2,
        Paint()..color = Colors.white.withValues(alpha: 0.62 + 0.30 * intensity),
      );
      canvas.restore();
    }

    // 2) Anodized Theme Mounting Bracket bolted completely flush to edge/corner
    const hingePivot = _ProductSpotlightStageState._hingePivot;
    if (mountStyle == SpotlightMountStyle.leftWall) {
      final wallPlate = RRect.fromLTRBAndCorners(
        0.0,
        hingePivot.dy - 6.5,
        4.2,
        hingePivot.dy + 6.5,
        topRight: const Radius.circular(3.0),
        bottomRight: const Radius.circular(3.0),
      );
      canvas.drawRRect(
        wallPlate.shift(const Offset(1.0, 1.4)),
        Paint()..color = Colors.black.withValues(alpha: 0.34),
      );
      canvas.drawRRect(
        wallPlate,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0.0, hingePivot.dy - 6.5),
            Offset(0.0, hingePivot.dy + 6.5),
            [metalLight, metalMid, metalDark],
            const [0.0, 0.42, 1.0],
          )
          ..isAntiAlias = true,
      );
      canvas.drawLine(
        Offset(2.8, hingePivot.dy),
        hingePivot,
        Paint()
          ..color = metalBracket
          ..strokeWidth = 3.4
          ..strokeCap = StrokeCap.round,
      );
    } else {
      canvas.drawLine(
        const Offset(2.0, 2.0),
        hingePivot,
        Paint()
          ..color = metalBracket
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawCircle(
        const Offset(2.8, 2.8),
        4.6,
        Paint()..color = metalDark,
      );
    }

    // 3) Gimbal-Mounted Cylindrical Spotlight Housing pivoting smoothly at hingePivot
    canvas.save();
    canvas.translate(hingePivot.dx, hingePivot.dy);
    canvas.rotate(aimAngle);

    final barrelRect = RRect.fromLTRBAndCorners(
      -4.5,
      -7.8,
      17.5,
      7.8,
      topLeft: const Radius.circular(6.0),
      bottomLeft: const Radius.circular(6.0),
      topRight: const Radius.circular(2.5),
      bottomRight: const Radius.circular(2.5),
    );
    // Lightweight zero-blur two-step soft shadow under barrel
    canvas.drawRRect(
      barrelRect.inflate(1.2).shift(const Offset(1.4, 2.6)),
      Paint()..color = Colors.black.withValues(alpha: 0.18),
    );
    canvas.drawRRect(
      barrelRect.shift(const Offset(1.1, 2.1)),
      Paint()..color = Colors.black.withValues(alpha: 0.32),
    );

    canvas.drawRRect(
      barrelRect,
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, -7.8),
          const Offset(0, 7.8),
          [metalLight, metalMid, metalDark],
          const [0.0, 0.45, 1.0],
        )
        ..isAntiAlias = true,
    );

    // Specular highlight ridge along top of barrel
    canvas.drawLine(
      const Offset(-0.5, -4.6),
      const Offset(14.8, -4.6),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.38 + 0.18 * intensity)
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round,
    );

    // Recessed front bezel ring
    final lensRect = Rect.fromCenter(
      center: const Offset(17.1, 0),
      width: 5.6,
      height: 15.2,
    );
    canvas.drawOval(
      lensRect,
      Paint()
        ..color = metalDark
        ..isAntiAlias = true,
    );

    // Glowing glass lens inside bezel
    final innerLens = Rect.fromCenter(
      center: const Offset(17.5, 0),
      width: 3.8,
      height: 11.8,
    );
    canvas.drawOval(
      innerLens,
      Paint()
        ..color = Color.lerp(
          Color.lerp(accentColor, Colors.black, 0.25)!,
          const Color(0xFFFFFDF7),
          intensity,
        )!
        ..isAntiAlias = true,
    );

    // Lens bloom / optical halo when spotlight is ON (radial gradient, zero blur)
    if (intensity > 0.02) {
      canvas.drawCircle(
        const Offset(18.6, 0),
        14.0,
        Paint()
          ..shader = ui.Gradient.radial(
            const Offset(18.6, 0),
            14.0,
            [
              Color.fromRGBO(255, 253, 245, 0.85 * intensity),
              Color.fromRGBO(255, 250, 238, 0.30 * intensity),
              const Color(0x00000000),
            ],
            const [0.0, 0.44, 1.0],
          ),
      );
    }

    // Precision metallic hinge screw pin at rotation pivot
    canvas.drawCircle(
      Offset.zero,
      2.1,
      Paint()..color = metalDark,
    );
    canvas.drawCircle(
      const Offset(-0.4, -0.4),
      0.9,
      Paint()..color = metalLight.withValues(alpha: 0.85),
    );

    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SpotlightFixtureAndCordPainter oldDelegate) =>
      oldDelegate.scale != scale ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.mountStyle != mountStyle;
}

/// Immediately claims the gesture arena on pointer down so dragging the
/// spotlight head or hanging pull-cord never gets hijacked by the parent
/// vertical ScrollView or horizontal PageView.
class _EagerCordPanRecognizer extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}
