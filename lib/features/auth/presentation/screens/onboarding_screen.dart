import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_design.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/app_haptics.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../router/routes.dart';
import '../providers/auth_provider.dart';

/// Clean 3-step first-launch personalization wizard:
/// 1) Language (Arabic / English)
/// 2) Brand Colors & Logo (Men's Blue / Women's Fulla Pink)
/// 3) Appearance Theme (Light / Dark)
/// Then navigates straight to Login (`AppRoutes.login`).
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key, this.onFinished});

  final VoidCallback? onFinished;

  /// Kept as a no-op for backward compatibility with SplashScreen.
  static Future<void> warmUpInitialSlides(BuildContext context) async {}

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const int _totalSteps = 3;
  int _stepIndex = 0;

  bool _isAuthenticated() {
    try {
      return ref.read(authControllerProvider).isAuthenticated;
    } catch (_) {
      return false;
    }
  }

  Future<void> _completeAndNavigate() async {
    ref.read(onboardingCompletedProvider.notifier).state = true;
    await AppPreferences.setOnboardingCompleted(true);
    if (!mounted) return;

    if (widget.onFinished != null) {
      widget.onFinished!();
      return;
    }

    if (_isAuthenticated()) {
      if (context.canPop()) {
        context.pop();
        return;
      }
    }
    context.go(AppRoutes.login);
  }

  Future<void> _handleNext() async {
    if (_stepIndex < _totalSteps - 1) {
      setState(() => _stepIndex++);
      return;
    }
    await _completeAndNavigate();
  }

  void _handleBack() {
    if (_stepIndex > 0) {
      setState(() => _stepIndex--);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(appLocaleProvider);
    final brandStyle = ref.watch(brandStyleProvider);
    final themeMode = ref.watch(themeModeProvider);
    final isDark = themeMode == ThemeMode.dark;
    final isAuthenticated = _isAuthenticated();

    final isLast = _stepIndex == _totalSteps - 1;
    final primaryLabel = !isLast
        ? 'التالي'
        : (isAuthenticated ? 'حفظ والعودة' : 'ابدأ الآن');

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AuthDesign.maxFormWidth,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: AppSpacing.sm),

                    // 1) Top Bar: Back + 3-Segment Step Bar + Skip/Close
                    Row(
                      children: [
                        SizedBox(
                          width: 44,
                          height: 44,
                          child: _stepIndex > 0
                              ? IconButton(
                                  onPressed: AppHaptics.action(_handleBack),
                                  icon: Icon(
                                    AppIcons.back,
                                    color: AppColors.icon,
                                    size: 20,
                                  ),
                                  tooltip: 'رجوع'.tr,
                                )
                              : null,
                        ),
                        Expanded(
                          child: Row(
                            children: List.generate(_totalSteps, (i) {
                              final filled = i <= _stepIndex;
                              return Expanded(
                                child: AnimatedContainer(
                                  duration: AppMotion.fast,
                                  curve: AppMotion.curve,
                                  height: 4,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: filled
                                        ? AppColors.primary
                                        : AppColors.borderStrong,
                                    borderRadius: BorderRadius.circular(
                                      AppRadii.pill,
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                        SizedBox(
                          width: 60,
                          child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: TextButton(
                              onPressed: AppHaptics.action(
                                () => unawaited(_completeAndNavigate()),
                              ),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 6,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                foregroundColor: AppColors.textMuted,
                              ),
                              child: Text(
                                isAuthenticated ? 'إغلاق'.tr : 'تخطي'.tr,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: AppFont.semiBold,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),

                    // 2) Main Centered Setup Content
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.sm,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(height: AppSpacing.xs),

                            // Live Branded Logo Badge (updates live with Blue/Pink & Light/Dark)
                            Center(
                              child: AnimatedContainer(
                                duration: AppMotion.normal,
                                width: 68,
                                height: 68,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: AppColors.primarySoft,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: AppColors.primaryBorder,
                                    width: 1.4,
                                  ),
                                ),
                                child: const AppLogoMark(size: 42),
                              ),
                            ),

                            const SizedBox(height: AppSpacing.md),

                            // Step Content with Crisp Animated Transition
                            AnimatedSwitcher(
                              duration: AppMotion.normal,
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              transitionBuilder: (child, animation) =>
                                  FadeTransition(
                                    opacity: animation,
                                    child: SlideTransition(
                                      position: Tween<Offset>(
                                        begin: const Offset(0, 0.05),
                                        end: Offset.zero,
                                      ).animate(animation),
                                      child: child,
                                    ),
                                  ),
                              child: switch (_stepIndex) {
                                0 => _LanguageStepView(
                                  key: const ValueKey('setup_step_language'),
                                  locale: locale,
                                  onSelect: (next) {
                                    ref.read(appLocaleProvider.notifier).state =
                                        next;
                                  },
                                ),
                                1 => _BrandStyleStepView(
                                  key: const ValueKey('setup_step_brand'),
                                  brandStyle: brandStyle,
                                  isDark: isDark,
                                  onSelect: (next) {
                                    ref
                                            .read(brandStyleProvider.notifier)
                                            .state =
                                        next;
                                  },
                                ),
                                _ => _ThemeModeStepView(
                                  key: const ValueKey('setup_step_theme'),
                                  themeMode: themeMode,
                                  onSelect: (next) {
                                    ref.read(themeModeProvider.notifier).state =
                                        next;
                                  },
                                ),
                              },
                            ),
                          ],
                        ),
                      ),
                    ),

                    // 3) Pinned Primary Action Button
                    Padding(
                      padding: const EdgeInsets.only(
                        top: AppSpacing.xs,
                        bottom: AppSpacing.md,
                      ),
                      child: AppButton(
                        label: primaryLabel,
                        onPressed: () => unawaited(_handleNext()),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StepHeader extends StatelessWidget {
  const _StepHeader({
    required this.stepBadge,
    required this.title,
    required this.subtitle,
  });

  final String stepBadge;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: AppColors.primarySoft,
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(color: AppColors.primaryBorder),
          ),
          child: Text(
            stepBadge,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: AppFont.bold,
              color: AppColors.primaryDark,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            fontWeight: AppFont.extraBold,
            color: AppColors.text,
            height: 1.25,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            color: AppColors.textMuted,
            height: 1.5,
          ),
        ),
      ],
    );
  }
}

class _LanguageStepView extends StatelessWidget {
  const _LanguageStepView({
    super.key,
    required this.locale,
    required this.onSelect,
  });

  final Locale locale;
  final ValueChanged<Locale> onSelect;

  @override
  Widget build(BuildContext context) {
    final isAr = locale.languageCode != 'en';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StepHeader(
          stepBadge: '${'الخطوة'.tr} 1 / 3',
          title: 'اختر لغة التطبيق'.tr,
          subtitle: 'يمكنك تغيير اللغة لاحقاً من الإعدادات في أي وقت'.tr,
        ),
        const SizedBox(height: AppSpacing.md),
        _SetupOptionCard(
          selected: isAr,
          leading: _LanguageGlyphBadge(label: 'ع', selected: isAr),
          title: 'العربية',
          subtitle: 'اللغة الافتراضية للتطبيق (RTL)'.tr,
          onTap: () => onSelect(const Locale('ar')),
        ),
        const SizedBox(height: AppSpacing.sm),
        _SetupOptionCard(
          selected: !isAr,
          leading: _LanguageGlyphBadge(label: 'EN', selected: !isAr),
          title: 'English',
          subtitle: 'App interface in English (LTR)',
          onTap: () => onSelect(const Locale('en')),
        ),
      ],
    );
  }
}

