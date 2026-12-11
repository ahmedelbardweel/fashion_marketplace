import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../theme/app_design.dart';
import '../utils/app_haptics.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/app_skeleton.dart';
import 'visual_search_service.dart';
import 'voice_search_service.dart';

/// Holds the most recent active [VisualSearchQuery] so product and catalog
/// filters can rank by visual histogram & color similarity, and show a thumbnail
/// chip in the search toolbar.
class ActiveVisualSearchStore {
  ActiveVisualSearchStore._();

  static final ActiveVisualSearchStore instance = ActiveVisualSearchStore._();

  final ValueNotifier<VisualSearchQuery?> currentQuery =
      ValueNotifier<VisualSearchQuery?>(null);

  void setQuery(VisualSearchQuery? query) {
    currentQuery.value = query;
  }

  void clear() {
    if (currentQuery.value != null) {
      currentQuery.value = null;
    }
  }
}

/// Manages the ChatGPT-style floating voice orb overlay at the bottom of the screen
/// (no bottom sheet, non-blocking, 60/120fps CustomPainter waveform).
class VoiceSearchFloatingOverlay {
  VoiceSearchFloatingOverlay._();

  static OverlayEntry? _activeEntry;
  static final ValueNotifier<bool> isActiveNotifier = ValueNotifier<bool>(
    false,
  );

  static bool get isActive => _activeEntry != null;

  static void show({
    required BuildContext context,
    required ValueChanged<String> onResult,
    ValueChanged<VoiceSearchIntent>? onIntentResult,
  }) {
    if (_activeEntry != null) {
      dismiss();
      return;
    }

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _ChatGptVoiceOrbOverlayWidget(
        onSubmit: (intent) {
          dismiss();
          if (intent.isEmpty) return;
          if (onIntentResult != null) {
            onIntentResult(intent);
          } else {
            final text = intent.buildQueryText(
              includeColor: true,
              includeSize: true,
            );
            if (text.trim().isNotEmpty) {
              onResult(text.trim());
            }
          }
        },
        onCancel: () {
          unawaited(VoiceSearchService.instance.cancelListening());
          dismiss();
        },
      ),
    );

    _activeEntry = entry;
    isActiveNotifier.value = true;
    overlay.insert(entry);
  }

  static void dismiss() {
    final entry = _activeEntry;
    _activeEntry = null;
    isActiveNotifier.value = false;
    try {
      entry?.remove();
    } catch (_) {}
  }
}

/// Legacy helper kept for backward compatibility if called anywhere else;
/// delegates to the floating overlay and resolves with the spoken string.
Future<String?> showVoiceSearchSheet(BuildContext context) {
  final completer = Completer<String?>();
  VoiceSearchFloatingOverlay.show(
    context: context,
    onResult: (text) {
      if (!completer.isCompleted) {
        completer.complete(text);
      }
    },
  );
  return completer.future;
}

/// Opens the visual search bottom sheet (Camera / Gallery + interactive garment
/// crop & quick confirmation), returning the finalized [VisualSearchQuery].
Future<VisualSearchQuery?> showVisualSearchSheet(
  BuildContext context, {
  VisualSearchQuery? initialQuery,
}) {
  return AppBottomSheet.show<VisualSearchQuery>(
    context: context,
    child: _VisualSearchSheetBody(initialQuery: initialQuery),
  );
}

// =============================================================================
// ChatGPT-Style Floating Bottom Voice Orb & Real-Time Waveform Overlay
// =============================================================================

class _ChatGptVoiceOrbOverlayWidget extends StatefulWidget {
  const _ChatGptVoiceOrbOverlayWidget({
    required this.onSubmit,
    required this.onCancel,
  });

  final ValueChanged<VoiceSearchIntent> onSubmit;
  final VoidCallback onCancel;

  @override
  State<_ChatGptVoiceOrbOverlayWidget> createState() =>
      _ChatGptVoiceOrbOverlayWidgetState();
}

