import 'package:fashion_marketplace/core/theme/app_design.dart';
import 'package:fashion_marketplace/core/theme/app_theme.dart';
import 'package:fashion_marketplace/features/auth/presentation/screens/onboarding_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppColors.isDark = false;
    AppColors.brandStyle = AppBrandStyle.men;
    AppLang.isEn = false;
    await AppPreferences.init();
  });

  tearDown(() {
    AppColors.isDark = false;
    AppColors.brandStyle = AppBrandStyle.men;
    AppLang.isEn = false;
  });

  testWidgets(
    '3-step personalization onboarding: 1) Language -> 2) Brand Colors -> 3) Theme -> Login',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var finished = false;
      late WidgetRef capturedRef;

      await tester.pumpWidget(
        ProviderScope(
          child: Consumer(
            builder: (context, ref, _) {
              capturedRef = ref;
              final locale = ref.watch(appLocaleProvider);
              final style = ref.watch(brandStyleProvider);
              final mode = ref.watch(themeModeProvider);
              AppColors.brandStyle = style;
              AppColors.isDark = mode == ThemeMode.dark;
              AppLang.isEn = locale.languageCode == 'en';
              return MaterialApp(
                home: Directionality(
                  textDirection: locale.languageCode == 'en'
                      ? TextDirection.ltr
                      : TextDirection.rtl,
                  child: OnboardingScreen(onFinished: () => finished = true),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Step 1: Language selection
      expect(find.text('اختر لغة التطبيق'), findsOneWidget);
      expect(find.text('العربية'), findsOneWidget);
      expect(find.text('English'), findsOneWidget);
      expect(find.text('التالي'), findsOneWidget);

      // Keep Arabic and advance to Step 2: Colors & Logo
      await tester.tap(find.text('التالي'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('تخصيص ألوان التصميم والشعار'), findsOneWidget);
      expect(find.text('التصميم الرجالي'), findsOneWidget);
      expect(find.text('التصميم النسائي'), findsOneWidget);

      // Select Women's Fulla Pink live
      await tester.tap(find.text('التصميم النسائي'));
      await tester.pumpAndSettle();
      expect(
        capturedRef.read(brandStyleProvider),
        equals(AppBrandStyle.women),
      );
      expect(AppColors.primary, equals(AppPalette.womenPrimary));

      // Advance to Step 3: Light / Dark Theme
      await tester.tap(find.text('التالي'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('اختر مظهر التطبيق'), findsOneWidget);
      expect(find.text('الوضع النهاري'), findsOneWidget);
      expect(find.text('الوضع الليلي'), findsOneWidget);
      expect(find.text('ابدأ الآن'), findsOneWidget);

      // Toggle Dark Mode live
      await tester.tap(find.text('الوضع الليلي'));
      await tester.pumpAndSettle();
      expect(capturedRef.read(themeModeProvider), equals(ThemeMode.dark));
      expect(AppColors.isDark, isTrue);

      // Finish and confirm completion state
      await tester.tap(find.text('ابدأ الآن'));
      await tester.pumpAndSettle();
      expect(finished, isTrue);
      expect(AppPreferences.initialOnboardingCompleted, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
