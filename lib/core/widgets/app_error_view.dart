import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../network/network_guard.dart';
import '../offline/network_monitor_service.dart';
import '../theme/app_design.dart';
import '../utils/app_haptics.dart';

/// Categorizes transient failures into Offline (no internet) vs Server Glitch.
enum AppErrorKind { offline, server }

/// Ultra-lightweight, zero-animation editorial error / offline state matching
/// INSHOW's monochrome design system across Customer, Shop, and Admin roles.
///
/// Uses a static vector [CustomPainter] wrapped in [RepaintBoundary] (zero
/// timers, zero Lottie/image decoding, zero extra memory pressure).
class AppErrorView extends StatelessWidget {
  const AppErrorView({
    super.key,
    required this.kind,
    this.title,
    this.message,
    this.actionLabel,
    this.onRetry,
    this.isRetrying = false,
    this.compact = false,
  });

  /// Smart factory that inspects [error], live connectivity, and [message]
  /// to automatically pick the exact Offline vs Server presentation.
  factory AppErrorView.fromError({
    Key? key,
    Object? error,
    String? title,
    String? message,
    String? actionLabel,
    VoidCallback? onRetry,
    bool isRetrying = false,
    bool compact = false,
  }) {
    final kind = classify(error: error, message: message);
    return AppErrorView(
      key: key,
      kind: kind,
      title: title,
      message: message,
      actionLabel: actionLabel,
      onRetry: onRetry,
      isRetrying: isRetrying,
      compact: compact,
    );
  }

  final AppErrorKind kind;
  final String? title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onRetry;
  final bool isRetrying;
  final bool compact;

  /// Classifies any failure or error text into [AppErrorKind.offline] vs
  /// [AppErrorKind.server].
  static AppErrorKind classify({Object? error, String? message}) {
    if (!NetworkMonitorService.instance.isOnline) {
      return AppErrorKind.offline;
    }
    if (error is AppNetworkException) {
      return error.kind == AppNetworkFailureKind.serverUnavailable
          ? AppErrorKind.server
          : AppErrorKind.offline;
    }
    if (error != null && AppErrorMapper.isNetworkError(error)) {
      return AppErrorKind.offline;
    }
    final lower = (message ?? '').toLowerCase();
    if (lower.contains('الإنترنت') ||
        lower.contains('الانترنت') ||
        lower.contains('واي فاي') ||
        lower.contains('انقطع الاتصال') ||
        lower.contains('الاتصال بطيء') ||
        lower.contains('no internet') ||
        lower.contains('wi-fi') ||
        lower.contains('wifi') ||
        lower.contains('offline') ||
        lower.contains('network')) {
      return AppErrorKind.offline;
    }
    return AppErrorKind.server;
  }

  bool _isGenericFallback(String raw) {
    final clean = raw.trim();
    return clean.isEmpty ||
        clean == 'تعذر تحميل البيانات' ||
        clean == 'Failed to load data' ||
        clean == 'حدث خطأ غير متوقع، حاول مرة أخرى.' ||
        clean == 'Unexpected error, please try again.';
  }

