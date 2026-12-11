import 'dart:async';
import 'dart:math' as math;

import 'package:custom_refresh_indicator/custom_refresh_indicator.dart';
import 'package:flutter/material.dart';

import '../theme/app_design.dart';
import '../utils/app_haptics.dart';

/// Luxury branded pull-to-refresh wrapper powered by [CustomRefreshIndicator].
/// Elastic content push-down reveals an Inshow logo medallion with a real-time
/// progress arc while pulling, an orbiting gradient halo while refreshing, and
/// a crisp checkmark + haptic confirmation on completion.
class AppRefreshIndicator extends StatefulWidget {
  const AppRefreshIndicator({
    super.key,
    required this.onRefresh,
    required this.child,
    this.displacement = 48,
    this.edgeOffset = 0,
  });

  final Future<void> Function() onRefresh;
  final Widget child;
  final double displacement;
  final double edgeOffset;

  static const Duration _doubleTapWindow = Duration(milliseconds: 650);
  static final List<_AppRefreshIndicatorState> _activeInstances = [];
  static String? _lastNavRoute;
  static DateTime? _lastNavTapAt;

  /// Clears stored bottom-navigation tap state (useful in tests).
  @visibleForTesting
  static void resetNavTapTracker() {
    _lastNavRoute = null;
    _lastNavTapAt = null;
  }

  /// Triggers pull-to-refresh (scrolling to the top first if needed) on the
  /// currently visible [AppRefreshIndicator] in the active route.
  static Future<bool> refreshCurrent() async {
    final target = _findActiveInstance();
    if (target == null) return false;
    await target._scrollToTop();
    if (!target.mounted) return false;
    await target._triggerProgrammaticRefresh();
    return true;
  }

  /// Handles bottom-navigation tab taps across all roles:
  /// - Tapping an inactive tab navigates immediately (no double-tap delay).
  /// - Tapping an already-selected tab while on a nested sub-route pops back
  ///   to [targetRoute].
  /// - Tapping the same tab twice within [_doubleTapWindow] refreshes the page
  ///   using [AppRefreshIndicator] (or falls back to scrolling to top).
  static void handleBottomNavTap({
    required String targetRoute,
    required bool selected,
    required String currentLocation,
    required VoidCallback onNavigate,
  }) {
    final now = DateTime.now();
    final isDoubleTap =
        _lastNavRoute == targetRoute &&
        _lastNavTapAt != null &&
        now.difference(_lastNavTapAt!) <= _doubleTapWindow;

    if (isDoubleTap && selected) {
      _lastNavRoute = null;
      _lastNavTapAt = null;
      unawaited(refreshCurrent());
      return;
    }

    _lastNavRoute = targetRoute;
    _lastNavTapAt = now;

    if (!selected || currentLocation != targetRoute) {
      onNavigate();
      return;
    }

    // Single tap on the already-selected tab root: gently scroll back to top.
    final active = _findActiveInstance();
    if (active != null) {
      unawaited(active._scrollToTop());
    }
  }

  static _AppRefreshIndicatorState? _findActiveInstance() {
    _AppRefreshIndicatorState? fallback;
    for (var i = _activeInstances.length - 1; i >= 0; i--) {
      final candidate = _activeInstances[i];
      if (!candidate.mounted) continue;
      final route = ModalRoute.of(candidate.context);
      if (route?.isCurrent ?? true) {
        return candidate;
      }
      fallback ??= candidate;
    }
    return fallback;
  }

  @override
  State<AppRefreshIndicator> createState() => _AppRefreshIndicatorState();
}

