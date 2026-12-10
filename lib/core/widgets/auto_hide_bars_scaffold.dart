import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../theme/app_design.dart';

/// A scaffold shell that smoothly collapses its [topBar] and [bottomBar] when
/// the user scrolls down (expanding the center [body] to fill the screen) and
/// reveals both immediately as soon as the user scrolls back up.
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
  final Object? resetKey;

  @override
  State<AutoHideBarsScaffold> createState() => _AutoHideBarsScaffoldState();
}

class _AutoHideBarsScaffoldState extends State<AutoHideBarsScaffold>
    with SingleTickerProviderStateMixin {
  static const double _hideThresholdPx = 22.0;
  static const double _showThresholdPx = 4.0;
  static const double _minScrollableExtent = 80.0;

  late final AnimationController _controller;
  late final CurvedAnimation _curve;

  bool _barsVisible = true;
  double _downAccum = 0.0;
  double _upAccum = 0.0;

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
  }

  @override
  void didUpdateWidget(covariant AutoHideBarsScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enableAutoHide || widget.resetKey != oldWidget.resetKey) {
      _showBars();
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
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

  bool _handleScrollNotification(ScrollNotification notification) {
    if (!widget.enableAutoHide) return false;
    if (notification.metrics.axis != Axis.vertical) return false;

    // Keep bars visible whenever the on-screen keyboard is open (e.g. searching).
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      _showBars();
      return false;
    }

    final metrics = notification.metrics;

    // Always reveal when back at the top or if content isn't tall enough to scroll.
    if (metrics.pixels <= 0 || metrics.maxScrollExtent < _minScrollableExtent) {
      _showBars();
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
        // Scrolling down -> hide bars after a small intentional distance.
        _upAccum = 0.0;
        _downAccum += delta;
        if (_barsVisible &&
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
    final topInset = MediaQuery.paddingOf(context).top;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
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

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle.copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: widget.backgroundColor,
        floatingActionButton: widget.floatingActionButton,
        bottomSheet: widget.bottomSheet,
        body: Column(
          children: [
            AnimatedBuilder(
              animation: _curve,
              child: topBarWithoutStatusPadding,
              builder: (context, child) {
                final t = _curve.value;
                final statusBarColor = widget.pinnedTopBar != null
                    ? widget.topBarBackgroundColor
                    : (Color.lerp(
                            widget.backgroundColor,
                            widget.topBarBackgroundColor,
                            t,
                          ) ??
                          widget.backgroundColor);
                return Column(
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
                          child: child,
                        ),
                      ),
                    ),
                    if (widget.pinnedTopBar != null && t < 1.0)
                      ColoredBox(
                        color: widget.topBarBackgroundColor,
                        child: SizedBox(
                          width: double.infinity,
                          height: (1.0 - t) * 6.0,
                        ),
                      ),
                  ],
                );
              },
            ),
            if (widget.pinnedTopBar != null) widget.pinnedTopBar!,
            Expanded(
              child: NotificationListener<ScrollNotification>(
                onNotification: _handleScrollNotification,
                child: widget.body,
              ),
            ),
            if (widget.pinnedBottom != null) widget.pinnedBottom!,
            if (widget.bottomBar != null)
              AnimatedBuilder(
                animation: _curve,
                child: widget.bottomBar,
                builder: (context, child) {
                  final t = _curve.value;
                  return ClipRect(
                    child: Align(
                      alignment: Alignment.topCenter,
                      heightFactor: t,
                      child: IgnorePointer(
                        ignoring: t < 0.05,
                        child: child,
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
