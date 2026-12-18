import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../offline/network_monitor_service.dart';
import '../theme/app_design.dart';
import 'app_error_view.dart';
import 'app_ui_scale.dart';

enum _BarSlot { body, topBar, bottomBar }

/// A scaffold shell that smoothly collapses its [topBar] and [bottomBar] when
/// the user scrolls down (expanding the center [body] to fill the screen) and
/// reveals both immediately as soon as the user scrolls back up.
///
/// Uses a [CustomMultiChildLayout] overlay stack so [body] extends cleanly
/// behind the rounded bottom corners of the AppBar and the rounded top corners
/// of the Bottom Navigation / sticky bottom bars — eliminating solid corner
/// cutouts while keeping scroll=0 and list-end content 100% unclipped.
/// Broadcasts transparent-hero top-bar transition state (`solidness`: 0.0 at
/// scroll=0 over the hero banner -> 1.0 once scrolled past the banner) so
/// AppBar surfaces, titles, and icon buttons adapt seamlessly in Light & Dark.
class HeroTopBarOverlayScope extends InheritedWidget {
  const HeroTopBarOverlayScope({
    super.key,
    required this.solidness,
    required this.active,
    required super.child,
  });

  /// `0.0` = fully transparent over hero banner, `1.0` = solid scrolled AppBar.
  final double solidness;
  final bool active;

  /// True while the top bar is visually over the hero banner (crisp white
  /// foreground + translucent dark-glass pills).
  bool get useHeroForeground => active && solidness < 0.45;

  /// True once scrolled past the hero banner in Light Mode (forces crisp dark
  /// foreground on the pure-white AppBar surface).
  bool get useLightSurfaceForeground =>
      active && solidness >= 0.45 && !AppColors.isDark;

  /// Scrolled top bar surface: crisp pure white in Light Mode, sleek solid
  /// dark surface (`AppBarDesign.background`) in Dark Mode.
  static Color get scrolledBackground =>
      AppColors.isDark ? AppBarDesign.background : AppPalette.white;
  static Color get scrolledBorder =>
      AppColors.isDark ? AppBarDesign.borderColor : AppPalette.gray200;

  static HeroTopBarOverlayScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HeroTopBarOverlayScope>();

  @override
  bool updateShouldNotify(HeroTopBarOverlayScope oldWidget) =>
      oldWidget.solidness != solidness || oldWidget.active != active;
}

/// Broadcasts the floating bottom navigation bar's scroll-driven expansion
/// (`1.0` = full height with labels & regular icons, `0.0` = ultra-compact
/// icon-only bar docked low at the bottom edge while scrolling down).
class BottomNavScrollCollapseScope extends InheritedWidget {
  const BottomNavScrollCollapseScope({
    super.key,
    required this.expansion,
    required super.child,
  });

  /// `1.0` = expanded, `0.0` = compact icon-only.
  final double expansion;

  static double of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<BottomNavScrollCollapseScope>()
          ?.expansion ??
      1.0;

  @override
  bool updateShouldNotify(BottomNavScrollCollapseScope oldWidget) =>
      oldWidget.expansion != expansion;
}

/// Broadcasts how collapsed the primary top AppBar is (`0.0` = visible,
/// `1.0` = collapsed while [AutoHideBarsScaffold.pinnedTopBar] stays pinned).
class TopBarScrollCollapseScope extends InheritedWidget {
  const TopBarScrollCollapseScope({
    super.key,
    required this.collapse,
    required super.child,
  });

  /// `0.0` = top bar visible, `1.0` = top bar collapsed.
  final double collapse;

  static double of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<TopBarScrollCollapseScope>()
          ?.collapse ??
      0.0;

  @override
  bool updateShouldNotify(TopBarScrollCollapseScope oldWidget) =>
      oldWidget.collapse != collapse;
}

/// Provides optional action buttons (e.g. Notifications & Cart) that smoothly
/// dock into the pinned search toolbar when the top AppBar collapses on scroll.
class DockedToolbarActionsScope extends InheritedWidget {
  const DockedToolbarActionsScope({
    super.key,
    required this.actions,
    required super.child,
  });

  final List<Widget> actions;

  static List<Widget> of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<DockedToolbarActionsScope>()
          ?.actions ??
      const <Widget>[];

  @override
  bool updateShouldNotify(DockedToolbarActionsScope oldWidget) =>
      oldWidget.actions != actions;
}

