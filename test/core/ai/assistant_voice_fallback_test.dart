import 'package:fashion_marketplace/core/ai/assistant_voice.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_tts');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  test('reconnects Android speech once after service death', () async {
    int calls = 0, reconnects = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'getLanguages':
          return ['ar-JO'];
        case 'getVoices':
          return [];
        case 'getEngines':
          return ['com.google.android.tts'];
        case 'getDefaultEngine':
          return 'com.google.android.tts';
        case 'setEngine':
          reconnects++;
          return 1;
        case 'speak':
          if (++calls == 1) throw PlatformException(code: 'dead_service');
          return 1;
        default:
          return 1;
      }
    });
    final voice = DeviceAssistantVoice();
    expect(await voice.configure(false), isTrue);
    await voice.speak('أهلا');
    expect(reconnects, 1);
    expect(calls, 2);
  });

  test(
    'uses an alternative language when the TTS engine cannot list voices',
    () async {
      final attempts = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getLanguages') return ['en_US'];
        if (call.method == 'setLanguage') {
          attempts.add(call.arguments as String);
          return call.arguments == 'en-GB' ? 1 : 0;
        }
        if (call.method == 'getVoices') {
          throw PlatformException(code: 'UNAVAILABLE');
        }
        return 1;
      });
      expect(await DeviceAssistantVoice().configure(true), isTrue);
      expect(attempts, ['en-US', 'en-GB']);
    },
  );

  test('prefers installed offline speech over a network-only voice', () async {
    String? selected;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getLanguages') return [];
      if (call.method == 'getVoices') {
        return [
          {
            'name': 'neural network',
            'locale': 'ar-PS',
            'network_required': '1',
          },
          {'name': 'offline', 'locale': 'ar-JO', 'network_required': '0'},
        ];
      }
      if (call.method == 'setVoice') {
        selected = call.arguments['name'] as String;
      }
      return 1;
    });
    expect(await DeviceAssistantVoice().configure(false), isTrue);
    expect(selected, 'offline');
  });
}
