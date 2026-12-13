import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_design.dart';
import '../utils/app_haptics.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import 'assistant_chat_screen.dart';
import 'assistant_cloud.dart';
import 'assistant_quick_overlay.dart';
import 'model_store.dart' as store;

String _label(String ar, String en) => AppLang.isEn ? en : ar;

enum AssistantDownloadState {
  checking,
  missing,
  downloading,
  verifying,
  paused,
  downloaded,
  failed,
}

class AssistantDownloadController extends ChangeNotifier {
  AssistantDownloadState state = AssistantDownloadState.checking;
  int received = 0;
  int total = 0;
  bool _cancelled = false;
  bool _busy = false;
  DateTime _lastUpdate = DateTime(2000);

  Future<void> check() async {
    if (_busy) return;
    _busy = true;
    state = AssistantDownloadState.checking;
    notifyListeners();
    try {
      state = await store.hasModelFast()
          ? AssistantDownloadState.downloaded
          : AssistantDownloadState.missing;
    } catch (_) {
      state = AssistantDownloadState.failed;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> download() async {
    if (_busy) return;
    _busy = true;
    _cancelled = false;
    state = AssistantDownloadState.downloading;
    notifyListeners();
    try {
      await store.downloadModel((count, size) {
        received = count;
        total = size;
        state = count == size
            ? AssistantDownloadState.verifying
            : AssistantDownloadState.downloading;
        final now = DateTime.now();
        if (count == size ||
            now.difference(_lastUpdate).inMilliseconds >= 150) {
          _lastUpdate = now;
          notifyListeners();
        }
      }, () => _cancelled);
      state = _cancelled
          ? AssistantDownloadState.paused
          : AssistantDownloadState.downloaded;
    } catch (e) {
      debugPrint('Assistant download failed: $e');
      state = _cancelled
          ? AssistantDownloadState.paused
          : AssistantDownloadState.failed;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  void pause() {
    _cancelled = true;
  }
}

final _download = AssistantDownloadController();
final ValueNotifier<bool> _sheetOpen = ValueNotifier<bool>(false);
final ValueNotifier<bool> _pickerOpen = ValueNotifier<bool>(false);
bool _checkingNavTap = false;
OverlayEntry? _pickerEntry;

/// Shared launcher facade used by the Magnetic Glass Edge Pill (and any
/// legacy/auxiliary entry points) so download checks, mode picking, Quick Talk,
/// and Deep Chat stay unified across the app.
abstract final class AssistantLauncher {
  static AssistantDownloadController get downloadController => _download;
  static ValueListenable<bool> get sheetOpen => _sheetOpen;
  static ValueListenable<bool> get pickerOpen => _pickerOpen;

  static void dismissModePicker() => _dismissModePicker();

  static Future<void> triggerTap(
    BuildContext context, {
    GoRouter? router,
    Offset? anchorCenter,
    bool? dockOnRight,
  }) => _onAssistantNavTap(
    context,
    router: router,
    anchorCenter: anchorCenter,
    dockOnRight: dockOnRight,
  );

  static Future<void> triggerQuickTalk(
    BuildContext context, {
    GoRouter? router,
  }) => _onAssistantQuickTalkDirect(context, router: router);

  static Future<void> openDownloadSheet(
    BuildContext context, {
    GoRouter? router,
  }) => _openDownloadSheet(context, router: router);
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

Future<bool> _ensureModelReady() async {
  if (assistantCloudEnabled ||
      _download.state == AssistantDownloadState.downloaded) {
    return true;
  }
  if (_checkingNavTap) return false;
  _checkingNavTap = true;
  try {
    // Instant (<1ms) disk check — never freezes UI or flashes a checking sheet.
    if (_download.state != AssistantDownloadState.downloading &&
        _download.state != AssistantDownloadState.verifying) {
      await _download.check();
    }
  } finally {
    _checkingNavTap = false;
  }
  return _download.state == AssistantDownloadState.downloaded;
}

Future<void> _onAssistantNavTap(
  BuildContext context, {
  GoRouter? router,
  Offset? anchorCenter,
  bool? dockOnRight,
}) async {
  if (_checkingNavTap || _sheetOpen.value) return;

  // If Quick Talk overlay is already open, tapping toggles it closed.
  if (AssistantQuickOverlay.isOpen.value) {
    AssistantQuickOverlay.dismiss();
    return;
  }
  // If Mode Picker is already open, toggle it closed.
  if (_pickerOpen.value) {
    _dismissModePicker();
    return;
  }

  // While actively downloading or verifying, show progress sheet directly.
  if (!assistantCloudEnabled &&
      (_download.state == AssistantDownloadState.downloading ||
          _download.state == AssistantDownloadState.verifying)) {
    await _openDownloadSheet(context, router: router);
    return;
  }

  final ready = await _ensureModelReady();
  if (!context.mounted) return;

  if (ready) {
    _showModePicker(
      context,
      router: router,
      anchorCenter: anchorCenter,
      dockOnRight: dockOnRight,
    );
    return;
  }

  await _openDownloadSheet(context, router: router);
}

Future<void> _onAssistantQuickTalkDirect(
  BuildContext context, {
  GoRouter? router,
}) async {
  if (_checkingNavTap || _sheetOpen.value) return;
  _dismissModePicker();
  if (AssistantQuickOverlay.isOpen.value) return;

  final ready = await _ensureModelReady();
  if (!context.mounted) return;

  if (ready) {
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
    return;
  }

  await _openDownloadSheet(context, router: router);
}

Future<void> _openDownloadSheet(
  BuildContext context, {
  GoRouter? router,
}) async {
  if (_sheetOpen.value) return;
  _sheetOpen.value = true;
  if (!kIsWeb && _download.state == AssistantDownloadState.missing) {
    unawaited(_download.download());
  }
  try {
    await AppBottomSheet.show<void>(
      context: context,
      child: _AssistantSheet(parentContext: context, router: router),
    );
  } finally {
    _sheetOpen.value = false;
  }
}

class AssistantBottomNavItem extends StatelessWidget {
  const AssistantBottomNavItem({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      _sheetOpen,
      _pickerOpen,
      AssistantQuickOverlay.isOpen,
    ]),
    builder: (context, _) {
      final active =
          _sheetOpen.value ||
          _pickerOpen.value ||
          AssistantQuickOverlay.isOpen.value;

      return Expanded(
        child: Tooltip(
          message: _label('مساعد AI الصوتي', 'Voice AI assistant'),
          child: InkWell(
            onTap: AppHaptics.action(() => unawaited(_onAssistantNavTap(context))),
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            hoverColor: Colors.transparent,
            focusColor: Colors.transparent,
            splashFactory: NoSplash.splashFactory,
            child: Center(
              child: AnimatedContainer(
                duration: AppMotion.fast,
                constraints: const BoxConstraints(
                  minWidth: 42,
                  minHeight: BottomNavDesign.indicatorHeight,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
                decoration: BoxDecoration(
                  color: active ? BottomNavDesign.indicator : Colors.transparent,
                  borderRadius: BorderRadius.circular(
                    BottomNavDesign.indicatorRadius,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      active ? AppIcons.voiceAiActive : AppIcons.voiceAi,
                      size: BottomNavDesign.iconSize,
                      color: active
                          ? BottomNavDesign.selectedIcon
                          : BottomNavDesign.unselectedIcon,
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _label('المساعد', 'Voice AI'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: BottomNavDesign.labelSize,
                          color: active
                              ? BottomNavDesign.selectedLabel
                              : BottomNavDesign.unselectedLabel,
                          fontWeight: active
                              ? BottomNavDesign.selectedWeight
                              : BottomNavDesign.unselectedWeight,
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
    },
  );
}

/// Circular AppBar download button matching `AppBarCircleButton` (40×40
/// surfaceAlt circle, 17px download icon) whose border itself acts as the
/// progress ring: gray (`AppColors.borderStrong`) for the remaining part and
/// `AppColors.primary` for the downloaded portion. Appears ONLY while
/// downloading or verifying; collapses to 0px when idle.
class AssistantAppBarDownloadIndicator extends StatelessWidget {
  const AssistantAppBarDownloadIndicator({
    super.key,
    this.padding = const EdgeInsetsDirectional.only(start: 6),
  });

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _download,
    builder: (context, _) {
      final isDownloading =
          _download.state == AssistantDownloadState.downloading;
      final isVerifying = _download.state == AssistantDownloadState.verifying;
      final visible = isDownloading || isVerifying;

      final progress = isVerifying
          ? 1.0
          : (isDownloading && _download.total > 0)
          ? (_download.received / _download.total).clamp(0.0, 1.0)
          : 0.0;

      return AnimatedSize(
        duration: AppMotion.normal,
        curve: AppMotion.curve,
        child: AnimatedSwitcher(
          duration: AppMotion.fast,
          switchInCurve: AppMotion.curve,
          switchOutCurve: AppMotion.curve,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.85, end: 1.0).animate(animation),
              child: child,
            ),
          ),
          child: !visible
              ? const SizedBox.shrink(key: ValueKey('idle'))
              : Padding(
                  key: const ValueKey('active'),
                  padding: padding,
                  child: Center(
                    child: Tooltip(
                      message: isVerifying
                          ? _label('جارٍ التحقق من الملف', 'Verifying download')
                          : _label(
                              'جارٍ تنزيل المساعد',
                              'Downloading assistant',
                            ),
                      child: Material(
                        color: AppColors.surfaceAlt,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: AppHaptics.action(
                            () => _openDownloadSheet(context),
                          ),
                          child: CustomPaint(
                            foregroundPainter: AssistantProgressRingPainter(
                              progress: progress,
                              trackColor: AppColors.borderStrong,
                              progressColor: AppColors.primary,
                              strokeWidth: 1.2,
                            ),
                            child: SizedBox.square(
                              dimension: 40,
                              child: Center(
                                child: Icon(
                                  isVerifying
                                      ? AppIcons.check
                                      : AppIcons.download,
                                  size: 16,
                                  color: AppBarDesign.iconColor,
                                ),
                              ),
                            ),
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
}

class AssistantProgressRingPainter extends CustomPainter {
  const AssistantProgressRingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
    required this.strokeWidth,
  });

  final double progress;
  final Color trackColor;
  final Color progressColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress > 0) {
      final activePaint = Paint()
        ..color = progressColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * progress.clamp(0.0, 1.0),
        false,
        activePaint,
      );
    }
  }

  @override
  bool shouldRepaint(AssistantProgressRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.progressColor != progressColor ||
      oldDelegate.strokeWidth != strokeWidth;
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
    final media = MediaQuery.of(context);
    final screen = media.size;
    final padding = media.padding;
    final radius = BorderRadius.circular(AppRadii.pill);
    final fill = AppColors.surface.withValues(
      alpha: AppColors.isDark ? 0.88 : 0.94,
    );

    final anchor = widget.anchorCenter;
    final isRight = widget.dockOnRight ?? true;

    final pillContent = RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: AppShadows.floating,
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: BackdropFilter(
            filter: ImageFilter.blur(
              sigmaX: AssistantDesign.quickBlurSigma,
              sigmaY: AssistantDesign.quickBlurSigma,
            ),
            child: Material(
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
            ),
          ),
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

class _AssistantSheet extends StatelessWidget {
  const _AssistantSheet({required this.parentContext, this.router});

  final BuildContext parentContext;
  final GoRouter? router;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _download,
    builder: (context, _) {
      final state = _download.state;
      final downloading = state == AssistantDownloadState.downloading;
      final checking = state == AssistantDownloadState.checking;
      final verifying = state == AssistantDownloadState.verifying;
      final downloaded = state == AssistantDownloadState.downloaded;
      final failed = state == AssistantDownloadState.failed;
      final progress = _download.total > 0
          ? (_download.received / _download.total).clamp(0.0, 1.0)
          : null;
      final title = switch (state) {
        AssistantDownloadState.checking => _label(
          'جارٍ فحص المساعد',
          'Checking assistant',
        ),
        AssistantDownloadState.missing => _label(
          'مساعدك على هاتفك',
          'Your assistant, on your phone',
        ),
        AssistantDownloadState.downloading => _label(
          'جارٍ تنزيل المساعد',
          'Downloading assistant',
        ),
        AssistantDownloadState.verifying => _label(
          'جارٍ التحقق من الملف',
          'Verifying download',
        ),
        AssistantDownloadState.paused => _label(
          'التنزيل متوقف مؤقتًا',
          'Download paused',
        ),
        AssistantDownloadState.downloaded => _label(
          'اكتمل تنزيل النموذج',
          'Model downloaded',
        ),
        AssistantDownloadState.failed => _label(
          'تعذّر تجهيز المساعد',
          'Could not prepare assistant',
        ),
      };
      return AppBottomSheetScaffold(
        title: _label('مساعد AI', 'AI assistant'),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: AppSpacing.lg),
              Semantics(
                label: title,
                value: downloading && progress != null
                    ? '${(progress * 100).floor()}%'
                    : null,
                child: SizedBox.square(
                  dimension: AssistantDesign.progressSize,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned.fill(
                        child: CircularProgressIndicator(
                          value:
                              checking ||
                                  verifying ||
                                  (downloading && progress == null)
                              ? null
                              : downloading
                              ? progress
                              : downloaded
                              ? 1
                              : 0,
                          strokeWidth: AssistantDesign.stroke,
                          backgroundColor: AppColors.primarySoft,
                          color: AppColors.primary,
                        ),
                      ),
                      if (downloading && progress != null)
                        Text(
                          '${(progress * 100).floor()}%',
                          style: Theme.of(context).textTheme.headlineSmall,
                        )
                      else
                        Icon(
                          downloaded ? AppIcons.checkCircle : AppIcons.voiceAi,
                          color: AppColors.primary,
                          size: AssistantDesign.centerIconSize,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                kIsWeb
                    ? _label(
                        'تنزيل النموذج متاح في تطبيق الهاتف.',
                        'Model download is available in the mobile app.',
                      )
                    : downloaded
                    ? _label(
                        'اكتمل تجهيز النموذج على هاتفك. اختر وضع التحدث المناسب لك.',
                        'The model is ready on your phone. Choose how you want to talk.',
                      )
                    : failed
                    ? _label(
                        'تحقّق من الاتصال والمساحة المتاحة ثم أعد المحاولة. سنستكمل الملف الجزئي إن أمكن.',
                        'Check your connection and storage, then retry. Partial downloads will resume when possible.',
                      )
                    : checking
                    ? _label(
                        'نتأكد من وجود الملف وسلامته.',
                        'Checking the model file and its integrity.',
                      )
                    : verifying
                    ? _label(
                        'اكتمل نقل البيانات، نتحقق من سلامتها قبل اعتماد النموذج.',
                        'Transfer complete. Checking integrity before accepting the model.',
                      )
                    : _label(
                        'تنزيل لمرة واحدة بحجم يقارب 500 ميغابايت. يُفضّل استخدام Wi-Fi. بيانات المنتجات تحتاج اتصالًا بالإنترنت.',
                        'A one-time download of about 500 MB. Wi-Fi recommended. Product data requires internet.',
                      ),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              if (_download.total > 0 && !downloaded && !checking) ...[
                const SizedBox(height: AppSpacing.md),
                Text(
                  '${(_download.received / 1000000).toStringAsFixed(1)} / ${(_download.total / 1000000).toStringAsFixed(1)} MB',
                  textDirection: TextDirection.ltr,
                ),
                Text(
                  '${_label('المتبقي: ', 'Remaining: ')}${((_download.total - _download.received).clamp(0, _download.total) / 1000000).toStringAsFixed(1)} MB',
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              if (downloaded) ...[
                AppButton(
                  label: _label('التحدث السريع', 'Quick Talk'),
                  leading: Icon(AppIcons.voiceAi, size: 18),
                  onPressed: () {
                    Navigator.of(context).pop();
                    if (!parentContext.mounted) return;
                    AssistantQuickOverlay.show(
                      parentContext,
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
                ),
                const SizedBox(height: AppSpacing.sm),
                AppButton(
                  label: _label('التحدث العميق', 'Deep Chat'),
                  variant: AppButtonVariant.outlined,
                  leading: Icon(AppIcons.reviews, size: 18),
                  onPressed: () {
                    Navigator.of(context).pop();
                    if (!parentContext.mounted) return;
                    unawaited(
                      AssistantChatScreen.open(parentContext, router: router),
                    );
                  },
                ),
              ] else if (!kIsWeb && !checking && !verifying)
                AppButton(
                  label: downloading
                      ? _label('إيقاف مؤقت', 'Pause')
                      : _label(
                          'تنزيل / استكمال المساعد',
                          'Download / resume assistant',
                        ),
                  onPressed: downloading
                      ? _download.pause
                      : () => unawaited(_download.download()),
                ),
              const SizedBox(height: AppSpacing.sm),
              AppButton(
                label: _label('إغلاق', 'Close'),
                variant: AppButtonVariant.text,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      );
    },
  );
}
