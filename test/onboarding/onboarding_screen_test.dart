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
    'minimal 3-step onboarding: 1) Man/Woman -> 2) Language -> 3) Light/Dark -> Login',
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

      // Step 1: هل أنت رجل أم امرأة؟ (no icons or cluttered text)
      expect(find.text('هل أنت رجل أم امرأة؟'), findsOneWidget);
      expect(find.text('رجل'), findsOneWidget);
      expect(find.text('امرأة'), findsOneWidget);
      expect(find.text('التالي'), findsOneWidget);

      await tester.tap(find.text('امرأة'));
      await tester.pumpAndSettle();
      expect(
        capturedRef.read(brandStyleProvider),
        equals(AppBrandStyle.women),
      );
      expect(AppColors.primary, equals(AppPalette.womenPrimary));

      // Step 2: اختر اللغة
      await tester.tap(find.text('التالي'));
      await tester.pumpAndSettle();
      expect(find.text('اختر اللغة'), findsOneWidget);
      expect(find.text('العربية'), findsOneWidget);
      expect(find.text('English'), findsOneWidget);

      // Step 3: اختر المظهر
      await tester.tap(find.text('التالي'));
      await tester.pumpAndSettle();
      expect(find.text('اختر المظهر'), findsOneWidget);
      expect(find.text('فاتح'), findsOneWidget);
      expect(find.text('داكن'), findsOneWidget);
      expect(find.text('ابدأ الآن'), findsOneWidget);

      await tester.tap(find.text('داكن'));
      await tester.pumpAndSettle();
      expect(capturedRef.read(themeModeProvider), equals(ThemeMode.dark));
      expect(AppColors.isDark, isTrue);

      // Finish -> Login
      await tester.tap(find.text('ابدأ الآن'));
      await tester.pumpAndSettle();
      expect(finished, isTrue);
      expect(AppPreferences.initialOnboardingCompleted, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