class _LanguageGlyphBadge extends StatelessWidget {
  const _LanguageGlyphBadge({required this.label, required this.selected});

  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 46,
      height: 46,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: selected ? AppColors.primary : AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(AppRadii.md),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 16,
          fontWeight: AppFont.extraBold,
          color: selected ? AppColors.onPrimary : AppColors.text,
        ),
      ),
    );
  }
}

class _BrandStyleStepView extends StatelessWidget {
  const _BrandStyleStepView({
    super.key,
    required this.brandStyle,
    required this.isDark,
    required this.onSelect,
  });

  final AppBrandStyle brandStyle;
  final bool isDark;
  final ValueChanged<AppBrandStyle> onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StepHeader(
          stepBadge: '${'الخطوة'.tr} 2 / 3',
          title: 'تخصيص ألوان التصميم والشعار'.tr,
          subtitle:
              'اختر الطابع اللوني الذي يناسبك لتغيير ألوان التطبيق والشعار فوراً'
                  .tr,
        ),
        const SizedBox(height: AppSpacing.md),
        _BrandChoiceTile(
          style: AppBrandStyle.men,
          title: 'التصميم الرجالي'.tr,
          subtitle: 'ألوان زرقاء أنيقة مع شعار أزرق'.tr,
          selected: brandStyle == AppBrandStyle.men,
          isDark: isDark,
          onTap: () => onSelect(AppBrandStyle.men),
        ),
        const SizedBox(height: AppSpacing.sm),
        _BrandChoiceTile(
          style: AppBrandStyle.women,
          title: 'التصميم النسائي'.tr,
          subtitle: 'ألوان زهرية ناعمة مع شعار زهري'.tr,
          selected: brandStyle == AppBrandStyle.women,
          isDark: isDark,
          onTap: () => onSelect(AppBrandStyle.women),
        ),
      ],
    );
  }
}

