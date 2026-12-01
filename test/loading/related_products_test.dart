import 'dart:async';
import 'dart:convert';

import 'package:fashion_marketplace/core/cache/app_memory_cache.dart';
import 'package:fashion_marketplace/core/pagination/paginated_state.dart';
import 'package:fashion_marketplace/core/widgets/product_grid_skeleton.dart';
import 'package:fashion_marketplace/features/customer/data/catalog_feed_service.dart';
import 'package:fashion_marketplace/features/customer/data/customer_repository.dart';
import 'package:fashion_marketplace/features/customer/domain/models/customer_product.dart';
import 'package:fashion_marketplace/features/customer/presentation/providers/customer_providers.dart';
import 'package:fashion_marketplace/features/customer/presentation/widgets/related_products_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RelatedRepo extends Fake implements CustomerRepository {
  int calls = 0;
  Future<PaginatedPage<CustomerProduct>> Function()? load;
  @override
  Future<PaginatedPage<CustomerProduct>> getRelatedProductsPage({
    required String categoryId, required String excludeProductId,
    required int limit, Map<String, dynamic>? cursor, bool forceRefresh = false,
  }) {
    calls++;
    expect(categoryId, 'category');
    expect(excludeProductId, 'open');
    return load!();
  }
}

void main() {
  setUp(() => AppMemoryCache.instance.clear());
  for (final anchor in ['p1', 'absent']) {
    test('related cursor neither skips nor repeats rows when anchor is $anchor', () async {
      final requests = <Map<String, dynamic>>[];
      final client = SupabaseClient('https://example.com', 'anon',
        httpClient: MockClient((request) async {
          final params = jsonDecode(request.body) as Map<String, dynamic>;
          requests.add(params);
          final after = params['p_cursor']?['position'] as int? ?? 0;
          final rows = [for (var i = after + 1; i <= 7; i++) {
            'id': 'p$i', 'category_id': 'category', 'name': 'item$i',
            'cursor': {'position': i},
          }].take(params['p_limit'] as int).toList();
          return http.Response(jsonEncode(rows), 200, request: request,
            headers: {'content-type': 'application/json'});
        }));
      addTearDown(client.dispose);
      final fetcher = cursorPageFetcher((offset, limit, cursor) => CatalogFeedService(client).fetch(
        filters: {'p_category_ids': ['category'], 'p_sort': 'newest'}, limit: limit,
        cursor: cursor, excludeProductId: anchor));
      final ids = <String>[];
      for (var offset = 0;; offset += 2) {
        final page = await fetcher(offset, 2);
        ids.addAll(page.items.map((p) => p.id));
        if (page.items.length < 2) break;
      }
      expect(ids, [for (var i = 1; i <= 7; i++) if ('p$i' != anchor) 'p$i']);
      expect(requests.every((r) => r['p_limit'] == 3), isTrue);
      expect(requests.every((r) => (r['p_category_ids'] as List).single == 'category'), isTrue);
    });
  }

  Widget wrap(RelatedRepo repo, {String? category = 'category'}) => ProviderScope(
    overrides: [customerRepositoryProvider.overrideWithValue(repo)],
    child: MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: RelatedProductsSection(productId: 'open', categoryId: category,
        onToggleFavorite: (_) async {}),
    ))),
  );

  testWidgets('missing category hides the section and does not fetch a general catalog', (tester) async {
    final repo = RelatedRepo();
    await tester.pumpWidget(wrap(repo, category: null));
    expect(repo.calls, 0);
    expect(find.text('منتجات من نفس التصنيف'), findsNothing);
  });

  testWidgets('initial skeleton becomes a confirmed same-category empty result', (tester) async {
    final gate = Completer<PaginatedPage<CustomerProduct>>();
    final repo = RelatedRepo()..load = () => gate.future;
    await tester.pumpWidget(wrap(repo));
    await tester.pump();
    expect(find.byType(ProductGridSkeleton), findsOneWidget);
    gate.complete(const PaginatedPage(items: []));
    await tester.pumpAndSettle();
    expect(find.text('لا توجد منتجات أخرى في هذا التصنيف'), findsOneWidget);
  });

  testWidgets('failed related read exposes retry instead of hiding as empty', (tester) async {
    final repo = RelatedRepo()..load = () async => throw TimeoutException('slow');
    await tester.pumpWidget(wrap(repo));
    await tester.pumpAndSettle();
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.text('لا توجد منتجات أخرى في هذا التصنيف'), findsNothing);
    repo.load = () async => const PaginatedPage(items: []);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(repo.calls, 2);
    expect(find.text('لا توجد منتجات أخرى في هذا التصنيف'), findsOneWidget);
  });
}
