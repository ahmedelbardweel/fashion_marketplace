import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/auth/presentation/providers/auth_provider.dart';
import '../../features/auth/presentation/screens/splash_screen.dart';
import '../../router/routes.dart';
import '../performance/app_performance_profile.dart';
import '../theme/app_design.dart';
import '../utils/app_haptics.dart';
import 'assistant_button.dart';
import 'assistant_chat_screen.dart';
import 'assistant_quick_overlay.dart';

/// Lightweight [NavigatorObserver] that tracks open modal popups (dialogs and
/// bottom sheets) so the floating edge pill fades out cleanly instead of
/// sitting above dimmed modal scrims.
class AssistantModalRouteObserver extends NavigatorObserver {
  AssistantModalRouteObserver._();

  static final AssistantModalRouteObserver instance =
      AssistantModalRouteObserver._();

  final ValueNotifier<bool> hasActivePopup = ValueNotifier<bool>(false);
  int _popupDepth = 0;

  void _sync() {
    final active = _popupDepth > 0;
    if (hasActivePopup.value != active) {
      hasActivePopup.value = active;
    }
    if (active) {
      AssistantLauncher.dismissModePicker();
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) {
      _popupDepth++;
      _sync();
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) {
      _popupDepth = math.max(0, _popupDepth - 1);
      _sync();
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) {
      _popupDepth = math.max(0, _popupDepth - 1);
      _sync();
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    var delta = 0;
    if (oldRoute is PopupRoute) delta--;
    if (newRoute is PopupRoute) delta++;
    if (delta != 0) {
      _popupDepth = math.max(0, _popupDepth + delta);
      _sync();
    }
  }
}

/// Global host wrapping the app viewport to render the Magnetic Glass Edge Pill
/// for quick voice/deep AI access without occupying a bottom navigation slot.
///
/// Performance architecture:
/// - Scroll observation is zero-setState: only flips a single [ValueNotifier]
///   when scroll direction crosses the tuck/untuck hysteresis threshold.
/// - Drag & spring physics drive a [ValueNotifier<Offset>] + GPU
///   [Transform.translate] inside a [RepaintBoundary], never rebuilding [child].
/// - While tucked during active scrolling, [BackdropFilter] is omitted so
///   120fps feeds incur zero saveLayer GPU blur cost.
class AssistantEdgePillHost extends StatefulWidget {
  const AssistantEdgePillHost({
    super.key,
    required this.router,
    required this.child,
  });

  final GoRouter router;
  final Widget child;

  @override
  State<AssistantEdgePillHost> createState() => _AssistantEdgePillHostState();
}

class _AssistantEdgePillHostState extends State<AssistantEdgePillHost> {
  static const double _tuckThresholdPx = 28.0;
  static const double _untuckThresholdPx = 12.0;
  static const double _minExtentToTuck = 180.0;

  final ValueNotifier<bool> _tucked = ValueNotifier<bool>(false);
  double _downAccum = 0.0;
  double _upAccum = 0.0;

  @override
  void dispose() {
    _tucked.dispose();
    super.dispose();
  }

  bool _handleScroll(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }

    final metrics = notification.metrics;

    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta;
      if (delta == null || delta == 0) return false;

      if (metrics.pixels <= 4.0) {
        _downAccum = 0.0;
        _upAccum = 0.0;
        if (_tucked.value) _tucked.value = false;
        return false;
      }

      if (delta > 0 && metrics.maxScrollExtent >= _minExtentToTuck) {
        _upAccum = 0.0;
        _downAccum += delta;
        if (!_tucked.value &&
            _downAccum >= _tuckThresholdPx &&
            !AssistantLauncher.pickerOpen.value) {
          _tucked.value = true;
          _downAccum = 0.0;
        }
      } else if (delta < 0) {
        _downAccum = 0.0;
        _upAccum += -delta;
        if (_tucked.value && _upAccum >= _untuckThresholdPx) {
          _tucked.value = false;
          _upAccum = 0.0;
        }
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _handleScroll,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          _MagneticAssistantPillLayer(
            router: widget.router,
            tuckedNotifier: _tucked,
          ),
        ],
      ),
    );
  }
}

