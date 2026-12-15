import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fashion_marketplace/core/ai/assistant_vocabulary.dart';
import 'package:fashion_marketplace/core/ai/assistant_controller.dart';
import 'package:fashion_marketplace/core/ai/assistant_intent.dart';
import 'package:fashion_marketplace/core/ai/assistant_model.dart';
import 'package:fashion_marketplace/core/ai/assistant_reply.dart';
import 'package:fashion_marketplace/features/customer/domain/models/customer_product.dart';
import 'assistant_cloud_controller_test.dart'
    show FakeLocalModel, FakeVoice, FakeCatalog;

class Dialogue extends FakeLocalModel {
  String? received;
  final historySeen = <List<Map<String, String>>>[];
  final intents = <AssistantIntent>[];
  StreamController<String>? pending;
  @override
  Future<AssistantIntent> understand(
    String text, {
    AssistantIntent? previous,
    List<Map<String, String>> history = const [],
    required List<String> results,
    required bool hasSelection,
    bool quickMode = false,
  }) async {
    received = text;
    historySeen.add(history);
    return intents.removeAt(0);
  }

  @override
  Stream<String> reply(
    String request, {
    required List<Map<String, String>> history,
    required bool english,
    required String facts,
  }) =>
      pending?.stream ??
      Stream.fromIterable(
        facts.isEmpty
            ? ['كاجوال ولا رياضي؟', ' وشو الميزانية؟']
            : ['بدك تشوف كمان؟'],
      );
}

CustomerProduct product(String id) => CustomerProduct.fromMap(
  {
    'id': id,
    'name': 'بلوزة $id',
    'price': 150,
    'status': 'published',
    'details': {'material': 'قطن'},
  },
  variants: [
    ProductVariant(
      id: '1',
      productId: id,
      color: 'أسود',
      size: 'M',
      stock: 2,
      isActive: true,
    ),
    ProductVariant(
      id: '2',
      productId: id,
      color: 'أبيض',
      size: 'L',
      stock: 2,
      isActive: true,
    ),
  ],
);

class Catalog extends FakeCatalog {
  final searches = <AssistantIntent>[];
  String? read;
  @override
  Future<List<CustomerProduct>> search(AssistantIntent intent) async {
    searches.add(intent);
    if (intent.query == 'بلوزز' || intent.query == 'مجهول') return [];
    return [product('first'), product('second')];
  }

  @override
  Future<CustomerProduct?> details(String productId) async {
    read = productId;
    return product(productId);
  }
}

