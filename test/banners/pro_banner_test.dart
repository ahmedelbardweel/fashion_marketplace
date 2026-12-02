import 'package:fashion_marketplace/core/banners/banner_editor_sheet.dart';
import 'package:fashion_marketplace/core/banners/banner_management_card.dart';
import 'package:fashion_marketplace/core/banners/banner_style_config.dart';
import 'package:fashion_marketplace/core/theme/app_design.dart';
import 'package:fashion_marketplace/core/widgets/promo_banner_carousel.dart';
import 'package:fashion_marketplace/features/admin/domain/models/catalog_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BannerStyleConfig serialization', () {
    test('defaults when map is null or invalid', () {
      final fromNull = BannerStyleConfig.fromMap(null);
      expect(fromNull.layout, BannerLayoutStyle.classic);
      expect(fromNull.colorPreset, BannerColorPreset.brand);
      expect(fromNull.overlayStrength, BannerOverlayStrength.medium);
      expect(fromNull.imageFocus, BannerImageFocus.center);
      expect(fromNull.ctaStyle, BannerCtaStyle.solidWhite);
      expect(fromNull.showBadge, isTrue);
      expect(fromNull.showCta, isTrue);
      expect(fromNull.badgeText, isNull);
    });

    test('round-trip preserves all fields', () {
      const config = BannerStyleConfig(
        layout: BannerLayoutStyle.centered,
        colorPreset: BannerColorPreset.obsidian,
        overlayStrength: BannerOverlayStrength.strong,
        imageFocus: BannerImageFocus.top,
        badgeText: 'خصم حتى 50%',
        showBadge: true,
        ctaStyle: BannerCtaStyle.glass,
        showCta: false,
      );
      final parsed = BannerStyleConfig.fromMap(config.toMap());
      expect(parsed.layout, BannerLayoutStyle.centered);
      expect(parsed.colorPreset, BannerColorPreset.obsidian);
      expect(parsed.overlayStrength, BannerOverlayStrength.strong);
      expect(parsed.imageFocus, BannerImageFocus.top);
      expect(parsed.badgeText, 'خصم حتى 50%');
      expect(parsed.showBadge, isTrue);
      expect(parsed.ctaStyle, BannerCtaStyle.glass);
      expect(parsed.showCta, isFalse);
    });
  });

  group('AdminBanner targeting & scheduling', () {
    final now = DateTime(2026, 6, 15, 12, 0);

    AdminBanner makeBanner({
      bool isActive = true,
      BannerAudienceStyle audience = BannerAudienceStyle.all,
      DateTime? startsAt,
      DateTime? endsAt,
      BannerTargetType targetType = BannerTargetType.defaultAction,
      String? targetId,
    }) {
      return AdminBanner(
        id: 'b-1',
        title: 'تخفيضات الصيف',
        subtitle: 'خصومات مميزة',
        isActive: isActive,
        sortOrder: 0,
        audienceStyle: audience,
        startsAt: startsAt,
        endsAt: endsAt,
        targetType: targetType,
        targetId: targetId,
      );
    }

    test('parses extended columns from map', () {
      final banner = AdminBanner.fromMap({
        'id': 'b-9',
        'title': 'عرض رجالي',
        'is_active': true,
        'sort_order': 2,
        'style_config': {
          'layout': 'framed',
          'color_preset': 'sky',
          'badge_text': 'وصل حديثاً',
          'cta_style': 'brand',
        },
        'target_type': 'product',
        'target_id': 'prod-42',
        'audience_style': 'men',
        'starts_at': '2026-06-01T00:00:00Z',
        'ends_at': '2026-06-30T23:59:59Z',
      });
      expect(banner.styleConfig.layout, BannerLayoutStyle.framed);
      expect(banner.styleConfig.colorPreset, BannerColorPreset.sky);
      expect(banner.styleConfig.badgeText, 'وصل حديثاً');
      expect(banner.styleConfig.ctaStyle, BannerCtaStyle.brand);
      expect(banner.targetType, BannerTargetType.product);
      expect(banner.targetId, 'prod-42');
      expect(banner.audienceStyle, BannerAudienceStyle.men);
      expect(banner.hasSchedule, isTrue);
    });

    test('filters by active state, schedule window, and brand audience', () {
      final paused = makeBanner(isActive: false);
      expect(
        paused.isVisibleToCustomer(currentBrandStyle: AppBrandStyle.men, now: now),
        isFalse,
      );

      final future = makeBanner(startsAt: now.add(const Duration(days: 1)));
      expect(
        future.isVisibleToCustomer(currentBrandStyle: AppBrandStyle.men, now: now),
        isFalse,
      );

      final expired = makeBanner(endsAt: now.subtract(const Duration(hours: 1)));
      expect(
        expired.isVisibleToCustomer(currentBrandStyle: AppBrandStyle.women, now: now),
        isFalse,
      );

      final womenOnly = makeBanner(
        audience: BannerAudienceStyle.women,
        startsAt: now.subtract(const Duration(days: 1)),
        endsAt: now.add(const Duration(days: 1)),
      );
      expect(
        womenOnly.isVisibleToCustomer(currentBrandStyle: AppBrandStyle.men, now: now),
        isFalse,
      );
      expect(
        womenOnly.isVisibleToCustomer(currentBrandStyle: AppBrandStyle.women, now: now),
        isTrue,
      );
    });
  });

  group('Pro Banner Widgets (RTL 360x780)', () {
    Widget wrapRtl(Widget child) {
      return MaterialApp(
        theme: ThemeData.light(useMaterial3: true),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: child),
        ),
      );
    }

    testWidgets('PromoBannerSlideCard renders all 4 layouts without overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      for (final layout in BannerLayoutStyle.values) {
        final banner = AdminBanner(
          id: 'b-${layout.key}',
          title: 'تشكيلة الصيف الجديدة',
          subtitle: 'توصيل سريع لجميع المناطق',
          ctaLabel: 'تسوق الآن',
          imagePath: layout == BannerLayoutStyle.imageOnly
              ? 'https://example.com/banner.jpg'
              : null,
          isActive: true,
          sortOrder: 0,
          styleConfig: BannerStyleConfig(
            layout: layout,
            colorPreset: BannerColorPreset.rose,
            badgeText: 'عرض خاص',
          ),
        );
        await tester.pumpWidget(
          wrapRtl(
            Padding(
              padding: const EdgeInsets.all(16),
              child: PromoBannerSlideCard(
                banner: banner,
                height: 150,
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        if (layout == BannerLayoutStyle.imageOnly) {
          expect(find.text('تشكيلة الصيف الجديدة'), findsNothing);
        } else {
          expect(find.text('تشكيلة الصيف الجديدة'), findsOneWidget);
        }
      }
    });

    testWidgets('BannerManagementCard & BannerEditorSheet render cleanly', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final banner = AdminBanner(
        id: 'b-edit',
        title: 'خصم 30%',
        subtitle: 'على الأزياء الرجالية',
        isActive: true,
        sortOrder: 1,
        audienceStyle: BannerAudienceStyle.men,
        targetType: BannerTargetType.offers,
        styleConfig: const BannerStyleConfig(
          layout: BannerLayoutStyle.framed,
          colorPreset: BannerColorPreset.sky,
          badgeText: 'عرض خاص',
        ),
      );

      var toggled = false;
      await tester.pumpWidget(
        wrapRtl(
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: BannerManagementCard(
              banner: banner,
              originLabel: 'بنر الإدارة',
              showSortOrder: true,
              onEdit: () {},
              onToggleActive: (_) => toggled = true,
              onDelete: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('تخصيص البنر'), findsOneWidget);
      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(toggled, isTrue);

      await tester.pumpWidget(
        wrapRtl(
          SizedBox(
            height: 700,
            child: BannerEditorSheet(
              banner: banner,
              defaultTitle: 'عروض المتجر',
              defaultCtaLabel: 'تصفح المحل',
              fallbackBadgeLabel: 'بنر المتجر',
              showSortOrder: true,
              products: const [
                BannerLinkOption(id: 'p1', label: 'قميص صيفي'),
              ],
              categories: const [
                BannerLinkOption(id: 'c1', label: 'قمصان'),
              ],
              onUploadImage: (_) async => 'https://example.com/banner.jpg',
              onSave: (_) async => null,
              onDelete: () async => null,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('معاينة مباشرة'), findsOneWidget);

      // Switch between tabs and ensure zero overflows/exceptions
      await tester.tap(find.text('المحتوى'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('الوجهة والجدولة'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
