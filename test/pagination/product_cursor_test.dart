import 'dart:convert';

import 'package:fashion_marketplace/core/pagination/product_cursor.dart';
import 'package:fashion_marketplace/core/filtering/filter_models.dart';
import 'package:fashion_marketplace/features/admin/data/admin_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test(
    'deep inventory page uses cursor, deterministic order and zero offset',
    () async {
      http.Request? sent;
      final client = SupabaseClient(
        'https://example.com',
        'anon',
        httpClient: MockClient((request) async {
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