class _ChatGptVoiceOrbOverlayWidgetState
    extends State<_ChatGptVoiceOrbOverlayWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveController;
  final ValueNotifier<double> _soundLevel = ValueNotifier<double>(0.0);
  final ValueNotifier<String> _liveTranscript = ValueNotifier<String>('');
  final ValueNotifier<String?> _errorText = ValueNotifier<String?>(null);
  final ValueNotifier<bool> _isListening = ValueNotifier<bool>(true);

  Timer? _silenceSubmitTimer;
  bool _submitted = false;
  int _sessionId = 0;

  @override
  void initState() {
    super.initState();
    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
    WidgetsBinding.instance.addPostFrameCallback((_) => _beginListening());
  }

  @override
  void dispose() {
    _sessionId++;
    _silenceSubmitTimer?.cancel();
    _waveController.dispose();
    _soundLevel.dispose();
    _liveTranscript.dispose();
    _errorText.dispose();
    _isListening.dispose();
    super.dispose();
  }

  Future<void> _beginListening({VoiceSearchLocaleMode? mode}) async {
    final session = ++_sessionId;
    _silenceSubmitTimer?.cancel();
    _submitted = false;
    _errorText.value = null;
    _soundLevel.value = 0.0;
    _isListening.value = true;

    try {
      await VoiceSearchService.instance.startListening(
        mode: mode,
        onSoundLevelChange: (level) {
          if (!mounted || session != _sessionId) return;
          // Normalize typical speech_to_text dB range (-2..10) into (0.0..1.0)
          final normalized = ((level + 2.0) / 10.0).clamp(0.05, 1.0);
          _soundLevel.value = normalized;
        },
        onStatus: (status) {
          if (!mounted || session != _sessionId) return;
          if (status == 'listening') {
            _isListening.value = true;
            return;
          }
          if (status == 'done' || status == 'notListening') {
            _isListening.value = false;
            _soundLevel.value = 0.0;
            if (!_submitted && _liveTranscript.value.trim().isNotEmpty) {
              _finishAndSubmit();
            } else if (!_submitted && _errorText.value == null) {
              _errorText.value = 'لم نتمكن من سماعك، حاول مرة أخرى'.tr;
            }
          }
        },
        onError: (err) {
          if (!mounted || session != _sessionId) return;
          _isListening.value = false;
          _soundLevel.value = 0.0;
          if (_liveTranscript.value.trim().isNotEmpty) {
            _finishAndSubmit();
          } else {
            final lowerErr = err.toLowerCase();
            if (lowerErr.contains('permission') || lowerErr.contains('audio')) {
              _errorText.value = 'تأكد من منح صلاحية الميكروفون'.tr;
            } else {
              _errorText.value = 'لم نتمكن من سماعك، حاول مرة أخرى'.tr;
            }
          }
        },
        onResult: (text, isFinal) {
          if (!mounted || session != _sessionId) return;
          _errorText.value = null;
          _liveTranscript.value = text;
          _silenceSubmitTimer?.cancel();

          if (isFinal && text.trim().isNotEmpty) {
            _finishAndSubmit();
          } else if (text.trim().isNotEmpty) {
            // Auto-submit smoothly after 1.6s of silence once words are spoken
            _silenceSubmitTimer = Timer(
              const Duration(milliseconds: 1600),
              _finishAndSubmit,
            );
          }
        },
      );
    } catch (_) {
      if (!mounted || session != _sessionId) return;
      _isListening.value = false;
      _soundLevel.value = 0.0;
      _errorText.value = 'تأكد من منح صلاحية الميكروفون'.tr;
    }
  }

  Future<void> _toggleLocaleMode() async {
    final current = VoiceSearchService.instance.localeMode;
    final next = current == VoiceSearchLocaleMode.arabic
        ? VoiceSearchLocaleMode.english
        : VoiceSearchLocaleMode.arabic;
    await VoiceSearchService.instance.setLocaleMode(next);
    if (!mounted || _submitted) return;
    _liveTranscript.value = '';
    await _beginListening(mode: next);
  }

  void _finishAndSubmit() {
    if (_submitted) return;
    final raw = _liveTranscript.value.trim();
    if (raw.isEmpty) {
      widget.onCancel();
      return;
    }
    _submitted = true;
    _sessionId++;
    _silenceSubmitTimer?.cancel();
    unawaited(VoiceSearchService.instance.stopListening());
    final intent = parseVoiceSearchIntent(raw);
    widget.onSubmit(intent);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return Positioned(
      left: 16,
      right: 16,
      bottom: math.max(bottomInset + 84, 96),
      child: Material(
        color: Colors.transparent,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Live Speech Bubble + Structured Intent Preview Pills
            ValueListenableBuilder<String?>(
              valueListenable: _errorText,
              builder: (context, err, _) {
                return ValueListenableBuilder<String>(
                  valueListenable: _liveTranscript,
                  builder: (context, transcript, _) {
                    final parsed = transcript.trim().isEmpty
                        ? null
                        : parseVoiceSearchIntent(transcript);
                    final badges = parsed?.previewBadges ?? const <String>[];
                    final display =
                        err ??
                        (transcript.isEmpty
                            ? 'تحدث الآن...'.tr
                            : transcript);
                    final isAr = isArabicSpeech(display);
                    final isExpanded = err != null || badges.isNotEmpty;

                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      constraints: const BoxConstraints(maxWidth: 332),
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: isExpanded ? 11 : 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surface.withValues(alpha: 0.96),
                        borderRadius: BorderRadius.circular(
                          isExpanded ? AppRadii.lg : AppRadii.pill,
                        ),
                        border: Border.all(
                          color: err != null
                              ? AppColors.error
                              : AppColors.primaryBorder,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x22000000),
                            blurRadius: 16,
                            offset: Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Directionality(
                            textDirection: isAr
                                ? TextDirection.rtl
                                : TextDirection.ltr,
                            child: Text(
                              display,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: transcript.isEmpty
                                    ? AppFont.medium
                                    : AppFont.bold,
                                color: err != null
                                    ? AppColors.error
                                    : (transcript.isEmpty
                                          ? AppColors.textMuted
                                          : AppColors.text),
                              ),
                            ),
                          ),
                          if (err != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              'اضغط للتحدث مجدداً'.tr,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: AppFont.medium,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ] else if (badges.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              alignment: WrapAlignment.center,
                              children: badges
                                  .map(
                                    (badge) => Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.primarySoft,
                                        borderRadius: BorderRadius.circular(
                                          AppRadii.pill,
                                        ),
                                        border: Border.all(
                                          color: AppColors.primaryBorder,
                                        ),
                                      ),
                                      child: Text(
                                        badge.tr,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: AppFont.bold,
                                          color: AppColors.primaryDark,
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(growable: false),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                );
              },
            ),

            const SizedBox(height: 12),

            // ChatGPT-style Floating Wave Orb + Quick Cancel + Confirm / Language Toggle
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Cancel (X) Circle
                GestureDetector(
                  onTap: AppHaptics.action(widget.onCancel),
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.borderStrong),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x1F000000),
                          blurRadius: 10,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Icon(
                      AppIcons.close,
                      size: 19,
                      color: AppColors.icon,
                    ),
                  ),
                ),

                const SizedBox(width: 14),

                // Main ChatGPT-style Animated Waveform Circle Orb
                RepaintBoundary(
                  child: GestureDetector(
                    onTap: AppHaptics.action(() {
                      if (_liveTranscript.value.trim().isNotEmpty) {
                        _finishAndSubmit();
                      } else if (_errorText.value != null ||
                          !_isListening.value) {
                        unawaited(_beginListening());
                      } else {
                        widget.onCancel();
                      }
                    }),
                    child: AnimatedBuilder(
                      animation: Listenable.merge([
                        _waveController,
                        _soundLevel,
                        _errorText,
                        _isListening,
                      ]),
                      builder: (context, _) {
                        final hasError = _errorText.value != null;
                        final activeListening =
                            _isListening.value && !hasError;
                        final level = activeListening ? _soundLevel.value : 0.0;
                        final haloScale = 1.0 + (level * 0.28);
                        return SizedBox(
                          width: 84,
                          height: 84,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Transform.scale(
                                scale: haloScale,
                                child: Container(
                                  width: 68,
                                  height: 68,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: AppColors.primary.withValues(
                                      alpha: activeListening ? 0.18 : 0.09,
                                    ),
                                  ),
                                ),
                              ),
                              Container(
                                width: 66,
                                height: 66,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: AppColors.primary,
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.primary.withValues(
                                        alpha: 0.38,
                                      ),
                                      blurRadius: 18,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                child: hasError
                                    ? const Icon(
                                        AppIcons.refresh,
                                        size: 26,
                                        color: AppColors.onPrimary,
                                      )
                                    : CustomPaint(
                                        painter: _ChatGptWaveOrbPainter(
                                          phase: _waveController.value,
                                          amplitude: level,
                                          color: AppColors.onPrimary,
                                        ),
                                      ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),

                const SizedBox(width: 14),

                // Right 42x42 Circle: Instant Confirm when speaking, else AR/EN Toggle
                ValueListenableBuilder<String>(
                  valueListenable: _liveTranscript,
                  builder: (context, transcript, _) {
                    if (transcript.trim().isNotEmpty) {
                      return Tooltip(
                        message: 'تأكيد البحث'.tr,
                        child: GestureDetector(
                          onTap: AppHaptics.action(_finishAndSubmit),
                          child: Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: AppColors.primarySoft,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppColors.primaryBorder,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x1F000000),
                                  blurRadius: 10,
                                  offset: Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Icon(
                              AppIcons.check,
                              size: 20,
                              color: AppColors.primaryDark,
                            ),
                          ),
                        ),
                      );
                    }

                    return ValueListenableBuilder<VoiceSearchLocaleMode>(
                      valueListenable:
                          VoiceSearchService.instance.localeModeNotifier,
                      builder: (context, mode, _) {
                        final label = mode == VoiceSearchLocaleMode.arabic
                            ? 'ع'
                            : 'EN';
                        return Tooltip(
                          message: 'تبديل لغة الصوت'.tr,
                          child: GestureDetector(
                            onTap: AppHaptics.action(
                              () => unawaited(_toggleLocaleMode()),
                            ),
                            child: Container(
                              width: 42,
                              height: 42,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppColors.borderStrong,
                                ),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x1F000000),
                                    blurRadius: 10,
                                    offset: Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Text(
                                label,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: AppFont.bold,
                                  color: AppColors.text,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// High-performance 60/120fps CustomPainter drawing the ChatGPT-style
/// fluid vertical voice bars inside the floating circle orb.
class _ChatGptWaveOrbPainter extends CustomPainter {
  const _ChatGptWaveOrbPainter({
    required this.phase,
    required this.amplitude,
    required this.color,
  });

  final double phase;
  final double amplitude;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    const barCount = 5;
    const barWidth = 4.2;
    const spacing = 4.6;
    const totalWidth = (barCount * barWidth) + ((barCount - 1) * spacing);
    final startX = (size.width - totalWidth) / 2.0;
    final centerY = size.height / 2.0;

    // Envelope weights so center bars are taller like ChatGPT voice mode
    const weights = [0.48, 0.78, 1.0, 0.78, 0.48];
    final effectiveAmp = math.max(0.18, amplitude);

    for (var i = 0; i < barCount; i++) {
      final wave = math.sin((phase * 2 * math.pi) + (i * 0.95));
      final dynamicFactor = 0.35 + (0.65 * ((wave + 1.0) / 2.0));
      final barHeight =
          (8.0 + (22.0 * effectiveAmp * weights[i] * dynamicFactor)).clamp(
            6.0,
            30.0,
          );

      final left = startX + i * (barWidth + spacing);
      final rrect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(left + barWidth / 2.0, centerY),
          width: barWidth,
          height: barHeight,
        ),
        const Radius.circular(99),
      );
      canvas.drawRRect(rrect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ChatGptWaveOrbPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.amplitude != amplitude ||
        oldDelegate.color != color;
  }
}

// =============================================================================
// Visual Image Search Sheet (Camera / Gallery + Interactive Garment Cropper)
// =============================================================================

class _VisualSearchSheetBody extends StatefulWidget {
  const _VisualSearchSheetBody({this.initialQuery});

  final VisualSearchQuery? initialQuery;

  @override
  State<_VisualSearchSheetBody> createState() => _VisualSearchSheetBodyState();
}

class _VisualSearchSheetBodyState extends State<_VisualSearchSheetBody> {
  final ImagePicker _picker = ImagePicker();

  Uint8List? _sourceBytes;
  String _fileNameHint = '';
  Rect _cropRect = const Rect.fromLTRB(0.08, 0.08, 0.92, 0.92);
  VisualSearchQuery? _previewQuery;
  String? _selectedGarment;
  String? _overrideColor;
  late bool _removeBackground;
  bool _previewDirty = false;
  bool _showColorPicker = false;
  bool _analyzing = false;
  bool _submitting = false;
  String? _errorMessage;
  Timer? _reanalyzeTimer;
  int _analysisGen = 0;

  bool get _supportsNativeCutout =>
      VisualSearchService.supportsNativeBackgroundRemoval;

  @override
  void initState() {
    super.initState();
    _removeBackground = _supportsNativeCutout;
    final initial = widget.initialQuery;
    if (initial != null) {
      _sourceBytes = initial.sourceImageBytes;
      _cropRect =
          initial.normalizedCropRect ??
          const Rect.fromLTRB(0.08, 0.08, 0.92, 0.92);
      _previewQuery = initial;
      _selectedGarment = initial.selectedGarmentType ??
          initial.inferredKeywords.firstOrNull;
      _removeBackground = initial.backgroundRemoved || _supportsNativeCutout;
    }
  }

  @override
  void dispose() {
    _reanalyzeTimer?.cancel();
    super.dispose();
  }

  bool get _isDefaultCrop =>
      (_cropRect.left - 0.08).abs() < 0.01 &&
      (_cropRect.top - 0.08).abs() < 0.01 &&
      (_cropRect.right - 0.92).abs() < 0.01 &&
      (_cropRect.bottom - 0.92).abs() < 0.01;

  Future<void> _pickImage(ImageSource source) async {
    setState(() {
      _analyzing = true;
      _errorMessage = null;
    });

    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1080,
        maxHeight: 1080,
        imageQuality: 88,
      );
      if (picked == null) {
        if (mounted) setState(() => _analyzing = false);
        return;
      }

      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      _sourceBytes = bytes;
      _fileNameHint = picked.name;
      _cropRect = const Rect.fromLTRB(0.08, 0.08, 0.92, 0.92);
      _overrideColor = null;
      _showColorPicker = false;

      await _runPreviewAnalysis();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _analyzing = false;
        _errorMessage =
            'تعذر فتح الكاميرا أو قراءة الصورة. تأكد من منح الصلاحيات المطلوبة.'
                .tr;
      });
    }
  }

  void _onCropChanged(Rect next) {
    setState(() {
      _cropRect = next;
      _overrideColor = null;
      _previewDirty = true;
    });
    _reanalyzeTimer?.cancel();
    _reanalyzeTimer = Timer(
      const Duration(milliseconds: 220),
      () => unawaited(_runPreviewAnalysis()),
    );
  }

  Future<void> _runPreviewAnalysis() async {
    final bytes = _sourceBytes;
    if (bytes == null) return;
    final gen = ++_analysisGen;
    setState(() => _analyzing = true);
    try {
      final result = await VisualSearchService.instance.analyzeImageBytes(
        bytes,
        fileNameHint: _fileNameHint,
        cropRect: _cropRect,
        removeBackground: false,
        selectedGarmentType: _selectedGarment,
      );
      if (!mounted || gen != _analysisGen) return;
      setState(() {
        _previewQuery = result;
        _previewDirty = false;
        _selectedGarment ??= result.inferredKeywords.firstOrNull;
        _analyzing = false;
      });
    } catch (_) {
      if (!mounted || gen != _analysisGen) return;
      setState(() {
        _analyzing = false;
        _errorMessage = 'تعذر تحليل الصورة، حاول اختيار صورة أخرى.'.tr;
      });
    }
  }

  Future<void> _confirmAndSearch() async {
    final bytes = _sourceBytes;
    if (bytes == null || _submitting) return;
    final needsNativeCutout =
        _removeBackground &&
        _supportsNativeCutout &&
        !(_previewQuery?.backgroundRemoved ?? false);

    if (_previewQuery != null && !_previewDirty && !needsNativeCutout) {
      var result = _previewQuery!.copyWith(
        selectedGarmentType: _selectedGarment,
        clearGarmentType: _selectedGarment == null,
      );
      if (_overrideColor != null && _overrideColor!.trim().isNotEmpty) {
        final chosen = _overrideColor!.trim();
        result = result.copyWith(
          primaryColorName: chosen,
          primarySwatch: VisualSearchService.swatchForColorName(chosen),
          secondaryColorNames: result.secondaryColorNames
              .where((c) => c != chosen)
              .toList(growable: false),
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(result);
      return;
    }

    setState(() => _submitting = true);

    try {
      var result = await VisualSearchService.instance.analyzeImageBytes(
        bytes,
        fileNameHint: _fileNameHint,
        cropRect: _cropRect,
        removeBackground: _removeBackground && _supportsNativeCutout,
        selectedGarmentType: _selectedGarment,
      );
      if (_overrideColor != null && _overrideColor!.trim().isNotEmpty) {
        final chosen = _overrideColor!.trim();
        result = result.copyWith(
          primaryColorName: chosen,
          primarySwatch: VisualSearchService.swatchForColorName(chosen),
          secondaryColorNames: result.secondaryColorNames
              .where((c) => c != chosen)
              .toList(growable: false),
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(result);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = 'تعذر إكمال التحليل، حاول مرة أخرى.'.tr;
      });
    }
  }

  void _resetToPicker() {
    _reanalyzeTimer?.cancel();
    _analysisGen++;
    setState(() {
      _sourceBytes = null;
      _previewQuery = null;
      _selectedGarment = null;
      _overrideColor = null;
      _showColorPicker = false;
      _analyzing = false;
      _submitting = false;
      _errorMessage = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasImage = _sourceBytes != null;
    final activeColorName =
        _overrideColor ?? _previewQuery?.primaryColorName ?? '';
    final activeSwatch = activeColorName.isNotEmpty
        ? VisualSearchService.swatchForColorName(activeColorName)
        : (_previewQuery?.primarySwatch ?? AppColors.primary);

    return AppBottomSheetScaffold(
      title: hasImage ? 'تحديد القطعة للبحث'.tr : 'البحث الذكي بالصورة'.tr,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!hasImage) ...[
            Text(
              'صوّر المنتج بالكاميرا أو ارفع صورته من جهازك للعثور عليه أو على المنتجات المشابهة له'
                  .tr,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: AppColors.textMuted,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (_analyzing) ...[
              const SizedBox(height: AppSpacing.sm),
              AppSkeleton(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Bone(
                      width: double.infinity,
                      height: 112,
                      borderRadius: BorderRadius.circular(AppRadii.lg),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Bone(
                      width: 190,
                      height: 14,
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'جارٍ تحليل ألوان وتفاصيل المنتج في الصورة...'.tr,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: AppFont.semiBold,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
            ] else ...[
              if (_errorMessage != null) _buildErrorBanner(_errorMessage!),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _VisualSourceCard(
                        icon: AppIcons.camera,
                        title: 'تصوير بالكاميرا'.tr,
                        subtitle: 'التقط صورة مباشرة للمنتج'.tr,
                        onTap: () => _pickImage(ImageSource.camera),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: _VisualSourceCard(
                        icon: AppIcons.banners,
                        title: 'رفع من الهاتف'.tr,
                        subtitle: 'اختر صورة من المعرض'.tr,
                        onTap: () => _pickImage(ImageSource.gallery),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ] else ...[
              if (_errorMessage != null) _buildErrorBanner(_errorMessage!),

              // Crop instruction & quick reset
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'حرّك الإطار لتحديد القطعة المطلوبة بدقة'.tr,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                  if (!_isDefaultCrop)
                    InkWell(
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                      onTap: AppHaptics.action(() {
                        _onCropChanged(
                          const Rect.fromLTRB(0.08, 0.08, 0.92, 0.92),
                        );
                      }),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Text(
                          'إعادة الإطار'.tr,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: AppFont.bold,
                            color: AppColors.primaryDark,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),

              // Interactive Google-Lens-style Garment Cropper
              _InteractiveGarmentCropper(
                imageBytes: _sourceBytes!,
                cropRect: _cropRect,
                aspectRatio: _previewQuery?.aspectRatio ?? 1.0,
                onCropChanged: _onCropChanged,
              ),

              const SizedBox(height: AppSpacing.sm),

              // Detected color + pattern summary card
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(AppRadii.md),
                  border: Border.all(color: AppColors.borderStrong),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        if (_analyzing) ...[
                          const AppSkeleton(
                            child: Bone.circle(size: 16),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'جارٍ تحليل القطعة المحددة...'.tr,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ),
                        ] else ...[
                          Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              color: activeSwatch,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppColors.borderStrong,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${'اللون المكتشف'.tr}: ${activeColorName.tr}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: AppFont.bold,
                                color: AppColors.text,
                              ),
                            ),
                          ),
                          if (_previewQuery != null) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primarySoft,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.pill,
                                ),
                                border: Border.all(
                                  color: AppColors.primaryBorder,
                                ),
                              ),
                              child: Text(
                                _previewQuery!.pattern.labelAr.tr,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: AppFont.bold,
                                  color: AppColors.primaryDark,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          InkWell(
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                            onTap: AppHaptics.action(() {
                              setState(
                                () => _showColorPicker = !_showColorPicker,
                              );
                            }),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              child: Text(
                                _showColorPicker
                                    ? 'إخفاء'.tr
                                    : 'تعديل اللون'.tr,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: AppFont.bold,
                                  color: AppColors.primaryDark,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (_showColorPicker) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 32,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: kVisualColorPalette.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 6),
                          itemBuilder: (context, index) {
                            final item = kVisualColorPalette[index];
                            final selected = activeColorName == item.nameAr;
                            return GestureDetector(
                              onTap: AppHaptics.action(() {
                                setState(() {
                                  _overrideColor = item.nameAr;
                                  _showColorPicker = false;
                                });
                              }),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? AppColors.primarySoft
                                      : AppColors.surface,
                                  borderRadius: BorderRadius.circular(
                                    AppRadii.pill,
                                  ),
                                  border: Border.all(
                                    color: selected
                                        ? AppColors.primary
                                        : AppColors.borderStrong,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 11,
                                      height: 11,
                                      decoration: BoxDecoration(
                                        color: item.swatch,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: AppColors.borderStrong,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      item.nameAr.tr,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: selected
                                            ? AppFont.bold
                                            : AppFont.medium,
                                        color: selected
                                            ? AppColors.primaryDark
                                            : AppColors.text,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: AppSpacing.sm),

              // Quick garment type selector (prevents cross-category noise)
              Text(
                'نوع القطعة (اختياري لدقة أعلى)'.tr,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: AppFont.semiBold,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 34,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: kVisualGarmentChoices.length + 1,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (context, index) {
                    final isAll = index == 0;
                    final label = isAll
                        ? 'الكل'
                        : kVisualGarmentChoices[index - 1];
                    final selected = isAll
                        ? _selectedGarment == null
                        : _selectedGarment == label;
                    return GestureDetector(
                      onTap: AppHaptics.action(() {
                        setState(() {
                          _selectedGarment = isAll ? null : label;
                        });
                      }),
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: selected
                              ? AppColors.primary
                              : AppColors.surface,
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          border: Border.all(
                            color: selected
                                ? AppColors.primary
                                : AppColors.borderStrong,
                          ),
                        ),
                        child: Text(
                          label.tr,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: selected
                                ? AppFont.bold
                                : AppFont.medium,
                            color: selected
                                ? AppColors.onPrimary
                                : AppColors.text,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              if (_supportsNativeCutout) ...[
                const SizedBox(height: AppSpacing.xs),
                InkWell(
                  borderRadius: BorderRadius.circular(AppRadii.sm),
                  onTap: AppHaptics.action(() {
                    setState(() => _removeBackground = !_removeBackground);
                  }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(
                          _removeBackground
                              ? AppIcons.checkCircleFilled
                              : AppIcons.radioUnchecked,
                          size: 18,
                          color: _removeBackground
                              ? AppColors.primary
                              : AppColors.textMuted,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'عزل الخلفية تلقائياً لزيادة دقة المطابقة'.tr,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: AppFont.medium,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],

              const SizedBox(height: AppSpacing.md),

              // Primary Search CTA + Change Photo
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: 'بحث بهذه الصورة',
                      isLoading: _submitting,
                      leading: const Icon(AppIcons.search, size: 18),
                      onPressed: _analyzing ? null : _confirmAndSearch,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  AppButton(
                    label: 'تغيير',
                    variant: AppButtonVariant.secondary,
                    expand: false,
                    onPressed: _submitting ? null : _resetToPicker,
                  ),
                ],
              ),
            ],
        ],
      ),
    );
  }

  Widget _buildErrorBanner(String message) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.errorSoft,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.error),
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12.5,
          color: AppColors.error,
          fontWeight: AppFont.semiBold,
        ),
      ),
    );
  }
}

enum _CropDragMode { none, move, topLeft, topRight, bottomLeft, bottomRight }

/// Interactive Google-Lens-style garment cropper allowing the user to resize
/// corners or drag the frame to isolate a specific item in a full photo.
class _InteractiveGarmentCropper extends StatefulWidget {
  const _InteractiveGarmentCropper({
    required this.imageBytes,
    required this.cropRect,
    required this.aspectRatio,
    required this.onCropChanged,
  });

  final Uint8List imageBytes;
  final Rect cropRect;
  final double aspectRatio;
  final ValueChanged<Rect> onCropChanged;

  @override
  State<_InteractiveGarmentCropper> createState() =>
      _InteractiveGarmentCropperState();
}

class _InteractiveGarmentCropperState
    extends State<_InteractiveGarmentCropper> {
  _CropDragMode _dragMode = _CropDragMode.none;
  Offset _lastPos = Offset.zero;

  static const double _minSize = 0.22;

  Rect _fittedImageRect(Size box) {
    final safeRatio = widget.aspectRatio > 0.1 ? widget.aspectRatio : 1.0;
    final boxRatio = box.width / math.max(box.height, 1.0);
    double w, h;
    if (safeRatio > boxRatio) {
      w = box.width;
      h = w / safeRatio;
    } else {
      h = box.height;
      w = h * safeRatio;
    }
    final dx = (box.width - w) / 2.0;
    final dy = (box.height - h) / 2.0;
    return Rect.fromLTWH(dx, dy, w, h);
  }

  Rect _pixelCropRect(Rect imgRect) {
    return Rect.fromLTRB(
      imgRect.left + widget.cropRect.left * imgRect.width,
      imgRect.top + widget.cropRect.top * imgRect.height,
      imgRect.left + widget.cropRect.right * imgRect.width,
      imgRect.top + widget.cropRect.bottom * imgRect.height,
    );
  }

  _CropDragMode _hitTest(Offset local, Rect cropPx) {
    const cornerRadius = 26.0;
    if ((local - cropPx.topLeft).distance <= cornerRadius) {
      return _CropDragMode.topLeft;
    }
    if ((local - cropPx.topRight).distance <= cornerRadius) {
      return _CropDragMode.topRight;
    }
    if ((local - cropPx.bottomLeft).distance <= cornerRadius) {
      return _CropDragMode.bottomLeft;
    }
    if ((local - cropPx.bottomRight).distance <= cornerRadius) {
      return _CropDragMode.bottomRight;
    }
    if (cropPx.contains(local)) return _CropDragMode.move;
    return _CropDragMode.none;
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadii.lg),
      child: Container(
        height: 215,
        decoration: BoxDecoration(
          color: AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(AppRadii.lg),
          border: Border.all(color: AppColors.borderStrong),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final boxSize = Size(constraints.maxWidth, constraints.maxHeight);
            final imgRect = _fittedImageRect(boxSize);
            final cropPx = _pixelCropRect(imgRect);

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (details) {
                _dragMode = _hitTest(details.localPosition, cropPx);
                _lastPos = details.localPosition;
              },
              onPanUpdate: (details) {
                if (_dragMode == _CropDragMode.none) return;
                final delta = details.localPosition - _lastPos;
                _lastPos = details.localPosition;

                final dx = delta.dx / math.max(imgRect.width, 1.0);
                final dy = delta.dy / math.max(imgRect.height, 1.0);
                final r = widget.cropRect;

                Rect next;
                switch (_dragMode) {
                  case _CropDragMode.move:
                    final w = r.width;
                    final h = r.height;
                    final nl = (r.left + dx).clamp(0.0, 1.0 - w);
                    final nt = (r.top + dy).clamp(0.0, 1.0 - h);
                    next = Rect.fromLTWH(nl, nt, w, h);
                  case _CropDragMode.topLeft:
                    final nl = (r.left + dx).clamp(0.0, r.right - _minSize);
                    final nt = (r.top + dy).clamp(0.0, r.bottom - _minSize);
                    next = Rect.fromLTRB(nl, nt, r.right, r.bottom);
                  case _CropDragMode.topRight:
                    final nr = (r.right + dx).clamp(r.left + _minSize, 1.0);
                    final nt = (r.top + dy).clamp(0.0, r.bottom - _minSize);
                    next = Rect.fromLTRB(r.left, nt, nr, r.bottom);
                  case _CropDragMode.bottomLeft:
                    final nl = (r.left + dx).clamp(0.0, r.right - _minSize);
                    final nb = (r.bottom + dy).clamp(r.top + _minSize, 1.0);
                    next = Rect.fromLTRB(nl, r.top, r.right, nb);
                  case _CropDragMode.bottomRight:
                    final nr = (r.right + dx).clamp(r.left + _minSize, 1.0);
                    final nb = (r.bottom + dy).clamp(r.top + _minSize, 1.0);
                    next = Rect.fromLTRB(r.left, r.top, nr, nb);
                  case _CropDragMode.none:
                    return;
                }
                widget.onCropChanged(next);
              },
              onPanEnd: (_) => _dragMode = _CropDragMode.none,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(
                    widget.imageBytes,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                  ),
                  CustomPaint(
                    painter: _GarmentCropOverlayPainter(
                      cropRect: cropPx,
                      accentColor: AppColors.primary,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _GarmentCropOverlayPainter extends CustomPainter {
  const _GarmentCropOverlayPainter({
    required this.cropRect,
    required this.accentColor,
  });

  final Rect cropRect;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Offset.zero & size;
    final scrimPath = Path()
      ..addRect(full)
      ..addRRect(RRect.fromRectAndRadius(cropRect, const Radius.circular(10)))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      scrimPath,
      Paint()..color = const Color(0x73000000),
    );

    // Subtle crisp inner border
    canvas.drawRRect(
      RRect.fromRectAndRadius(cropRect, const Radius.circular(10)),
      Paint()
        ..color = const Color(0xCCFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    // Google-Lens-style primary corner brackets
    final bracketPaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.4
      ..strokeCap = StrokeCap.round;

    const len = 18.0;
    final l = cropRect.left;
    final t = cropRect.top;
    final r = cropRect.right;
    final b = cropRect.bottom;

    // Top-left
    canvas.drawLine(Offset(l, t + len), Offset(l, t), bracketPaint);
    canvas.drawLine(Offset(l, t), Offset(l + len, t), bracketPaint);
    // Top-right
    canvas.drawLine(Offset(r - len, t), Offset(r, t), bracketPaint);
    canvas.drawLine(Offset(r, t), Offset(r, t + len), bracketPaint);
    // Bottom-left
    canvas.drawLine(Offset(l, b - len), Offset(l, b), bracketPaint);
    canvas.drawLine(Offset(l, b), Offset(l + len, b), bracketPaint);
    // Bottom-right
    canvas.drawLine(Offset(r - len, b), Offset(r, b), bracketPaint);
    canvas.drawLine(Offset(r, b), Offset(r, b - len), bracketPaint);
  }

  @override
  bool shouldRepaint(covariant _GarmentCropOverlayPainter oldDelegate) {
    return oldDelegate.cropRect != cropRect ||
        oldDelegate.accentColor != accentColor;
  }
}

class _VisualSourceCard extends StatelessWidget {
  const _VisualSourceCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceSubtle,
      borderRadius: BorderRadius.circular(AppRadii.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        onTap: AppHaptics.action(onTap),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.lg,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.lg),
            border: Border.all(color: AppColors.borderStrong),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.primaryBorder),
                ),
                child: Icon(icon, size: 25, color: AppColors.primaryDark),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.25,
                  fontWeight: AppFont.bold,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.35,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
