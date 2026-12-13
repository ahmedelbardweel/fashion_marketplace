import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:fashion_marketplace/core/network/network_guard.dart';

void main() {
  testWidgets('assistant response arriving after 36 seconds is delivered', (
    tester,
  ) async {
    const connectivity = MethodChannel(
      'dev.fluttercommunity.plus/connectivity',
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      connectivity,
      (_) async => ['wifi'],
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        connectivity,
        null,
      ),
    );
    final client = AppHttpClient(
      inner: MockClient((request) async {
        await Future<void>.delayed(const Duration(seconds: 36));
        return http.Response(
          '{"reply":"مرحبا"}',
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    addTearDown(client.close);
    http.StreamedResponse? received;
    Object? failure;
    final pending = client
        .send(
          http.Request(
            'POST',
            Uri.parse('https://example.test/functions/v1/assistant-chat'),
          ),
        )
        .then(
          (value) {
            received = value;
          },
          onError: (Object error) {
            failure = error;
          },
        );
    await tester.pump();
    await tester.pump(const Duration(seconds: 21));
    expect(failure, isNull);
    expect(received, isNull);
    await tester.pump(const Duration(seconds: 15));
    await tester.pump();
    expect(received, isNotNull);
    await pending;
    expect(failure, isNull);
    expect(received?.statusCode, 200);
  });
}
