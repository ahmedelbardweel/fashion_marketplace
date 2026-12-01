import 'dart:convert';

import 'package:fashion_marketplace/core/cache/app_memory_cache.dart';
import 'package:fashion_marketplace/core/filtering/filter_models.dart';
import 'package:fashion_marketplace/core/pagination/product_cursor.dart';
import 'package:fashion_marketplace/features/admin/data/admin_repository.dart';
import 'package:fashion_marketplace/features/shop/data/shop_catalog_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUp(() => AppMemoryCache.instance.clear());

  test('admin products page uses get_admin_products_page RPC with keyset cursor', () async {
    http.Request? sent;
    final client = SupabaseClient(
      'https://example.com',
      'anon',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        sent = request;
        expect(request.url.path, endsWith('/rpc/get_admin_products_page'));
        return http.Response(
          jsonEncode([
            {
              'id': '00000000-0000-0000-0000-000000000001',
              'name': 'shirt blue',
              'price': 30,
              'status': 'published',
              'updated_at': '2026-01-01T00:00:00Z',
              'cursor': {
                'id': '00000000-0000-0000-0000-000000000001',
                'updated_at': '2026-01-01T00:00:00Z',
                'price': 30,
                'name': 'shirt blue',
                'sort': 'price_asc',
              },
            },
          ]),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);

    final cursor = {
      'id': '00000000-0000-0000-0000-000000000002',
      'updated_at': '2026-01-01T00:00:00Z',
      'price': 20,
      'sort': 'price_asc',
    };
    final page = await AdminRepository(client: client).fetchProductsPage(
      limit: 1,
      offset: 900000,
      search: 'shirt blue',
      sort: ProductSortOption.priceAsc,
      cursor: cursor,
    );
    final body = jsonDecode(sent!.body) as Map<String, dynamic>;
    expect(body['p_sort'], 'price_asc');
    expect(body['p_limit'], 1);
    expect(body['p_search'], 'shirt blue');
    expect(body['p_cursor'], cursor);
    expect(page.nextCursor?['id'], '00000000-0000-0000-0000-000000000001');
  });

  test('shop products & offers use get_shop_products_page RPC with offer filter and cursor', () async {
    final requests = <Map<String, dynamic>>[];
    final client = SupabaseClient(
      'https://example.com',
      'anon',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        expect(request.url.path, endsWith('/rpc/get_shop_products_page'));
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        requests.add(body);
        final isSecond = body['p_cursor'] != null;
        return http.Response(
          jsonEncode([
            {
              'id': isSecond
                  ? '00000000-0000-0000-0000-000000000002'
                  : '00000000-0000-0000-0000-000000000001',
              'shop_id': '00000000-0000-0000-0000-000000000099',
              'name': isSecond ? 'offer 2' : 'offer 1',
              'price': 80,
              'original_price': 100,
              'discount_amount': 20,
              'discount_percent': 20,
              'status': 'published',
              'updated_at': '2026-01-01T00:00:00Z',
              'cursor': {
                'id': isSecond
                    ? '00000000-0000-0000-0000-000000000002'
                    : '00000000-0000-0000-0000-000000000001',
                'updated_at': '2026-01-01T00:00:00Z',
                'price': 80,
                'name': isSecond ? 'offer 2' : 'offer 1',
                'sort': 'newest',
              },
            },
          ]),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);

    final repo = ShopCatalogRepository(client: client);
    final p1 = await repo.fetchMyProductsPage(
      limit: 1,
      offset: 0,
      offerFilter: 'with_offer',
    );
    expect(p1.items.single.id, '00000000-0000-0000-0000-000000000001');
    expect(p1.nextCursor?['sort'], 'newest');
    expect(requests.first['p_offer_filter'], 'with_offer');

    final p2 = await repo.fetchMyProductsPage(
      limit: 1,
      offset: 1,
      cursor: p1.nextCursor,
      offerFilter: 'with_offer',
    );
    expect(p2.items.single.id, '00000000-0000-0000-0000-000000000002');
    expect(requests.last['p_cursor'], p1.nextCursor);
  });

  test(
    'deep inventory fallback page uses bounded cursor, deterministic order and zero offset when RPC is missing',
    () async {
      http.Request? sent;
      final client = SupabaseClient(
        'https://example.com',
        'anon',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/rpc/get_admin_products_page')) {
            return http.Response(
              jsonEncode({'code': 'PGRST202', 'message': 'Could not find the function'}),
              404,
              request: request,
              headers: {'content-type': 'application/json'},
            );
          }
          sent = request;
          return http.Response(
            jsonEncode([
              {
                'id': '00000000-0000-0000-0000-000000000001',
                'name': 'shirt blue',
                'price': 30,
                'status': 'published',
                'updated_at': '2026-01-01T00:00:00Z',
              },
            ]),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final page = await AdminRepository(client: client).fetchProductsPage(
        limit: 1,
        offset: 900000,
        search: 'shirt blue',
        sort: ProductSortOption.priceAsc,
        cursor: {
          'id': '00000000-0000-0000-0000-000000000002',
          'updated_at': '2026-01-01T00:00:00Z',
          'price': 20,
        },
      );
      expect(sent!.url.queryParameters['offset'], '0');
      expect(sent!.url.queryParameters['limit'], '1');
      expect(sent!.url.queryParameters['price'], 'gte.20');
      expect(
        sent!.url.queryParameters['order'],
        'price.asc.nullslast,updated_at.desc.nullslast,id.desc.nullslast',
      );
      expect(
        sent!.url.queryParametersAll['or']!.length,
        2,
      ); // search AND cursor
      expect(
        sent!.url.queryParametersAll['or']!.last,
        contains('price.gt."20"'),
      );
      expect(page.nextCursor?['id'], '00000000-0000-0000-0000-000000000001');
    },
  );

  test('product names are escaped as values in cursor grammar', () async {
    http.Request? sent;
    final client = SupabaseClient(
      'https://example.com',
      'anon',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        sent = request;
        return http.Response(
          '[]',
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);
    await applyProductCursor(
      client.from('products').select(),
      {'id': 'id', 'updated_at': '2026-01-01', 'name': 'a",id.gt.x\\b'},
      field: 'name',
      ascending: true,
    );
    expect(sent!.url.queryParameters['name'], r'gte.a",id.gt.x\b');
    expect(
      sent!.url.queryParameters['or'],
      contains(r'name.gt."a\",id.gt.x\\b"'),
    );
    expect(
      () => applyProductCursor(
        client.from('products').select(),
        {},
        field: 'updated_at',
        ascending: false,
      ),
      throwsFormatException,
    );
  });
}
