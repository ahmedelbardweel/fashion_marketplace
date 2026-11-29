import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fashion_marketplace/core/theme/app_theme.dart';
import 'package:fashion_marketplace/features/auth/presentation/screens/onboarding_screen.dart';

void main() {
  testWidgets(
    'onboarding displays 1) App idea, 2) Virtual Try-On, 3) Welcome with waving hand and Next/Start buttons',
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

      // Slide 1: الفكرة (App Idea) + زر التالي
      expect(find.text('كل متاجرك المفضلة في مكان واحد'), findsOneWidget);
      expect(find.text('التالي'), findsOneWidget);
      expect(find.text('تسجيل الدخول'), findsOneWidget);

      // Tap "التالي" to advance to Slide 2: التجربة (Virtual Try-On)
      await tester.tap(find.text('التالي'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('جرّب القطعة قبل ما تطلبها'), findsOneWidget);
      expect(find.text('التالي'), findsOneWidget);

      // Tap "التالي" to advance to Slide 3: مرحباً + إشارة الترحيب 👋 + ابدأ الآن
      await tester.tap(find.text('التالي'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('👋'), findsOneWidget);
      expect(find.text('مرحباً'), findsOneWidget);
      expect(find.text('ابدأ الآن'), findsOneWidget);

      // Tap "ابدأ الآن"
      await tester.tap(find.text('ابدأ الآن'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(finished, isTrue);
      expect(AppPreferences.initialOnboardingCompleted, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