class AutoHideBarsScaffold extends StatefulWidget {
  const AutoHideBarsScaffold({
    super.key,
    required this.backgroundColor,
    required this.topBarBackgroundColor,
    required this.topBar,
    this.pinnedTopBar,
    required this.body,
    this.pinnedBottom,
    this.bottomBar,
    this.floatingActionButton,
    this.bottomSheet,
    this.enableAutoHide = true,
    this.extendBodyUnderTopCorners = false,
    this.extendBodyBehindTopBar = false,
    this.floatingBottomBar = true,
    this.resetKey,
  });

  final Color backgroundColor;
  final Color topBarBackgroundColor;
  final Widget topBar;
  final Widget? pinnedTopBar;
  final Widget body;
  final Widget? pinnedBottom;
  final Widget? bottomBar;
  final Widget? floatingActionButton;
  final Widget? bottomSheet;
  final bool enableAutoHide;
  final bool extendBodyUnderTopCorners;
  final bool extendBodyBehindTopBar;
  final bool floatingBottomBar;
  final Object? resetKey;

  @override
  State<AutoHideBarsScaffold> createState() => _AutoHideBarsScaffoldState();
}

class _AutoHideBarsScaffoldState extends State<AutoHideBarsScaffold>
    with SingleTickerProviderStateMixin {
  static const double _hideThresholdPx = 24.0;
  static const double _showThresholdPx = 6.0;
  /// Minimum [ScrollMetrics.maxScrollExtent] required (while bars are visible)
  /// before auto-hiding is allowed. Must comfortably exceed the combined height
  /// of the collapsible top & bottom bars (~140-160px) so hiding the bars never
  /// shrinks maxScrollExtent to 0 and causes a show/hide oscillation loop.
  static const double _minExtentToHide = 240.0;

  late final AnimationController _controller;
  late final CurvedAnimation _curve;
  final ValueNotifier<({double top, double bottom})> _overlapNotifier =
      ValueNotifier((top: 0.0, bottom: 0.0));
  late final Listenable _layoutRepaint;

  bool _barsVisible = true;
  bool _retryingService = false;
  double _downAccum = 0.0;
  double _upAccum = 0.0;
  bool _pendingOverlapFrame = false;
  ({double top, double bottom})? _queuedOverlap;

  Future<void> _handleServiceRetry() async {
    if (_retryingService) return;
    setState(() => _retryingService = true);
    try {
      await NetworkMonitorService.instance.checkNow(force: true);
    } finally {
      if (mounted) {
        setState(() => _retryingService = false);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: 1.0,
    );
    _curve = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeOutCubic,
    );
    _layoutRepaint = Listenable.merge([_curve, _overlapNotifier]);
  }

  @override
  void didUpdateWidget(covariant AutoHideBarsScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enableAutoHide || widget.resetKey != oldWidget.resetKey) {
      _showBars();
      if (widget.resetKey != oldWidget.resetKey) {
        _scheduleOverlapUpdate(0.0, 0.0, defer: true);
      }
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    _overlapNotifier.dispose();
    super.dispose();
  }

  void _hideBars() {
    if (!_barsVisible || !widget.enableAutoHide) return;
    _barsVisible = false;
    _downAccum = 0.0;
    _upAccum = 0.0;
    _controller.reverse();
  }

  void _showBars() {
    _downAccum = 0.0;
    _upAccum = 0.0;
    if (_barsVisible) return;
    _barsVisible = true;
    _controller.forward();
  }

  void _scheduleOverlapUpdate(
    double topOverlap,
    double bottomOverlap, {
    required bool defer,
  }) {
    final next = (
      top: topOverlap
          .clamp(0.0, math.max(AppBarDesign.bottomRadius, 24.0))
          .toDouble(),
      bottom: bottomOverlap.clamp(0.0, BottomNavDesign.topRadius).toDouble(),
    );
    final current = _queuedOverlap ?? _overlapNotifier.value;
    if ((next.top - current.top).abs() < 0.5 &&
        (next.bottom - current.bottom).abs() < 0.5) {
      return;
    }
    if (!defer) {
      _queuedOverlap = null;
      _overlapNotifier.value = next;
      return;
    }
    _queuedOverlap = next;
    if (_pendingOverlapFrame) return;
    _pendingOverlapFrame = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingOverlapFrame = false;
      final queued = _queuedOverlap;
      _queuedOverlap = null;
      if (mounted && queued != null) {
        _overlapNotifier.value = queued;
      }
    });
  }

  void _updateCornerOverlaps(ScrollMetrics metrics, {required bool defer}) {
    final pixels = metrics.pixels.isFinite ? metrics.pixels : 0.0;
    final maxExtent = metrics.maxScrollExtent.isFinite
        ? metrics.maxScrollExtent
        : 0.0;
    final topOverlap = pixels <= 0 ? 0.0 : pixels;
    final remainingBelow = maxExtent <= 0 ? 0.0 : (maxExtent - pixels);
    final bottomOverlap = remainingBelow <= 0 ? 0.0 : remainingBelow;
    _scheduleOverlapUpdate(topOverlap, bottomOverlap, defer: defer);
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }

    final metrics = notification.metrics;

    if (notification is ScrollMetricsNotification) {
      _updateCornerOverlaps(metrics, defer: true);
      if (!_controller.isAnimating &&
          (metrics.pixels <= 0 ||
              (_barsVisible && metrics.maxScrollExtent < _minExtentToHide) ||
              (!_barsVisible && metrics.maxScrollExtent <= 1.0))) {
        _showBars();
      }
      return false;
    }

    if (notification is ScrollUpdateNotification) {
      _updateCornerOverlaps(metrics, defer: false);
    }

    if (!widget.enableAutoHide) return false;

    // Keep bars visible whenever the on-screen keyboard is open (e.g. searching).
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      _showBars();
      return false;
    }

    // Always reveal when back at the very top of the feed.
    if (metrics.pixels <= 0) {
      _showBars();
      return false;
    }

    // On short pages where hiding the bars would collapse the scroll extent,
    // keep the bars steadily visible so they never flicker or get stuck.
    if (_barsVisible && metrics.maxScrollExtent < _minExtentToHide) {
      _downAccum = 0.0;
      _upAccum = 0.0;
      return false;
    }

    if (notification is UserScrollNotification) {
      if (notification.direction == ScrollDirection.forward) {
        // Immediate response as soon as the user initiates an upward scroll.
        _showBars();
      } else if (notification.direction == ScrollDirection.idle) {
        _downAccum = 0.0;
        _upAccum = 0.0;
      }
      return false;
    }

    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta;
      if (delta == null || delta == 0) return false;

      // Ignore synthetic viewport-resize deltas while our own bar animation runs.
      if (_controller.isAnimating && notification.dragDetails == null) {
        return false;
      }

      if (delta > 0) {
        // Ignore overscroll bounce at the very bottom edge.
        if (metrics.pixels >= metrics.maxScrollExtent) {
          return false;
        }
        // Scrolling down -> hide bars after a small intentional distance.
        _upAccum = 0.0;
        _downAccum += delta;
        if (_barsVisible &&
            metrics.maxScrollExtent >= _minExtentToHide &&
            _downAccum >= _hideThresholdPx &&
            metrics.pixels > 24.0) {
          _hideBars();
        }
      } else {
        // Ignore passive rubber-band bounce at the very bottom edge.
        if (notification.dragDetails == null &&
            metrics.pixels >= metrics.maxScrollExtent) {
          return false;
        }
        // Scrolling back up -> reveal immediately.
        _downAccum = 0.0;
        _upAccum += -delta;
        if (!_barsVisible && _upAccum >= _showThresholdPx) {
          _showBars();
        }
      }
    }

    return false;
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final topInset = mediaQuery.padding.top;
    final bottomInset = mediaQuery.padding.bottom;
    final keyboardOpen = mediaQuery.viewInsets.bottom > 0;
    if (keyboardOpen && !_barsVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showBars();
      });
    }

    final overlayStyle = AppColors.isDark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark;

    final topBarWithoutStatusPadding = MediaQuery.removePadding(
      context: context,
      removeTop: true,
      child: widget.topBar,
    );

    final isFloatingBottom =
        widget.floatingBottomBar &&
        widget.bottomBar != null &&
        widget.pinnedBottom == null;

    final uiScale = AppUiScaleScope.of(context);
    final floatingNavVirtualHeight =
        (BottomNavDesign.floatingHeight + BottomNavDesign.floatingBottomMargin) /
        uiScale;

    Widget bodyContent = widget.body;
    if (isFloatingBottom) {
      final floatingClearance = floatingNavVirtualHeight + (14.0 / uiScale);
      bodyContent = MediaQuery(
        data: mediaQuery.copyWith(
          padding: mediaQuery.padding.copyWith(
            bottom: bottomInset + floatingClearance,
          ),
        ),
        child: bodyContent,
      );
    }

    final bodyHost = NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: bodyContent,
    );

    final hasAnyBottom = widget.pinnedBottom != null || widget.bottomBar != null;
    final theme = Theme.of(context);
    final snackBarBottomMargin = isFloatingBottom
        ? floatingNavVirtualHeight + (14.0 / uiScale)
        : (widget.bottomBar != null
            ? (BottomNavDesign.height + 12.0) / uiScale
            : 12.0);
    final effectiveTheme = hasAnyBottom
        ? theme.copyWith(
            snackBarTheme: theme.snackBarTheme.copyWith(
              insetPadding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                snackBarBottomMargin,
              ),
            ),
          )
        : theme;

    return ValueListenableBuilder<NetworkServiceState>(
      valueListenable: NetworkMonitorService.instance.stateNotifier,
      builder: (context, serviceState, _) {
        final isDisconnected = serviceState != NetworkServiceState.online;
        final activeBottomBar = widget.bottomBar;
        final activePinnedBottom = isDisconnected ? null : widget.pinnedBottom;
        final activeHasAnyBottom =
            activePinnedBottom != null || activeBottomBar != null;
        final activeIsFloatingBottom =
            widget.floatingBottomBar &&
            activeBottomBar != null &&
            activePinnedBottom == null;

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: overlayStyle.copyWith(statusBarColor: Colors.transparent),
          child: Theme(
            data: effectiveTheme,
            child: Scaffold(
              backgroundColor: widget.backgroundColor,
              floatingActionButton: isDisconnected
                  ? null
                  : widget.floatingActionButton,
              bottomSheet: isDisconnected ? null : widget.bottomSheet,
              body: AnimatedBuilder(
                animation: _layoutRepaint,
                child: bodyHost,
                builder: (context, cachedBody) {
                  final t = isDisconnected ? 1.0 : _curve.value;
                  final overlap = _overlapNotifier.value;
                  final isHero =
                      !isDisconnected && widget.extendBodyBehindTopBar;
                  final heroSolidness = isHero
                      ? (overlap.top > 1.0 ? 1.0 : 0.0)
                      : 1.0;

                  final heroScrolledBg =
                      HeroTopBarOverlayScope.scrolledBackground;
                  final effectiveTopBg = isHero
                      ? heroScrolledBg.withValues(
                          alpha: heroScrolledBg.a * heroSolidness,
                        )
                      : widget.topBarBackgroundColor;

                  final statusBarColor = isHero
                      ? effectiveTopBg
                      : (widget.pinnedTopBar != null
                            ? widget.topBarBackgroundColor
                            : (Color.lerp(
                                    widget.backgroundColor,
                                    widget.topBarBackgroundColor,
                                    t,
                                  ) ??
                                  widget.backgroundColor));

                  Widget topOverlay = Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (topInset > 0)
                        ColoredBox(
                          color: statusBarColor,
                          child: SizedBox(
                            width: double.infinity,
                            height: topInset,
                          ),
                        ),
                      ClipRect(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          heightFactor: t,
                          child: IgnorePointer(
                            ignoring: t < 0.05,
                            child: topBarWithoutStatusPadding,
                          ),
                        ),
                      ),
                      if (widget.pinnedTopBar != null && t < 1.0)
                        ColoredBox(
                          color: effectiveTopBg,
                          child: SizedBox(
                            width: double.infinity,
                            height: (1.0 - t) * 6.0,
                          ),
                        ),
                      if (widget.pinnedTopBar != null)
                        TopBarScrollCollapseScope(
                          collapse: (1.0 - t).clamp(0.0, 1.0),
                          child: widget.pinnedTopBar!,
                        ),
                    ],
                  );

                  if (isHero) {
                    final scrimAlpha = 0.34 * (1.0 - heroSolidness);
                    topOverlay = HeroTopBarOverlayScope(
                      solidness: heroSolidness,
                      active: true,
                      child: DecoratedBox(
                        decoration: scrimAlpha > 0.01
                            ? BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.black.withValues(alpha: scrimAlpha),
                                    Colors.black.withValues(
                                      alpha: scrimAlpha * 0.45,
                                    ),
                                    Colors.transparent,
                                  ],
                                  stops: const [0.0, 0.62, 1.0],
                                ),
                              )
                            : const BoxDecoration(),
                        child: topOverlay,
                      ),
                    );
                  }

                  final Widget bottomOverlay;
                  if (!activeHasAnyBottom) {
                    bottomOverlay = const SizedBox.shrink();
                  } else if (activeIsFloatingBottom) {
                    bottomOverlay = BottomNavScrollCollapseScope(
                      expansion: t,
                      child: activeBottomBar,
                    );
                  } else {
                    bottomOverlay = Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ?activePinnedBottom,
                        if (activeBottomBar != null)
                          ClipRect(
                            child: Align(
                              alignment: Alignment.topCenter,
                              heightFactor: t,
                              child: IgnorePointer(
                                ignoring: t < 0.05,
                                child: activeBottomBar,
                              ),
                            ),
                          ),
                      ],
                    );
                  }

                  final dynamicOverlayStyle = isHero
                      ? (heroSolidness < 0.45
                            ? SystemUiOverlayStyle.light
                            : overlayStyle)
                      : overlayStyle;

                  final Widget activeBody = isDisconnected
                      ? ColoredBox(
                          color: widget.backgroundColor,
                          child: Padding(
                            padding: EdgeInsets.only(
                              bottom: activeIsFloatingBottom
                                  ? (bottomInset + floatingNavVirtualHeight)
                                  : 0,
                            ),
                            child: Center(
                              child: SingleChildScrollView(
                                physics: const NeverScrollableScrollPhysics(),
                                child: AppErrorView(
                                  kind:
                                      serviceState ==
                                          NetworkServiceState.serverError
                                      ? AppErrorKind.server
                                      : AppErrorKind.offline,
                                  isRetrying: _retryingService,
                                  onRetry: _handleServiceRetry,
                                ),
                              ),
                            ),
                          ),
                        )
                      : cachedBody!;

                  return AnnotatedRegion<SystemUiOverlayStyle>(
                    value: dynamicOverlayStyle.copyWith(
                      statusBarColor: Colors.transparent,
                    ),
                    child: CustomMultiChildLayout(
                      delegate: _AutoHideBarsLayoutDelegate(
                        topInset: topInset,
                        topOverlap: isDisconnected
                            ? 0.0
                            : (widget.extendBodyUnderTopCorners
                                  ? AppBarDesign.bottomRadius
                                  : overlap.top),
                        bottomOverlap: isDisconnected ? 0.0 : overlap.bottom,
                        topCornerMax: AppBarDesign.bottomRadius,
                        bottomCornerMax: BottomNavDesign.topRadius,
                        floatingBottomBar: activeIsFloatingBottom,
                        extendBodyBehindTopBar: isHero,
                      ),
                      children: [
                        LayoutId(id: _BarSlot.body, child: activeBody),
                        LayoutId(id: _BarSlot.topBar, child: topOverlay),
                        LayoutId(id: _BarSlot.bottomBar, child: bottomOverlay),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AutoHideBarsLayoutDelegate extends MultiChildLayoutDelegate {
  _AutoHideBarsLayoutDelegate({
    required this.topInset,
    required this.topOverlap,
    required this.bottomOverlap,
    required this.topCornerMax,
    required this.bottomCornerMax,
    required this.floatingBottomBar,
    this.extendBodyBehindTopBar = false,
  });

  final double topInset;
  final double topOverlap;
  final double bottomOverlap;
  final double topCornerMax;
  final double bottomCornerMax;
  final bool floatingBottomBar;
  final bool extendBodyBehindTopBar;

  @override
  void performLayout(Size size) {
    final loose = BoxConstraints(
      minWidth: size.width,
      maxWidth: size.width,
      minHeight: 0,
      maxHeight: size.height,
    );

    final topSize = layoutChild(_BarSlot.topBar, loose);
    final bottomSize = layoutChild(_BarSlot.bottomBar, loose);

    final visibleTopBarHeight = math.max(0.0, topSize.height - topInset);
    final effectiveTopOverlap = math.min(
      topOverlap,
      math.min(topCornerMax, visibleTopBarHeight),
    );
    final effectiveBottomOverlap = math.min(
      bottomOverlap,
      math.min(bottomCornerMax, bottomSize.height),
    );

    final bodyTop = extendBodyBehindTopBar
        ? 0.0
        : math.max(topInset, topSize.height - effectiveTopOverlap);
    final bodyBottom = floatingBottomBar
        ? 0.0
        : math.max(0.0, bottomSize.height - effectiveBottomOverlap);
    final bodyHeight = math.max(0.0, size.height - bodyTop - bodyBottom);

    layoutChild(
      _BarSlot.body,
      BoxConstraints.tightFor(width: size.width, height: bodyHeight),
    );

    positionChild(_BarSlot.body, Offset(0, bodyTop));
    positionChild(_BarSlot.topBar, Offset.zero);
    positionChild(_BarSlot.bottomBar, Offset(0, size.height - bottomSize.height));
  }

  @override
  bool shouldRelayout(covariant _AutoHideBarsLayoutDelegate oldDelegate) {
    return oldDelegate.topInset != topInset ||
        oldDelegate.topOverlap != topOverlap ||
        oldDelegate.bottomOverlap != bottomOverlap ||
        oldDelegate.topCornerMax != topCornerMax ||
        oldDelegate.bottomCornerMax != bottomCornerMax ||
        oldDelegate.floatingBottomBar != floatingBottomBar ||
        oldDelegate.extendBodyBehindTopBar != extendBodyBehindTopBar;
  }
}
