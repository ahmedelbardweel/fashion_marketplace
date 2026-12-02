import 'package:fashion_marketplace/core/l10n/app_translations.dart';
import 'package:fashion_marketplace/core/l10n/auto_translate_service.dart';
import 'package:fashion_marketplace/features/admin/domain/models/catalog_models.dart';
import 'package:fashion_marketplace/features/customer/domain/models/customer_product.dart';
import 'package:fashion_marketplace/features/customer/domain/models/customer_shop.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    AppLang.isEn = false;
    AutoTranslateService.clearCache();
  });

  group('AutoTranslateService', () {
    test('detects Arabic vs non-Arabic text accurately', () {
      expect(AutoTranslateService.hasArabic('فستان صيفي'), isTrue);
      expect(AutoTranslateService.hasArabic('Summer Dress'), isFalse);
      expect(AutoTranslateService.hasArabic('XL 123'), isFalse);
      expect(AutoTranslateService.hasArabic('   '), isFalse);
      expect(AutoTranslateService.hasArabic(null), isFalse);
    });

    test('passes through already-English text without calling backend', () async {
      var calls = 0;
      final svc = AutoTranslateService(
        backend: (_) async {
          calls++;
          return 'SHOULD_NOT_BE_CALLED';
        },
      );
      expect(
        await svc.translateToEnglish('Oversized Black Hoodie', titleCase: true),
        'Oversized Black Hoodie',
      );
      expect(calls, 0);
    });

    test('resolves fashion glossary terms instantly without network', () async {
      var calls = 0;
      final svc = AutoTranslateService(
        backend: (_) async {
          calls++;
          return 'fallback';
        },
      );
      expect(await svc.translateToEnglish('فستان سهرة'), 'Evening Dress');
      expect(await svc.translateToEnglish('قطن طبيعي'), '100% Natural Cotton');
      expect(await svc.translateToEnglish('أسود، أبيض، كحلي'), 'Black, White, Navy Blue');
      expect(calls, 0);
    });

    test('uses backend for general sentences, polishes casing, and caches', () async {
      var calls = 0;
      final svc = AutoTranslateService(
        backend: (ar) async {
          calls++;
          if (ar.contains('شتوي')) {
            return 'warm winter coat for men in navy';
          }
          return 'soft summer fabric with fast delivery';
        },
      );

      final title = await svc.translateToEnglish(
        'معطف شتوي دافئ للرجال باللون الكحلي',
        titleCase: true,
      );
      expect(title, 'Warm Winter Coat for Men in Navy');

      // Second call hits in-memory cache
      final cached = await svc.translateToEnglish(
        'معطف شتوي دافئ للرجال باللون الكحلي',
        titleCase: true,
      );
      expect(cached, 'Warm Winter Coat for Men in Navy');
      expect(calls, 1);

      final desc = await svc.translateToEnglish(
        'قماش صيفي مريح مع توصيل سريع للباب',
        titleCase: false,
      );
      expect(desc, 'Soft summer fabric with fast delivery');
      expect(calls, 2);
    });

    test('translateFields runs concurrently and preserves explicit existingEn', () async {
      final svc = AutoTranslateService(
        backend: (ar) async => 'translated $ar',
      );
      final out = await svc.translateFields({
        'name_en': (ar: 'معطف فاخر', existingEn: 'Luxury Coat', titleCase: true),
        'description_en': (
          ar: 'وصف طويل للقطعة',
          existingEn: null,
          titleCase: false,
        ),
        'material_en': (ar: 'كتان', existingEn: null, titleCase: true),
      });
      expect(out['name_en'], 'Luxury Coat');
      expect(out['description_en'], startsWith('Translated '));
      expect(out['material_en'], 'Linen');
    });

    test('returns null gracefully when backend throws (offline safety)', () async {
      final svc = AutoTranslateService(
        backend: (_) async => throw Exception('offline'),
      );
      final res = await svc.translateToEnglish('وصف مخصص غير موجود بالقاموس');
      expect(res, isNull);
    });
  });

  group('Bilingual model getters (AR vs EN)', () {
    test('models switch cleanly between Arabic and stored English', () {
      final product = CustomerProduct.fromLiteFeedMap({
        'id': 'p1',
        'shop_id': 's1',
        'shop_name': 'متجر الأناقة',
        'shop_name_en': 'Elegance Store',
        'category_name': 'فساتين',
        'category_name_en': 'Dresses',
        'name': 'فستان كتان صيفي',
        'name_en': 'Summer Linen Dress',
        'offer_title': 'خصم الصيف',
        'offer_title_en': 'Summer Sale',
        'price': 120,
      });

      final shop = CustomerShop.fromMap({
        'id': 's1',
        'name': 'متجر الأناقة',
        'name_en': 'Elegance Store',
        'description': 'أفضل أزياء الموسم',
        'description_en': 'Best fashion of the season',
      });

      final banner = AdminBanner.fromMap({
        'id': 'b1',
        'title': 'تخفيضات الموسم',
        'title_en': 'Season Sale',
        'subtitle': 'حتى 50% خصم',
        'subtitle_en': 'Up to 50% off',
        'cta_label': 'تسوق الآن',
        'cta_label_en': 'Shop Now',
        'is_active': true,
        'style_config': {
          'badge_text': 'عرض حصري',
          'badge_text_en': 'Exclusive Offer',
        },
      });

      final notif = AdminNotification.fromMap({
        'id': 'n1',
        'title': 'عرض جديد لك',
        'title_en': 'New Offer for You',
        'body': 'تخفيضات اليوم فقط',
        'body_en': 'Today only discounts',
        'audience': 'customer',
      });

      // Arabic mode
      AppLang.isEn = false;
      expect(product.localizedName, 'فستان كتان صيفي');
      expect(product.localizedShopName, 'متجر الأناقة');
      expect(shop.localizedDescription, 'أفضل أزياء الموسم');
      expect(banner.localizedTitle, 'تخفيضات الموسم');
      expect(banner.styleConfig.localizedBadgeText, 'عرض حصري');
      expect(notif.localizedTitle, 'عرض جديد لك');

      // English mode
      AppLang.isEn = true;
      expect(product.localizedName, 'Summer Linen Dress');
      expect(product.localizedShopName, 'Elegance Store');
      expect(product.localizedCategoryName, 'Dresses');
      expect(product.localizedOfferTitle, 'Summer Sale');
      expect(shop.localizedName, 'Elegance Store');
      expect(shop.localizedDescription, 'Best fashion of the season');
      expect(banner.localizedTitle, 'Season Sale');
      expect(banner.localizedSubtitle, 'Up to 50% off');
      expect(banner.localizedCtaLabel, 'Shop Now');
      expect(banner.styleConfig.localizedBadgeText, 'Exclusive Offer');
      expect(notif.localizedTitle, 'New Offer for You');
      expect(notif.localizedBody, 'Today only discounts');
    });
  });
}
