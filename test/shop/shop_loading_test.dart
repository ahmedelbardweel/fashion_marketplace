import 'package:fashion_marketplace/core/filtering/filter_models.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fashion_marketplace/features/auth/domain/models/app_user.dart';
import 'package:fashion_marketplace/features/auth/domain/models/user_role.dart';
import 'package:fashion_marketplace/features/auth/presentation/providers/auth_provider.dart';
import 'package:fashion_marketplace/features/shop/data/shop_catalog_repository.dart';
import 'package:fashion_marketplace/features/shop/domain/models/shop_product.dart';
import 'package:fashion_marketplace/features/shop/presentation/providers/shop_catalog_providers.dart';

class TestAuth extends StateNotifier<AuthSessionState>
    implements AuthController {
  TestAuth()
    : super(
        const AuthSessionState(
          status: AuthStatus.authenticated,
          user: AppUser(
            id: 'shop-owner',
            email: 'shop@test.com',
            role: UserRole.shop,
            isActive: true,
            profileCompleted: true,
          ),
        ),
      );
  void busy() => state = state.copyWith(isBusy: true);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Repo extends Fake implements ShopCatalogRepository {
  final searches = <String?>[];
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #getCachedMyProductsPage)
      return Future<PaginatedPage<ShopProduct>?>.value(null);
    if (invocation.memberName == #fetchMyProductsPage) {
      searches.add(invocation.namedArguments[#search] as String?);
      return Future.value(
        const PaginatedPage<ShopProduct>(items: [], rawCount: 0),
      );
    }
    return super.noSuchMethod(invocation);
  }
}

void main() {
  test(
    'offers ignore inventory filters, send their own debounced search and stay warm across busy changes',
    () async {
      final repo = Repo();
      final auth = TestAuth();
      final c = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith((_) => auth),
          shopCatalogRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(c.dispose);
      c.read(shopProductFilterProvider.notifier).state = ShopProductFilterState
          .empty
          .copyWith(search: 'inventory');
      c.listen(shopProductsPaginatedProvider, (_, __) {});
      c.listen(shopOfferProductsProvider, (_, __) {});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(repo.searches, containsAll(['inventory', '']));
      final offers = c.read(shopOfferProductsProvider.notifier);
      auth.busy();
      expect(
        identical(c.read(shopOfferProductsProvider.notifier), offers),
        true,
      );
      final before = repo.searches.length;
      c.read(shopOfferSearchProvider.notifier).state = ShopProductFilterState
          .empty
          .copyWith(search: 'shirt');
      c.read(shopOfferSearchProvider.notifier).state = ShopProductFilterState
          .empty
          .copyWith(search: 'shirts');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(repo.searches.skip(before).toList(), ['shirts']);
      expect(c.read(shopProductFilterProvider).search, 'inventory');
    },
  );
}
