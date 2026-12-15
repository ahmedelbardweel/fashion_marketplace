import 'package:fashion_marketplace/core/ai/assistant_intent.dart';
import 'package:fashion_marketplace/core/ai/outfit_search.dart';
import 'package:fashion_marketplace/features/customer/domain/models/customer_product.dart';
import 'package:flutter_test/flutter_test.dart';

CustomerProduct item(
  String name,
  String material, {
  String description = '',
  int price = 140,
  int stock = 1,
  String color = 'أسود',
}) => CustomerProduct.fromMap(
  {
    'id': name,
    'name': name,
    'price': price,
    'description': description,
    'details': {'material': material},
  },
  variants: [
    ProductVariant(
      id: '1',
      productId: name,
      color: color,
      size: 'M',
      stock: stock,
      isActive: true,
    ),
    ProductVariant(
      id: '2',
      productId: name,
      color: 'أبيض',
      size: 'L',
      stock: stock,
      isActive: true,
    ),
  ],
);

void main() {
  test('winter browse ranks stocked products by price with no old budget', () {
    final plan = OutfitSearch(
      const AssistantIntent(
        weather: OutfitWeather.cold,
        inStock: true,
        cheapestFirst: true,
      ),
    );
    final matches = plan.rank([
      item('معطف', 'صوف', price: 420),
      item('فستان صيفي', 'شيفون', price: 40),
      item('كنزة', 'قطن', stock: 0, price: 10),
      item('Winter jacket', 'fleece', price: 125),
      item('هودي', 'قطن', price: 90),
    ]);
    expect(matches.map((p) => p.effectivePrice), [90, 125, 420]);
    expect(plan.recommendation([], '', false), contains('شتوية'));
  });
  const summer = AssistantIntent(
    style: OutfitStyle.celebration,
    weather: OutfitWeather.hot,
    maxPrice: 200,
  );
  final products = [
    item('هودي', 'قطن'),
    item('بدلة رسمية شتوية', 'صوف خفيف'),
    item('بدلة رسمية', 'كتان', price: 195),
    item('فستان سهرة', 'شيفون', price: 160),
    item('فستان سهرة', 'شيفون', price: 210),
    item('جاكيت', 'كتان', description: 'مناسب لحفلات الزفاف'),
    item('Formal suit', 'linen', stock: 0),
    item('Swimsuit', 'cotton'),
    item('طقم غير رسمي', 'قطن'),
    item('Not formal', 'linen'),
  ];
  test(
    'color alternatives use the same available size and distinguish preferences',
    () {
      const strict = AssistantIntent(
        style: OutfitStyle.celebration,
        size: 'M',
        outfitColors: ['كحلي', 'أسود'],
      );
      final navy = item('بدلة', 'كتان', color: 'navy', price: 180);
      final other = item('بدلة رسمية', 'كتان', color: 'بني', price: 80);
      final strictPlan = OutfitSearch(strict);
      expect(strictPlan.rank([other, navy]), [navy]);
      expect(strictPlan.matchedColor(navy), 'كحلي');
      final soft = OutfitSearch(
        AssistantIntent.fromJson({...strict.toJson(), 'colorsOptional': true}),
      );
      expect(soft.rank([other, navy]), [navy, other]);
      final wrongSize = OutfitSearch(
        AssistantIntent.fromJson({...strict.toJson(), 'size': 'L'}),
      );
      expect(wrongSize.rank([navy]), isEmpty);
    },
  );
  test('empty catalog gives advice without promising stock', () {
    final text = OutfitSearch(summer).recommendation([], '', false);
    expect(text, contains('ما لقيت'));
    expect(text, contains('200'));
    expect(text, contains('الكتّان'));
  });
  test(
    'summer event needs both occasion and climate, live stock and budget',
    () {
      final plan = OutfitSearch(summer);
      final matches = plan.rank(products);
      expect(matches.map((p) => p.name), ['فستان سهرة', 'بدلة رسمية', 'جاكيت']);
      expect(plan.evidence(matches.first, false), contains('شيفون'));
    },
  );
  test(
    'follow up removes unwanted garments while preserving weather and budget',
    () {
      final intent = AssistantIntent.fromJson({
        ...summer.toJson(),
        'exclude': 'فساتين',
        'cheapestFirst': true,
      });
      expect(OutfitSearch(intent).rank(products).map((p) => p.name), [
        'جاكيت',
        'بدلة رسمية',
      ]);
    },
  );
  test('different variants cannot meet the same request', () {
    final intent = AssistantIntent.fromJson({
      ...summer.toJson(),
      'color': 'أسود',
      'size': 'L',
    });
    expect(OutfitSearch(intent).rank(products), isEmpty);
  });
  test('office rain and English data use separate concepts', () {
    const interview = AssistantIntent(
      style: OutfitStyle.business,
      weather: OutfitWeather.rainy,
    );
    final jacket = item('Office blazer', 'waterproof');
    expect(OutfitSearch(interview).rank([...products, jacket]), [jacket]);
    expect(
      OutfitSearch(summer).rank([item('Wedding gown', 'chiffon')]),
      hasLength(1),
    );
  });
  test('explicit product type does not get replaced by general style', () {
    final intent = AssistantIntent.fromJson({
      ...summer.toJson(),
      'query': 'فساتين',
    });
    expect(OutfitSearch(intent).rank(products).single.name, 'فستان سهرة');
  });
}
