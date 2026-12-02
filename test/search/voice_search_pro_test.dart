import 'package:fashion_marketplace/core/filtering/filter_models.dart';
import 'package:fashion_marketplace/core/search/voice_search_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('VoiceSearchIntent parsing', () {
    test('extracts Arabic product, color, size, max price, and availability', () {
      final intent = parseVoiceSearchIntent(
        'بدي فستان أحمر مقاس لارج أقل من 200 شيكل متوفر',
      );

      expect(intent.query, equals('فستان'));
      expect(intent.color, equals('أحمر'));
      expect(intent.size, equals('L'));
      expect(intent.maxPrice, equals(200));
      expect(intent.minPrice, isNull);
      expect(intent.inStockOnly, isTrue);
      expect(intent.hasStructuredFilters, isTrue);
      expect(
        intent.previewBadges,
        containsAll(['أحمر', 'L', '≤ 200 ₪', 'متوفر']),
      );
    });

    test('parses spoken Arabic price ranges and Arabic-Indic numerals', () {
      final spoken = parseVoiceSearchIntent(
        'ابحث عن جاكيت كحلي بين خمسين و ميتين شيكل الأعلى تقييما',
      );
      expect(spoken.query, equals('جاكيت'));
      expect(spoken.color, equals('كحلي'));
      expect(spoken.minPrice, equals(50));
      expect(spoken.maxPrice, equals(200));
      expect(spoken.sort, equals(ProductSortOption.topRated));
      expect(spoken.previewBadges, contains('50 - 200 ₪'));

      final indic = parseVoiceSearchIntent('حذاء مقاس ٤٢ فوق ١٥٠ شيكل');
      expect(indic.query, equals('حذاء'));
      expect(indic.size, equals('42'));
      expect(indic.minPrice, equals(150));
      expect(indic.previewBadges, containsAll(['42', '≥ 150 ₪']));
    });

    test('parses English spoken queries with color, price cap, and sort', () {
      final intent = parseVoiceSearchIntent(
        'show me a black hoodie under 150 cheapest in stock',
      );
      expect(intent.query, equals('hoodie'));
      expect(intent.color, equals('أسود'));
      expect(intent.maxPrice, equals(150));
      expect(intent.sort, equals(ProductSortOption.priceAsc));
      expect(intent.inStockOnly, isTrue);
    });

    test('applies intent cleanly to ProductFilter, Shop, and Admin filters', () {
      final intent = parseVoiceSearchIntent(
        'بدي بنطلون أسود مقاس XL أقل من 180 شيكل متوفر الأرخص',
      );

      final customer = intent.applyToProductFilter(ProductFilter.empty);
      expect(customer.search, equals('بنطلون'));
      expect(customer.color, equals('أسود'));
      expect(customer.size, equals('XL'));
      expect(customer.maxPrice, equals(180));
      expect(customer.inStockOnly, isTrue);
      expect(customer.sort, equals(ProductSortOption.priceAsc));

      final shop = intent.applyToShopFilter(ShopProductFilterState.empty);
      expect(shop.search, equals('بنطلون أسود XL'));
      expect(shop.maxPrice, equals(180));
      expect(shop.stockFilter, equals(StockFilter.inStock));
      expect(shop.sort, equals(ProductSortOption.priceAsc));

      final admin = intent.applyToAdminFilter(AdminProductFilterState.empty);
      expect(admin.search, equals('بنطلون أسود XL'));
      expect(admin.maxPrice, equals(180));
      expect(admin.sort, equals(ProductSortOption.priceAsc));
    });

    test('persists voice locale toggle preference', () async {
      await VoiceSearchService.instance.setLocaleMode(
        VoiceSearchLocaleMode.english,
      );
      expect(
        VoiceSearchService.instance.localeMode,
        equals(VoiceSearchLocaleMode.english),
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('voice_search_locale_mode_v1'), equals('english'));

      await VoiceSearchService.instance.setLocaleMode(
        VoiceSearchLocaleMode.arabic,
      );
      expect(
        VoiceSearchService.instance.localeMode,
        equals(VoiceSearchLocaleMode.arabic),
      );
    });
  });
}
