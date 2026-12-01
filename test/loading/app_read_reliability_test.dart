import 'dart:async';

import 'package:fashion_marketplace/core/cache/app_memory_cache.dart';
import 'package:fashion_marketplace/core/network/catalog_retry.dart';
import 'package:fashion_marketplace/core/network/network_guard.dart';
import 'package:fashion_marketplace/core/network/read_fallback.dart';
import 'package:fashion_marketplace/core/offline/offline_providers.dart';
import 'package:fashion_marketplace/core/offline/read_recovery.dart';
import 'package:fashion_marketplace/core/pagination/paginated_state.dart';
import 'package:fashion_marketplace/features/admin/data/admin_repository.dart';
import 'package:fashion_marketplace/features/customer/data/customer_repository.dart';
import 'package:fashion_marketplace/features/shop/data/shop_catalog_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => AppMemoryCache.instance.clear());

  test('failed read accepts cached content but rejects unverified emptiness', () {
    final failure = AppNetworkException.noInternet();
    final fallback = ReadFallback()..capture(failure);
    expect(fallback.require(['cached']), ['cached']);
    expect(() => fallback.require(<String>[]), throwsA(same(failure)));
    expect(() => fallback.require(null), throwsA(same(failure)));
    expect(() => fallback.require(const PaginatedPage<String>(items: [])), throwsA(same(failure)));
    fallback.capture(const PostgrestException(message: 'forbidden', code: '42501'));
    expect(() => fallback.require(['private cached data']), throwsA(isA<PostgrestException>()));
  });

  test('nested reads share one retry budget', () async {
    var calls = 0;
    await expectLater(retryCatalogRead(() => retryCatalogRead(() async {
      calls++;
      throw TimeoutException('offline');
    }, delay: (_) async {}), delay: (_) async {}), throwsA(isA<TimeoutException>()));
    expect(calls, 2);
  });

  for (final role in ['customer', 'shop', 'admin']) {
    test('$role first-install read failure never becomes an empty list', () async {
      final failure = AppNetworkException.noInternet();
      final client = SupabaseClient('https://example.com', 'anon',
        httpClient: MockClient((_) async => throw failure));
      addTearDown(client.dispose);
      final Future<Object> read = switch (role) {
        'customer' => CustomerRepository(client: client).getBanners(),
        'shop' => ShopCatalogRepository(client: client).fetchActiveCategories(),
        _ => AdminRepository(client: client).fetchUsers(),
      };
      await expectLater(read, throwsA(same(failure)));
    });
    test('$role successful empty result remains a valid empty list', () async {
      final client = SupabaseClient('https://example.com', 'anon',
        httpClient: MockClient((request) async => http.Response('[]', 200,
          request: request, headers: {'content-type': 'application/json'})));
      addTearDown(client.dispose);
      final Future<Object> read = switch (role) {
        'customer' => CustomerRepository(client: client).getBanners(),
        'shop' => ShopCatalogRepository(client: client).fetchActiveCategories(),
        _ => AdminRepository(client: client).fetchUsers(),
      };
      expect(await read, isEmpty);
    });
  }

  test('order mutation is not replayed by the shared read policy', () async {
    var calls = 0;
    final client = SupabaseClient('https://example.com', 'anon',
      httpClient: MockClient((_) async { calls++; throw AppNetworkException.unreachable(); }));
    addTearDown(client.dispose);
    await expectLater(AdminRepository(client: client).updateOrderStatus(
      orderId: 'order', status: 'delivered'), throwsA(isA<AppNetworkException>()));
    expect(calls, 1);
  });

  test('read providers reload on reconnect, not on initial online emission', () async {
    final online = StateProvider<bool>((ref) => false);
    var reads = 0;
    final provider = FutureProvider.autoDispose<int>((ref) async {
      ref.recoverReadOnReconnect();
      return ++reads;
    });
    final container = ProviderContainer(overrides: [
      isOnlineProvider.overrideWith((ref) => ref.watch(online)),
    ]);
    addTearDown(container.dispose);
    final subscription = container.listen(provider, (_, _) {});
    addTearDown(subscription.close);
    expect(await container.read(provider.future), 1);
    container.read(online.notifier).state = true;
    await container.pump();
    expect(await container.read(provider.future), 2);
    expect(reads, 2);
  });
}
