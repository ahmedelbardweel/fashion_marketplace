import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../performance/app_performance_profile.dart';
import '../theme/app_design.dart';
import '../utils/app_haptics.dart';
import 'assistant_chat_screen.dart';
import 'assistant_quick_overlay.dart';

String _label(String ar, String en) => AppLang.isEn ? en : ar;

final ValueNotifier<bool> _pickerOpen = ValueNotifier<bool>(false);
OverlayEntry? _pickerEntry;
Future<void> Function()? _pickerReverse;
bool _pickerClosing = false;

/// Shared launcher facade used by the bottom-nav assistant button and the
/// magnetic edge pill to open Quick Talk or Deep Chat instantly (Cloud AI).
abstract final class AssistantLauncher {
  static ValueListenable<bool> get pickerOpen => _pickerOpen;

  static void dismissModePicker() => _dismissModePicker();

  static Future<void> triggerTap(
    BuildContext context, {
    GoRouter? router,
    Offset? anchorCenter,
    bool? dockOnRight,
    Rect? anchorRect,
  }) async {
    if (AssistantQuickOverlay.isOpen.value) {
      AssistantQuickOverlay.dismiss();
      return;
    }
    if (_pickerOpen.value) {
      _dismissModePicker();
      return;
    }
    _showModePicker(
      context,
      router: router,
      anchorCenter: anchorCenter,
      dockOnRight: dockOnRight,
      anchorRect: anchorRect,
    );
  }

  static Future<void> triggerQuickTalk(
    BuildContext context, {
    GoRouter? router,
  }) async {
    _dismissModePicker();
    if (AssistantQuickOverlay.isOpen.value) return;
    AssistantQuickOverlay.show(
      context,
      router: router,
      onExpandToDeepChat: (overlayContext, effectiveRouter) {
        unawaited(
          AssistantChatScreen.open(
            overlayContext,
            router: effectiveRouter ?? router,
          ),
        );
      },
    );
  }
}

void _dismissModePicker({bool immediate = false}) {
  final entry = _pickerEntry;
  if (entry == null) {
    if (_pickerOpen.value) _pickerOpen.value = false;
    return;
  }
  if (_pickerOpen.value) _pickerOpen.value = false;

  if (immediate || _pickerReverse == null) {
    _pickerEntry = null;
    _pickerReverse = null;
    _pickerClosing = false;
    entry.remove();
    return;
  }

  if (_pickerClosing) return;
  _pickerClosing = true;
  final reverse = _pickerReverse!;
  unawaited(
    reverse().whenComplete(() {
      if (_pickerEntry == entry) {
        _pickerEntry = null;
        _pickerReverse = null;
        _pickerClosing = false;
        entry.remove();
      }
    }),
  );
}

void _showModePicker(
  BuildContext context, {
  GoRouter? router,
  Offset? anchorCenter,
  bool? dockOnRight,
  Rect? anchorRect,
}) {
  if (_pickerEntry != null) {
    if (_pickerClosing) {
      _dismissModePicker(immediate: true);
    } else {
      _dismissModePicker();
      return;
    }
  }
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;

  _pickerOpen.value = true;
  _pickerClosing = false;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _AssistantModePickerOverlay(
      anchorCenter: anchorCenter,
      dockOnRight: dockOnRight,
      anchorRect: anchorRect,
      onBindReverse: (reverseFn) {
        if (_pickerEntry == entry) {
          _pickerReverse = reverseFn;
        }
      },
      onDismiss: _dismissModePicker,
      onQuickTalk: () {
        _dismissModePicker(immediate: true);
        if (!context.mounted) return;
        AssistantQuickOverlay.show(
          context,
          router: router,
          onExpandToDeepChat: (overlayContext, effectiveRouter) {
            unawaited(
              AssistantChatScreen.open(
                overlayContext,
                router: effectiveRouter ?? router,
              ),
            );
          },
        );
      },
      onDeepChat: () {
        _dismissModePicker(immediate: true);
        AssistantQuickOverlay.dismiss();
        if (!context.mounted) return;
        unawaited(AssistantChatScreen.open(context, router: router));
      },
    ),
  );
  _pickerEntry = entry;
  overlay.insert(entry);
}

class _AssistantModePickerOverlay extends StatefulWidget {
  const _AssistantModePickerOverlay({
    required this.onDismiss,
    required this.onQuickTalk,
    required this.onDeepChat,
    required this.onBindReverse,
    this.anchorCenter,
    this.dockOnRight,
    this.anchorRect,
  });

  final VoidCallback onDismiss;
  final VoidCallback onQuickTalk;
  final VoidCallback onDeepChat;
  final ValueChanged<Future<void> Function()> onBindReverse;
  final Offset? anchorCenter;
  final bool? dockOnRight;
  final Rect? anchorRect;

  @override
  State<_AssistantModePickerOverlay> createState() =>
      _AssistantModePickerOverlayState();
}

