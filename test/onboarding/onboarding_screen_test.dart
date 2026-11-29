import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fashion_marketplace/core/theme/app_theme.dart';
import 'package:fashion_marketplace/features/auth/presentation/screens/onboarding_screen.dart';

void main() {
  testWidgets(
    'onboarding displays 3 editorial hero slides with brand Get Started and Login actions without overflow',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var finished = false;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: OnboardingScreen(onFinished: () => finished = true),
            ),
          ),
        ),
      );

      // Slide 1
      expect(find.text('اكتشف أحدث صيحات الموضة'), findsOneWidget);
      expect(find.text('ابدأ الآن'), findsOneWidget);
      expect(find.text('تسجيل الدخول'), findsOneWidget);

      // Swipe to Slide 2 (in RTL, dragging right advances to the next page)
      await tester.drag(find.byType(PageView), const Offset(260, 0));
      await tester.pumpAndSettle();
      expect(find.text('إطلالات عصرية بلمسة متفرّدة'), findsOneWidget);

      // Swipe to Slide 3
      await tester.drag(find.byType(PageView), const Offset(260, 0));
      await tester.pumpAndSettle();
      expect(find.text('تأنّق بكل ثقة ومتعة'), findsOneWidget);

      // Tap Get Started
      await tester.tap(find.text('ابدأ الآن'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(finished, isTrue);
      expect(AppPreferences.initialOnboardingCompleted, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
