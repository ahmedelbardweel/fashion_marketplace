import 'dart:convert';

import 'package:fashion_marketplace/core/cache/app_memory_cache.dart';
import 'package:fashion_marketplace/core/search/search_history_service.dart';
import 'package:fashion_marketplace/core/search/search_suggestions.dart';
import 'package:fashion_marketplace/core/widgets/app_filter_bar.dart';
import 'package:fashion_marketplace/features/customer/data/customer_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUp(() async {
    AppMemoryCache.instance.clear();
    SharedPreferences.setMockInitialValues({});
    await SearchHistoryService.instance.clear();
  });

  test('SearchHistoryService records, deduplicates, removes and clears terms', () async {
    final history = SearchHistoryService.instance;
    await history.record('فستان');
    await history.record('حذاء');
    await history.record('فستان');
    expect(history.history.value, ['فستان', 'حذاء']);

    await history.remove('حذاء');
    expect(history.history.value, ['فستان']);

    await history.clear();
    expect(history.history.value, isEmpty);
  });

  test('getSearchSuggestions calls get_search_suggestions RPC and skips <2 chars', () async {
    var calls = 0;
    final client = SupabaseClient(
      'https://example.com',
      'anon',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        calls++;
        expect(request.url.path, endsWith('/rpc/get_search_suggestions'));
        return http.Response(
          jsonEncode({
            'categories': [
              {'id': 'cat-1', 'name': 'فساتين سهرة'},
            ],
            'shops': [
              {'id': 'shop-1', 'name': 'متجر الأناقة'},
            ],
            'products': [
              {
                'id': 'prod-1',
                'name': 'فستان أحمر فاخر',
                'price': 120,
                'discount_percent': 25,
                'category_name': 'فساتين سهرة',
              },
            ],
          }),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);

    final repo = CustomerRepository(client: client);
    final tooShort = await repo.getSearchSuggestions('ف');
    expect(tooShort.isEmpty, isTrue);
    expect(calls, 0);

    final res = await repo.getSearchSuggestions('فس');
    expect(calls, 1);
    expect(res.categories.single.name, 'فساتين سهرة');
    expect(res.shops.single.name, 'متجر الأناقة');
    expect(res.products.single.name, 'فستان أحمر فاخر');
    expect(res.products.single.discountPercent, 25);
  });

  testWidgets(
    'AppFilterToolbar displays popular/recent searches on focus and live suggestions while typing',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await SearchHistoryService.instance.record('عباية سوداء');

      var currentQuery = '';
      SearchProductSuggestion? tappedProduct;
      SearchCategorySuggestion? tappedCategory;

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return AppFilterToolbar(
                    searchValue: currentQuery,
                    enableSearchHistory: true,
                    showPopularSearches: true,
                    onSearchChanged: (v) => setState(() => currentQuery = v),
                    onFetchSuggestions: (q) async => const SearchSuggestionsResult(
                      categories: [
                        SearchCategorySuggestion(id: 'c1', name: 'فساتين'),
                      ],
                      shops: [
                        SearchShopSuggestion(id: 's1', name: 'متجر النخبة'),
                      ],
                      products: [
                        SearchProductSuggestion(
                          id: 'p1',
                          name: 'فستان سهرة أحمر',
                          price: 150,
                          discountPercent: 20,
                          categoryName: 'فساتين',
                        ),
                      ],
                    ),
                    onCategorySuggestionTap: (c) => tappedCategory = c,
                    onProductSuggestionTap: (p) => tappedProduct = p,
                  );
                },
              ),
            ),
          ),
        ),
      );

      // Resting state: panel hidden
      expect(find.text('عمليات البحث الأخيرة'), findsNothing);
      expect(find.text('بحث شائع'), findsNothing);

      // Focus search box: recent & popular appear
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('عمليات البحث الأخيرة'), findsOneWidget);
      expect(find.text('عباية سوداء'), findsOneWidget);
      expect(find.text('بحث شائع'), findsOneWidget);

      // Type 2+ chars: live suggestions appear
      await tester.enterText(find.byType(TextField), 'فس');
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(find.text('فساتين'), findsAtLeastNWidgets(1));
      expect(find.text('متجر النخبة'), findsOneWidget);
      expect(find.text('فستان سهرة أحمر'), findsOneWidget);
      expect(find.text('-20%'), findsOneWidget);

      // Tap suggested product
      await tester.tap(find.text('فستان سهرة أحمر'));
      await tester.pumpAndSettle();
      expect(tappedProduct?.id, 'p1');
      expect(tappedCategory, isNull);
    },
  );
}
