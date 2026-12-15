import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../ai/assistant_button.dart';
import '../ai/assistant_quick_overlay.dart';
import '../performance/app_performance_profile.dart';
import '../theme/app_design.dart';
import '../utils/app_haptics.dart';
import 'app_ui_scale.dart';
import 'auto_hide_bars_scaffold.dart';

/// Descriptor for a single tab inside [LiquidGlassBottomNav].
class LiquidGlassNavItem {
  const LiquidGlassNavItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.onTap,
    this.badgeCount = 0,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
  final VoidCallback onTap;
  final int badgeCount;
}

/// Authentic iOS 26 Liquid Glass floating bottom navigation bar with a detached
/// trailing Liquid Glass AI Assistant circle — matching Apple's iOS 26
/// `TabView` + detached action circle layout on both iOS and Android.
class LiquidGlassBottomNav extends StatefulWidget {
  const LiquidGlassBottomNav({
    super.key,
    required this.items,
    required this.currentIndex,
    this.showAssistantButton = true,
  }) : assert(items.length >= 2);

  final List<LiquidGlassNavItem> items;
  final int currentIndex;
  final bool showAssistantButton;

  @override
  State<LiquidGlassBottomNav> createState() => _LiquidGlassBottomNavState();
}

class _LiquidGlassBottomNavState extends State<LiquidGlassBottomNav>
    with TickerProviderStateMixin {
  static const SpringDescription _slideSpring = SpringDescription(
    mass: 1.0,
    stiffness: 360.0,
    damping: 27.0,
  );

  static const SpringDescription _liftSpring = SpringDescription(
    mass: 1.0,
    stiffness: 340.0,
    damping: 26.0,
  );

  late final AnimationController _slideController;
  late final AnimationController _liftController;
  late final ValueNotifier<double> _pos;
  final ValueNotifier<double> _velocity = ValueNotifier<double>(0.0);
  final ValueNotifier<double> _lift = ValueNotifier<double>(0.0);
  late final ValueNotifier<int> _visualIndex;

  bool _dragging = false;
  bool _pointerDown = false;
  double _lastTickPos = 0.0;
  double _trackWidth = 0.0;

  int get _clampedIndex =>
      widget.currentIndex.clamp(0, widget.items.length - 1);

  @override
  void initState() {
    super.initState();
    final initial = _clampedIndex;
    _lastTickPos = initial.toDouble();
    _pos = ValueNotifier<double>(initial.toDouble());
    _visualIndex = ValueNotifier<int>(initial);

    _slideController = AnimationController.unbounded(
      vsync: this,
      value: initial.toDouble(),
    )..addListener(_onSlideTick);

    _liftController = AnimationController.unbounded(
      vsync: this,
      value: 0.0,
    )..addListener(_onLiftTick);
  }

  @override
  void didUpdateWidget(covariant LiquidGlassBottomNav oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = _clampedIndex;
    if (!_dragging) {
      if (_visualIndex.value != target) {
        _visualIndex.value = target;
      }
      if ((target.toDouble() - _pos.value).abs() > 0.002) {
        _animateSlideTo(target.toDouble());
      }
    }
  }

  @override
  void dispose() {
    _slideController
      ..removeListener(_onSlideTick)
      ..dispose();
    _liftController
      ..removeListener(_onLiftTick)
      ..dispose();
    _pos.dispose();
    _velocity.dispose();
    _lift.dispose();
    _visualIndex.dispose();
    super.dispose();
  }

  void _onSlideTick() {
    final next = _slideController.value;
    final delta = next - _lastTickPos;
    _lastTickPos = next;
    _pos.value = next;
    _velocity.value = (delta * 26.0).clamp(-3.5, 3.5);
  }

  void _onLiftTick() {
    _lift.value = _liftController.value.clamp(0.0, 1.0);
  }

  void _animateSlideTo(double target, {double velocity = 0.0}) {
    final clamped = target.clamp(0.0, (widget.items.length - 1).toDouble());
    final current = _pos.value;
    if ((clamped - current).abs() < 0.001) {
      _pos.value = clamped;
      _velocity.value = 0.0;
      return;
    }
    _lastTickPos = current;
    final sim = SpringSimulation(
      _slideSpring,
      current,
      clamped,
      velocity.clamp(-8.0, 8.0),
    );
    _slideController.animateWith(sim).whenCompleteOrCancel(() {
      if (mounted && !_dragging) {
        _velocity.value = 0.0;
      }
    });
  }

  void _animateLiftTo(double target) {
    final sim = SpringSimulation(_liftSpring, _lift.value, target, 0.0);
    _liftController.animateWith(sim);
  }

  double _localXToIndex(double localDx, bool isRtl) {
    final count = widget.items.length;
    if (_trackWidth <= 0 || count <= 1) return 0.0;
    final slotWidth = _trackWidth / count;
    final rawFromLeft = ((localDx / slotWidth) - 0.5).clamp(
      0.0,
      (count - 1).toDouble(),
    );
    return isRtl ? (count - 1).toDouble() - rawFromLeft : rawFromLeft;
  }

  double _posToPhysicalAlignmentX(double pos, bool isRtl) {
    final count = widget.items.length;
    if (count <= 1) return 0.0;
    final visualSlot = isRtl ? (count - 1).toDouble() - pos : pos;
    return -1.0 + (2.0 * visualSlot / (count - 1));
  }

  void _handlePointerDown(PointerDownEvent event, bool isRtl) {
    _pointerDown = true;
    _animateLiftTo(1.0);
  }

  void _handlePointerUpOrCancel() {
    if (!_pointerDown) return;
    _pointerDown = false;
    if (!_dragging) {
      _animateLiftTo(0.0);
    }
  }

  void _handleDragStart(DragStartDetails details, bool isRtl) {
    _slideController.stop();
    _dragging = true;
    _animateLiftTo(1.0);
    _updateDrag(details.localPosition.dx, isRtl);
    AppHaptics.selection();
  }

  void _handleDragUpdate(DragUpdateDetails details, bool isRtl) {
    if (!_dragging) return;
    _updateDrag(details.localPosition.dx, isRtl);
  }

  void _updateDrag(double localDx, bool isRtl) {
    final frac = _localXToIndex(localDx, isRtl);
    final delta = frac - _pos.value;
    _pos.value = frac;
    _velocity.value = ((isRtl ? -delta : delta) * 28.0).clamp(-3.5, 3.5);

    final nearest = frac.round().clamp(0, widget.items.length - 1);
    if (nearest != _visualIndex.value) {
      _visualIndex.value = nearest;
      AppHaptics.selection();
    }
  }

  void _handleDragEnd(DragEndDetails details, bool isRtl) {
    if (!_dragging) return;
    _dragging = false;
    _pointerDown = false;
    final targetIndex = _visualIndex.value.clamp(0, widget.items.length - 1);
    final vx = details.velocity.pixelsPerSecond.dx;
    final slotWidth = _trackWidth > 0 ? _trackWidth / widget.items.length : 60.0;
    final slotVelocity = (isRtl ? -vx : vx) / math.max(1.0, slotWidth);

    _animateSlideTo(targetIndex.toDouble(), velocity: slotVelocity);
    _animateLiftTo(0.0);
    AppHaptics.tap();
    widget.items[targetIndex].onTap();
  }

  void _handleDragCancel() {
    if (!_dragging) return;
    _dragging = false;
    _pointerDown = false;
    final fallback = _clampedIndex;
    _visualIndex.value = fallback;
    _animateSlideTo(fallback.toDouble());
    _animateLiftTo(0.0);
  }

  void _handleTabTap(int index) {
    _pointerDown = false;
    _visualIndex.value = index;
    _animateSlideTo(index.toDouble());
    _animateLiftTo(0.0);
    AppHaptics.tap();
    widget.items[index].onTap();
  }

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final isDark = AppColors.isDark;
    final expand = BottomNavScrollCollapseScope.of(context).clamp(0.0, 1.0);
    final labelFactor = ((expand - 0.15) / 0.85).clamp(0.0, 1.0);
    final denseTabs = widget.items.length >= 6;
    final expandedHorizontalMargin = denseTabs ? 10.0 : 14.0;
    final labelSize = denseTabs ? 10.0 : 11.0;

    // Smoothly morph between full height (62) + regular icons and compact
    // icon-only bar (42) docked low & squeezed toward the center while scrolling.
    const compactHeight = 42.0;
    const compactGap = 6.0;
    final barHeight = ui.lerpDouble(
      compactHeight,
      BottomNavDesign.floatingHeight,
      expand,
    )!;
    final barRadius = barHeight / 2.0;
    final expandedIconSize = denseTabs ? 20.5 : 22.0;
    final compactIconSize = denseTabs ? 17.5 : 18.5;
    final iconSize = ui.lerpDouble(compactIconSize, expandedIconSize, expand)!;
    final topPad = ui.lerpDouble(2.0, 6.0, expand)!;
    final bottomMargin = ui.lerpDouble(
      4.0,
      BottomNavDesign.floatingBottomMargin,
      expand,
    )!;
    final gap = ui.lerpDouble(compactGap, 8.0, expand)!;

    final surfaceColor = BottomNavDesign.floatingSurface;
    final borderColor = BottomNavDesign.floatingBorder;

    // Pure transparent optical refraction lens (glassColor alpha = 0 so
    // GlassEffect never paints a milky-white edge ring in Dark Mode).
    const lensSettings = LiquidGlassSettings(
      thickness: 14,
      blur: 0,
      refractiveIndex: 1.15,
      chromaticAberration: 0.0,
      lightIntensity: 0.0,
      ambientStrength: 0.0001,
      ambientRim: 0.0001,
      fresnelStrength: 0.0,
      rimLight: 0.0001,
      rimShade: 0.0001,
      rimShadeEnds: 0.0001,
      lensModel: GlassLensModel.paraxial,
      glassColor: Colors.transparent,
    );

    final pillFillColor = isDark
        ? const Color(0x26FFFFFF)
        : const Color(0x14000000);

    final indicatorListenable = Listenable.merge([_pos, _velocity, _lift]);

    return AppUiUnscaledBox(
      child: Builder(
        builder: (unscaledCtx) {
          final safeBottom = MediaQuery.paddingOf(unscaledCtx).bottom;
          final screenWidth = MediaQuery.sizeOf(unscaledCtx).width;

          // Pull the compact bar inward toward the center so icon gaps stay
          // tight and balanced instead of stretching edge-to-edge.
          final compactSlotWidth = denseTabs ? 40.0 : 44.0;
          final targetCompactRowWidth =
              (widget.items.length * compactSlotWidth) +
              8.0 +
              (widget.showAssistantButton ? (compactHeight + compactGap) : 0.0);
          final compactHorizontalMargin = math.max(
            expandedHorizontalMargin,
            (screenWidth - targetCompactRowWidth) / 2.0,
          );
          final horizontalMargin = ui.lerpDouble(
            compactHorizontalMargin,
            expandedHorizontalMargin,
            expand,
          )!;

          return Padding(
            padding: EdgeInsets.fromLTRB(
              horizontalMargin,
              topPad,
              horizontalMargin,
              safeBottom + bottomMargin,
            ),
            child: SizedBox(
              height: barHeight,
              child: LayoutBuilder(
                builder: (context, outerConstraints) {
                  final expandedCircle =
                      (screenWidth - expandedHorizontalMargin * 2) < 360
                      ? 54.0
                      : BottomNavDesign.floatingHeight;
                  final circleSize = ui.lerpDouble(
                    compactHeight,
                    expandedCircle,
                    expand,
                  )!;

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // ── Main Floating Solid Gray Tab Pill ──────────────────
                      Expanded(
                        child: SizedBox(
                          height: barHeight,
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final trackWidth = constraints.maxWidth - 8.0;
                              final slotWidth =
                                  trackWidth / widget.items.length;
                              final trackHeight = constraints.maxHeight - 8.0;
                              _trackWidth = trackWidth;

                              return Listener(
                                onPointerDown: (e) =>
                                    _handlePointerDown(e, isRtl),
                                onPointerUp: (_) => _handlePointerUpOrCancel(),
                                onPointerCancel: (_) =>
                                    _handlePointerUpOrCancel(),
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onHorizontalDragStart: (d) =>
                                      _handleDragStart(d, isRtl),
                                  onHorizontalDragUpdate: (d) =>
                                      _handleDragUpdate(d, isRtl),
                                  onHorizontalDragEnd: (d) =>
                                      _handleDragEnd(d, isRtl),
                                  onHorizontalDragCancel: _handleDragCancel,
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      // 1) Solid gray floating capsule
                                      Positioned.fill(
                                        child: RepaintBoundary(
                                          child: DecoratedBox(
                                            decoration: BoxDecoration(
                                              color: surfaceColor,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    barRadius,
                                                  ),
                                              border: Border.all(
                                                color: borderColor,
                                                width: 1.0,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),

                                    // 2) Uniform borderless sliding pill
                                    Positioned.fill(
                                      child: IgnorePointer(
                                        child: Padding(
                                          padding: const EdgeInsets.all(4.0),
                                          child: ListenableBuilder(
                                            listenable: indicatorListenable,
                                            builder: (context, _) {
                                              final liftVal = _lift.value;
                                              final pos = _pos.value.clamp(
                                                0.0,
                                                (widget.items.length - 1)
                                                    .toDouble(),
                                              );
                                              final visualSlot = isRtl
                                                  ? (widget.items.length - 1)
                                                            .toDouble() -
                                                        pos
                                                  : pos;
                                              final expandX = 9.0 * liftVal;
                                              final expandY = 6.0 * liftVal;
                                              final stretchX =
                                                  (_velocity.value.abs() * 3.0)
                                                      .clamp(0.0, 10.0);
                                              final pillW =
                                                  slotWidth +
                                                  (expandX * 2) +
                                                  stretchX;
                                              final pillH =
                                                  trackHeight + (expandY * 2);
                                              final left =
                                                  (visualSlot * slotWidth) -
                                                  expandX -
                                                  (stretchX / 2.0);

                                              return Stack(
                                                clipBehavior: Clip.none,
                                                children: [
                                                  Positioned(
                                                    left: left,
                                                    top: -expandY,
                                                    width: pillW,
                                                    height: pillH,
                                                    child: DecoratedBox(
                                                      decoration: BoxDecoration(
                                                        color: pillFillColor,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              GlassDefaults
                                                                  .capsuleRadius,
                                                            ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                    ),

                                    // 3) Tab icons & labels
                                    Positioned.fill(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                        ),
                                        child: ValueListenableBuilder<int>(
                                          valueListenable: _visualIndex,
                                          builder: (context, activeIdx, _) {
                                            return ValueListenableBuilder<
                                              double
                                            >(
                                              valueListenable: _lift,
                                              builder: (context, liftVal, _) {
                                                return Row(
                                                  children: [
                                                    for (
                                                      var i = 0;
                                                      i < widget.items.length;
                                                      i++
                                                    )
                                                      _LiquidGlassTabSlot(
                                                        item: widget.items[i],
                                                        selected:
                                                            i == activeIdx,
                                                        liftAmount:
                                                            i == activeIdx
                                                            ? liftVal
                                                            : 0.0,
                                                        iconSize: iconSize,
                                                        labelSize: labelSize,
                                                        labelFactor:
                                                            labelFactor,
                                                        onTap: () =>
                                                            _handleTabTap(i),
                                                      ),
                                                  ],
                                                );
                                              },
                                            );
                                          },
                                        ),
                                      ),
                                    ),

                                    // 4) Clear optical refraction lens on hold
                                    //    (skipped automatically on low-end GPUs)
                                    if (AppPerformanceProfile.instance.allowBlur)
                                      Positioned.fill(
                                        child: RepaintBoundary(
                                          child: IgnorePointer(
                                            child: ListenableBuilder(
                                              listenable: indicatorListenable,
                                              builder: (context, _) {
                                                final liftVal = _lift.value;
                                                if (liftVal <= 0.02) {
                                                  return const SizedBox.shrink();
                                                }
                                                final alignX =
                                                    _posToPhysicalAlignmentX(
                                                      _pos.value,
                                                      isRtl,
                                                    );
                                                final expansion =
                                                    EdgeInsets.symmetric(
                                                      horizontal: 9.0 * liftVal,
                                                      vertical: 6.0 * liftVal,
                                                    );

                                                return Stack(
                                                  clipBehavior: Clip.none,
                                                  children: [
                                                    AnimatedGlassIndicator(
                                                      velocity: _velocity.value,
                                                      itemCount:
                                                          widget.items.length,
                                                      alignment: Alignment(
                                                        alignX,
                                                        0.0,
                                                      ),
                                                      thickness: liftVal,
                                                      quality:
                                                          GlassQuality.premium,
                                                      indicatorColor:
                                                          Colors.transparent,
                                                      isBackgroundIndicator:
                                                          false,
                                                      paintBackground: false,
                                                      paintGlass: true,
                                                      paintInnerShadow: false,
                                                      padding:
                                                          const EdgeInsets.all(
                                                            4.0,
                                                          ),
                                                      expansion: expansion,
                                                      pinchStrength:
                                                          0.35 * liftVal,
                                                      settings: lensSettings,
                                                      borderRadius: GlassDefaults
                                                          .capsuleRadius,
                                                    ),
                                                  ],
                                                );
                                              },
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),

                    // ── Detached Solid Gray AI Assistant Circle ────────────
                    if (widget.showAssistantButton) ...[
                      SizedBox(width: gap),
                      _DetachedGlassAssistantButton(
                        size: circleSize,
                        expand: expand,
                        labelFactor: labelFactor,
                        isDark: isDark,
                        isRtl: isRtl,
                        horizontalMargin: horizontalMargin,
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        );
        },
      ),
    );
  }
}

/// Detached circular Liquid Glass AI Assistant button sitting beside the
/// bottom navigation pill — identical to iOS 26's detached action circle.
/// Shares the parent [AdaptiveLiquidGlassLayer] for zero extra backdrop cost.
class _DetachedGlassAssistantButton extends StatefulWidget {
  const _DetachedGlassAssistantButton({
    required this.size,
    required this.expand,
    required this.labelFactor,
    required this.isDark,
    required this.isRtl,
    required this.horizontalMargin,
  });

  final double size;
  final double expand;
  final double labelFactor;
  final bool isDark;
  final bool isRtl;
  final double horizontalMargin;

  @override
  State<_DetachedGlassAssistantButton> createState() =>
      _DetachedGlassAssistantButtonState();
}

class _DetachedGlassAssistantButtonState
    extends State<_DetachedGlassAssistantButton> {
  final ValueNotifier<bool> _pressed = ValueNotifier<bool>(false);
  late final Listenable _stateListenable;

  @override
  void initState() {
    super.initState();
    _stateListenable = Listenable.merge([
      AssistantLauncher.sheetOpen,
      AssistantLauncher.pickerOpen,
      AssistantQuickOverlay.isOpen,
      AssistantLauncher.downloadController,
    ]);
  }

  @override
  void dispose() {
    _pressed.dispose();
    super.dispose();
  }

  void _handleTap() {
    AppHaptics.tap();
    final router = GoRouter.maybeOf(context);
    unawaited(
      AssistantLauncher.triggerTap(
        context,
        router: router,
        dockOnRight: !widget.isRtl,
      ),
    );
  }

  void _handleLongPress() {
    _pressed.value = false;
    AppHaptics.success();
    final router = GoRouter.maybeOf(context);
    unawaited(AssistantLauncher.triggerQuickTalk(context, router: router));
  }

  @override
  Widget build(BuildContext context) {
    final tooltipText = AppLang.isEn
        ? 'AI Assistant — tap for modes, hold for Quick Talk'
        : 'المساعد الذكي — اضغط للخيارات، مطوّل للتحدث السريع';

    return Tooltip(
      message: tooltipText,
      child: ValueListenableBuilder<bool>(
        valueListenable: _pressed,
        builder: (context, isPressed, child) {
          return AnimatedScale(
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            scale: isPressed ? 0.91 : 1.0,
            child: child,
          );
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _pressed.value = true,
          onTapUp: (_) => _pressed.value = false,
          onTapCancel: () => _pressed.value = false,
          onTap: _handleTap,
          onLongPress: _handleLongPress,
          child: ListenableBuilder(
            listenable: _stateListenable,
            builder: (context, _) {
              final active =
                  AssistantLauncher.sheetOpen.value ||
                  AssistantLauncher.pickerOpen.value ||
                  AssistantQuickOverlay.isOpen.value;

              final download = AssistantLauncher.downloadController;
              final isDownloading =
                  download.state == AssistantDownloadState.downloading;
              final isVerifying =
                  download.state == AssistantDownloadState.verifying;
              final showProgress = isDownloading || isVerifying;
              final progress = isVerifying
                  ? 1.0
                  : (isDownloading && download.total > 0)
                  ? (download.received / download.total).clamp(0.0, 1.0)
                  : 0.0;

              final activeFill = widget.isDark
                  ? const Color(0x26FFFFFF)
                  : const Color(0x14000000);

              final assistantLabel = isVerifying
                  ? (AppLang.isEn ? 'Verify' : 'تحقق')
                  : isDownloading
                  ? '${(progress * 100).floor()}%'
                  : (AppLang.isEn ? 'AI' : 'المساعد');

              Widget circle = Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: BottomNavDesign.floatingSurface,
                  border: Border.all(
                    color: BottomNavDesign.floatingBorder,
                    width: 1.0,
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: active ? activeFill : Colors.transparent,
                  ),
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: ui.lerpDouble(4, 8, widget.expand)!,
                        vertical: ui.lerpDouble(2, 4, widget.expand)!,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (showProgress)
                            Icon(
                              isVerifying
                                  ? AppIcons.check
                                  : AppIcons.download,
                              size: ui.lerpDouble(18, 22, widget.expand)!,
                              color: AppColors.text,
                            )
                          else
                            Icon(
                              active
                                  ? AppIcons.voiceAiActive
                                  : AppIcons.voiceAi,
                              size: ui.lerpDouble(20, 26, widget.expand)!,
                              color: active
                                  ? AppColors.text
                                  : AppColors.iconMuted,
                            ),
                          if (widget.labelFactor > 0.02)
                            ClipRect(
                              child: Align(
                                alignment: Alignment.topCenter,
                                heightFactor: widget.labelFactor,
                                child: Opacity(
                                  opacity: widget.labelFactor,
                                  child: Padding(
                                    padding: const EdgeInsets.only(top: 1.5),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        assistantLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: active
                                              ? BottomNavDesign.selectedWeight
                                              : BottomNavDesign
                                                    .unselectedWeight,
                                          color: active
                                              ? AppColors.text
                                              : AppColors.textMuted,
                                          height: 1.05,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              );

              if (showProgress) {
                circle = CustomPaint(
                  foregroundPainter: AssistantProgressRingPainter(
                    progress: progress,
                    trackColor: AppColors.borderStrong,
                    progressColor: AppColors.text,
                    strokeWidth: 2.0,
                  ),
                  child: circle,
                );
              }

              return RepaintBoundary(child: circle);
            },
          ),
        ),
      ),
    );
  }
}

class _LiquidGlassTabSlot extends StatelessWidget {
  const _LiquidGlassTabSlot({
    required this.item,
    required this.selected,
    required this.liftAmount,
    required this.iconSize,
    required this.labelSize,
    required this.labelFactor,
    required this.onTap,
  });

  final LiquidGlassNavItem item;
  final bool selected;
  final double liftAmount;
  final double iconSize;
  final double labelSize;
  final double labelFactor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final activeColor = AppColors.text;
    final inactiveColor = AppColors.iconMuted;
    final labelColor = selected ? AppColors.text : AppColors.textMuted;
    final scale = selected ? (1.0 + 0.08 * liftAmount) : 0.98;

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: Transform.scale(
            scale: scale,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: ui.lerpDouble(4.0, 7.0, labelFactor)!,
                vertical: ui.lerpDouble(2.0, 5.0, labelFactor)!,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Icon(
                        selected ? item.activeIcon : item.icon,
                        size: iconSize,
                        color: selected ? activeColor : inactiveColor,
                      ),
                      if (item.badgeCount > 0)
                        PositionedDirectional(
                          end: -8,
                          top: -5,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4.5,
                              vertical: 1.2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.error,
                              borderRadius: BorderRadius.circular(
                                AppRadii.pill,
                              ),
                            ),
                            constraints: const BoxConstraints(minWidth: 15),
                            child: Text(
                              item.badgeCount > 99
                                  ? '99+'
                                  : '${item.badgeCount}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: AppPalette.white,
                                fontSize: 9,
                                fontWeight: AppFont.bold,
                                height: 1.1,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (labelFactor > 0.02)
                    ClipRect(
                      child: Align(
                        alignment: Alignment.topCenter,
                        heightFactor: labelFactor,
                        child: Opacity(
                          opacity: labelFactor,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                AppLang.tr(item.label),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: labelSize,
                                  color: labelColor,
                                  fontWeight: selected
                                      ? BottomNavDesign.selectedWeight
                                      : BottomNavDesign.unselectedWeight,
                                  height: 1.1,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