void main() {
  late Dialogue model;
  late FakeVoice voice;
  late Catalog catalog;
  late AssistantController controller;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    model = Dialogue();
    voice = FakeVoice();
    catalog = Catalog();
    controller = AssistantController(
      vocabulary: AssistantVocabulary('user', 'customer'),
      model: model,
      catalog: catalog,
      voice: voice,
      english: false,
    );
    await controller.initialize();
  });

  test(
    'explicit teaching is verified, persistent, isolated and erasable',
    () async {
      await controller.send('لما أحكي كندرة قصدي مجهول');
      final saved = AssistantVocabulary('user', 'customer');
      expect(await saved.expand('كندرة'), 'كندرة');
      await controller.send('لما أحكي كندرة قصدي حذاء');
      await controller.resetConversation();
      expect(await saved.expand('بدي كندرة تحت ١٩٩.٥'), 'بدي حذاء تحت ١٩٩.٥');
      expect(
        await AssistantVocabulary('other', 'customer').expand('كندرة'),
        'كندرة',
      );
      expect(
        await AssistantVocabulary('user', 'shop').expand('كندرة'),
        'كندرة',
      );
      await controller.send('بدي كندرة');
      expect(catalog.searches.last.query, 'حذاء');
      await controller.send('امسح كلماتي');
      expect(await saved.expand('كندرة'), 'كندرة');
    },
  );

  test('learns catalog spelling for one chat and preserves filters', () async {
    const typo = AssistantIntent(
      query: 'بلوزز',
      color: 'أسود',
      size: 'M',
      maxPrice: 200,
      inStock: true,
    );
    model.intents.addAll([typo, typo]);
    await controller.send('بدي ملابس');
    expect(catalog.searches.single.inStock, isTrue);
    await controller.send('بلوزز');
    expect(catalog.searches.last.toJson(), {
      ...typo.toJson(),
      'query': 'بلوزة',
    });
    expect(controller.messages.last.text, contains('بدل'));
    await controller.resetConversation();
    await controller.send('بلوزز');
    expect(catalog.searches.last.query, 'بلوزز');
  });

  test('ambiguous catalog corrections never trigger an automatic retry', () {
    final words = AssistantVocabulary('user', 'shop');
    words.observe(['بلوزة', 'بلوزا']);
    expect(words.correction('بلوزز'), isNull);
    expect(words.correction('بلوزة'), isNull);
  });
  tearDown(() => controller.dispose());
  test(
    'fresh winter collection clears interview constraints, no model needed',
    () async {
      await controller.send('Find Nike shoes under 300 shekels');
      await controller.send(
        'عندي مقابلة شغل والجو برد وبتشتي، ويفضل يكون رمادي أو كحلي ومعي ثلاثمية شيكل',
      );
      expect(catalog.searches.last.style, OutfitStyle.business);
      expect(catalog.searches.last.maxPrice, 300);
      await controller.send(
        'طيب خلص انسى الميزانية، فرجيني شو عندك ملابس شتوية متوفرة بالمتجر، ورتبلي إياها من الأرخص للأغلى.',
      );
      expect(controller.error, isNull);
      expect(catalog.searches, hasLength(3));
      const expected = AssistantIntent(
        weather: OutfitWeather.cold,
        inStock: true,
        cheapestFirst: true,
      );
      expect(catalog.searches.last.toJson(), expected.toJson());
      expect(voice.spoken.last, contains('الأرخص للأغلى'));
      expect(model.calls, 0);
      expect(model.historySeen, isEmpty);
    },
  );
  test('a budget-only reset preserves other active filters', () async {
    await controller.send('بدي بوت نايك أسود تحت ٣٠٠ شيكل');
    final original = catalog.searches.single;
    await controller.send('طيب انسى الميزانية');
    expect(catalog.searches.last.toJson(), {
      ...original.toJson(),
      'maxPrice': null,
    });
    await controller.send('رتبهم من الأرخص للأغلى');
    expect(catalog.searches.last.cheapestFirst, isTrue);
    expect(catalog.searches.last.color, 'أسود');
    await controller.send('تحت ٢٠٠');
    expect(catalog.searches.last.maxPrice, 199.99);
    await controller.send('شيل الميزانية وبدي باللون كحلي');
    expect(catalog.searches.last.maxPrice, isNull);
    expect(catalog.searches.last.color, 'كحلي');
    expect(catalog.searches.last.query, original.query);
    expect(model.calls, 0);
  });
  test(
    'seasonal browsing works in either language without a previous search',
    () async {
      for (final request in [
        'Show me available winter clothes, cheapest first',
        'ورجيني أواعي شتوية متوفرة من الارخص للاغلى',
      ]) {
        await controller.resetConversation();
        await controller.send(request);
        expect(controller.error, isNull, reason: request);
        expect(controller.lastSearch?.weather, OutfitWeather.cold);
        expect(controller.lastSearch?.cheapestFirst, isTrue);
      }
      await controller.send('بدي ملابس صيفية تحت ١٥٠ شيكل');
      expect(controller.lastSearch?.weather, OutfitWeather.hot);
      expect(controller.lastSearch?.maxPrice, 149.99);
      expect(model.calls, 0);
    },
  );
  test(
    'cold rainy interview, budget increase, fabric and availability use no model',
    () async {
      await controller.send(
        'اسمع يا زلمة، بكرا عندي مقابلة شغل بشركة كبيرة، وبدي أطلع قدّامهم مرتب وأنيق، بس مش رسمي زيادة عن اللزوم، والدنيا هالأيام برد وبتشتي، فبدي إشي يدفيني ويكون شكله حلو، ويفضّل يكون رمادي أو كحلي، ومعي ثلاثمية شيكل ومش حابب أتجاوزهم. شو بتنصحني ألبس؟',
      );
      expect(controller.error, isNull);
      final first = catalog.searches.single;
      expect(first.style, OutfitStyle.business);
      expect(first.weather, OutfitWeather.cold);
      expect(first.rainLayer, isTrue);
      expect(first.smartCasual, isTrue);
      expect(first.maxPrice, 300);
      expect(first.outfitColors, ['رمادي', 'كحلي']);
      expect(first.colorsOptional, isTrue);
      expect(voice.spoken.last, contains('للمطر'));
      await controller.send(
        'طيب لو زدت الميزانية خمسين شيكل، بتقدر تجيبلي إشي أحلى؟',
      );
      expect(catalog.searches.last.toJson(), {
        ...first.toJson(),
        'maxPrice': 350.0,
      });
      await controller.send(
        'طب الثاني اللي فرجيتني إياه، شو خامته؟ وفي منه لون أسود؟',
      );
      expect(catalog.read, 'second');
      expect(voice.spoken.last, contains('قطن'));
      expect(voice.spoken.last, contains('متوفّر بـ أسود'));
      expect(model.calls, 0);
      expect(model.historySeen, isEmpty);
    },
  );
  test('guards model memory using available RAM rather than storage', () {
    expect(
      LocalAssistantModel.hasHeadroom('MemAvailable:    2381816 kB'),
      isFalse,
    );
    expect(
      LocalAssistantModel.hasHeadroom('MemAvailable:    4194304 kB'),
      isTrue,
    );
  });
  test('direct product searches and details need zero model calls', () async {
    await controller.send('Find Nike shoes under 300 shekels');
    expect(controller.error, isNull);
    expect(catalog.searches.single.query, 'nike shoes');
    expect(catalog.searches.single.maxPrice, 299.99);
    expect(voice.spoken, isNotEmpty);
    await controller.send('الثاني في منه أسود؟');
    expect(catalog.read, 'second');
    expect(voice.spoken.last, contains('متوفّر بـ أسود'));
    await controller.send('بدي بوت نايك تحت ٣٠٠ شيكل');
    expect(catalog.searches.last.query, 'بوت نايك');
    expect(catalog.searches.last.maxPrice, 299.99);
    await controller.send('Find black Adidas sneakers');
    expect(catalog.searches.last.color, 'أسود');
    await controller.send('Find the cheapest available shoes');
    expect(catalog.searches.last.cheapestFirst, isTrue);
    expect(catalog.searches.last.inStock, isTrue);
    expect(model.calls, 0);
    expect(model.historySeen, isEmpty);
  });

  test(
    'clear occasion requests and simple refinements avoid model inference',
    () async {
      await controller.send('بدي فستان لعرس بالصيف');
      expect(catalog.searches.single.query, 'فستان');
      await controller.send('تحت ٢٠٠');
      expect(catalog.searches.last.style, OutfitStyle.celebration);
      expect(catalog.searches.last.weather, OutfitWeather.hot);
      expect(catalog.searches.last.maxPrice, 199.99);
      expect(model.historySeen, isEmpty);
    },
  );
  test(
    'a Palestinian wedding request starts fresh after English Adidas search',
    () async {
      await controller.send('Find black Adidas sneakers');
      await controller.send(
        'اسمع يا زلمة، عندي عرس صاحبي آخر الأسبوع، والدنيا هالأيام نار، فبدي إشي ألبسه يكون مرتب وشيك وبنفس الوقت ما أشوب فيه، بس برضو مش حابب أدفع كتير، يعني آخري ميتين وخمسين شيكل، وإذا في إشي لونه كحلي أو أسود بكون ممتاز. شو بتنصحني؟',
      );
      expect(controller.error, isNull);
      expect(catalog.searches, hasLength(2));
      final intent = catalog.searches.last;
      expect(intent.style, OutfitStyle.celebration);
      expect(intent.weather, OutfitWeather.hot);
      expect(intent.maxPrice, 250);
      expect(intent.query, isEmpty);
      expect(intent.color, isEmpty);
      expect(intent.outfitColors, ['كحلي', 'أسود']);
      expect(intent.colorsOptional, isTrue);
      expect(voice.spoken.last, contains('لعرس'));
      expect(model.calls, 0);
      expect(model.historySeen, isEmpty);
    },
  );
  test('spoken paraphrases and written budgets avoid the model', () async {
    for (final request in [
      'معزوم عفرح والجو نار، ميزانيتي ٢٥٠',
      'بدي طقم للصيف لحفلة بحدود الميتين وخمسين',
      'summer wedding outfit up to 250 shekels',
    ]) {
      await controller.send(request);
      expect(controller.error, isNull, reason: request);
      expect(catalog.searches.last.maxPrice, 250);
      expect(catalog.searches.last.style, OutfitStyle.celebration);
      expect(catalog.searches.last.weather, OutfitWeather.hot);
    }
    expect(model.calls, 0);
  });
  test(
    'dialogue streams, retains clarification and refreshes the second item',
    () async {
      model.intents.addAll(const [
        AssistantIntent(action: AssistantAction.help),
        AssistantIntent(action: AssistantAction.help),
      ]);
      final partials = <String>[];
      controller.addListener(() => partials.add(controller.partialReply));
      await controller.send('بدي اشي للجامعة');
      expect(partials, contains('كاجوال ولا رياضي؟'));
      await controller.send('كاجوال وما يتعدى الميتين');
      expect(catalog.searches.single.maxPrice, 200);
      expect(catalog.searches.single.style, OutfitStyle.casual);
      expect(model.historySeen, hasLength(1));
      await controller.send('الثاني في منه أسود؟');
      expect(catalog.read, 'second');
      expect(voice.spoken.last, contains('متوفّر بـ أسود'));
      expect(controller.partialReply, isEmpty);
      await controller.send('شو ممكن أنسّق معه؟');
      expect(
        model.historySeen.last.any((m) => m['text']!.contains('الميزانية')),
        isTrue,
      );
      expect(model.historySeen.last.last['text'], contains('متوفّر بـ أسود'));
    },
  );
  test(
    'interrupt discards an unfinished answer and stops late speech',
    () async {
      model.intents.add(const AssistantIntent(action: AssistantAction.help));
      final stream = model.pending = StreamController<String>();
      final request = controller.send('ساعدني');
      await Future<void>.delayed(Duration.zero);
      stream.add('جزء');
      await Future<void>.delayed(Duration.zero);
      expect(controller.partialReply, 'جزء');
      await controller.interrupt();
      stream.add('متأخر');
      await stream.close();
      await request;
      expect(controller.partialReply, isEmpty);
      expect(voice.spoken, isEmpty);
      expect(controller.messages.length, 1);
    },
  );
  test('stock cannot combine a color and size from separate variants', () {
    expect(
      AssistantReply.details(
        product('2'),
        english: false,
        color: 'أسود',
        size: 'L',
      ),
      contains('ما لقيت'),
    );
  });
}
