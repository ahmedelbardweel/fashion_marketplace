import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_design.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/app_haptics.dart';
import '../../../../core/widgets/app_brand_style_sheet.dart';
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

  Future<void> _handlePrimaryAction() async {
    if (_stepIndex < _totalPages - 1) {
      await _pageController.nextPage(
        duration: AppMotion.normal,
        curve: AppMotion.curve,
      );
      return;
    }
    await _navigateAfterFinish(AppRoutes.register);
  }

  Future<void> _handleLogin() => _navigateAfterFinish(AppRoutes.login);

  @override
  Widget build(BuildContext context) {
    ref.watch(brandStyleProvider);
    final isAuthenticated = _isAuthenticated();
    final totalPages = _totalPages;
    final isLast = _stepIndex == totalPages - 1;
    final currentSlide = _heroSlides[_stepIndex];

    final primaryLabel = !isLast
        ? 'التالي'.tr
        : (isAuthenticated ? 'تم'.tr : 'ابدأ الآن'.tr);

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
                    stops: const [0.0, 0.38, 0.70, 1.0],
                    colors: [
                      Colors.black.withValues(alpha: 0.16),
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.64),
                      Colors.black.withValues(alpha: 0.90),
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
                                  () => _navigateAfterFinish(AppRoutes.login),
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

                        // Animated Title & Subtitle (with waving hand on welcome slide 3)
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
                                if (currentSlide.isWelcomeFinale) ...[
                                  const _WavingHandGreetingBadge(),
                                  const SizedBox(height: AppSpacing.sm),
                                ],
                                Text(
                                  currentSlide.title.tr,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: currentSlide.isWelcomeFinale
                                        ? 34
                                        : 26,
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

                        const SizedBox(height: AppSpacing.md),

                        // Men's (Blue) / Women's (Fulla Pink) Live Style Selector
                        const OnboardingBrandStyleSelector(),

                        const SizedBox(height: AppSpacing.md),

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

                        // Primary CTA Button ("التالي" on slides 1-2, "ابدأ الآن" on slide 3)
                        AppButton(
                          label: primaryLabel,
                          onPressed: _handlePrimaryAction,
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
    this.isWelcomeFinale = false,
  });

  final String assetPath;
  final String title;
  final String description;
  final Alignment alignment;
  final bool isWelcomeFinale;
}

const List<_HeroSlideData> _heroSlides = [
  // 1) الفكرة (App Idea)
  _HeroSlideData(
    assetPath: 'assets/images/onboarding/onboarding_hero_1.jpg',
    title: 'كل متاجرك المفضلة في مكان واحد',
    description:
        'تصفح أزياء المتاجر المعتمدة حسب القسم والنوع، واستخدم الفلاتر للوصول للمقاس والسعر المناسب بسهولة.',
    alignment: Alignment.topCenter,
  ),
  // 2) التجربة (Virtual Camera Try-On)
  _HeroSlideData(
    assetPath: 'assets/images/onboarding/onboarding_hero_2.jpg',
    title: 'جرّب القطعة قبل ما تطلبها',
    description:
        'افتح الكاميرا من مكانك، اختر منطقة اللبس المناسبة، وشاهد كيف تبدو القطعة عليك مباشرة قبل الشراء.',
    alignment: Alignment.topCenter,
  ),
  // 3) مرحباً (Welcome Finale with Waving Hand)
  _HeroSlideData(
    assetPath: 'assets/images/onboarding/onboarding_hero_3.jpg',
    title: 'مرحباً',
    description: 'جاهز لتجربة تسوق أزياء مختلفة؟ ابدأ رحلتك معنا الآن.',
    alignment: Alignment.center,
    isWelcomeFinale: true,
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
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.primary, AppPalette.ink],
            ),
          ),
        ),
      ),
    );
  }
}

class _WavingHandGreetingBadge extends StatefulWidget {
  const _WavingHandGreetingBadge();

  @override
  State<_WavingHandGreetingBadge> createState() =>
      _WavingHandGreetingBadgeState();
}

class _WavingHandGreetingBadgeState extends State<_WavingHandGreetingBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveController;

  @override
  void initState() {
    super.initState();
    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _waveController.stop();
    } else if (!_waveController.isAnimating) {
      _waveController.repeat();
    }
  }

  @override
  void dispose() {
    _waveController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _waveController,
        builder: (context, child) {
          final wt = _waveController.value;
          final activeWave = wt < 0.72
              ? math.sin((wt / 0.72) * math.pi * 4)
              : 0.0;
          return Transform.rotate(
            angle: activeWave * 0.26,
            alignment: const Alignment(0.25, 0.70),
            child: child,
          );
        },
        child: const Text(
          '👋',
          style: TextStyle(fontSize: 64),
        ),
      ),
    );
  }
}
