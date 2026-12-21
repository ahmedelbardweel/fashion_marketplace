import 'dart:async';

import 'package:custom_refresh_indicator/custom_refresh_indicator.dart';
import 'package:flutter/material.dart';

import '../theme/app_design.dart';
import '../utils/app_haptics.dart';

/// Minimalist luxury pull-to-refresh indicator across the entire app:
/// reveals a bold, wide **INSHOW** wordmark with the app's skeleton shimmer
/// wave sweeping continuously inside every letter.
class AppRefreshIndicator extends StatefulWidget {
  const AppRefreshIndicator({
    super.key,
    required this.onRefresh,
    required this.child,
    this.displacement = 48,
    this.edgeOffset = 0,
    this.inlineSlot = false,
  });

  final Future<void> Function() onRefresh;
  final Widget child;
  final double displacement;
  final double edgeOffset;

  /// When `true`, the pull-to-refresh shimmer wordmark renders inside a
  /// descendant [AppRefreshInlineSlot] (e.g. directly below a top hero banner)
  /// instead of pushing down or overlapping the top of the viewport.
  final bool inlineSlot;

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
    with SingleTickerProviderStateMixin {
  static const double _headerHeight = 62;
  static const double _offsetToArmed = 66;

  final GlobalKey<CustomRefreshIndicatorState> _indicatorKey =
      GlobalKey<CustomRefreshIndicatorState>();
  late final IndicatorController _indicatorController;
  late final AnimationController _shimmerController;

  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    AppRefreshIndicator._activeInstances.add(this);
    _indicatorController = IndicatorController();
    _shimmerController = AnimationController(
      vsync: this,
      duration: SkeletonDesign.duration,
    );
  }

