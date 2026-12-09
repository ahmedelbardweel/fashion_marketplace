import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_design.dart';
import '../widgets/app_bar_circle_button.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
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
      state = await store.hasModel()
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
    } catch (_) {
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
bool _sheetOpen = false;

class AssistantAppBarButton extends StatelessWidget {
  const AssistantAppBarButton({super.key});

  Future<void> _open(BuildContext context) async {
    if (_sheetOpen) return;
    _sheetOpen = true;
    unawaited(_prepare());
    try {
      await AppBottomSheet.show<void>(
        context: context,
        child: const _AssistantSheet(),
      );
    } finally {
      _sheetOpen = false;
    }
  }

  Future<void> _prepare() async {
    await _download.check();
    if (!kIsWeb && _download.state == AssistantDownloadState.missing) {
      await _download.download();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _download,
    builder: (context, _) => Stack(
      alignment: Alignment.center,
      children: [
        AppBarCircleButton(
          tooltip: _label('مساعد AI', 'AI assistant'),
          icon: AppIcons.sparkles,
          iconColor: AppColors.primary,
          onTap: () => _open(context),
        ),
        if (_download.state == AssistantDownloadState.downloading)
          IgnorePointer(
            child: SizedBox.square(
              dimension: AssistantDesign.appBarProgressSize,
              child: CircularProgressIndicator(
                strokeWidth: AssistantDesign.smallStroke,
                color: AppColors.primary,
                value: _download.total > 0
                    ? _download.received / _download.total
                    : null,
              ),
            ),
          ),
      ],
    ),
  );
}

class _AssistantSheet extends StatelessWidget {
  const _AssistantSheet();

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
                          downloaded ? AppIcons.checkCircle : AppIcons.sparkles,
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
                        'النموذج محفوظ على جهازك. المحادثة الصوتية ستتاح بعد ربط محرك التشغيل.',
                        'The model is saved on your device. Voice conversation requires the inference engine integration.',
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
              if (!kIsWeb && !checking && !verifying && !downloaded)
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