class _AssistantModePickerOverlayState
    extends State<_AssistantModePickerOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  late final Animation<double> _curve;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 180),
    )..forward();
    _curve = CurvedAnimation(
      parent: _anim,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, 1.0),
      end: Offset.zero,
    ).animate(_curve);
    widget.onBindReverse(() async {
      if (!mounted) return;
      await _anim.reverse();
    });
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final radius = BorderRadius.circular(BottomNavDesign.floatingRadius);
    final allowBlur = AppPerformanceProfile.instance.allowBlur;
    final fill = AppColors.primary;
    final fg = AppColors.onPrimary;
    final borderColor = fg.withValues(alpha: 0.18);
    final anchorRect = widget.anchorRect;
    final cardWidth = anchorRect?.width ?? BottomNavDesign.floatingHeight;

    final anchor = widget.anchorCenter;
    final isRight = widget.dockOnRight ?? true;

    final innerCard = Material(
      color: fill,
      child: Container(
        width: cardWidth,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: borderColor, width: 1.0),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _MiniModePillButton(
              icon: AppIcons.voiceAiActive,
              label: _label('التحدث السريع', 'Quick Talk'),
              foregroundColor: fg,
              onTap: widget.onQuickTalk,
            ),
            Divider(
              height: 1,
              thickness: 1,
              color: borderColor,
            ),
            _MiniModePillButton(
              icon: IconsaxPlusBold.messages_2,
              label: _label('التحدث العميق', 'Deep Chat'),
              foregroundColor: fg,
              onTap: widget.onDeepChat,
            ),
          ],
        ),
      ),
    );

    final pillContent = RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: AppPerformanceProfile.instance.isLowEnd
              ? null
              : AppShadows.floating,
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: allowBlur
              ? BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: AssistantDesign.quickBlurSigma,
                    sigmaY: AssistantDesign.quickBlurSigma,
                  ),
                  child: innerCard,
                )
              : innerCard,
        ),
      ),
    );

    final Widget positionedPill;
    if (anchorRect != null) {
      positionedPill = Positioned(
        left: anchorRect.left,
        width: anchorRect.width,
        bottom: (screen.height - anchorRect.top) + 6,
        child: ClipRect(
          child: SlideTransition(
            position: _slide,
            child: FadeTransition(
              opacity: _curve,
              child: pillContent,
            ),
          ),
        ),
      );
    } else if (anchor != null) {
      const estimatedPillHeight = 42.0;
      final minTop = padding.top + 14.0;
      final maxTop = math.max(
        minTop,
        screen.height - padding.bottom - estimatedPillHeight - 14.0,
      );
      final clampedTop = (anchor.dy - estimatedPillHeight / 2).clamp(
        minTop,
        maxTop,
      );
      final horizontalOffset =
          AssistantDesign.edgePillDockedInset +
          AssistantDesign.edgePillSize +
          10.0;

      positionedPill = Positioned(
        top: clampedTop,
        right: isRight ? horizontalOffset : null,
        left: isRight ? null : horizontalOffset,
        child: FadeTransition(
          opacity: _curve,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.86, end: 1.0).animate(_curve),
            alignment: isRight ? Alignment.centerRight : Alignment.centerLeft,
            child: pillContent,
          ),
        ),
      );
    } else {
      final bottomInset =
          padding.bottom +
          BottomNavDesign.floatingHeight +
          BottomNavDesign.floatingBottomMargin +
          8;
      final edgeInset = BottomNavDesign.floatingHorizontalMargin;
      final dockRight = widget.dockOnRight;
      if (dockRight != null) {
        positionedPill = Positioned(
          left: dockRight ? null : edgeInset,
          right: dockRight ? edgeInset : null,
          bottom: bottomInset,
          child: ClipRect(
            child: SlideTransition(
              position: _slide,
              child: FadeTransition(
                opacity: _curve,
                child: pillContent,
              ),
            ),
          ),
        );
      } else {
        positionedPill = Positioned(
          left: 0,
          right: 0,
          bottom: bottomInset,
          child: Center(
            child: ClipRect(
              child: SlideTransition(
                position: _slide,
                child: FadeTransition(
                  opacity: _curve,
                  child: pillContent,
                ),
              ),
            ),
          ),
        );
      }
    }

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onDismiss,
            child: const ColoredBox(color: Colors.transparent),
          ),
        ),
        positionedPill,
      ],
    );
  }
}

class _MiniModePillButton extends StatelessWidget {
  const _MiniModePillButton({
    required this.icon,
    required this.label,
    required this.foregroundColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color foregroundColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(BottomNavDesign.floatingRadius),
      splashColor: foregroundColor.withValues(alpha: 0.14),
      highlightColor: foregroundColor.withValues(alpha: 0.08),
      onTap: AppHaptics.action(onTap),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 11),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 24, color: foregroundColor),
            const SizedBox(height: 5),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: AppFont.extraBold,
                color: foregroundColor,
                height: 1.15,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
