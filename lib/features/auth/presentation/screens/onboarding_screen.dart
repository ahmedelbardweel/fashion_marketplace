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

/// Ultra-minimal 3-step first-launch personalization:
/// 1) هل أنت رجل أم امرأة؟ (Men's Blue / Women's Pink)
/// 2) اختر اللغة (العربية / English)
/// 3) اختر المظهر (فاتح / داكن)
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

    if (_isAuthenticated() && context.canPop()) {
      context.pop();
      return;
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
    final brandStyle = ref.watch(brandStyleProvider);
    final locale = ref.watch(appLocaleProvider);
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

                    // Top Bar: Back + 3-Segment Minimal Progress + Skip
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
                                  height: 3.5,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: filled
                                        ? AppColors.primary
                                        : AppColors.border,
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
                          width: 56,
                          child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: TextButton(
                              onPressed: AppHaptics.action(
                                () => unawaited(_completeAndNavigate()),
                              ),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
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
                                  fontWeight: AppFont.medium,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),

                    const Spacer(flex: 2),

                    // Clean Live-Tinted Logo (no clutter)
                    const Center(child: AppLogoMark(size: 56)),

                    const SizedBox(height: AppSpacing.xl),

                    // Single Clean Question + 2 Minimal Gray-Bordered Options
                    AnimatedSwitcher(
                      duration: AppMotion.normal,
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) => FadeTransition(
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
                        0 => _MinimalChoiceStep(
                          key: const ValueKey('step_gender'),
                          question: 'هل أنت رجل أم امرأة؟'.tr,
                          firstLabel: 'رجل'.tr,
                          firstSelected: brandStyle == AppBrandStyle.men,
                          onFirstTap: () {
                            ref.read(brandStyleProvider.notifier).state =
                                AppBrandStyle.men;
                          },
                          secondLabel: 'امرأة'.tr,
                          secondSelected: brandStyle == AppBrandStyle.women,
                          onSecondTap: () {
                            ref.read(brandStyleProvider.notifier).state =
                                AppBrandStyle.women;
                          },
                        ),
                        1 => _MinimalChoiceStep(
                          key: const ValueKey('step_language'),
                          question: 'اختر اللغة'.tr,
                          firstLabel: 'العربية',
                          firstSelected: locale.languageCode != 'en',
                          onFirstTap: () {
                            ref.read(appLocaleProvider.notifier).state =
                                const Locale('ar');
                          },
                          secondLabel: 'English',
                          secondSelected: locale.languageCode == 'en',
                          onSecondTap: () {
                            ref.read(appLocaleProvider.notifier).state =
                                const Locale('en');
                          },
                        ),
                        _ => _MinimalChoiceStep(
                          key: const ValueKey('step_theme'),
                          question: 'اختر المظهر'.tr,
                          firstLabel: 'فاتح'.tr,
                          firstSelected: themeMode != ThemeMode.dark,
                          onFirstTap: () {
                            ref.read(themeModeProvider.notifier).state =
                                ThemeMode.light;
                          },
                          secondLabel: 'داكن'.tr,
                          secondSelected: themeMode == ThemeMode.dark,
                          onSecondTap: () {
                            ref.read(themeModeProvider.notifier).state =
                                ThemeMode.dark;
                          },
                        ),
                      },
                    ),

                    const Spacer(flex: 3),

                    // Primary CTA Button ("التالي" -> "ابدأ الآن")
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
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

class _MinimalChoiceStep extends StatelessWidget {
  const _MinimalChoiceStep({
    super.key,
    required this.question,
    required this.firstLabel,
    required this.firstSelected,
    required this.onFirstTap,
    required this.secondLabel,
    required this.secondSelected,
    required this.onSecondTap,
  });

  final String question;
  final String firstLabel;
  final bool firstSelected;
  final VoidCallback onFirstTap;
  final String secondLabel;
  final bool secondSelected;
  final VoidCallback onSecondTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          question,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            fontWeight: AppFont.bold,
            color: AppColors.text,
            height: 1.3,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _MinimalOptionTile(
          label: firstLabel,
          selected: firstSelected,
          onTap: onFirstTap,
        ),
        const SizedBox(height: AppSpacing.sm),
        _MinimalOptionTile(
          label: secondLabel,
          selected: secondSelected,
          onTap: onSecondTap,
        ),
      ],
    );
  }
}

class _MinimalOptionTile extends StatelessWidget {
  const _MinimalOptionTile({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.surfaceAlt : AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadii.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.md),
        onTap: AppHaptics.action(onTap),
        child: AnimatedContainer(
          duration: AppMotion.fast,
          height: 54,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.md),
            border: Border.all(
              color: selected ? AppColors.textMuted : AppColors.border,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: selected ? AppFont.bold : AppFont.medium,
              color: AppColors.text,
            ),
          ),
        ),
      ),
    );
  }
}