class _MagneticAssistantPillLayer extends ConsumerStatefulWidget {
  const _MagneticAssistantPillLayer({
    required this.router,
    required this.tuckedNotifier,
  });

  final GoRouter router;
  final ValueNotifier<bool> tuckedNotifier;

  @override
  ConsumerState<_MagneticAssistantPillLayer> createState() =>
      _MagneticAssistantPillLayerState();
}

class _MagneticAssistantPillLayerState
    extends ConsumerState<_MagneticAssistantPillLayer>
    with SingleTickerProviderStateMixin {
  static const String _prefSideKey = 'assistant_edge_pill_right_v1';
  static const String _prefYFractionKey = 'assistant_edge_pill_y_v1';

  static const SpringDescription _snapSpring = SpringDescription(
    mass: 1.0,
    stiffness: 380.0,
    damping: 28.0,
  );

  late final AnimationController _snapController;
  final ValueNotifier<Offset> _pos = ValueNotifier<Offset>(Offset.zero);
  final ValueNotifier<bool> _dragging = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _pressed = ValueNotifier<bool>(false);

  bool _dockOnRight = true;
  double _yFraction = 0.72;
  bool _hasLayout = false;
  Size _lastScreen = Size.zero;
  EdgeInsets _lastPadding = EdgeInsets.zero;

  Offset _snapStart = Offset.zero;
  Offset _snapEnd = Offset.zero;

  String _currentPath = AppRoutes.splash;
  late final Listenable _overlayStateListenable;

  @override
  void initState() {
    super.initState();
    _snapController = AnimationController.unbounded(vsync: this)
      ..addListener(_onSnapTick);
    _overlayStateListenable = Listenable.merge([
      AssistantQuickOverlay.isOpen,
      AssistantChatScreen.isOpen,
      AssistantLauncher.sheetOpen,
      AssistantLauncher.pickerOpen,
      AssistantLauncher.downloadController,
      AssistantModalRouteObserver.instance.hasActivePopup,
    ]);
    _currentPath = _readRoutePath();
    widget.router.routerDelegate.addListener(_onRouteChanged);
    unawaited(_restorePreferences());
  }

  @override
  void didUpdateWidget(covariant _MagneticAssistantPillLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.router != widget.router) {
      oldWidget.router.routerDelegate.removeListener(_onRouteChanged);
      widget.router.routerDelegate.addListener(_onRouteChanged);
      _currentPath = _readRoutePath();
    }
  }

  @override
  void dispose() {
    widget.router.routerDelegate.removeListener(_onRouteChanged);
    _snapController
      ..removeListener(_onSnapTick)
      ..dispose();
    _pos.dispose();
    _dragging.dispose();
    _pressed.dispose();
    super.dispose();
  }

  String _readRoutePath() {
    try {
      return widget.router.routeInformationProvider.value.uri.path;
    } catch (_) {
      return AppRoutes.splash;
    }
  }

  void _onRouteChanged() {
    final nextPath = _readRoutePath();
    if (nextPath == _currentPath) return;
    _currentPath = nextPath;
    AssistantLauncher.dismissModePicker();
    if (widget.tuckedNotifier.value) {
      widget.tuckedNotifier.value = false;
    }
    if (mounted) setState(() {});
  }

  Future<void> _restorePreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedRight = prefs.getBool(_prefSideKey);
      final savedY = prefs.getDouble(_prefYFractionKey);
      if (!mounted) return;
      var changed = false;
      if (savedRight != null && savedRight != _dockOnRight) {
        _dockOnRight = savedRight;
        changed = true;
      }
      if (savedY != null) {
        final clamped = savedY.clamp(0.0, 1.0);
        if ((clamped - _yFraction).abs() > 0.001) {
          _yFraction = clamped;
          changed = true;
        }
      }
      if (changed && _hasLayout && !_dragging.value) {
        _pos.value = _computeDockedPosition(_lastScreen, _lastPadding);
        setState(() {});
      }
    } catch (_) {
      // Ignore storage errors and keep defaults.
    }
  }

  Future<void> _savePreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefSideKey, _dockOnRight);
      await prefs.setDouble(_prefYFractionKey, _yFraction);
    } catch (_) {
      // Ignore non-fatal storage failures.
    }
  }

  bool _isRouteAllowed(String path) {
    if (path.isEmpty || path == AppRoutes.splash) return false;
    if (path.startsWith(AppRoutes.onboarding) ||
        path.startsWith(AppRoutes.login) ||
        path.startsWith(AppRoutes.register) ||
        path.startsWith(AppRoutes.verifyEmail) ||
        path == AppRoutes.shopStatus ||
        path.endsWith('/complete-profile') ||
        path.endsWith('/ar') ||
        path.endsWith('/realtime-tryon')) {
      return false;
    }
    return true;
  }

  double _minY(EdgeInsets padding) =>
      padding.top + AppBarDesign.height + 14.0;

  double _maxY(Size screen, EdgeInsets padding) {
    final minY = _minY(padding);
    final rawMax =
        screen.height -
        padding.bottom -
        BottomNavDesign.floatingHeight -
        BottomNavDesign.floatingBottomMargin -
        AssistantDesign.edgePillSize -
        18.0;
    return math.max(minY, rawMax);
  }

  double _dockedX(Size screen, bool onRight) {
    if (onRight) {
      return screen.width -
          AssistantDesign.edgePillSize -
          AssistantDesign.edgePillDockedInset;
    }
    return AssistantDesign.edgePillDockedInset;
  }

  Offset _computeDockedPosition(Size screen, EdgeInsets padding) {
    final minY = _minY(padding);
    final maxY = _maxY(screen, padding);
    final y = minY + (maxY - minY) * _yFraction.clamp(0.0, 1.0);
    return Offset(_dockedX(screen, _dockOnRight), y);
  }

  void _syncLayout(Size screen, EdgeInsets padding) {
    if (screen.isEmpty) return;
    if (!_hasLayout || screen != _lastScreen || padding != _lastPadding) {
      _hasLayout = true;
      _lastScreen = screen;
      _lastPadding = padding;
      if (!_dragging.value) {
        _snapController.stop();
        _pos.value = _computeDockedPosition(screen, padding);
      }
    }
  }

  void _onSnapTick() {
    final t = _snapController.value;
    _pos.value = Offset(
      _snapStart.dx + (_snapEnd.dx - _snapStart.dx) * t,
      _snapStart.dy + (_snapEnd.dy - _snapStart.dy) * t,
    );
  }

  void _handlePanStart(DragStartDetails details) {
    _snapController.stop();
    AssistantLauncher.dismissModePicker();
    if (widget.tuckedNotifier.value) {
      widget.tuckedNotifier.value = false;
    }
    _pressed.value = false;
    _dragging.value = true;
    AppHaptics.selection();
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    final screen = _lastScreen;
    final padding = _lastPadding;
    if (screen.isEmpty) return;
    final size = AssistantDesign.edgePillSize;
    final minY = _minY(padding);
    final maxY = _maxY(screen, padding);
    final nextX = (_pos.value.dx + details.delta.dx)
        .clamp(0.0, math.max(0.0, screen.width - size))
        .toDouble();
    final nextY = (_pos.value.dy + details.delta.dy)
        .clamp(minY, maxY)
        .toDouble();
    _pos.value = Offset(nextX, nextY);
  }

  void _handlePanEnd(DragEndDetails details) {
    _dragging.value = false;
    final screen = _lastScreen;
    final padding = _lastPadding;
    if (screen.isEmpty) return;

    final size = AssistantDesign.edgePillSize;
    final vx = details.velocity.pixelsPerSecond.dx;
    final vy = details.velocity.pixelsPerSecond.dy;

    final centerX = _pos.value.dx + size / 2;
    final nextOnRight = vx.abs() > 240.0
        ? vx > 0
        : centerX >= screen.width / 2;

    final minY = _minY(padding);
    final maxY = _maxY(screen, padding);
    final projectedY = (_pos.value.dy + vy * 0.08).clamp(minY, maxY);

    final span = maxY - minY;
    _yFraction = span > 1.0 ? ((projectedY - minY) / span).clamp(0.0, 1.0) : 0.72;
    final sideChanged = nextOnRight != _dockOnRight;
    _dockOnRight = nextOnRight;

    _snapStart = _pos.value;
    _snapEnd = Offset(_dockedX(screen, _dockOnRight), projectedY);

    final distance = (_snapEnd - _snapStart).distance;
    final normalizedVelocity = distance > 1.0
        ? (details.velocity.pixelsPerSecond.distance / distance).clamp(0.0, 6.0)
        : 0.0;

    final simulation = SpringSimulation(
      _snapSpring,
      0.0,
      1.0,
      normalizedVelocity,
    );
    _snapController.animateWith(simulation);
    AppHaptics.selection();

    if (sideChanged && mounted) {
      setState(() {});
    }
    unawaited(_savePreferences());
  }

  void _handlePanCancel() {
    if (!_dragging.value) return;
    _handlePanEnd(DragEndDetails());
  }

  BuildContext? _navigatorContext() =>
      widget.router.routerDelegate.navigatorKey.currentContext;

  void _handleTap() {
    final navContext = _navigatorContext();
    if (navContext == null || !navContext.mounted) return;
    AppHaptics.tap();
    if (widget.tuckedNotifier.value) {
      widget.tuckedNotifier.value = false;
    }
    final docked = _computeDockedPosition(_lastScreen, _lastPadding);
    final anchorCenter = Offset(
      docked.dx + AssistantDesign.edgePillSize / 2,
      _pos.value.dy + AssistantDesign.edgePillSize / 2,
    );
    unawaited(
      AssistantLauncher.triggerTap(
        navContext,
        router: widget.router,
        anchorCenter: anchorCenter,
        dockOnRight: _dockOnRight,
      ),
    );
  }

  void _handleLongPress() {
    final navContext = _navigatorContext();
    if (navContext == null || !navContext.mounted) return;
    _pressed.value = false;
    if (widget.tuckedNotifier.value) {
      widget.tuckedNotifier.value = false;
    }
    AppHaptics.success();
    unawaited(
      AssistantLauncher.triggerQuickTalk(navContext, router: widget.router),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final splashDone = ref.watch(splashCompletedProvider);
    final user = auth.user;
    final routeVisible =
        splashDone &&
        auth.isAuthenticated &&
        user != null &&
        user.isActive &&
        _isRouteAllowed(_currentPath);

    if (!routeVisible) {
      return const SizedBox.shrink();
    }

    final screen = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    _syncLayout(screen, padding);

    return ListenableBuilder(
      listenable: _overlayStateListenable,
      builder: (context, _) {
        final hiddenByOverlay =
            keyboardOpen ||
            AssistantQuickOverlay.isOpen.value ||
            AssistantChatScreen.isOpen.value ||
            AssistantLauncher.sheetOpen.value ||
            AssistantModalRouteObserver.instance.hasActivePopup.value;

        final pickerActive = AssistantLauncher.pickerOpen.value;
        final download = AssistantLauncher.downloadController;
        final isDownloading =
            download.state == AssistantDownloadState.downloading;
        final isVerifying = download.state == AssistantDownloadState.verifying;
        final showProgress = isDownloading || isVerifying;
        final progress = isVerifying
            ? 1.0
            : (isDownloading && download.total > 0)
            ? (download.received / download.total).clamp(0.0, 1.0)
            : 0.0;

        return ValueListenableBuilder<Offset>(
          valueListenable: _pos,
          builder: (context, offset, _) {
            return ValueListenableBuilder<bool>(
              valueListenable: widget.tuckedNotifier,
              builder: (context, tucked, _) {
                return ValueListenableBuilder<bool>(
                  valueListenable: _dragging,
                  builder: (context, isDragging, _) {
                    final effectiveTucked =
                        tucked && !isDragging && !pickerActive;
                    final pillSize = AssistantDesign.edgePillSize;
                    final slideFraction =
                        AssistantDesign.edgePillDockedInset / pillSize;
                    final tuckSlideOffset = effectiveTucked
                        ? Offset(
                            _dockOnRight ? slideFraction : -slideFraction,
                            0.0,
                          )
                        : Offset.zero;

                    return Positioned(
                      left: 0,
                      top: 0,
                      child: Transform.translate(
                        offset: offset,
                        child: AnimatedSlide(
                          duration: AppMotion.fast,
                          curve: AppMotion.curve,
                          offset: tuckSlideOffset,
                          child: IgnorePointer(
                            ignoring: hiddenByOverlay,
                            child: AnimatedOpacity(
                              duration: AppMotion.fast,
                              curve: AppMotion.curve,
                              opacity: hiddenByOverlay ? 0.0 : 1.0,
                              child: AnimatedScale(
                                duration: AppMotion.fast,
                                curve: AppMotion.curve,
                                scale: hiddenByOverlay
                                    ? 0.72
                                    : isDragging
                                    ? 1.08
                                    : 1.0,
                                child: RepaintBoundary(
                                  child: ValueListenableBuilder<bool>(
                                    valueListenable: _pressed,
                                    builder: (context, isPressed, _) {
                                      return AnimatedScale(
                                        duration: const Duration(
                                          milliseconds: 110,
                                        ),
                                        curve: Curves.easeOut,
                                        scale: isPressed ? 0.91 : 1.0,
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTapDown: (_) =>
                                              _pressed.value = true,
                                          onTapUp: (_) =>
                                              _pressed.value = false,
                                          onTapCancel: () =>
                                              _pressed.value = false,
                                          onTap: _handleTap,
                                          onLongPress: _handleLongPress,
                                          onPanStart: _handlePanStart,
                                          onPanUpdate: _handlePanUpdate,
                                          onPanEnd: _handlePanEnd,
                                          onPanCancel: _handlePanCancel,
                                          child: _MagneticPillVisual(
                                            size: pillSize,
                                            dockOnRight: _dockOnRight,
                                            tucked: effectiveTucked,
                                            active: pickerActive,
                                            dragging: isDragging,
                                            showProgress: showProgress,
                                            isVerifying: isVerifying,
                                            progress: progress,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

class _MagneticPillVisual extends StatelessWidget {
  const _MagneticPillVisual({
    required this.size,
    required this.dockOnRight,
    required this.tucked,
    required this.active,
    required this.dragging,
    required this.showProgress,
    required this.isVerifying,
    required this.progress,
  });

  final double size;
  final bool dockOnRight;
  final bool tucked;
  final bool active;
  final bool dragging;
  final bool showProgress;
  final bool isVerifying;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final tooltipText = AppLang.isEn
        ? 'AI Assistant — tap for modes, hold for Quick Talk'
        : 'المساعد الذكي — اضغط للخيارات، مطوّل للتحدث السريع';

    final edgeAlignment = dockOnRight
        ? Alignment.centerRight
        : Alignment.centerLeft;

    // Generous 46×46 hit area even when visually slimmed into a 20px edge tab.
    return Semantics(
      button: true,
      label: tooltipText,
      child: SizedBox.square(
        dimension: size,
        child: Align(
          alignment: edgeAlignment,
          child: AnimatedSwitcher(
            duration: AppMotion.fast,
            switchInCurve: AppMotion.curve,
            switchOutCurve: AppMotion.curve,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.86, end: 1.0).animate(animation),
                alignment: edgeAlignment,
                child: child,
              ),
            ),
            child: tucked
                ? _TuckedEdgeTab(
                    key: ValueKey('tucked_$dockOnRight'),
                    dockOnRight: dockOnRight,
                    showProgress: showProgress,
                    progress: progress,
                  )
                : _ExpandedGlassOrb(
                    key: const ValueKey('expanded'),
                    size: size,
                    active: active,
                    dragging: dragging,
                    showProgress: showProgress,
                    isVerifying: isVerifying,
                    progress: progress,
                  ),
          ),
        ),
      ),
    );
  }
}

/// Ultra-lightweight edge tab shown while scrolling down.
/// Deliberately omits [BackdropFilter] to avoid GPU saveLayer overhead during
/// 120fps feed scrolling while maintaining theme glass aesthetics.
class _TuckedEdgeTab extends StatelessWidget {
  const _TuckedEdgeTab({
    super.key,
    required this.dockOnRight,
    required this.showProgress,
    required this.progress,
  });

  final bool dockOnRight;
  final bool showProgress;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.horizontal(
      left: dockOnRight
          ? const Radius.circular(AssistantDesign.edgePillTuckedRadius)
          : Radius.zero,
      right: dockOnRight
          ? Radius.zero
          : const Radius.circular(AssistantDesign.edgePillTuckedRadius),
    );
    final fill = AppColors.surface.withValues(
      alpha: AppColors.isDark ? 0.88 : 0.92,
    );

    return AnimatedContainer(
      duration: AppMotion.normal,
      curve: AppMotion.curve,
      width: AssistantDesign.edgePillTuckedVisible,
      height: AssistantDesign.edgePillTuckedHeight,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: radius,
        border: Border(
          top: BorderSide(color: AppColors.border, width: 1.0),
          bottom: BorderSide(color: AppColors.border, width: 1.0),
          left: dockOnRight
              ? BorderSide(color: AppColors.border, width: 1.0)
              : BorderSide.none,
          right: dockOnRight
              ? BorderSide.none
              : BorderSide(color: AppColors.border, width: 1.0),
        ),
        boxShadow: AppShadows.soft,
      ),
      alignment: Alignment.center,
      child: Container(
        width: 3.5,
        height: 18,
        decoration: BoxDecoration(
          color: showProgress
              ? AppColors.borderStrong
              : AppColors.iconMuted.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(AppRadii.pill),
        ),
        alignment: Alignment.bottomCenter,
        child: showProgress
            ? FractionallySizedBox(
                heightFactor: progress.clamp(0.15, 1.0),
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                ),
              )
            : null,
      ),
    );
  }
}

/// Frosted glass magnetic orb matching Inshow's [AppBarCircleButton] and
/// [AssistantQuickOverlay] visual language across every palette & dark mode.
class _ExpandedGlassOrb extends StatelessWidget {
  const _ExpandedGlassOrb({
    super.key,
    required this.size,
    required this.active,
    required this.dragging,
    required this.showProgress,
    required this.isVerifying,
    required this.progress,
  });

  final double size;
  final bool active;
  final bool dragging;
  final bool showProgress;
  final bool isVerifying;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final fill = active
        ? AppColors.surfaceAlt.withValues(
            alpha: AppColors.isDark ? 0.92 : 0.95,
          )
        : AppColors.surface.withValues(
            alpha: AppColors.isDark ? 0.82 : 0.88,
          );
    final borderColor = (active || dragging)
        ? AppColors.borderStrong
        : AppColors.border;

    Widget orbContent = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fill,
        border: showProgress
            ? null
            : Border.all(
                color: borderColor,
                width: 1.0,
              ),
      ),
      alignment: Alignment.center,
      child: showProgress
          ? Icon(
              isVerifying ? AppIcons.check : AppIcons.download,
              size: 18,
              color: AppBarDesign.iconColor,
            )
          : Icon(
              active ? AppIcons.voiceAiActive : AppIcons.voiceAi,
              size: AssistantDesign.edgePillIconSize,
              color: active ? AppColors.text : AppBarDesign.iconColor,
            ),
    );

    if (showProgress) {
      orbContent = CustomPaint(
        foregroundPainter: AssistantProgressRingPainter(
          progress: progress,
          trackColor: AppColors.borderStrong,
          progressColor: AppColors.primary,
          strokeWidth: AssistantDesign.edgePillProgressStroke,
        ),
        child: orbContent,
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: dragging ? AppShadows.floating : AppShadows.soft,
      ),
      child: ClipOval(
        child: AppPerformanceProfile.instance.allowBlur
            ? BackdropFilter(
                filter: ImageFilter.blur(
                  sigmaX: AssistantDesign.edgePillBlurSigma,
                  sigmaY: AssistantDesign.edgePillBlurSigma,
                ),
                child: orbContent,
              )
            : orbContent,
      ),
    );
  }
}