class _AppRefreshIndicatorState extends State<AppRefreshIndicator>
    with TickerProviderStateMixin {
  static const double _headerHeight = 86;
  static const double _offsetToArmed = 88;

  final GlobalKey<CustomRefreshIndicatorState> _indicatorKey =
      GlobalKey<CustomRefreshIndicatorState>();
  late final IndicatorController _indicatorController;
  late final AnimationController _orbitController;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseScale;

  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    AppRefreshIndicator._activeInstances.add(this);
    _indicatorController = IndicatorController();
    _orbitController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 920),
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _pulseScale = Tween<double>(begin: 0.92, end: 1.06).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    AppRefreshIndicator._activeInstances.remove(this);
    _orbitController.dispose();
    _pulseController.dispose();
    _indicatorController.dispose();
    super.dispose();
  }

  Future<void> _scrollToTop() async {
    if (!mounted) return;
    final scrollable = _findVerticalScrollable(context);
    if (scrollable == null || !scrollable.mounted) return;
    final position = scrollable.position;
    if (position.hasPixels && position.pixels > position.minScrollExtent) {
      await position.animateTo(
        position.minScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  static ScrollableState? _findVerticalScrollable(BuildContext root) {
    ScrollableState? found;
    void visit(Element element) {
      if (found != null) return;
      if (element is StatefulElement && element.state is ScrollableState) {
        final state = element.state as ScrollableState;
        if (state.position.axis == Axis.vertical) {
          found = state;
          return;
        }
      }
      element.visitChildren(visit);
    }

    root.visitChildElements(visit);
    return found;
  }

  Future<void> _triggerProgrammaticRefresh() async {
    if (!mounted || _isRefreshing) return;
    final indicatorState = _indicatorKey.currentState;
    if (indicatorState != null && _indicatorController.state.isIdle) {
      await indicatorState.refresh(
        draggingDuration: const Duration(milliseconds: 120),
        draggingCurve: Curves.easeOutCubic,
      );
      return;
    }
    await _handleRefresh();
  }

  Future<void> _handleRefresh() async {
    if (_isRefreshing) return;
    _isRefreshing = true;
    try {
      await widget.onRefresh();
    } finally {
      _isRefreshing = false;
    }
  }

  void _onStateChanged(IndicatorStateChange change) {
    if (change.didChange(
      from: IndicatorState.dragging,
      to: IndicatorState.armed,
    )) {
      AppHaptics.selection();
    } else if (change.didChange(to: IndicatorState.loading)) {
      AppHaptics.tap();
      if (mounted && !MediaQuery.disableAnimationsOf(context)) {
        unawaited(_orbitController.repeat());
        unawaited(_pulseController.repeat(reverse: true));
      }
    } else if (change.didChange(to: IndicatorState.complete) ||
        change.didChange(
          from: IndicatorState.loading,
          to: IndicatorState.finalizing,
        )) {
      AppHaptics.success();
      _orbitController.stop();
      _pulseController.stop();
      _pulseController.reset();
    } else if (change.didChange(to: IndicatorState.idle) ||
        change.didChange(to: IndicatorState.canceling)) {
      _orbitController.stop();
      _orbitController.reset();
      _pulseController.stop();
      _pulseController.reset();
    }
  }

  String _statusLabel(IndicatorState state) {
    return switch (state) {
      IndicatorState.armed => 'اترك للتحديث'.tr,
      IndicatorState.settling || IndicatorState.loading => 'جارٍ جلب الجديد...'.tr,
      IndicatorState.complete || IndicatorState.finalizing => 'تم التحديث'.tr,
      _ => 'اسحب للتحديث'.tr,
    };
  }

  @override
  Widget build(BuildContext context) {
    return CustomRefreshIndicator(
      key: _indicatorKey,
      controller: _indicatorController,
      onRefresh: _handleRefresh,
      onStateChanged: _onStateChanged,
      offsetToArmed: _offsetToArmed,
      autoRebuild: false,
      notificationPredicate: (notification) =>
          notification.depth == 0 && notification.metrics.axis == Axis.vertical,
      durations: const RefreshIndicatorDurations(
        settleDuration: Duration(milliseconds: 130),
        finalizeDuration: Duration(milliseconds: 260),
        cancelDuration: Duration(milliseconds: 220),
      ),
      builder: (context, child, controller) {
        return AnimatedBuilder(
          animation: Listenable.merge([controller, _orbitController]),
          child: child,
          builder: (context, scrollableChild) {
            final value = controller.value.clamp(0.0, 1.35);
            final state = controller.state;
            final showHeader = !state.isIdle && value > 0.01;
            final translateY = value * _headerHeight;

            return Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                if (showHeader)
                  Positioned(
                    top: widget.edgeOffset,
                    left: 0,
                    right: 0,
                    height: translateY.clamp(0.0, _headerHeight * 1.35),
                    child: IgnorePointer(
                      child: _InshowRefreshHeader(
                        progress: value.clamp(0.0, 1.0),
                        state: state,
                        orbitTurns: _orbitController.value,
                        pulseScale: _pulseScale,
                        label: _statusLabel(state),
                      ),
                    ),
                  ),
                Transform.translate(
                  offset: Offset(0, translateY),
                  child: scrollableChild,
                ),
              ],
            );
          },
        );
      },
      child: widget.child,
    );
  }
}

class _InshowRefreshHeader extends StatelessWidget {
  const _InshowRefreshHeader({
    required this.progress,
    required this.state,
    required this.orbitTurns,
    required this.pulseScale,
    required this.label,
  });

