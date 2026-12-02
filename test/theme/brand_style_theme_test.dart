import 'package:fashion_marketplace/core/theme/app_design.dart';
import 'package:fashion_marketplace/core/theme/app_theme.dart';
import 'package:fashion_marketplace/core/widgets/app_brand_style_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppColors.isDark = false;
    AppColors.brandStyle = AppBrandStyle.men;
    await AppPreferences.init();
  });

  tearDown(() {
    AppColors.isDark = false;
    AppColors.brandStyle = AppBrandStyle.men;
  });

  group('Men Blue & Women Fulla Pink Brand Style Theme', () {
    test('switches light/dark palette and logo gradients cleanly with zero turquoise', () async {
      // Men's Blue (default)
      expect(AppColors.brandStyle, equals(AppBrandStyle.men));
      expect(AppColors.primary, equals(AppPalette.menPrimary));
      expect(AppColors.primaryDark, equals(AppPalette.menPrimaryDark));
      expect(AppColors.primarySoft, equals(AppPalette.menPrimarySoft));
      expect(AppColors.primaryBorder, equals(AppPalette.menPrimaryBorder));
      expect(
        AppColors.logoGradientFor(),
        equals(AppPalette.menLogoGradientLight),
      );

      AppColors.isDark = true;
      expect(AppColors.primary, equals(AppPalette.menDarkPrimary));
      expect(
        AppColors.logoGradientFor(),
        equals(AppPalette.menLogoGradientDark),
      );

      // Persist Women's Fulla Pink and restore via AppPreferences.init()
      AppColors.isDark = false;
      await AppPreferences.setBrandStyle(AppBrandStyle.women);
      await AppPreferences.init();

      expect(AppPreferences.initialBrandStyle, equals(AppBrandStyle.women));
      expect(AppColors.brandStyle, equals(AppBrandStyle.women));
      expect(AppColors.primary, equals(AppPalette.womenPrimary));
      expect(AppColors.primaryDark, equals(AppPalette.womenPrimaryDark));
      expect(AppColors.primarySoft, equals(AppPalette.womenPrimarySoft));
      expect(AppColors.primaryBorder, equals(AppPalette.womenPrimaryBorder));
      expect(
        AppColors.logoGradientFor(dark: false),
        equals(AppPalette.womenLogoGradientLight),
      );
      expect(
        AppColors.logoGradientFor(dark: true),
        equals(AppPalette.womenLogoGradientDark),
      );

      AppColors.isDark = true;
      expect(AppColors.primary, equals(AppPalette.womenDarkPrimary));
    });

    testWidgets(
      'OnboardingBrandStyleSelector and showAppBrandStyleSheet switch theme live on 360x780 RTL',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        late WidgetRef capturedRef;
        await tester.pumpWidget(
          ProviderScope(
            child: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                final style = ref.watch(brandStyleProvider);
                AppColors.brandStyle = style;
                return MaterialApp(
                  theme: ThemeData(
                    colorScheme: ColorScheme.light(
                      primary: AppColors.primary,
                      onPrimary: AppColors.onPrimary,
                    ),
                  ),
                  home: Directionality(
                    textDirection: TextDirection.rtl,
                    child: Scaffold(
                      backgroundColor: Colors.black,
                      body: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const AppLogoMark(size: 48),
                          const SizedBox(height: 16),
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 16),
                            child: OnboardingBrandStyleSelector(),
                          ),
                          const SizedBox(height: 16),
                          Builder(
                            builder: (btnCtx) => ElevatedButton(
                              onPressed: () => showAppBrandStyleSheet(btnCtx),
                              child: const Text('فتح التخصيص'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(ShaderMask), findsAtLeastNWidgets(1));
        expect(capturedRef.read(brandStyleProvider), equals(AppBrandStyle.men));

        // Tap Women's pill on onboarding selector
        await tester.tap(find.text('نسائي'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          capturedRef.read(brandStyleProvider),
          equals(AppBrandStyle.women),
        );
        expect(AppColors.primary, equals(AppPalette.womenPrimary));

        // Open settings bottom sheet and switch back to Men's Blue
        await tester.tap(find.text('فتح التخصيص'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('التصميم الرجالي'), findsOneWidget);
        expect(find.text('التصميم النسائي'), findsOneWidget);

        await tester.tap(find.text('التصميم الرجالي'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(capturedRef.read(brandStyleProvider), equals(AppBrandStyle.men));
        expect(AppColors.primary, equals(AppPalette.menPrimary));
      },
    );
  });
}
