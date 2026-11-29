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

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key, this.onFinished});

  final VoidCallback? onFinished;

  /// Pre-decodes the initial onboarding hero images into [ImageCache] so the
  /// first slide opens with zero decode jank.
  static Future<void> warmUpInitialSlides(BuildContext context) async {
    for (var i = 0; i < 2 && i < _heroSlides.length; i++) {
      if (!context.mounted) return;
      try {
        await precacheImage(AssetImage(_heroSlides[i].assetPath), context);
      } catch (_) {
        // Ignore decode errors during pre-warm; Image widget handles fallback.
      }
    }
  }

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  int _stepIndex = 0;
  late final PageController _pageController;
  bool _precacheStarted = false;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_precacheStarted) {
      _precacheStarted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_precacheSlidesSequentially());
        }
      });
    }
  }

  Future<void> _precacheSlidesSequentially() async {
    for (var i = 0; i < _heroSlides.length; i++) {
      if (!mounted) return;
      try {
        await precacheImage(AssetImage(_heroSlides[i].assetPath), context);
      } catch (_) {}
      await Future<void>.delayed(Duration.zero);
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  static int get _totalPages => _heroSlides.length;

  bool _isAuthenticated() {
    try {
      return ref.watch(authControllerProvider).status ==
          AuthStatus.authenticated;
    } catch (_) {
      return false;
    }
  }

  Future<void> _navigateAfterFinish(String unauthenticatedRoute) async {
    ref.read(onboardingCompletedProvider.notifier).state = true;
    unawaited(AppPreferences.setOnboardingCompleted(true));
    if (!mounted) return;
    if (widget.onFinished != null) {
      widget.onFinished!();
      return;
    }
    try {
      final auth = ref.read(authControllerProvider);
      if (auth.status == AuthStatus.authenticated) {
        if (context.canPop()) {
          context.pop();
        } else if (auth.user != null) {
          context.go(AppRoutes.homeForRole(auth.user!.role.name));
        } else {
          context.go(AppRoutes.login);
        }
        return;
      }
    } catch (_) {}
    context.go(unauthenticatedRoute);
  }

  Future<void> _handleGetStarted() => _navigateAfterFinish(AppRoutes.register);

  Future<void> _handleLogin() => _navigateAfterFinish(AppRoutes.login);

  @override
  Widget build(BuildContext context) {
    final isAuthenticated = _isAuthenticated();
    final totalPages = _totalPages;
    final currentSlide = _heroSlides[_stepIndex];

    final primaryLabel = isAuthenticated ? 'تم'.tr : 'ابدأ الآن'.tr;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppPalette.ink,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // 1) Full-screen swipeable editorial background photos
            RepaintBoundary(
              child: PageView.builder(
                controller: _pageController,
                physics: const BouncingScrollPhysics(),
                itemCount: totalPages,
                onPageChanged: (index) => setState(() => _stepIndex = index),
                itemBuilder: (context, index) {
                  return _HeroSlideBackground(
                    key: ValueKey('onboarding_hero_$index'),
                    slide: _heroSlides[index],
                  );
                },
              ),
            ),

            // 2) Bottom editorial gradient overlay so text & brand buttons stand out
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.42, 0.72, 1.0],
                    colors: [
                      Colors.black.withValues(alpha: 0.14),
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.62),
                      Colors.black.withValues(alpha: 0.88),
                    ],
                  ),
                ),
              ),
            ),

            // 3) Foreground content (Title, Subtitle, Page Indicator, Brand CTA, Login link)
            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AuthDesign.maxFormWidth,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (isAuthenticated)
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.xs),
                            child: Align(
                              alignment: AlignmentDirectional.topEnd,
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: AppPalette.white,
                                  backgroundColor: Colors.black.withValues(
                                    alpha: 0.28,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 6,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                      AppRadii.pill,
                                    ),
                                  ),
                                ),
                                onPressed: AppHaptics.action(
                                  _handleGetStarted,
                                ),
                                child: Text(
                                  'إغلاق'.tr,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: AppFont.bold,
                                    color: AppPalette.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        const Spacer(),

                        // Animated Title & Subtitle for current slide
                        IgnorePointer(
                          child: AnimatedSwitcher(
                            duration: AppMotion.normal,
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) {
                              return FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(0, 0.10),
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: child,
                                ),
                              );
                            },
                            child: Column(
                              key: ValueKey('onboarding_copy_$_stepIndex'),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  currentSlide.title.tr,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 27,
                                    fontWeight: AppFont.extraBold,
                                    color: AppPalette.white,
                                    height: 1.22,
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.sm,
                                  ),
                                  child: Text(
                                    currentSlide.description.tr,
                                    textAlign: TextAlign.center,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: AppFont.medium,
                                      color: AppPalette.white.withValues(
                                        alpha: 0.86,
                                      ),
                                      height: 1.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(height: AppSpacing.lg),

                        // Connected dots / pill indicator matching the reference design
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(totalPages, (i) {
                            final active = i == _stepIndex;
                            return GestureDetector(
                              onTap: AppHaptics.action(() {
                                _pageController.animateToPage(
                                  i,
                                  duration: AppMotion.normal,
                                  curve: AppMotion.curve,
                                );
                              }),
                              child: AnimatedContainer(
                                duration: AppMotion.fast,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 3.5,
                                ),
                                width: active ? 22 : 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: active
                                      ? AppColors.primary
                                      : AppPalette.white.withValues(
                                          alpha: 0.45,
                                        ),
                                  borderRadius: BorderRadius.circular(
                                    AppRadii.pill,
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),

                        const SizedBox(height: AppSpacing.lg),

                        // Primary CTA Button in our brand identity (AppButton)
                        AppButton(
                          label: primaryLabel,
                          onPressed: _handleGetStarted,
                        ),

                        const SizedBox(height: AppSpacing.sm),

                        // Bottom "Login" text button
                        if (!isAuthenticated)
                          Center(
                            child: TextButton(
                              onPressed: AppHaptics.action(_handleLogin),
                              style: TextButton.styleFrom(
                                foregroundColor: AppPalette.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.md,
                                  vertical: AppSpacing.xs,
                                ),
                              ),
                              child: Text(
                                'تسجيل الدخول'.tr,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: AppFont.bold,
                                  color: AppPalette.white,
                                ),
                              ),
                            ),
                          ),

                        const SizedBox(height: AppSpacing.md),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroSlideData {
  const _HeroSlideData({
    required this.assetPath,
    required this.title,
    required this.description,
    this.alignment = Alignment.topCenter,
  });

  final String assetPath;
  final String title;
  final String description;
  final Alignment alignment;
}

const List<_HeroSlideData> _heroSlides = [
  _HeroSlideData(
    assetPath: 'assets/images/onboarding/onboarding_hero_1.jpg',
    title: 'اكتشف أحدث صيحات الموضة',
    description:
        'واكب عالم الأزياء مع أحدث الإطلالات المختارة خصيصاً لك من أفضل المتاجر المعتمدة.',
    alignment: Alignment.topCenter,
  ),
  _HeroSlideData(
    assetPath: 'assets/images/onboarding/onboarding_hero_2.jpg',
    title: 'إطلالات عصرية بلمسة متفرّدة',
    description:
        'تصفّح أحدث التشكيلات والإصدارات الحصرية وجرّبها مباشرة بالكاميرا قبل الشراء.',
    alignment: Alignment.topCenter,
  ),
  _HeroSlideData(
    assetPath: 'assets/images/onboarding/onboarding_hero_3.jpg',
    title: 'تأنّق بكل ثقة ومتعة',
    description:
        'اختر مقاسك ولونك المفضّل واطلب بسهولة مع متابعة فورية لطلبك حتى باب بيتك.',
    alignment: Alignment.center,
  ),
];

class _HeroSlideBackground extends StatelessWidget {
  const _HeroSlideBackground({super.key, required this.slide});

  final _HeroSlideData slide;

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: Image.asset(
        slide.assetPath,
        fit: BoxFit.cover,
        alignment: slide.alignment,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppPalette.primary, AppPalette.ink],
            ),
          ),
        ),
      ),
    );
  }
}