  @override
  Widget build(BuildContext context) {
    final isOffline = kind == AppErrorKind.offline;

    final resolvedTitle = (title != null && title!.trim().isNotEmpty)
        ? AppLang.tr(title!.trim())
        : (isOffline ? 'لا يوجد اتصال بالإنترنت'.tr : 'عذراً!'.tr);

    final rawMsg = message?.trim() ?? '';
    final resolvedMessage = _isGenericFallback(rawMsg)
        ? (isOffline
              ? 'تحقق من اتصالك بشبكة الواي فاي أو بيانات الهاتف وحاول مرة أخرى.'
                    .tr
              : 'حدث خلل مؤقت في الخادم، نعمل على إصلاحه. يرجى المحاولة لاحقاً.'
                    .tr)
        : AppLang.tr(rawMsg);

    final resolvedAction =
        (actionLabel != null && actionLabel!.trim().isNotEmpty)
        ? AppLang.tr(actionLabel!.trim())
        : 'حاول مجدداً'.tr;

    final illustrationWidth = compact ? 98.0 : 142.0;
    final illustrationHeight = compact ? 74.0 : 104.0;

    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: compact ? AppSpacing.md : AppSpacing.xl,
        horizontal: AppSpacing.lg,
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RepaintBoundary(
              child: SizedBox(
                width: illustrationWidth,
                height: illustrationHeight,
                child: CustomPaint(
                  painter: _EditorialErrorPainter(
                    kind: kind,
                    isDark: AppColors.isDark,
                    ink: AppColors.text,
                    muted: AppColors.textMuted,
                    surface: AppColors.surfaceAlt,
                    border: AppColors.borderStrong,
                    background: AppColors.background,
                  ),
                ),
              ),
            ),
            SizedBox(height: compact ? AppSpacing.sm : AppSpacing.md),
            Text(
              resolvedTitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: compact ? 15.5 : 18.5,
                fontWeight: AppFont.extraBold,
                letterSpacing: AppLang.isEn ? 0.6 : 0.0,
                color: AppColors.text,
                height: 1.25,
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 292),
              child: Text(
                resolvedMessage,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: compact ? 12.5 : 13.5,
                  fontWeight: AppFont.medium,
                  color: AppColors.textSecondary,
                  height: 1.5,
                ),
              ),
            ),
            if (onRetry != null) ...[
              SizedBox(height: compact ? AppSpacing.md : AppSpacing.lg),
              SizedBox(
                width: compact ? 180 : 216,
                height: compact ? 42 : 46,
                child: Material(
                  color: ButtonDesign.primaryBackground,
                  borderRadius: BorderRadius.circular(ButtonDesign.radius),
                  child: InkWell(
                    onTap: isRetrying ? null : AppHaptics.action(onRetry!),
                    borderRadius: BorderRadius.circular(ButtonDesign.radius),
                    child: Center(
                      child: isRetrying
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: ButtonDesign.primaryForeground,
                              ),
                            )
                          : Text(
                              resolvedAction,
                              style: TextStyle(
                                fontSize: compact ? 13 : 14,
                                fontWeight: AppFont.bold,
                                color: ButtonDesign.primaryForeground,
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Pure vector monochrome editorial illustration (zero bitmaps, zero tickers).
/// Scales cleanly to any size and adapts natively to Light & Dark modes.
class _EditorialErrorPainter extends CustomPainter {
  const _EditorialErrorPainter({
    required this.kind,
    required this.isDark,
    required this.ink,
    required this.muted,
    required this.surface,
    required this.border,
    required this.background,
  });

  final AppErrorKind kind;
  final bool isDark;
  final Color ink;
  final Color muted;
  final Color surface;
  final Color border;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w * 0.5;
    final cy = h * 0.54;
    final scale = (w / 142.0).clamp(0.6, 1.4);

    // 1) Soft editorial monochrome backdrop ellipse + subtle ground shadow line
    final haloPaint = Paint()..color = surface;
    canvas.drawCircle(Offset(cx, cy - 2 * scale), 38 * scale, haloPaint);

    final groundPaint = Paint()
      ..color = border.withValues(alpha: isDark ? 0.5 : 0.7)
      ..strokeWidth = 1.4 * scale
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(cx - 42 * scale, h * 0.90),
      Offset(cx + 42 * scale, h * 0.90),
      groundPaint,
    );

    // 2) Crisp editorial geometric sparkle accents (+ and tiny rings/dots)
    final accentPaint = Paint()
      ..color = muted.withValues(alpha: 0.75)
      ..strokeWidth = 1.3 * scale
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    void drawPlus(double x, double y, double r) {
      canvas.drawLine(Offset(x - r, y), Offset(x + r, y), accentPaint);
      canvas.drawLine(Offset(x, y - r), Offset(x, y + r), accentPaint);
    }

    drawPlus(w * 0.22, h * 0.24, 3.2 * scale);
    drawPlus(w * 0.80, h * 0.30, 2.6 * scale);
    canvas.drawCircle(
      Offset(w * 0.76, h * 0.16),
      2.3 * scale,
      accentPaint,
    );
    canvas.drawCircle(
      Offset(w * 0.19, h * 0.62),
      2.0 * scale,
      Paint()..color = muted.withValues(alpha: 0.45),
    );
    canvas.drawCircle(
      Offset(w * 0.84, h * 0.66),
      1.8 * scale,
      Paint()..color = muted.withValues(alpha: 0.55),
    );

    // 3) Subject line-art (Server glitch vs No Internet)
    final strokePaint = Paint()
      ..color = ink
      ..strokeWidth = 2.0 * scale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final mutedStrokePaint = Paint()
      ..color = muted
      ..strokeWidth = 1.7 * scale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final fillCardPaint = Paint()..color = background;
    final softFillPaint = Paint()
      ..color = ink.withValues(alpha: isDark ? 0.14 : 0.08);

    if (kind == AppErrorKind.offline) {
      // Minimalist editorial Cloud + disconnected Wi-Fi arcs + crisp slash
      final cloudPath = Path()
        ..moveTo(cx - 24 * scale, cy + 12 * scale)
        ..lineTo(cx + 22 * scale, cy + 12 * scale)
        ..arcToPoint(
          Offset(cx + 22 * scale, cy - 10 * scale),
          radius: Radius.circular(11 * scale),
          clockwise: false,
        )
        ..arcToPoint(
          Offset(cx - 4 * scale, cy - 18 * scale),
          radius: Radius.circular(15 * scale),
          clockwise: false,
        )
        ..arcToPoint(
          Offset(cx - 24 * scale, cy - 6 * scale),
          radius: Radius.circular(12 * scale),
          clockwise: false,
        )
        ..arcToPoint(
          Offset(cx - 24 * scale, cy + 12 * scale),
          radius: Radius.circular(9 * scale),
          clockwise: false,
        )
        ..close();

      canvas.drawPath(cloudPath, fillCardPaint);
      canvas.drawPath(cloudPath, strokePaint);

      // Inner muted signal waves
      final waveOrigin = Offset(cx, cy + 7 * scale);
      for (final radius in [8.5, 14.5]) {
        canvas.drawArc(
          Rect.fromCircle(center: waveOrigin, radius: radius * scale),
          -math.pi * 0.76,
          math.pi * 0.52,
          false,
          mutedStrokePaint,
        );
      }
      canvas.drawCircle(
        Offset(cx, cy + 5.5 * scale),
        1.8 * scale,
        Paint()..color = ink,
      );

      // Crisp diagonal disconnect slash with background knockout
      final slashStart = Offset(cx - 21 * scale, cy - 21 * scale);
      final slashEnd = Offset(cx + 21 * scale, cy + 20 * scale);
      canvas.drawLine(
        slashStart,
        slashEnd,
        Paint()
          ..color = background
          ..strokeWidth = 5.2 * scale
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(slashStart, slashEnd, strokePaint);
    } else {
      // Minimalist editorial Server Stack + detached cable + wrench repair badge
      final rackRect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx - 3 * scale, cy - 2 * scale),
          width: 48 * scale,
          height: 44 * scale,
        ),
        Radius.circular(10 * scale),
      );
      canvas.drawRRect(rackRect, fillCardPaint);
      canvas.drawRRect(rackRect, strokePaint);

      // Divider between upper & lower server blade
      canvas.drawLine(
        Offset(rackRect.left, cy - 2 * scale),
        Offset(rackRect.right, cy - 2 * scale),
        mutedStrokePaint,
      );

      // Top blade shaded strip & status dots
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            rackRect.left + 6 * scale,
            rackRect.top + 8 * scale,
            18 * scale,
            6 * scale,
          ),
          Radius.circular(3 * scale),
        ),
        softFillPaint,
      );
      canvas.drawCircle(
        Offset(rackRect.right - 9 * scale, rackRect.top + 11 * scale),
        2.0 * scale,
        Paint()..color = ink,
      );
      canvas.drawCircle(
        Offset(rackRect.right - 16 * scale, rackRect.top + 11 * scale),
        1.8 * scale,
        Paint()..color = muted,
      );

      // Bottom blade horizontal lines
      canvas.drawLine(
        Offset(rackRect.left + 8 * scale, cy + 9 * scale),
        Offset(rackRect.left + 24 * scale, cy + 9 * scale),
        mutedStrokePaint,
      );

      // Subtle detached cord loop curving off top-right (echoes editorial illustration)
      final cordPath = Path()
        ..moveTo(rackRect.right - 8 * scale, rackRect.top)
        ..cubicTo(
          rackRect.right - 4 * scale,
          rackRect.top - 14 * scale,
          rackRect.right + 14 * scale,
          rackRect.top - 12 * scale,
          rackRect.right + 10 * scale,
          rackRect.top - 2 * scale,
        );
      canvas.drawPath(cordPath, mutedStrokePaint);

      // Crisp overlapping exclamation/repair badge at bottom-right corner
      final badgeCenter = Offset(rackRect.right + 2 * scale, rackRect.bottom - 4 * scale);
      canvas.drawCircle(badgeCenter, 13.5 * scale, fillCardPaint);
      canvas.drawCircle(badgeCenter, 11.5 * scale, strokePaint);
      // Exclamation mark inside badge
      canvas.drawLine(
        Offset(badgeCenter.dx, badgeCenter.dy - 5.2 * scale),
        Offset(badgeCenter.dx, badgeCenter.dy + 0.8 * scale),
        strokePaint,
      );
      canvas.drawCircle(
        Offset(badgeCenter.dx, badgeCenter.dy + 4.8 * scale),
        1.3 * scale,
        Paint()..color = ink,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _EditorialErrorPainter oldDelegate) {
    return oldDelegate.kind != kind ||
        oldDelegate.isDark != isDark ||
        oldDelegate.ink != ink;
  }
}
