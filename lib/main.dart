import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'app.dart';
import 'core/ai/assistant_button.dart';
import 'config/supabase_config.dart';
import 'core/network/network_guard.dart';
import 'core/notifications/push_notification_service.dart';
import 'core/offline/background_preloader_service.dart';
import 'core/offline/local_database.dart';
import 'core/offline/network_monitor_service.dart';
import 'core/offline/offline_security_service.dart';
import 'core/offline/offline_sync_engine.dart';
import 'core/performance/app_performance_profile.dart';
import 'core/theme/app_design.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/screens/config_error_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Cap decoded ImageCache immediately before frame #1 and start the one-shot
  // adaptive low-end device governor so budget devices stay smooth & OOM-free.
  AppPerformanceProfile.instance.initialize();

  // Run only the tiny local prerequisites in parallel so Flutter renders
  // frame #1 immediately on both iOS & Android with zero launch lag.
  await Future.wait([
    AppPreferences.init(),
    LiquidGlassWidgets.initialize(),
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]),
    dotenv.load(fileName: '.env').catchError((_) {}),
  ]);

  final isDark = AppColors.isDark;
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarDividerColor: Colors.transparent,
    ),
  );

  try {
    if (!dotenv.isInitialized) {
      await dotenv.load(fileName: '.env');
    }
    // Fail fast on cold start if network interfaces are OFF so Supabase auth
    // initialization never stalls before SplashScreen renders.
    final hasInterface =
        await NetworkMonitorService.instance.hasNetworkInterface();
    if (!hasInterface) {
      NetworkMonitorService.instance.reportNetworkFailure();
    }
    AppHttpClient.startupMode = true;
    try {
      await SupabaseConfig.initialize();
    } finally {
      AppHttpClient.startupMode = false;
    }
  } catch (error) {
    runApp(
      ConfigErrorScreen(
        message: AppErrorMapper.message(
          error,
          fallback:
              'تعذر تشغيل التطبيق حالياً. تحقق من اتصالك بالإنترنت وأعد المحاولة.',
        ),
      ),
    );
    return;
  }

  // Register background FCM handler synchronously, then paint the UI first!
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

  runApp(
    LiquidGlassWidgets.wrap(
      theme: const GlassThemeData(style: GlassStyle.ios26),
      brightnessResolver: Theme.maybeBrightnessOf,
      child: const ProviderScope(child: FashionMarketplaceApp()),
    ),
  );

  // Defer all heavy local/network/push services until after frame #1 is queued
  // so nothing can ever block or stall the splash screen or initial feed.
  unawaited(_bootstrapBackgroundServices());
}

Future<void> _bootstrapBackgroundServices() async {
  // Yield briefly so Splash + first frame render cleanly with zero contention.
  await Future<void>.delayed(const Duration(milliseconds: 250));
  try {
    await Future.wait([
      OfflineSecurityService.instance.initialize().catchError((_) {}),
      LocalDatabase.instance.initialize().catchError((_) {}),
    ]);
  } catch (_) {}

  await Future<void>.delayed(const Duration(milliseconds: 500));
  unawaited(
    NetworkMonitorService.instance
        .initialize()
        .then((_) async {
          await OfflineSyncEngine.instance.initialize();
          // Delay silent full DB preload so active home feeds & images finish first.
          await Future<void>.delayed(const Duration(milliseconds: 1800));
          unawaited(BackgroundPreloaderService.instance.preloadAllSilently());
        })
        .catchError((_) {}),
  );

  await Future<void>.delayed(const Duration(milliseconds: 600));
  unawaited(
    PushNotificationService.instance
        .initialize()
        .timeout(const Duration(seconds: 6), onTimeout: () {})
        .catchError((_) {}),
  );
  unawaited(AssistantLauncher.downloadController.check());
}
