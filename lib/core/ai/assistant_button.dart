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
import 'model_store.dart' as store;

String _label(String ar, String en) => AppLang.isEn ? en : ar;

final ValueNotifier<bool> _pickerOpen = ValueNotifier<bool>(false);
OverlayEntry? _pickerEntry;
bool _cleanedLegacyDownload = false;

/// Shared launcher facade used by the bottom-nav assistant button and the
/// magnetic edge pill to open Quick Talk or Deep Chat instantly (Cloud AI —
/// zero local model downloads or progress sheets).
abstract final class AssistantLauncher {
  static ValueListenable<bool> get pickerOpen => _pickerOpen;

  static void dismissModePicker() => _dismissModePicker();

  /// One-time silent cleanup that cancels any leftover 1.28 GB background
  /// download task enqueued by an older local-model build.
  static Future<void> cleanupLegacyDownload() async {
    if (kIsWeb || _cleanedLegacyDownload) return;
    _cleanedLegacyDownload = true;
    await store.ModelTransfer((_, _, _) {}).cancelPendingIfUnused();
  }

  static Future<void> triggerTap(
    BuildContext context, {
    GoRouter? router,
    Offset? anchorCenter,
    bool? dockOnRight,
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

void _dismissModePicker() {
  final entry = _pickerEntry;
  _pickerEntry = null;
  entry?.remove();
  if (_pickerOpen.value) _pickerOpen.value = false;
}

void _showModePicker(
  BuildContext context, {
  GoRouter? router,
  Offset? anchorCenter,
  bool? dockOnRight,
}) {
  if (_pickerEntry != null) {
    _dismissModePicker();
    return;
  }
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;

  _pickerOpen.value = true;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _AssistantModePickerOverlay(
      anchorCenter: anchorCenter,
      dockOnRight: dockOnRight,
      onDismiss: _dismissModePicker,
      onQuickTalk: () {
        _dismissModePicker();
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
        _dismissModePicker();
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
    this.anchorCenter,
    this.dockOnRight,
  });

  final VoidCallback onDismiss;
  final VoidCallback onQuickTalk;
  final VoidCallback onDeepChat;
  final Offset? anchorCenter;
  final bool? dockOnRight;

  @override
  State<_AssistantModePickerOverlay> createState() =>
      _AssistantModePickerOverlayState();
}

class _AssistantModePickerOverlayState
    extends State<_AssistantModePickerOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  late final Animation<double> _curve;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(vsync: this, duration: AppMotion.fast)
      ..forward();
    _curve = CurvedAnimation(parent: _anim, curve: AppMotion.curve);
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
    final radius = BorderRadius.circular(AppRadii.pill);
    final allowBlur = AppPerformanceProfile.instance.allowBlur;
    final fill = AppColors.surface.withValues(
      alpha: allowBlur ? (AppColors.isDark ? 0.88 : 0.94) : 0.98,
    );

    final anchor = widget.anchorCenter;
    final isRight = widget.dockOnRight ?? true;

    final innerCard = Material(
      color: fill,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _MiniModePillButton(
              icon: AppIcons.voiceAi,
              label: _label('التحدث السريع', 'Quick Talk'),
              onTap: widget.onQuickTalk,
            ),
            Container(
              width: 1,
              height: 16,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              color: AppColors.border,
            ),
            _MiniModePillButton(
              icon: AppIcons.reviews,
              label: _label('التحدث العميق', 'Deep Chat'),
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
    if (anchor != null) {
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
          14;
      final dockRight = widget.dockOnRight;
      if (dockRight != null) {
        positionedPill = Positioned(
          left: dockRight ? null : 12,
          right: dockRight ? 12 : null,
          bottom: bottomInset,
          child: FadeTransition(
            opacity: _curve,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.88, end: 1.0).animate(_curve),
              alignment: dockRight
                  ? Alignment.bottomRight
                  : Alignment.bottomLeft,
              child: pillContent,
            ),
          ),
        );
      } else {
        positionedPill = Positioned(
          left: 0,
          right: 0,
          bottom: bottomInset,
          child: Center(
            child: FadeTransition(
              opacity: _curve,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.90, end: 1.0).animate(_curve),
                alignment: Alignment.bottomCenter,
                child: pillContent,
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
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadii.pill),
      onTap: AppHaptics.action(onTap),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: AppColors.icon),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: AppFont.semiBold,
                color: AppColors.text,
                height: 1.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
