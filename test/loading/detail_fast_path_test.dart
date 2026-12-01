import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fashion_marketplace/features/auth/presentation/providers/auth_provider.dart';
import 'package:fashion_marketplace/features/customer/presentation/providers/customer_providers.dart';
import 'package:fashion_marketplace/features/customer/domain/models/customer_product.dart';
import 'package:fashion_marketplace/core/widgets/loading_fixtures.dart';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:fashion_marketplace/core/cache/app_memory_cache.dart';
import 'package:fashion_marketplace/features/customer/data/customer_repository.dart';

class _Auth extends StateNotifier<AuthSessionState> implements AuthController {
  _Auth() : super(const AuthSessionState(status: AuthStatus.unauthenticated));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Repo extends Fake implements CustomerRepository {
  final result = Completer<CustomerProduct?>();
  @override
  Future<CustomerProduct?> getCachedProductDetails(String id) async =>
      LoadingFixtures.product;
  @override
  Future<CustomerProduct?> getProductDetails(
    String id, {
    bool forceRefresh = false,
  }) => result.future;
}

void main() {
  test(
    'cached detail appears while network refresh is still pending',
    () async {
      final repo = _Repo();
      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith((_) => _Auth()),
          customerRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      final provider = customerProductDetailsProvider('cached');
      container.listen(provider, (_, __) {});
      await Future<void>.delayed(Duration.zero);
      expect(container.read(provider).valueOrNull, LoadingFixtures.product);
      expect(repo.result.isCompleted, false);
      repo.result.complete(LoadingFixtures.product.copyWith(isFavorite: true));
      await Future<void>.delayed(Duration.zero);
      expect(container.read(provider).valueOrNull?.isFavorite, true);
    },
  );
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'detail renders from one request without waiting for reviews or favorites',
    () async {
      AppMemoryCache.instance.clear();
      final paths = <String>[];
      final client = SupabaseClient(
        'https://example.com',
        'anon',
        httpClient: MockClient((request) async {
          paths.add(request.url.path);
          return http.Response(
            jsonEncode({
              'id': 'fast-product',
              'shop_id': 'shop',
              'category_id': 'category',
              'name': 'Shirt',
              'price': 20,
              'status': 'published',
              'catalog_rating_avg': 4.25,
              'catalog_rating_count': 4000,
              'shops': {'name': 'Shop'},
              'categories': {'name': 'Clothing'},
              'variants': [],
              'images': [],
            }),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final repo = CustomerRepository(client: client);
      final product = await repo.getProductDetails(
        'fast-product',
        forceRefresh: true,
      );
      expect(paths, ['/rest/v1/products']);
      expect(product!.ratingAvg, 4.25);
      expect(product.ratingCount, 4000);
      expect(
        (await repo.getCachedProductDetails('fast-product'))?.id,
        product.id,
      );
      expect(paths.length, 1);
    },
  );
}
