import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fashion_marketplace/core/filtering/filter_models.dart';
import 'package:fashion_marketplace/core/search/smart_search_sheets.dart';
import 'package:fashion_marketplace/core/search/visual_search_service.dart';
import 'package:fashion_marketplace/core/widgets/app_filter_bar.dart';
import 'package:fashion_marketplace/features/customer/data/customer_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart';

Uint8List _makeSolidGarmentPng(int r, int g, int b, {int bg = 248}) {
  final canvas = img.Image(width: 96, height: 96);
  img.fill(canvas, color: img.ColorRgb8(bg, bg, bg));
  img.fillRect(
    canvas,
    x1: 18,
    y1: 16,
    x2: 78,
    y2: 80,
    color: img.ColorRgb8(r, g, b),
  );
  return Uint8List.fromList(img.encodePng(canvas));
}

Uint8List _makeTwoGarmentOutfitPng() {
  // Top half: red jacket, bottom half: blue jeans
  final canvas = img.Image(width: 96, height: 120);
  img.fill(canvas, color: img.ColorRgb8(248, 248, 248));
  img.fillRect(
    canvas,
    x1: 16,
    y1: 8,
    x2: 80,
    y2: 56,
    color: img.ColorRgb8(210, 35, 45),
  );
  img.fillRect(
    canvas,
    x1: 20,
    y1: 64,
    x2: 76,
    y2: 112,
    color: img.ColorRgb8(35, 95, 225),
  );
  return Uint8List.fromList(img.encodePng(canvas));
}

Uint8List _makeStripedGarmentPng() {
  final canvas = img.Image(width: 96, height: 96);
  img.fill(canvas, color: img.ColorRgb8(250, 250, 250));
  for (var y = 16; y <= 80; y++) {
    final isStripe = ((y ~/ 4) % 2) == 0;
    final color = isStripe
        ? img.ColorRgb8(25, 45, 95)
        : img.ColorRgb8(240, 240, 244);
    for (var x = 18; x <= 78; x++) {
      canvas.setPixel(x, y, color);
    }
  }
  return Uint8List.fromList(img.encodePng(canvas));
}

