import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/app_design.dart';
import '../theme/app_theme.dart';
import '../utils/app_haptics.dart';
import 'app_bottom_sheet.dart';

/// Opens the unified Men's (Blue) / Women's (Fulla Pink) brand color & logo
/// customization bottom sheet used across Customer, Shop, and Admin settings.
Future<void> showAppBrandStyleSheet(BuildContext context) {
  return AppBottomSheet.show<void>(
    context: context,
    child: Consumer(
      builder: (sheetCtx, sheetRef, _) {
        final currentStyle = sheetRef.watch(brandStyleProvider);
        final isDark = sheetRef.watch(themeModeProvider) == ThemeMode.dark;
        return AppBottomSheetScaffold(
          title: 'تخصيص ألوان التصميم والشعار'.tr,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'اختر الطابع اللوني الذي يناسبك لتغيير ألوان التطبيق والشعار فوراً'
                    .tr,
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _BrandStyleOptionCard(
                style: AppBrandStyle.men,
                title: 'التصميم الرجالي'.tr,
                subtitle: 'ألوان زرقاء أنيقة مع شعار أزرق'.tr,
                selected: currentStyle == AppBrandStyle.men,
                isDark: isDark,
                onTap: () {
                  sheetRef.read(brandStyleProvider.notifier).state =
                      AppBrandStyle.men;
                  Navigator.of(sheetCtx).pop();
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              _BrandStyleOptionCard(
                style: AppBrandStyle.women,
                title: 'التصميم النسائي'.tr,
                subtitle: 'ألوان زهرية ناعمة مع شعار زهري'.tr,
                selected: currentStyle == AppBrandStyle.women,
                isDark: isDark,
                onTap: () {
                  sheetRef.read(brandStyleProvider.notifier).state =
                      AppBrandStyle.women;
                  Navigator.of(sheetCtx).pop();
                },
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _BrandStyleOptionCard extends StatelessWidget {
  const _BrandStyleOptionCard({
    required this.style,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  final AppBrandStyle style;
  final String title;
  final String subtitle;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.primaryFor(style, dark: isDark);
    final soft = AppColors.primarySoftFor(style, dark: isDark);
    final swatches = AppColors.logoGradientFor(style: style, dark: isDark);

    return Material(
      color: selected ? soft : AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadii.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        onTap: AppHaptics.action(onTap),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.lg),
            border: Border.all(
              color: selected ? accent : AppColors.borderStrong,
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? AppColors.surface : soft,
                  borderRadius: BorderRadius.circular(AppRadii.md),
                  border: Border.all(color: accent.withValues(alpha: 0.35)),
                ),
                child: AppLogoMark(size: 30, previewStyle: style),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: AppFont.bold,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        for (var i = 0; i < swatches.length; i++) ...[
                          Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: swatches[i],
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppColors.surface,
                                width: 1.2,
                              ),
                            ),
                          ),
                          if (i != swatches.length - 1)
                            const SizedBox(width: 5),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Icon(
                selected ? AppIcons.checkCircleFilled : AppIcons.radioUnchecked,
                size: 22,
                color: selected ? accent : AppColors.iconMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact glassmorphic Men's (Blue) / Women's (Fulla Pink) style selector
/// shown on the first-launch Onboarding screen so users personalize colors
/// and logo immediately before entering the app.
class OnboardingBrandStyleSelector extends ConsumerWidget {
  const OnboardingBrandStyleSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeStyle = ref.watch(brandStyleProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'اختر طابع التصميم والألوان'.tr,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            fontWeight: AppFont.semiBold,
            color: AppPalette.white.withValues(alpha: 0.78),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            Expanded(
              child: _OnboardingStylePill(
                style: AppBrandStyle.men,
                label: 'رجالي'.tr,
                selected: activeStyle == AppBrandStyle.men,
                onTap: () {
                  ref.read(brandStyleProvider.notifier).state =
                      AppBrandStyle.men;
                },
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _OnboardingStylePill(
                style: AppBrandStyle.women,
                label: 'نسائي'.tr,
                selected: activeStyle == AppBrandStyle.women,
                onTap: () {
                  ref.read(brandStyleProvider.notifier).state =
                      AppBrandStyle.women;
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _OnboardingStylePill extends StatelessWidget {
  const _OnboardingStylePill({
    required this.style,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final AppBrandStyle style;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.primaryFor(style, dark: true);
    return GestureDetector(
      onTap: AppHaptics.action(onTap),
      child: AnimatedContainer(
        duration: AppMotion.fast,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: 0.24)
              : Colors.white.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(AppRadii.md),
          border: Border.all(
            color: selected
                ? accent
                : Colors.white.withValues(alpha: 0.24),
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.92),
                shape: BoxShape.circle,
              ),
              child: AppLogoMark(size: 20, previewStyle: style),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: AppFont.bold,
                  color: AppPalette.white,
                ),
              ),
            ),
            if (selected) ...[
              const SizedBox(width: 6),
              Icon(
                AppIcons.checkCircleFilled,
                size: 16,
                color: accent,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
