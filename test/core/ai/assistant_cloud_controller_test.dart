import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:fashion_marketplace/core/ai/assistant_catalog.dart';
import 'package:fashion_marketplace/core/ai/assistant_cloud.dart';
import 'package:fashion_marketplace/core/ai/assistant_controller.dart';
import 'package:fashion_marketplace/core/ai/assistant_intent.dart';
import 'package:fashion_marketplace/core/ai/assistant_model.dart';
import 'package:fashion_marketplace/core/ai/assistant_voice.dart';
import 'package:fashion_marketplace/features/customer/domain/models/customer_product.dart';

class FakeLocalModel implements AssistantModel {
  int calls = 0;
  @override
  Future<void> load() async {
    calls++;
  }

  @override
  Future<AssistantIntent> understand(
    String text, {
    AssistantIntent? previous,
    List<Map<String, String>> history = const [],
    required List<String> results,
    required bool hasSelection,
    bool quickMode = false,
  }) async {
    calls++;
    throw StateError('Cloud mode must never invoke local understanding');
  }

  @override
  Stream<String> reply(
    String request, {
    required List<Map<String, String>> history,
    required bool english,
    required String facts,
  }) => throw StateError('Unexpected local reply');
  @override
  void cancel() {}
  @override
  Future<void> close() async {}
}

class FakeCatalog implements AssistantCatalogReader {
  @override
  Future<List<CustomerProduct>> search(AssistantIntent intent) async =>
      throw StateError('No local queries');
  @override
  Future<CustomerProduct?> details(String productId) async =>
      throw StateError('No local queries');
}

class FakeVoice implements AssistantVoice {
  final spoken = <String>[];
  @override
  Future<bool> configure(bool english) async => true;
  @override
  Future<void> speak(String text) async {
    spoken.add(text);
  }

  @override
  Future<void> stopListening() async {}
  @override
  Future<void> stopSpeaking() async {}
  @override
  Future<void> close() async {}
  @override
  Future<void> listen({
    required bool english,
    required void Function(String, bool) onResult,
    required void Function(String) onStatus,
    required void Function(String) onError,
  }) async {}
}

class FakeCloud implements AssistantCloudConversation {
  final histories = <List<Map<String, String>>>[];
  final ids = <List<String>>[];
  final requests = <String>[];
  CloudConversationReply reply = const CloudConversationReply(
    text: 'شو الميزانية اللي بتناسبك؟',
  );
  Completer<CloudConversationReply>? pending;
  String? failure;
  @override
  Future<CloudConversationReply> send({
    required String message,
    required List<Map<String, String>> history,
    required List<String> productIds,
    required String? selectedId,
    required bool english,
  }) async {
    requests.add(message);
    histories.add(history.map((m) => Map<String, String>.from(m)).toList());
    ids.add(List<String>.from(productIds));
    if (failure != null) throw AssistantCloudException(failure!);
    return pending == null ? reply : pending!.future;
  }
}

void main() {
  late AssistantController controller;
  late FakeLocalModel local;
  late FakeCloud cloud;
  late FakeVoice voice;
  setUp(() async {
    local = FakeLocalModel();
    cloud = FakeCloud();
    voice = FakeVoice();
    controller = AssistantController(
      model: local,
      catalog: FakeCatalog(),
      voice: voice,
      english: false,
      cloud: cloud,
    );
    await controller.initialize();
  });
  tearDown(() {
    if (!controller.isDisposed) controller.dispose();
  });

  test(
    'natural follow-ups reach cloud with history and replies are spoken',
    () async {
      await controller.send('بدي اشي للبرد');
      await controller.send('مش غالي، بحدود المية وخمسين');
      expect(local.calls, 0);
      expect(cloud.histories.last.map((m) => m['role']), ['user', 'model']);
      expect(cloud.histories.last.first['text'], 'بدي اشي للبرد');
      expect(voice.spoken.length, 2);
      expect(controller.state, ConversationState.ready);
    },
  );
  test('free quota failures do not fall back to keyword/local model', () async {
    cloud.failure = 'quota_exceeded';
    await controller.send('بدي جاكيت أسود');
    expect(local.calls, 0);
    expect(voice.spoken, isEmpty);
    expect(controller.error, contains('حدود الاستخدام'));
    expect(controller.state, ConversationState.ready);
  });
  test('interrupted request cannot append or speak a late reply', () async {
    cloud.pending = Completer<CloudConversationReply>();
    final request = controller.send('ورجيني منتجات');
    await Future<void>.delayed(Duration.zero);
    await controller.interrupt();
    cloud.pending!.complete(const CloudConversationReply(text: 'late result'));
    await request;
    expect(voice.spoken, isEmpty);
    expect(controller.messages.where((m) => !m.isUser), isEmpty);
  });
  test('reset clears cloud context and product references', () async {
    await controller.send('بدي جاكيت');
    await controller.resetConversation();
    await controller.send('مرحبا');
    expect(cloud.histories.last, isEmpty);
    expect(cloud.ids.last, isEmpty);
  });
  test('long spoken answers are chunked without losing their ending', () async {
    final text = List.filled(350, 'تفاصيل').join(' ');
    cloud.reply = CloudConversationReply(text: text);
    await controller.send('اشرحلي الخيارات');
    expect(voice.spoken.length, greaterThan(1));
    expect(voice.spoken.join(' '), text);
  });
  test(
    'protected local facts are spoken but excluded from subsequent cloud history',
    () async {
      final product = CustomerProduct.fromMap({
        'id': 'product',
        'name': 'PRIVATE-DRAFT',
        'price': 120,
        'details': {'material': 'PRIVATE-MATERIAL'},
        'status': 'draft',
      });
      cloud.reply = CloudConversationReply(
        text: 'عرضت التفاصيل عندك.',
        selected: product,
        selectedChanged: true,
        privateFacts: true,
      );
      await controller.send('تفاصيل المنتج');
      expect(voice.spoken.last, contains('PRIVATE-MATERIAL'));
      cloud.reply = const CloudConversationReply(text: 'تفضل');
      await controller.send('شكرًا');
      expect(cloud.histories.last.toString(), isNot(contains('PRIVATE')));
    },
  );
}