  final double progress;
  final IndicatorState state;
  final double orbitTurns;
  final Animation<double> pulseScale;
  final String label;

  @override
  Widget build(BuildContext context) {
    final isLoading = state.isLoading || state.isSettling;
    final isComplete = state.isComplete || state.isFinalizing;
    final isArmed = state.isArmed;

    final opacity = isLoading || isComplete
        ? 1.0
        : ((progress - 0.12) / 0.55).clamp(0.0, 1.0);
    final badgeScale = isLoading || isComplete
        ? 1.0
        : (0.76 + 0.24 * Curves.easeOutBack.transform(progress));
    final accentColor = AppColors.primary;

    return ClipRect(
      child: OverflowBox(
        minHeight: 0,
        maxHeight: 112,
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 8),
          child: Opacity(
            opacity: opacity,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Transform.scale(
                  scale: badgeScale,
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // Soft medallion backdrop
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: isComplete
                                ? AppColors.primarySoft
                                : AppColors.surface,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: (isArmed || isComplete)
                                    ? accentColor.withValues(alpha: 0.22)
                                    : const Color(0x14000000),
                                blurRadius: isArmed || isComplete ? 14 : 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                        ),
                        // Precision progress / orbiting gradient halo ring
                        CustomPaint(
                          size: const Size(40, 40),
                          painter: _InshowOrbitRingPainter(
                            progress: progress,
                            isLoading: isLoading,
                            isComplete: isComplete,
                            orbitTurns: orbitTurns,
                            accentColor: accentColor,
                            trackColor: AppColors.border,
                          ),
                        ),
                        // Center mark: logo while dragging/loading, crisp check on complete
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          transitionBuilder: (child, anim) => ScaleTransition(
                            scale: anim,
                            child: FadeTransition(opacity: anim, child: child),
                          ),
                          child: isComplete
                              ? Icon(
                                  Icons.check_rounded,
                                  key: const ValueKey('refresh_done'),
                                  size: 20,
                                  color: accentColor,
                                )
                              : ScaleTransition(
                                  key: const ValueKey('refresh_logo'),
                                  scale: isLoading
                                      ? pulseScale
                                      : const AlwaysStoppedAnimation<double>(
                                          1.0,
                                        ),
                                  child: const AppLogoMark(size: 21),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: Text(
                    label,
                    key: ValueKey(label),
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: (isArmed || isComplete)
                          ? AppFont.bold
                          : AppFont.semiBold,
                      color: (isArmed || isComplete)
                          ? accentColor
                          : AppColors.textSecondary,
                      height: 1.15,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InshowOrbitRingPainter extends CustomPainter {
  const _InshowOrbitRingPainter({
    required this.progress,
    required this.isLoading,
    required this.isComplete,
    required this.orbitTurns,
    required this.accentColor,
    required this.trackColor,
  });

  final double progress;
  final bool isLoading;
  final bool isComplete;
  final double orbitTurns;
  final Color accentColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 2.2;
    final rect = Offset.zero & size;
    final ringRect = rect.deflate(strokeWidth / 2);

    // Subtle track
    canvas.drawOval(
      ringRect,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..isAntiAlias = true,
    );

    if (isComplete) {
      canvas.drawOval(
        ringRect,
        Paint()
          ..color = accentColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..isAntiAlias = true,
      );
      return;
    }

    if (isLoading) {
      final startAngle = orbitTurns * math.pi * 2 - math.pi / 2;
      const sweepAngle = math.pi * 1.45;
      final gradient = SweepGradient(
        startAngle: 0,
        endAngle: sweepAngle,
        colors: [
          accentColor.withValues(alpha: 0.0),
          accentColor.withValues(alpha: 0.45),
          accentColor,
        ],
        stops: const [0.0, 0.55, 1.0],
        transform: GradientRotation(startAngle),
      );
      canvas.drawArc(
        ringRect,
        startAngle,
        sweepAngle,
        false,
        Paint()
          ..shader = gradient.createShader(ringRect)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round
          ..isAntiAlias = true,
      );
      return;
    }

    // Dragging / armed progress arc
    final sweep = (progress.clamp(0.0, 1.0)) * math.pi * 2;
    if (sweep <= 0.01) return;
    canvas.drawArc(
      ringRect,
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..color = accentColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(covariant _InshowOrbitRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.isLoading != isLoading ||
      oldDelegate.isComplete != isComplete ||
      oldDelegate.orbitTurns != orbitTurns ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.trackColor != trackColor;
}