class _BrandChoiceTile extends StatelessWidget {
  const _BrandChoiceTile({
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

    return _SetupOptionCard(
      selected: selected,
      accentOverride: accent,
      softOverride: soft,
      leading: Container(
        width: 46,
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppColors.surface : soft,
          borderRadius: BorderRadius.circular(AppRadii.md),
          border: Border.all(color: accent.withValues(alpha: 0.35)),
        ),
        child: AppLogoMark(size: 28, previewStyle: style),
      ),
      title: title,
      subtitle: subtitle,
      extra: Row(
        children: [
          for (var i = 0; i < swatches.length; i++) ...[
            Container(
              width: 13,
              height: 13,
              decoration: BoxDecoration(
                color: swatches[i],
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.surface, width: 1.2),
              ),
            ),
            if (i != swatches.length - 1) const SizedBox(width: 5),
          ],
        ],
      ),
      onTap: onTap,
    );
  }
}

class _ThemeModeStepView extends StatelessWidget {
  const _ThemeModeStepView({
    super.key,
    required this.themeMode,
    required this.onSelect,
  });

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onSelect;

  @override
  Widget build(BuildContext context) {
    final isLight = themeMode != ThemeMode.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StepHeader(
          stepBadge: '${'الخطوة'.tr} 3 / 3',
          title: 'اختر مظهر التطبيق'.tr,
          subtitle: 'جرّب الوضع الفاتح أو الليلي وشاهد التغيير مباشرة قبل البدء'
              .tr,
        ),
        const SizedBox(height: AppSpacing.md),
        _SetupOptionCard(
          selected: isLight,
          leading: Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFF6F7FB),
              borderRadius: BorderRadius.circular(AppRadii.md),
              border: Border.all(color: const Color(0xFFD6DAE4)),
            ),
            child: Icon(
              AppIcons.sun,
              size: 22,
              color: isLight ? AppColors.primary : const Color(0xFF1C1C1C),
            ),
          ),
          title: 'الوضع النهاري'.tr,
          subtitle: 'خلفية فاتحة ومريحة للإضاءة العالية'.tr,
          onTap: () => onSelect(ThemeMode.light),
        ),
        const SizedBox(height: AppSpacing.sm),
        _SetupOptionCard(
          selected: !isLight,
          leading: Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFF141414),
              borderRadius: BorderRadius.circular(AppRadii.md),
              border: Border.all(color: const Color(0xFF333333)),
            ),
            child: Icon(
              IconsaxPlusLinear.moon,
              size: 22,
              color: !isLight ? AppColors.primary : AppPalette.white,
            ),
          ),
          title: 'الوضع الليلي'.tr,
          subtitle: 'ألوان داكنة مريحة للعين في الإضاءة الخافتة'.tr,
          onTap: () => onSelect(ThemeMode.dark),
        ),
      ],
    );
  }
}

class _SetupOptionCard extends StatelessWidget {
  const _SetupOptionCard({
    required this.selected,
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.extra,
    this.accentOverride,
    this.softOverride,
  });

  final bool selected;
  final Widget leading;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? extra;
  final Color? accentOverride;
  final Color? softOverride;

  @override
  Widget build(BuildContext context) {
    final accent = accentOverride ?? AppColors.primary;
    final soft = softOverride ?? AppColors.primarySoft;

    return Material(
      color: selected ? soft : AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadii.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        onTap: AppHaptics.action(onTap),
        child: AnimatedContainer(
          duration: AppMotion.fast,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: 13,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.lg),
            border: Border.all(
              color: selected ? accent : AppColors.borderStrong,
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              leading,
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
                    if (extra != null) ...[
                      const SizedBox(height: 6),
                      extra!,
                    ],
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