  @override
  void dispose() {
    AppRefreshIndicator._activeInstances.remove(this);
    _shimmerController.dispose();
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

  ScrollableState? _findVerticalScrollable(BuildContext root) {
    ScrollableState? found;
    void visit(Element element) {
      if (found != null) return;
      if (element is StatefulElement && element.state is ScrollableState) {
        final state = element.state as ScrollableState;
        if (state.axisDirection == AxisDirection.down ||
            state.axisDirection == AxisDirection.up) {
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
    final indicatorState = _indicatorKey.currentState;
    if (indicatorState != null && indicatorState.mounted) {
      await indicatorState.refresh(
        draggingDuration: const Duration(milliseconds: 200),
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
      AppHaptics.medium();
    } else if (change.didChange(to: IndicatorState.loading)) {
      if (mounted && !MediaQuery.disableAnimationsOf(context)) {
        unawaited(_shimmerController.repeat());
      }
    } else if (change.didChange(to: IndicatorState.complete) ||
        change.didChange(
          from: IndicatorState.loading,
          to: IndicatorState.finalizing,
        )) {
      _shimmerController.stop();
    } else if (change.didChange(to: IndicatorState.idle) ||
        change.didChange(to: IndicatorState.canceling)) {
      _shimmerController.stop();
      _shimmerController.reset();
    }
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
        finalizeDuration: Duration(milliseconds: 240),
        cancelDuration: Duration(milliseconds: 200),
      ),
      builder: (context, child, controller) {
        if (widget.inlineSlot) {
          return _AppRefreshScope(
            controller: controller,
            shimmerController: _shimmerController,
            child: child,
          );
        }

        return AnimatedBuilder(
          animation: Listenable.merge([controller, _shimmerController]),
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
                      child: Center(
                        child: _InshowWordmarkRefresh(
                          progress: value.clamp(0.0, 1.0),
                          state: state,
                          shimmerPhase: _shimmerController.value,
                          overDarkBanner: false,
                        ),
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

class _AppRefreshScope extends InheritedWidget {
  const _AppRefreshScope({
    required this.controller,
    required this.shimmerController,
    required super.child,
  });

  final IndicatorController controller;
  final AnimationController shimmerController;

  static _AppRefreshScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_AppRefreshScope>();

  @override
  bool updateShouldNotify(_AppRefreshScope oldWidget) =>
      oldWidget.controller != controller ||
      oldWidget.shimmerController != shimmerController;
}

/// Renders the shimmering **INSHOW** pull-to-refresh wordmark inline (for
/// example right below a full-bleed hero banner) when its ancestor
/// [AppRefreshIndicator] has `inlineSlot: true`.
class AppRefreshInlineSlot extends StatelessWidget {
  const AppRefreshInlineSlot({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = _AppRefreshScope.maybeOf(context);
    if (scope == null) return const SizedBox.shrink();

    return AnimatedBuilder(
      animation: Listenable.merge([scope.controller, scope.shimmerController]),
      builder: (context, _) {
        final value = scope.controller.value.clamp(0.0, 1.35);
        final state = scope.controller.state;
        if (state.isIdle || value <= 0.01) {
          return const SizedBox.shrink();
        }
        final height = (value * _AppRefreshIndicatorState._headerHeight).clamp(
          0.0,
          _AppRefreshIndicatorState._headerHeight * 1.35,
        );
        return SizedBox(
          width: double.infinity,
          height: height,
          child: ClipRect(
            child: Center(
              child: _InshowWordmarkRefresh(
                progress: value.clamp(0.0, 1.0),
                state: state,
                shimmerPhase: scope.shimmerController.value,
                overDarkBanner: false,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Reusable bold, wide **INSHOW** wordmark with the app's diagonal skeleton
/// shimmer loading wave animated strictly inside the letterforms.
/// Shared between [AppRefreshIndicator] and [SplashScreen].
class InshowShimmerWordmark extends StatelessWidget {
  const InshowShimmerWordmark({
    super.key,
    required this.shimmerPhase,
    this.fontSize = 24,
    this.letterSpacing = 5.8,
    this.horizontalStretch = 1.32,
    this.scale = 1.0,
    this.isComplete = false,
    this.overDarkBanner = false,
    this.sweepCenterOverride,
  });

  final double shimmerPhase;
  final double fontSize;
  final double letterSpacing;
  final double horizontalStretch;
  final double scale;
  final bool isComplete;
  final bool overDarkBanner;
  final double? sweepCenterOverride;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark;

    final Color baseColor;
    final Color shimmerColor;
    final Color completeColor;
    if (overDarkBanner) {
      baseColor = const Color(0x59FFFFFF);
      shimmerColor = const Color(0xFFFFFFFF);
      completeColor = const Color(0xFFFFFFFF);
    } else if (isDark) {
      baseColor = const Color(0xFF3A3A3E);
      shimmerColor = const Color(0xFFFFFFFF);
      completeColor = const Color(0xFFFFFFFF);
    } else {
      baseColor = const Color(0xFFC8C8CE);
      shimmerColor = const Color(0xFF111111);
      completeColor = const Color(0xFF111111);
    }

    final sweepCenter = sweepCenterOverride ?? (-0.45 + shimmerPhase * 1.90);

    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (fontSize * 0.065).clamp(1.2, 2.8)
      ..strokeJoin = StrokeJoin.round
      ..color = AppPalette.white;

    final wordmarkText = Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Text(
            'INSHOW',
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w900,
              letterSpacing: letterSpacing,
              height: 1.0,
              foreground: strokePaint,
            ),
          ),
          Text(
            'INSHOW',
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w900,
              letterSpacing: letterSpacing,
              height: 1.0,
              color: AppPalette.white,
              shadows: overDarkBanner
                  ? const [
                      Shadow(
                        color: Color(0x66000000),
                        blurRadius: 10,
                        offset: Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
          ),
        ],
      ),
    );

    final shadedWordmark = ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) {
        if (isComplete) {
          return LinearGradient(
            colors: [completeColor, completeColor],
          ).createShader(bounds);
        }
        final s0 = (sweepCenter - 0.34).clamp(0.0, 1.0);
        final s1 = sweepCenter.clamp(0.0, 1.0);
        final s2 = (sweepCenter + 0.34).clamp(0.0, 1.0);
        return LinearGradient(
          begin: const Alignment(-1.0, -0.35),
          end: const Alignment(1.0, 0.35),
          colors: [baseColor, shimmerColor, baseColor],
          stops: [s0, s1, s2],
        ).createShader(bounds);
      },
      child: wordmarkText,
    );

    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.diagonal3Values(horizontalStretch * scale, scale, 1.0),
      child: shadedWordmark,
    );
  }
}

/// Pure, wide, heavy **INSHOW** wordmark with the app's diagonal skeleton
/// shimmer loading wave animated strictly inside the letterforms.
class _InshowWordmarkRefresh extends StatelessWidget {
  const _InshowWordmarkRefresh({
    required this.progress,
    required this.state,
    required this.shimmerPhase,
    required this.overDarkBanner,
  });

  final double progress;
  final IndicatorState state;
  final double shimmerPhase;
  final bool overDarkBanner;

  @override
  Widget build(BuildContext context) {
    final isLoading = state.isLoading || state.isSettling;
    final isComplete = state.isComplete || state.isFinalizing;

    final opacity = isLoading || isComplete
        ? 1.0
        : ((progress - 0.10) / 0.50).clamp(0.0, 1.0);
    final scale = isComplete
        ? 1.04
        : (isLoading
              ? 1.0
              : (0.86 + 0.14 * Curves.easeOutCubic.transform(progress)));

    final sweepCenter = isLoading
        ? (-0.45 + shimmerPhase * 1.90)
        : (-0.30 + progress * 1.45);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Opacity(
          opacity: opacity,
          child: InshowShimmerWordmark(
            shimmerPhase: shimmerPhase,
            scale: scale,
            isComplete: isComplete,
            overDarkBanner: overDarkBanner,
            sweepCenterOverride: sweepCenter,
          ),
        ),
      ),
    );
  }
}
