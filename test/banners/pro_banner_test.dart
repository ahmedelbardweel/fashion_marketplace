import 'package:fashion_marketplace/core/banners/banner_editor_screen.dart';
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
      expect(fromNull.titleSize, BannerTitleSize.medium);
      expect(fromNull.subtitleSize, BannerSubtitleSize.medium);
      expect(fromNull.titleWeight, BannerFontWeightStyle.extraBold);
      expect(fromNull.subtitleBold, isFalse);
      expect(fromNull.textColor, BannerTextColorPreset.white);
      expect(fromNull.textShadow, isFalse);
    });

    test('round-trip preserves all visual and typography fields', () {
      const config = BannerStyleConfig(
        layout: BannerLayoutStyle.centered,
        colorPreset: BannerColorPreset.obsidian,
        overlayStrength: BannerOverlayStrength.strong,
        imageFocus: BannerImageFocus.top,
        badgeText: 'خصم حتى 50%',
        showBadge: true,
        ctaStyle: BannerCtaStyle.glass,
        showCta: false,
        titleSize: BannerTitleSize.xlarge,
        subtitleSize: BannerSubtitleSize.large,
        titleWeight: BannerFontWeightStyle.bold,
        subtitleBold: true,
        textColor: BannerTextColorPreset.gold,
        textShadow: true,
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
      expect(parsed.titleSize, BannerTitleSize.xlarge);
      expect(parsed.subtitleSize, BannerSubtitleSize.large);
      expect(parsed.titleWeight, BannerFontWeightStyle.bold);
      expect(parsed.subtitleBold, isTrue);
      expect(parsed.textColor, BannerTextColorPreset.gold);
      expect(parsed.textShadow, isTrue);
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
          'title_size': 'large',
          'title_weight': 'normal',
          'subtitle_bold': true,
          'text_color': 'charcoal',
          'text_shadow': true,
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
      expect(banner.styleConfig.titleSize, BannerTitleSize.large);
      expect(banner.styleConfig.titleWeight, BannerFontWeightStyle.normal);
      expect(banner.styleConfig.subtitleBold, isTrue);
      expect(banner.styleConfig.textColor, BannerTextColorPreset.charcoal);
      expect(banner.styleConfig.textShadow, isTrue);
      expect(banner.targetType, BannerTargetType.product);
      expect(banner.targetId, 'prod-42');
      expect(banner.audienceStyle, BannerAudienceStyle.men);
      expect(banner.hasSchedule, isTrue);
    });

    test('filters by active state, schedule window, and brand audience', () {
      final paused = makeBanner(isActive: false);
      expect(
        paused.isVisibleToCustomer(
          currentBrandStyle: AppBrandStyle.men,
          now: now,
        ),
        isFalse,
      );

      final future = makeBanner(startsAt: now.add(const Duration(days: 1)));
      expect(
        future.isVisibleToCustomer(
          currentBrandStyle: AppBrandStyle.men,
          now: now,
        ),
        isFalse,
      );

      final expired = makeBanner(endsAt: now.subtract(const Duration(hours: 1)));
      expect(
        expired.isVisibleToCustomer(
          currentBrandStyle: AppBrandStyle.women,
          now: now,
        ),
        isFalse,
      );

      final womenOnly = makeBanner(
        audience: BannerAudienceStyle.women,
        startsAt: now.subtract(const Duration(days: 1)),
        endsAt: now.add(const Duration(days: 1)),
      );
      expect(
        womenOnly.isVisibleToCustomer(
          currentBrandStyle: AppBrandStyle.men,
          now: now,
        ),
        isFalse,
      );
      expect(
        womenOnly.isVisibleToCustomer(
          currentBrandStyle: AppBrandStyle.women,
          now: now,
        ),
        isTrue,
      );
    });
  });

  group('Pro Banner Widgets & Full-Screen Editor (RTL 360x780)', () {
    Widget wrapRtl(Widget child) {
      return MaterialApp(
        theme: ThemeData.light(useMaterial3: true),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: child,
        ),
      );
    }

    testWidgets('PromoBannerSlideCard renders all 4 layouts & custom typography', (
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
            titleSize: BannerTitleSize.large,
            titleWeight: BannerFontWeightStyle.bold,
            subtitleSize: BannerSubtitleSize.large,
            subtitleBold: true,
            textColor: BannerTextColorPreset.cream,
            textShadow: true,
          ),
        );
        await tester.pumpWidget(
          wrapRtl(
            Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: PromoBannerSlideCard(
                  banner: banner,
                  height: 164,
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        if (layout == BannerLayoutStyle.imageOnly) {
          expect(find.text('تشكيلة الصيف الجديدة'), findsNothing);
        } else {
          final titleWidget = tester.widget<Text>(
            find.text('تشكيلة الصيف الجديدة'),
          );
          expect(titleWidget.style?.fontSize, BannerTitleSize.large.fontSize);
          expect(
            titleWidget.style?.fontWeight,
            BannerFontWeightStyle.bold.fontWeight,
          );
          expect(
            titleWidget.style?.color,
            BannerTextColorPreset.cream.titleColor,
          );
        }
      }
    });

    testWidgets(
      'BannerManagementCard & full-screen BannerEditorScreen work with typography controls',
      (tester) async {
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
            Scaffold(
              body: SingleChildScrollView(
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
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('تخصيص البنر'), findsOneWidget);
        await tester.tap(find.byType(Switch));
        await tester.pump();
        expect(toggled, isTrue);

        BannerEditorPayload? savedPayload;
        await tester.pumpWidget(
          wrapRtl(
            BannerEditorScreen(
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
              onSave: (payload) async {
                savedPayload = payload;
                return null;
              },
              onDelete: () async => null,
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('معاينة مباشرة'), findsOneWidget);

        // Switch to Text & Font tab and tweak size + weight
        await tester.tap(find.text('النص والخط'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('حجم العنوان'), findsOneWidget);
        expect(find.text('سماكة خط العنوان'), findsOneWidget);

        await tester.ensureVisible(find.text('ضخم'));
        await tester.tap(find.text('ضخم'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('عريض'));
        await tester.tap(find.text('عريض'));
        await tester.pumpAndSettle();

        // Switch to Targeting & Schedule tab
        await tester.tap(find.text('الوجهة والجدولة'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Save and verify updated typography reaches payload
        await tester.tap(find.text('حفظ البنر'));
        await tester.pumpAndSettle();
        expect(savedPayload, isNotNull);
        expect(savedPayload!.styleConfig.titleSize, BannerTitleSize.xlarge);
        expect(
          savedPayload!.styleConfig.titleWeight,
          BannerFontWeightStyle.bold,
        );
      },
    );
  });
}
