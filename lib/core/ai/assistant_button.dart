import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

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

void _dismissModePicker() {
  final entry = _pickerEntry;
  _pickerEntry = null;
  entry?.remove();
  if (_pickerOpen.value) _pickerOpen.value = false;
}

void _showModePicker(BuildContext context) {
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
      onDismiss: _dismissModePicker,
      onQuickTalk: () {
        _dismissModePicker();
        if (!context.mounted) return;
        AssistantQuickOverlay.show(
          context,
          onExpandToDeepChat: (overlayContext, router) {
            unawaited(AssistantChatScreen.open(overlayContext, router: router));
          },
        );
      },
      onDeepChat: () {
        _dismissModePicker();
        AssistantQuickOverlay.dismiss();
        if (!context.mounted) return;
        unawaited(AssistantChatScreen.open(context));
      },
    ),
  );
  _pickerEntry = entry;
  overlay.insert(entry);
}

Future<void> _onAssistantNavTap(BuildContext context) async {
  if (_checkingNavTap || _sheetOpen.value) return;

  // If Quick Talk overlay is already open, tapping the nav button closes it.
  if (AssistantQuickOverlay.isOpen.value) {
    AssistantQuickOverlay.dismiss();
    return;
  }
  // If Mode Picker is already open, toggle it closed.
  if (_pickerOpen.value) {
    _dismissModePicker();
    return;
  }

  if (assistantCloudEnabled || _download.state == AssistantDownloadState.downloaded) {
    _showModePicker(context);
    return;
  }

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
  if (!context.mounted) return;

  if (_download.state == AssistantDownloadState.downloaded) {
    _showModePicker(context);
    return;
  }

  await _openDownloadSheet(context);
}

Future<void> _openDownloadSheet(BuildContext context) async {
  if (_sheetOpen.value) return;
  _sheetOpen.value = true;
  if (!kIsWeb && _download.state == AssistantDownloadState.missing) {
    unawaited(_download.download());
  }
  try {
    await AppBottomSheet.show<void>(
      context: context,
      child: _AssistantSheet(parentContext: context),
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
                            foregroundPainter: _ProgressBorderPainter(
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

class _ProgressBorderPainter extends CustomPainter {
  const _ProgressBorderPainter({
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
  bool shouldRepaint(_ProgressBorderPainter oldDelegate) =>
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
  });

  final VoidCallback onDismiss;
  final VoidCallback onQuickTalk;
  final VoidCallback onDeepChat;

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
    final bottomInset =
        MediaQuery.paddingOf(context).bottom + BottomNavDesign.height + 10;
    final radius = BorderRadius.circular(AppRadii.pill);
    final fill = AppColors.surface.withValues(
      alpha: AppColors.isDark ? 0.84 : 0.90,
    );

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onDismiss,
            child: const ColoredBox(color: Colors.transparent),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: bottomInset,
          child: Center(
            child: FadeTransition(
              opacity: _curve,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.90, end: 1.0).animate(_curve),
                alignment: Alignment.bottomCenter,
                child: RepaintBoundary(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      boxShadow: AppShadows.soft,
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
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              borderRadius: radius,
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _MiniModePillButton(
                                  label: _label('التحدث السريع', 'Quick Talk'),
                                  onTap: widget.onQuickTalk,
                                ),
                                Container(
                                  width: 1,
                                  height: 14,
                                  color: AppColors.border,
                                ),
                                _MiniModePillButton(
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
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MiniModePillButton extends StatelessWidget {
  const _MiniModePillButton({
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadii.pill),
      onTap: AppHaptics.action(onTap),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: AppFont.semiBold,
            color: AppColors.text,
            height: 1.1,
          ),
        ),
      ),
    );
  }
}

class _AssistantSheet extends StatelessWidget {
  const _AssistantSheet({required this.parentContext});

  final BuildContext parentContext;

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
                      onExpandToDeepChat: (overlayContext, router) {
                        unawaited(
                          AssistantChatScreen.open(
                            overlayContext,
                            router: router,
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
                    unawaited(AssistantChatScreen.open(parentContext));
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
