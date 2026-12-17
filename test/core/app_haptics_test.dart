import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fashion_marketplace/core/widgets/global_haptics_host.dart';
import 'package:fashion_marketplace/core/widgets/haptic_settings_row.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:fashion_marketplace/core/widgets/app_button.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('fashion/haptics');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];
  setUp(() {
    messenger.setMockMethodCallHandler(channel, (call) async => false);
    AppHaptics.resetThrottle();
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            calls.add(call.arguments as String);
          }
          return null;
        });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });
  test('saved settings suppress muted cues including automatic taps', () async {
    SharedPreferences.setMockInitialValues({});
    await AppHaptics.init();
    await AppHaptics.configure(
      strength: HapticStrength.strong,
      toggle: HapticGroup.selection,
    );
    await AppHaptics.init();
    expect(AppHaptics.strength, HapticStrength.strong);
    expect(AppHaptics.active(HapticGroup.selection), isFalse);
    AppHaptics.automatic(false);
    AppHaptics.selection();
    await Future<void>.delayed(Duration.zero);
    expect(calls, isEmpty);
    await AppHaptics.configure(enabled: false);
    AppHaptics.success();
    await Future<void>.delayed(Duration.zero);
    expect(calls, isEmpty);
    SharedPreferences.setMockInitialValues({});
    await AppHaptics.init();
  });
  testWidgets('settings sheet toggles feedback and previews intensity', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: GlobalHapticsHost(child: HapticSettingsRow())),
      ),
    );
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
    expect(find.byType(SwitchListTile), findsNWidgets(5));
    calls.clear();
    AppHaptics.resetThrottle();
    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pumpAndSettle();
    expect(AppHaptics.enabled, isFalse);
    expect(calls, isEmpty);
    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pumpAndSettle();
    AppHaptics.resetThrottle();
    calls.clear();
    await tester.tap(find.byIcon(Icons.vibration));
    await tester.pumpAndSettle();
    expect(calls, ['HapticFeedbackType.mediumImpact']);
  });
  testWidgets(
    'manual page settling ticks once, automatic movement stays silent',
    (tester) async {
      final controller = PageController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: GlobalHapticsHost(
            child: PageView(
              controller: controller,
              children: const [SizedBox.expand(), SizedBox.expand()],
            ),
          ),
        ),
      );
      controller.jumpToPage(1);
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      await tester.drag(find.byType(PageView), const Offset(650, 0));
      await tester.pumpAndSettle();
      expect(calls, ['HapticFeedbackType.selectionClick']);
    },
  );
  test('transient channel errors fall back once and retry next time', () async {
    var count = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (++count == 1) throw PlatformException(code: 'unavailable');
      return true;
    });
    AppHaptics.tap();
    await Future<void>.delayed(Duration.zero);
    AppHaptics.resetThrottle();
    AppHaptics.tap();
    await Future<void>.delayed(Duration.zero);
    expect(count, 2);
    expect(calls, ['HapticFeedbackType.lightImpact']);
  });
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    test('one native call including first touch on $platform', () async {
      debugDefaultTargetPlatformOverride = platform;
      final native = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        native.add(call.method);
        expect(call.arguments, 'balanced');
        return true;
      });
      AppHaptics.automatic(false);
      AppHaptics.tap();
      AppHaptics.play(HapticCue.cart);
      AppHaptics.success();
      await Future<void>.delayed(Duration.zero);
      AppHaptics.success();
      await Future<void>.delayed(Duration.zero);
      expect(native, ['cart']);
      expect(calls, isEmpty);
    });
    test('native tap and result patterns on $platform', () async {
      debugDefaultTargetPlatformOverride = platform;
      var actions = 0;
      AppHaptics.action(() => actions++)!();
      AppHaptics.action(() => actions++)!();
      AppHaptics.success();
      await Future<void>.delayed(Duration.zero);
      expect(actions, 2);
      expect(calls, ['HapticFeedbackType.mediumImpact']);
      AppHaptics.resetThrottle();
      String? selected;
      AppHaptics.change<String>((v) => selected = v)!('M');
      AppHaptics.error();
      await Future<void>.delayed(Duration.zero);
      expect(selected, 'M');
      expect(calls.sublist(1), ['HapticFeedbackType.heavyImpact']);
    });
  }
  test('disabled callbacks remain null and desktop does not vibrate', () async {
    expect(AppHaptics.action(null), isNull);
    expect(AppHaptics.change<String>(null), isNull);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    var called = false;
    AppHaptics.action(() => called = true)!();
    await Future<void>.delayed(Duration.zero);
    expect(called, isTrue);
    expect(calls, isEmpty);
  });
  test(
    'unavailable haptics never prevent the action and async refresh is awaited',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            SystemChannels.platform,
            (_) async => throw PlatformException(code: 'unavailable'),
          );
      var called = false;
      await AppHaptics.refresh(() async {
        await Future<void>.delayed(Duration.zero);
        called = true;
      })();
      expect(called, isTrue);
    },
  );
  testWidgets(
    'shared buttons vibrate once and loading buttons do not vibrate',
    (tester) async {
      var actions = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppButton(label: 'حفظ', onPressed: () => actions++),
          ),
        ),
      );
      await tester.tap(find.text('حفظ'));
      await tester.pump();
      expect(actions, 1);
      expect(calls, ['HapticFeedbackType.lightImpact']);
      AppHaptics.resetThrottle();
      calls.clear();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppButton(
              label: 'حفظ',
              isLoading: true,
              onPressed: () => actions++,
            ),
          ),
        ),
      );
      await tester.tap(find.text('حفظ'), warnIfMissed: false);
      await tester.pump();
      expect(actions, 1);
      expect(calls, isEmpty);
    },
  );
}
