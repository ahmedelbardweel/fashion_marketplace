import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/offline/network_monitor_service.dart';
import '../../../../core/theme/app_design.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../router/session_gate.dart';
import '../../../shop/presentation/providers/shop_providers.dart';
import '../../domain/models/user_role.dart';
import '../providers/auth_provider.dart';
import 'onboarding_screen.dart';

final splashCompletedProvider = StateProvider<bool>((ref) => false);

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  static const MethodChannel _nativeThemeChannel = MethodChannel(
    'fashion/app_theme',
  );

  late final AnimationController _shimmerController;

  Timer? _completionTimer;
  bool _warmedAssets = false;
  bool _completed = false;
  bool _nativeSplashReleased = false;

  bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  void _releaseAndroidNativeSplash() {
    if (!_isAndroid || _nativeSplashReleased) return;
    _nativeSplashReleased = true;
    unawaited(
      _nativeThemeChannel
          .invokeMethod<void>('releaseSplash')
          .catchError((_) {}),
    );
  }

  @override
  void initState() {
    super.initState();
    _shimmerController = AnimationController(
      vsync: this,
      duration: SkeletonDesign.duration,
    );

    if (!_isAndroid) {
      // iOS / others: show the shimmering INSHOW splash cleanly after frame #1.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _completed) return;
        _completionTimer = Timer(
          const Duration(milliseconds: 850),
          _markSplashDone,
        );
      });
    }

    // Check internet immediately and restore session in parallel.
    // On Android, native INSHOW splash already covered boot — enter immediately
    // as soon as session restoration completes (zero double-splash wait!).
    unawaited(_bootstrapFromSplash());
  }

  Future<void> _bootstrapFromSplash() async {
    final hasInterface =
        await NetworkMonitorService.instance.hasNetworkInterface();
    if (!hasInterface) {
      NetworkMonitorService.instance.reportNetworkFailure();
    } else {
      // Non-blocking reachability probe so dead Wi-Fi is detected quickly
      // without ever delaying entry past the splash.
      unawaited(
        NetworkMonitorService.instance
            .checkNow(force: true)
            .timeout(const Duration(seconds: 2), onTimeout: () => false),
      );
    }

    if (!mounted) return;
    await ref.read(authControllerProvider.notifier).restoreSession();
    if (!mounted) return;
    // Pre-warm the shop record while still on Splash so signed-in shop owners
    // jump straight to Shop Dashboard with zero Login flash.
    final restored = ref.read(authControllerProvider);
    if (restored.isAuthenticated && restored.user?.role == UserRole.shop) {
      ref.read(myShopProvider);
    }

    if (_isAndroid) {
      _markSplashDone();
    }
  }

  void _markSplashDone() {
    if (_completed || !mounted) return;
    _completed = true;
    _completionTimer?.cancel();
    ref.read(splashCompletedProvider.notifier).state = true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!MediaQuery.disableAnimationsOf(context) &&
        !_shimmerController.isAnimating) {
      unawaited(_shimmerController.repeat());
    }
    if (!_warmedAssets) {
      _warmedAssets = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (!ref.read(onboardingCompletedProvider)) {
          unawaited(OnboardingScreen.warmUpInitialSlides(context));
        }
      });
    }
  }

  @override
  void dispose() {
    // On Android, SplashScreen disposes the exact moment GoRouter replaces it
    // with the real destination route — release the native splash right after
    // the destination frame is queued so Flutter's Splash NEVER flashes!
    if (_isAndroid) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _releaseAndroidNativeSplash();
      });
    }
    _completionTimer?.cancel();
    _shimmerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gate = ref.watch(sessionGateProvider);
    final showShopRetry = gate.awaitingShop && gate.shopError != null;
    if (showShopRetry) {
      _releaseAndroidNativeSplash();
    }
    final reducedMotion = MediaQuery.disableAnimationsOf(context);

    return Scaffold(
      backgroundColor: SplashDesign.background,
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _shimmerController,
                  builder: (context, _) => InshowShimmerWordmark(
                    shimmerPhase: _shimmerController.value,
                    fontSize: 30,
                    letterSpacing: 6.5,
                    isComplete: reducedMotion,
                  ),
                ),
              ),
              if (showShopRetry) ...[
                const SizedBox(height: 24),
                Text(
                  'تعذر تحميل بيانات المحل'.tr,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: AppFont.semiBold,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => ref.invalidate(myShopProvider),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.text,
                    side: BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadii.button),
                    ),
                  ),
                  child: Text('إعادة المحاولة'.tr),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