void main() {
  tearDown(() {
    ActiveVisualSearchStore.instance.clear();
  });

  group('VisualSearchService v2 (CIE Lab, Crop, Pattern & Compact Vector)', () {
    test('cropRect isolates top garment vs bottom garment accurately', () async {
      final outfit = _makeTwoGarmentOutfitPng();

      final topQuery = await VisualSearchService.instance.analyzeImageBytes(
        outfit,
        cropRect: const Rect.fromLTRB(0.10, 0.04, 0.90, 0.48),
      );
      final bottomQuery = await VisualSearchService.instance.analyzeImageBytes(
        outfit,
        cropRect: const Rect.fromLTRB(0.10, 0.52, 0.90, 0.96),
      );

      expect(topQuery.primaryColorName, equals('أحمر'));
      expect(bottomQuery.primaryColorName, equals('أزرق'));
      expect(topQuery.originalImageBytes, isNotNull);
      expect(topQuery.normalizedCropRect, isNotNull);
    });

    test('produces L2-normalized 40-float compact vector with high color discrimination', () async {
      final red1 = await VisualSearchService.instance.analyzeImageBytes(
        _makeSolidGarmentPng(212, 36, 44),
      );
      final red2 = await VisualSearchService.instance.analyzeImageBytes(
        _makeSolidGarmentPng(198, 42, 50),
      );
      final green = await VisualSearchService.instance.analyzeImageBytes(
        _makeSolidGarmentPng(28, 152, 74),
      );

      expect(red1.compactVector.length, equals(40));
      final norm = math.sqrt(
        red1.compactVector.fold<double>(0.0, (s, v) => s + v * v),
      );
      expect(norm, closeTo(1.0, 0.01));

      final sameColorSim = VisualSearchService.instance.compareHistograms(
        red1.compactVector,
        red2.compactVector,
      );
      final diffColorSim = VisualSearchService.instance.compareHistograms(
        red1.compactVector,
        green.compactVector,
      );
      expect(sameColorSim, greaterThan(0.90));
      expect(sameColorSim, greaterThan(diffColorSim + 0.30));
    });

    test('distinguishes plain vs striped fabric patterns', () async {
      final plain = await VisualSearchService.instance.analyzeImageBytes(
        _makeSolidGarmentPng(30, 50, 95),
      );
      final striped = await VisualSearchService.instance.analyzeImageBytes(
        _makeStripedGarmentPng(),
      );

      expect(plain.pattern, equals(VisualPatternType.plain));
      expect(striped.pattern, equals(VisualPatternType.striped));
    });

    test('selectedGarmentType suppresses cross-category false positives', () async {
      final query = await VisualSearchService.instance.analyzeImageBytes(
        _makeSolidGarmentPng(210, 35, 45),
        selectedGarmentType: 'فستان',
      );

      final dressScore = VisualSearchService.instance.scoreTextAndColorMetadata(
        query: query,
        productColors: const ['أحمر'],
        productName: 'فستان سهرة كلاسيك',
        categoryName: 'فساتين',
      );
      final shoeScore = VisualSearchService.instance.scoreTextAndColorMetadata(
        query: query,
        productColors: const ['أحمر'],
        productName: 'حذاء رياضي مريح',
        categoryName: 'أحذية',
      );

      expect(dressScore, greaterThan(0.8));
      expect(shoeScore, lessThan(0.35));
    });

    test('getVisualSearchPage invokes server-side get_visual_search_page RPC with 40-dim vector', () async {
      Map<String, dynamic>? sentBody;
      final client = SupabaseClient(
        'https://example.com',
        'anon',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          expect(request.url.path, endsWith('/rpc/get_visual_search_page'));
          sentBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode([
              {
                'id': 'prod-vis-1',
                'shop_id': 'shop-1',
                'category_id': 'cat-1',
                'name': 'فستان أحمر سهرة',
                'price': 185,
                'status': 'published',
                'created_at': '2026-12-01T10:00:00Z',
                'rating_avg': 4.8,
                'rating_count': 12,
                'shop_name': 'بوتيك الأناقة',
                'category_name': 'فساتين',
                'cover_image': 'https://example.com/red_dress.jpg',
                'total_stock': 5,
                'available_colors': ['أحمر'],
                'available_sizes': ['M', 'L'],
                'is_favorite': false,
                'visual_score': 0.91,
              },
            ]),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);

      final visualQuery = await VisualSearchService.instance.analyzeImageBytes(
        _makeSolidGarmentPng(210, 38, 46),
        selectedGarmentType: 'فستان',
      );
      final repo = CustomerRepository(client: client);
      final page = await repo.getVisualSearchPage(
        visualQuery: visualQuery,
        filter: ProductFilter.empty,
      );

      expect(sentBody, isNotNull);
      expect(sentBody!['p_primary_color'], equals('أحمر'));
      expect(sentBody!['p_garment_keyword'], equals('فستان'));
      expect((sentBody!['p_vector'] as List).length, equals(40));
      expect(page.items.length, equals(1));
      expect(page.items.single.id, equals('prod-vis-1'));
      expect(page.items.single.name, equals('فستان أحمر سهرة'));
    });

    testWidgets(
      'visual search crop & review sheet and toolbar re-crop banner render cleanly on 360x780 RTL',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final initial = (await tester.runAsync(
          () => VisualSearchService.instance.analyzeImageBytes(
            _makeTwoGarmentOutfitPng(),
            cropRect: const Rect.fromLTRB(0.10, 0.04, 0.90, 0.48),
          ),
        ))!;
        ActiveVisualSearchStore.instance.setQuery(initial);

        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: AppFilterToolbar(
                  searchValue: initial.searchQueryText,
                  onSearchChanged: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('تعديل القص'), findsOneWidget);

        // Open crop & confirmation sheet from the banner button
        await tester.tap(find.text('تعديل القص'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('تحديد القطعة للبحث'), findsOneWidget);
        expect(find.text('بحث بهذه الصورة'), findsOneWidget);

        // Select garment type chip and submit
        await tester.tap(find.text('جاكيت'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('بحث بهذه الصورة'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(
          ActiveVisualSearchStore.instance.currentQuery.value?.selectedGarmentType,
          equals('جاكيت'),
        );
      },
    );
  });
}
