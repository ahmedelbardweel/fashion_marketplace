import 'package:fashion_marketplace/core/ai/assistant_fast_parser.dart';
import 'package:fashion_marketplace/core/ai/outfit_search.dart';
import 'package:fashion_marketplace/core/ai/product_traits.dart';
import 'package:fashion_marketplace/features/customer/domain/models/customer_product.dart';
import 'package:flutter_test/flutter_test.dart';

CustomerProduct tagged(
  String name,
  Set<String> tags, {
  int stock = 1,
  int price = 100,
}) => CustomerProduct.fromMap(
  {
    'id': name,
    'name': name,
    'details': ProductTraits.write({}, tags),
    'price': price,
  },
  variants: [
    ProductVariant(
      id: 'v',
      productId: name,
      color: 'أسود',
      size: 'M',
      stock: stock,
      isActive: true,
    ),
  ],
);

OutfitSearch search(String text) => OutfitSearch(
  AssistantFastParser.tryParse(text, results: [], hasSelection: false)!,
);

void main() {
  test('suggestions respect negation and distinguish smart casual', () {
    expect(
      ProductTraits.suggest('بليزر شبه رسمي شتوي مبطن غير مقاوم للماء للجامعة'),
      unorderedEquals(['campus', 'smart', 'winter', 'lined']),
    );
  });
  test('clearing known tags preserves existing and future details', () {
    final old = {
      'material': 'قطن',
      'shopping_tags': {'future': true},
    };
    final next = ProductTraits.write(old, {'work', 'spring'});
    expect(ProductTraits.read(next), unorderedEquals(['work', 'spring']));
    expect(ProductTraits.write(next, {}), old);
  });
  test('merchant season wins over title, subject to stock and price', () {
    final plan = search('بدي ملابس شتوية تحت 300 شيكل');
    final matches = plan.rank([
      tagged('A', {'winter'}),
      tagged('جاكيت شتوي', {'summer'}),
      tagged('B', {'winter'}, stock: 0),
      tagged('C', {'winter'}, price: 350),
      tagged('معطف شتوي', {}),
    ]);
    expect(matches.map((p) => p.name), unorderedEquals(['A', 'معطف شتوي']));
  });
  test('fall, weight and audience must all match', () {
    final plan = search('بدي ملابس خريفية نسائية خفيفة');
    expect(
      plan
          .rank([
            tagged('A', {'autumn', 'women', 'light'}),
            tagged('B', {'spring', 'women', 'light'}),
            tagged('C', {'autumn', 'women', 'heavy'}),
            tagged('D', {'autumn', 'men', 'light'}),
          ])
          .single
          .name,
      'A',
    );
  });
  test('occasion and season combine on products with opaque names', () {
    final plan = search('بدي إشي مناسب لعرس بالصيف');
    expect(
      plan
          .rank([
            tagged('A', {'wedding', 'summer'}),
            tagged('B', {'work', 'summer'}),
            tagged('C', {'wedding', 'winter'}),
          ])
          .single
          .name,
      'A',
    );
  });
}
