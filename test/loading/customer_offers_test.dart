import 'dart:async';
import 'dart:convert';

import 'package:fashion_marketplace/core/cache/app_memory_cache.dart';
import 'package:fashion_marketplace/features/admin/domain/models/catalog_models.dart';
import 'package:fashion_marketplace/features/auth/presentation/providers/auth_provider.dart';
import 'package:fashion_marketplace/features/customer/data/customer_repository.dart';
import 'package:fashion_marketplace/features/customer/domain/models/customer_product.dart';
import 'package:fashion_marketplace/features/customer/presentation/providers/customer_providers.dart';
import 'package:fashion_marketplace/features/customer/presentation/screens/customer_offers_screen.dart';
import 'package:fashion_marketplace/features/customer/presentation/widgets/customer_shell.dart';
import 'package:fashion_marketplace/router/routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _TestAuthController extends StateNotifier<AuthSessionState>
    implements AuthController {
  _TestAuthController()
    : super(const AuthSessionState(status: AuthStatus.unauthenticated));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOffersRepository extends Fake implements CustomerRepository {
  int calls = 0;
  Future<PaginatedPage<CustomerProduct>> Function({
    String? categoryId,
    String? search,
    required int limit,
    required int offset,
    Map<String, dynamic>? cursor,
    bool forceRefresh,
  })?
  onGetOffers;

  @override
  void invalidateCatalogCache({bool includeStatic = false}) {}

  @override
  Future<PaginatedPage<CustomerProduct>?> getCachedOffersPage({
    String? categoryId,
    String? search,
    int limit = kProductPageSize,
  }) async => null;

  @override
  Future<PaginatedPage<CustomerProduct>> getOffersPage({
    String? categoryId,
    String? search,
    required int limit,
    required int offset,
    Map<String, dynamic>? cursor,
    bool forceRefresh = false,
  }) {
    calls++;
    return onGetOffers!(
      categoryId: categoryId,
      search: search,
      limit: limit,
      offset: offset,
      cursor: cursor,
      forceRefresh: forceRefresh,
    );
  }
}

Map<String, dynamic> _offerRow(int index, {int discount = 30}) => {
  'id': '00000000-0000-0000-0000-${index.toString().padLeft(12, '0')}',
  'shop_id': 'shop-1',
  'shop_name': 'متجر العروض',
  'name': 'فستان عرض $index',
  'price': 70,
  'original_price': 100,
  'discount_amount': 30,
  'discount_percent': discount,
  'status': 'published',
  'total_stock': 5,
  'cursor': {
    'id': '00000000-0000-0000-0000-${index.toString().padLeft(12, '0')}',
    'created_at': '2026-11-30T10:00:00Z',
    'discount_percent': discount,
    'sort': 'offers',
  },
};

void main() {
  setUp(() => AppMemoryCache.instance.clear());

  test('getOffersPage calls get_offers_page RPC and chains keyset cursors', () async {
    final requests = <Map<String, dynamic>>[];
    final client = SupabaseClient(
      'https://example.com',
      'anon',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        expect(request.url.path, endsWith('/rpc/get_offers_page'));
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        requests.add(body);
        final isSecondPage = body['p_cursor'] != null;
        final rows = isSecondPage
            ? [_offerRow(3, discount: 20)]
            : [_offerRow(1, discount: 40), _offerRow(2, discount: 30)];
        return http.Response(
          jsonEncode(rows),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);

    final repo = CustomerRepository(client: client);
    final page1 = await repo.getOffersPage(limit: 2, offset: 0);
    expect(page1.items.length, 2);
    expect(page1.items.first.discountPercent, 40);
    expect(page1.nextCursor?['sort'], 'offers');

    final page2 = await repo.getOffersPage(
      limit: 2,
      offset: 2,
      cursor: page1.nextCursor,
    );
    expect(page2.items.length, 1);
    expect(page2.nextCursor, isNull);
    expect(requests.length, 2);
    expect(requests.last['p_cursor'], page1.nextCursor);
  });

  testWidgets('CustomerBottomNav places Offers next to Products on narrow RTL viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final router = GoRouter(
      initialLocation: AppRoutes.customerCatalog,
      routes: [
        GoRoute(
          path: AppRoutes.customerHome,
          builder: (_, _) => const Scaffold(bottomNavigationBar: CustomerBottomNav()),
        ),
        GoRoute(
          path: AppRoutes.customerCatalog,
          builder: (_, _) => const Scaffold(bottomNavigationBar: CustomerBottomNav()),
        ),
        GoRoute(
          path: AppRoutes.customerOffers,
          builder: (_, _) => const Scaffold(bottomNavigationBar: CustomerBottomNav()),
        ),
        GoRoute(
          path: AppRoutes.customerFavorites,
          builder: (_, _) => const Scaffold(bottomNavigationBar: CustomerBottomNav()),
        ),
        GoRoute(
          path: AppRoutes.customerOrders,
          builder: (_, _) => const Scaffold(bottomNavigationBar: CustomerBottomNav()),
        ),
        GoRoute(
          path: AppRoutes.customerProfile,
          builder: (_, _) => const Scaffold(bottomNavigationBar: CustomerBottomNav()),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) =>
              Directionality(textDirection: TextDirection.rtl, child: child!),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final productsX = tester.getCenter(find.text('المنتجات')).dx;
    final offersX = tester.getCenter(find.text('العروض')).dx;
    final favoritesX = tester.getCenter(find.text('المفضلة')).dx;
    // In RTL, items flow right-to-left: المنتجات -> العروض -> المفضلة.
    expect(productsX, greaterThan(offersX));
    expect(offersX, greaterThan(favoritesX));

    await tester.tap(find.text('العروض'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, AppRoutes.customerOffers);
  });

  testWidgets('CustomerOffersScreen shows retry on error and loads offers on retry', (
    tester,
  ) async {
    final repo = _FakeOffersRepository()
      ..onGetOffers =
          ({
            String? categoryId,
            String? search,
            required int limit,
            required int offset,
            Map<String, dynamic>? cursor,
            bool forceRefresh = false,
          }) async => throw TimeoutException('slow');

    final router = GoRouter(
      initialLocation: AppRoutes.customerOffers,
      routes: [
        GoRoute(
          path: AppRoutes.customerOffers,
          builder: (_, _) => const CustomerOffersScreen(),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => _TestAuthController()),
          customerRepositoryProvider.overrideWithValue(repo),
          customerCategoriesProvider.overrideWith((_) async => const <CatalogCategory>[]),
          customerUnreadNotificationsCountProvider.overrideWithValue(0),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) =>
              Directionality(textDirection: TextDirection.rtl, child: child!),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('إعادة المحاولة'), findsOneWidget);

    repo.onGetOffers =
        ({
          String? categoryId,
          String? search,
          required int limit,
          required int offset,
          Map<String, dynamic>? cursor,
          bool forceRefresh = false,
        }) async => PaginatedPage<CustomerProduct>(
          items: [CustomerProduct.fromLiteFeedMap(_offerRow(1, discount: 35))],
          rawCount: 1,
        );

    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();

    expect(repo.calls, 2);
    expect(find.text('-35%'), findsOneWidget);
  });
}
