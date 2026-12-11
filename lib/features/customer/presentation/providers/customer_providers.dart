import '../../../../core/offline/read_recovery.dart';
import 'dart:async';

import '../../../../core/offline/offline_providers.dart';
import '../../data/catalog_feed_service.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/filtering/filter_models.dart';
export '../../../../core/filtering/filter_models.dart';
import '../../../../core/notifications/read_notifications_provider.dart';
export '../../../../core/notifications/read_notifications_provider.dart';
import '../../../../core/pagination/paginated_state.dart';
export '../../../../core/pagination/paginated_state.dart';
import '../../../../core/search/smart_search_sheets.dart';
import '../../../../core/search/visual_search_service.dart';

import '../../../admin/domain/models/catalog_models.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../data/customer_repository.dart';
import '../../domain/models/cart_item.dart';
import '../../domain/models/customer_order.dart';
import '../../domain/models/customer_product.dart';
import '../../domain/models/customer_shop.dart';

// Repository Provider
final customerRepositoryProvider = Provider<CustomerRepository>((ref) {
  return CustomerRepository();
});

// Profile Completion Controller
final completeCustomerProfileProvider =
    StateNotifierProvider<CompleteCustomerProfileController, AsyncValue<void>>(
      (ref) => CompleteCustomerProfileController(ref),
    );

class CompleteCustomerProfileController
    extends StateNotifier<AsyncValue<void>> {
  CompleteCustomerProfileController(this._ref)
    : super(const AsyncValue.data(null));

  final Ref _ref;

  Future<bool> submit({
    required String fullName,
    required String phone,
    required String city,
    required String address,
  }) async {
    state = const AsyncValue.loading();
    try {
      final user = await _ref
          .read(customerRepositoryProvider)
          .completeProfile(
            fullName: fullName,
            phone: phone,
            city: city,
            address: address,
          );
      _ref.read(authControllerProvider.notifier).setUser(user);
      state = const AsyncValue.data(null);
      return true;
    } catch (error, stack) {
      state = AsyncValue.error(error, stack);
      return false;
    }
  }

  String errorMessage(Object error) {
    return _ref.read(customerRepositoryProvider).mapError(error);
  }
}

extension AutoDisposeCacheFor on Ref<dynamic> {
  /// Keeps an autoDispose provider alive in memory for [duration] after the
  /// last listener unmounts so switching tabs never triggers redundant fetches.
  void cacheFor(Duration duration) {
    final link = keepAlive();
    Timer? timer;
    onCancel(() {
      timer?.cancel();
      timer = Timer(duration, link.close);
    });
    onResume(() {
      timer?.cancel();
    });
    onDispose(() {
      timer?.cancel();
    });
  }
}

// Single-request Home Bootstrap Provider (coalesced in AppMemoryCache)
final homeBootstrapProvider = FutureProvider.autoDispose<bool>((ref) async {
  ref.watch(authControllerProvider.select((state) => state.user?.id));
  ref.recoverReadOnReconnect();
  ref.cacheFor(const Duration(minutes: 3));
  return ref.watch(customerRepositoryProvider).warmHomeBootstrap();
});

// Banners Provider (kept warm across tab switches)
final customerBannersProvider = FutureProvider.autoDispose<List<AdminBanner>>((
  ref,
) async {
  ref.watch(authControllerProvider.select((state) => state.user?.id));
  ref.recoverReadOnReconnect();
  ref.cacheFor(const Duration(minutes: 5));
  final repo = ref.watch(customerRepositoryProvider);
  return repo.getBanners();
});

// Categories Provider (kept warm across tab switches)
final customerCategoriesProvider =
    FutureProvider.autoDispose<List<CatalogCategory>>((ref) async {
      ref.watch(authControllerProvider.select((state) => state.user?.id));
      ref.recoverReadOnReconnect();
      ref.cacheFor(const Duration(minutes: 10));
      final repo = ref.watch(customerRepositoryProvider);
      return repo.getCategories();
    });

// Shops Provider (kept warm across tab switches)
final customerShopsProvider = FutureProvider.autoDispose<List<CustomerShop>>((
  ref,
) async {
  ref.watch(authControllerProvider.select((state) => state.user?.id));
  ref.recoverReadOnReconnect();
  ref.cacheFor(const Duration(minutes: 5));
  final repo = ref.watch(customerRepositoryProvider);
  return repo.getShops();
});

// Single Shop Details Provider (kept warm across navigation)
final customerShopDetailsProvider = FutureProvider.autoDispose
    .family<CustomerShop?, String>((ref, shopId) async {
      ref.watch(authControllerProvider.select((state) => state.user?.id));
      ref.recoverReadOnReconnect();
      ref.cacheFor(const Duration(minutes: 5));
      final repo = ref.watch(customerRepositoryProvider);
      var active = true;
      ref.onDispose(() => active = false);
      final cached = await repo
          .getCachedShopDetails(shopId)
          .timeout(const Duration(milliseconds: 100), onTimeout: () => null);
      if (!active) return cached;
      if (cached != null) ref.state = AsyncData<CustomerShop?>(cached);
      return repo.getShopDetails(shopId, forceRefresh: true);
    });

// Current Filter State Provider (Catalog)
final productFilterProvider = StateProvider<ProductFilter>((ref) {
  return const ProductFilter();
});

// Quick Filter State Provider for Home Feed (kept independent from Catalog)
final homeProductFilterProvider = StateProvider<ProductFilter>((ref) {
  return const ProductFilter();
});

// Shop Public Profile Filter State Provider
final shopPublicProductFilterProvider = StateProvider.autoDispose
    .family<ProductFilter, String>((ref, shopId) {
      return const ProductFilter();
    });

/// Paginated product controller fetching [kProductPageSize] items per
/// request with Stale-While-Revalidate cache hydration, generation-safe
/// filter resets, and 350ms search debouncing.
class PaginatedCustomerProductsNotifier
    extends PaginatedListNotifier<CustomerProduct> {
  factory PaginatedCustomerProductsNotifier({
    required CustomerRepository repository,
    ProductFilter initialFilter = const ProductFilter(),
    String? shopId,
    bool useHomeBootstrap = false,
  }) => PaginatedCustomerProductsNotifier._(
    repository: repository,
    initialFilter: initialFilter,
    shopId: shopId,
    useHomeBootstrap: useHomeBootstrap,
    cursorTrack: CursorPaginationTrack(),
  );

  PaginatedCustomerProductsNotifier._({
    required CustomerRepository repository,
    required ProductFilter initialFilter,
    required this.shopId,
    required this.useHomeBootstrap,
    required CursorPaginationTrack cursorTrack,
  }) : _repository = repository,
       _filter = initialFilter,
       _cursorTrack = cursorTrack,
       super(
         fetcher: _createFetcher(
           repository: repository,
           shopId: shopId,
           filter: initialFilter,
           useHomeBootstrap: useHomeBootstrap,
           track: cursorTrack,
         ),
         initialCacheLoader: (limit) => _loadCachedFirstPage(
           repository: repository,
           shopId: shopId,
           filter: initialFilter,
           limit: limit,
         ),
         itemId: (item) => item.id,
       ) {
    ActiveVisualSearchStore.instance.currentQuery.addListener(
      _onVisualSearchChanged,
    );
  }

  final bool useHomeBootstrap;

  final CustomerRepository _repository;
  final String? shopId;
  final CursorPaginationTrack _cursorTrack;
  int _baseOffset = 0;
  int _rotationStep = 0;
  ProductFilter _filter;
  VisualSearchQuery? _lastVisualQuery =
      ActiveVisualSearchStore.instance.currentQuery.value;
  Timer? _searchDebounce;

  void _onVisualSearchChanged() {
    scheduleMicrotask(() {
      if (!mounted) return;
      final current = ActiveVisualSearchStore.instance.currentQuery.value;
      if (!identical(current, _lastVisualQuery)) {
        _lastVisualQuery = current;
        _searchDebounce?.cancel();
        _resetForCurrentFilter();
      }
    });
  }

  static Future<PaginatedPage<CustomerProduct>?> _loadCachedFirstPage({
    required CustomerRepository repository,
    required String? shopId,
    required ProductFilter filter,
    required int limit,
  }) {
    return repository.getCachedProductsPage(
      categoryId: filter.categoryId,
      shopId: shopId ?? filter.shopId,
      search: filter.search,
      minPrice: filter.minPrice,
      maxPrice: filter.maxPrice,
      color: filter.color,
      size: filter.size,
      inStockOnly: filter.inStockOnly,
      minRating: filter.minRating,
      sort: filter.sort,
      limit: limit,
      offset: 0,
    );
  }

  static PageFetcher<CustomerProduct> _createFetcher({
    required CustomerRepository repository,
    required String? shopId,
    required ProductFilter filter,
    bool useHomeBootstrap = false,
    bool forceRefresh = false,
    CursorPaginationTrack? track,
    Map<String, dynamic>? initialCursor,
    int initialOffset = 0,
  }) => cursorPageFetcher(
    (offset, limit, cursor) => repository.getCatalogPage(
      filter: filter,
      shopId: shopId,
      offset: offset,
      limit: limit,
      cursor: cursor,
      forceRefresh: forceRefresh && offset == initialOffset,
    ),
    track: track,
    initialCursor: initialCursor,
    initialOffset: initialOffset,
  );

  ProductFilter get filter => _filter;

  void updateFilter(ProductFilter next, {bool force = false}) {
    final activeVisual = ActiveVisualSearchStore.instance.currentQuery.value;
    final visualChanged = !identical(activeVisual, _lastVisualQuery);
    if (!force && !visualChanged && next == _filter) return;
    final searchChanged = next.search != _filter.search;
    _filter = next;
    _lastVisualQuery = activeVisual;
    _searchDebounce?.cancel();

    if (!visualChanged &&
        searchChanged &&
        (next.search?.trim().isNotEmpty ?? false)) {
      _searchDebounce = Timer(const Duration(milliseconds: 250), () {
        if (!mounted) return;
        _resetForCurrentFilter(preserveItems: state.items.isNotEmpty);
      });
    } else {
      _resetForCurrentFilter(
        preserveItems: searchChanged && state.items.isNotEmpty,
      );
    }
  }

  void _resetForCurrentFilter({bool preserveItems = false}) {
    final activeFilter = _filter;
    _baseOffset = 0;
    _rotationStep = 0;
    _cursorTrack.clear();
    resetWithFetcher(
      _createFetcher(
        repository: _repository,
        shopId: shopId,
        filter: activeFilter,
        useHomeBootstrap: useHomeBootstrap,
        track: _cursorTrack,
      ),
      nextCacheLoader: (limit) => _loadCachedFirstPage(
        repository: _repository,
        shopId: shopId,
        filter: activeFilter,
        limit: limit,
      ),
      preserveItemsWhileLoading: preserveItems,
    );
  }

  @override
  Future<void> refresh() {
    final activeFilter = _filter;
    _baseOffset = 0;
    _cursorTrack.clear();
    _repository.invalidateCatalogCache();
    return resetWithFetcher(
      _createFetcher(
        repository: _repository,
        shopId: shopId,
        filter: activeFilter,
        useHomeBootstrap: useHomeBootstrap,
        forceRefresh: true,
        track: _cursorTrack,
      ),
      nextCacheLoader: null,
      preserveItemsWhileLoading: true,
    );
  }

  /// Pull-to-refresh advancing past already-displayed products so the user
  /// immediately sees fresh unseen items (wraps cleanly when all items are seen).
  Future<void> refreshUnseen() async {
    final activeFilter = _filter;
    if (activeFilter.hasActiveFilters || state.items.isEmpty) {
      return refresh();
    }
    final displayed = state.fetchedCount > 0
        ? state.fetchedCount
        : state.items.length;
    final nextCursor = _cursorTrack.cursorAfterDisplayed(displayed);
    final canAdvance = nextCursor != null || (state.hasMore && displayed > 0);

    if (!canAdvance) {
      // End of catalog reached — restart cleanly from the beginning (or rotate small lists).
      await refresh();
      if (mounted && !state.hasMore && state.items.length > 2) {
        _rotationStep = (_rotationStep + 1) % state.items.length;
        final shift = (_rotationStep * 4) % state.items.length;
        if (shift > 0) {
          final rotated = [
            ...state.items.sublist(shift),
            ...state.items.sublist(0, shift),
          ];
          state = state.copyWith(items: rotated);
        }
      }
      return;
    }

    final nextOffset = _baseOffset + displayed;
    _baseOffset = nextOffset;
    _repository.invalidateCatalogCache();
    await resetWithFetcher(
      _createFetcher(
        repository: _repository,
        shopId: shopId,
        filter: activeFilter,
        useHomeBootstrap: useHomeBootstrap,
        forceRefresh: true,
        track: _cursorTrack,
        initialCursor: nextCursor,
        initialOffset: nextOffset,
      ),
      nextCacheLoader: null,
      preserveItemsWhileLoading: true,
    );

    if (mounted && state.items.isEmpty && state.initialError == null) {
      await refresh();
    }
  }

  void setProductFavorite(String productId, bool isFavorite) {
    updateWhere(
      (item) => item.id == productId,
      (item) => item.copyWith(isFavorite: isFavorite),
    );
  }

  @override
  void dispose() {
    ActiveVisualSearchStore.instance.currentQuery.removeListener(
      _onVisualSearchChanged,
    );
    _searchDebounce?.cancel();
    super.dispose();
  }
}

/// Paginated favorites controller fetching [kProductPageSize] (6) items per request.
class PaginatedCustomerFavoritesNotifier
    extends PaginatedListNotifier<CustomerProduct> {
  PaginatedCustomerFavoritesNotifier({required CustomerRepository repository})
    : super(
        fetcher: (offset, limit) =>
            repository.getFavoritesPage(limit: limit, offset: offset),
        itemId: (item) => item.id,
      );

  void applyFavoriteChange(CustomerProduct product, bool isFavorite) {
    if (isFavorite) {
      updateWhere(
        (item) => item.id == product.id,
        (item) => item.copyWith(isFavorite: true),
      );
      if (!state.items.any((item) => item.id == product.id)) {
        refresh();
      }
    } else {
      removeWhere((item) => item.id == product.id);
    }
  }
}

// Paginated Products Provider (Catalog — kept warm across tab switches)
final catalogProductsProvider =
    StateNotifierProvider.autoDispose<
      PaginatedCustomerProductsNotifier,
      PaginatedListState<CustomerProduct>
    >((ref) {
      ref.cacheFor(const Duration(minutes: 5));
      final repository = ref.watch(customerRepositoryProvider);
      final initialFilter = ref.read(productFilterProvider);
      final notifier = PaginatedCustomerProductsNotifier(
        repository: repository,
        initialFilter: initialFilter,
      );
      ref.listen<ProductFilter>(
        productFilterProvider,
        (previous, next) => notifier.updateFilter(next),
      );
      ref.listen<bool>(isOnlineProvider, (previous, online) {
        if (previous == false && online) {
          notifier.recoverConnection();
        }
      });
      return notifier;
    });

// Paginated Products Provider (Home feed — independent of static home data)
final homeProductsProvider =
    StateNotifierProvider.autoDispose<
      PaginatedCustomerProductsNotifier,
      PaginatedListState<CustomerProduct>
    >((ref) {
      ref.cacheFor(const Duration(minutes: 5));
      final repository = ref.watch(customerRepositoryProvider);
      final initialFilter = ref.read(homeProductFilterProvider);
      final notifier = PaginatedCustomerProductsNotifier(
        repository: repository,
        initialFilter: initialFilter,
        useHomeBootstrap: true,
      );
      ref.listen<ProductFilter>(
        homeProductFilterProvider,
        (previous, next) => notifier.updateFilter(next),
      );
      ref.listen<bool>(isOnlineProvider, (previous, online) {
        if (previous == false && online) {
          notifier.recoverConnection();
        }
      });
      return notifier;
    });

// Paginated Products Provider (Shop Public Profile — kept warm briefly)
final shopPublicProductsProvider = StateNotifierProvider.autoDispose
    .family<
      PaginatedCustomerProductsNotifier,
      PaginatedListState<CustomerProduct>,
      String
    >((ref, shopId) {
      ref.cacheFor(const Duration(minutes: 3));
      final repository = ref.watch(customerRepositoryProvider);
      final initialFilter = ref.read(shopPublicProductFilterProvider(shopId));
      final notifier = PaginatedCustomerProductsNotifier(
        repository: repository,
        initialFilter: initialFilter,
        shopId: shopId,
      );
      ref.listen<ProductFilter>(
        shopPublicProductFilterProvider(shopId),
        (previous, next) => notifier.updateFilter(next),
      );
      ref.listen<bool>(isOnlineProvider, (previous, online) {
        if (previous == false && online) {
          notifier.recoverConnection();
        }
      });
      return notifier;
    });

typedef RelatedProductsKey = ({String categoryId, String productId});

class RelatedProductsNotifier extends PaginatedListNotifier<CustomerProduct> {
  RelatedProductsNotifier(this.repository, this.key)
    : super(
        fetcher: _fetcherFor(repository, key),
        itemId: (product) => product.id,
      );
  final CustomerRepository repository;
  final RelatedProductsKey key;

  static PageFetcher<CustomerProduct> _fetcherFor(
    CustomerRepository repository,
    RelatedProductsKey key, {
    bool force = false,
  }) => cursorPageFetcher(
    (offset, limit, cursor) => repository.getRelatedProductsPage(
      categoryId: key.categoryId,
      excludeProductId: key.productId,
      limit: limit,
      cursor: cursor,
      forceRefresh: force && offset == 0,
    ),
  );

  @override
  Future<void> refresh() => resetWithFetcher(
    _fetcherFor(repository, key, force: true),
    preserveItemsWhileLoading: true,
  );
}

final relatedProductsProvider = StateNotifierProvider.autoDispose
    .family<
      RelatedProductsNotifier,
      PaginatedListState<CustomerProduct>,
      RelatedProductsKey
    >((ref, key) {
      final notifier = RelatedProductsNotifier(
        ref.watch(customerRepositoryProvider),
        key,
      );
      ref.recoverReadOnReconnect(reload: notifier.recoverConnection);
      return notifier;
    });

// Single Product Details Provider (kept warm for instant revisits)
final productRelatedWarmupProvider = Provider.autoDispose.family<void, String>((ref, productId) {
  final product = ref.watch(customerProductDetailsProvider(productId)).valueOrNull;
  final category = product?.categoryId;
  if (product != null && category != null && category.isNotEmpty) {
    ref.watch(relatedProductsProvider((categoryId: category, productId: product.id)));
  }
});

final customerProductDetailsProvider = FutureProvider.autoDispose
    .family<CustomerProduct?, String>((ref, productId) async {
      ref.watch(authControllerProvider.select((state) => state.user?.id));
      ref.recoverReadOnReconnect();
      ref.cacheFor(const Duration(minutes: 2));
      final repo = ref.watch(customerRepositoryProvider);
      var active = true;
      ref.onDispose(() => active = false);
      final cached = await repo
          .getCachedProductDetails(productId)
          .timeout(const Duration(milliseconds: 100), onTimeout: () => null);
      if (!active) return cached;
      if (cached != null) ref.state = AsyncData<CustomerProduct?>(cached);
      return repo.getProductDetails(productId, forceRefresh: true);
    });

// Product Reviews Provider (coalesced with getProductDetails & kept warm)
final productReviewsProvider = FutureProvider.autoDispose
    .family<List<ProductReview>, String>((ref, productId) async {
      ref.watch(authControllerProvider.select((state) => state.user?.id));
      ref.recoverReadOnReconnect();
      ref.cacheFor(const Duration(minutes: 2));
      return ref.watch(customerRepositoryProvider).getProductReviews(productId);
    });

// Paginated Favorites Provider
final customerFavoritesPaginatedProvider =
    StateNotifierProvider.autoDispose<
      PaginatedCustomerFavoritesNotifier,
      PaginatedListState<CustomerProduct>
    >((ref) {
      ref.cacheFor(const Duration(minutes: 3));
      ref.watch(authControllerProvider.select((s) => s.user?.id));
      final repository = ref.watch(customerRepositoryProvider);
      final notifier = PaginatedCustomerFavoritesNotifier(
        repository: repository,
      );
      ref.recoverReadOnReconnect(reload: notifier.recoverConnection);
      return notifier;
    });

/// Updates loaded paginated product lists in place without losing scroll
/// position or fetched pages when the user toggles a favorite heart.
void syncFavoriteAcrossProductLists(
  WidgetRef ref,
  CustomerProduct product,
  bool isFavorite,
) {
  if (ref.exists(catalogProductsProvider)) {
    ref
        .read(catalogProductsProvider.notifier)
        .setProductFavorite(product.id, isFavorite);
  }
  if (ref.exists(homeProductsProvider)) {
    ref
        .read(homeProductsProvider.notifier)
        .setProductFavorite(product.id, isFavorite);
  }
  if (ref.exists(shopPublicProductsProvider(product.shopId))) {
    ref
        .read(shopPublicProductsProvider(product.shopId).notifier)
        .setProductFavorite(product.id, isFavorite);
  }
  if (ref.exists(customerFavoritesPaginatedProvider)) {
    ref
        .read(customerFavoritesPaginatedProvider.notifier)
        .applyFavoriteChange(product, isFavorite);
  }
  if (ref.exists(offersProductsProvider)) {
    ref
        .read(offersProductsProvider.notifier)
        .updateWhere(
          (item) => item.id == product.id,
          (item) => item.copyWith(isFavorite: isFavorite),
        );
  }
  if (ref.exists(homeOffersPreviewProvider)) {
    ref
        .read(homeOffersPreviewProvider.notifier)
        .updateWhere(
          (item) => item.id == product.id,
          (item) => item.copyWith(isFavorite: isFavorite),
        );
  }
}

/// Filters for the customer offers tab (category + search only; ordering is
/// always "biggest discount first" on the server).
class OffersFilter {
  const OffersFilter({this.categoryId, this.search = ''});

  final String? categoryId;
  final String search;

  bool get hasActiveFilters =>
      (categoryId?.isNotEmpty ?? false) || search.trim().isNotEmpty;

  OffersFilter copyWith({
    String? categoryId,
    bool clearCategory = false,
    String? search,
  }) => OffersFilter(
    categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
    search: search ?? this.search,
  );

  @override
  bool operator ==(Object other) =>
      other is OffersFilter &&
      other.categoryId == categoryId &&
      other.search == search;

  @override
  int get hashCode => Object.hash(categoryId, search);
}

final offersFilterProvider = StateProvider<OffersFilter>(
  (ref) => const OffersFilter(),
);

/// Paginated offers controller: SQLite hydration, keyset cursor pages,
/// debounced search, prefetch and retry inherited from [PaginatedListNotifier].
class PaginatedOffersNotifier extends PaginatedListNotifier<CustomerProduct> {
  factory PaginatedOffersNotifier({
    required CustomerRepository repository,
    OffersFilter initialFilter = const OffersFilter(),
    int pageSize = kProductPageSize,
  }) => PaginatedOffersNotifier._(
    repository: repository,
    initialFilter: initialFilter,
    pageSize: pageSize,
    cursorTrack: CursorPaginationTrack(),
  );

  PaginatedOffersNotifier._({
    required CustomerRepository repository,
    required OffersFilter initialFilter,
    required super.pageSize,
    required CursorPaginationTrack cursorTrack,
  }) : _repository = repository,
       _filter = initialFilter,
       _cursorTrack = cursorTrack,
       super(
         fetcher: _createFetcher(
           repository,
           initialFilter,
           track: cursorTrack,
         ),
         initialCacheLoader: (limit) => repository.getCachedOffersPage(
           categoryId: initialFilter.categoryId,
           search: initialFilter.search,
           limit: limit,
         ),
         itemId: (item) => item.id,
       );

  final CustomerRepository _repository;
  final CursorPaginationTrack _cursorTrack;
  int _baseOffset = 0;
  int _rotationStep = 0;
  OffersFilter _filter;
  Timer? _searchDebounce;

  static PageFetcher<CustomerProduct> _createFetcher(
    CustomerRepository repository,
    OffersFilter filter, {
    bool forceRefresh = false,
    CursorPaginationTrack? track,
    Map<String, dynamic>? initialCursor,
    int initialOffset = 0,
  }) => cursorPageFetcher(
    (offset, limit, cursor) => repository.getOffersPage(
      categoryId: filter.categoryId,
      search: filter.search,
      offset: offset,
      limit: limit,
      cursor: cursor,
      forceRefresh: forceRefresh && offset == initialOffset,
    ),
    track: track,
    initialCursor: initialCursor,
    initialOffset: initialOffset,
  );

  void updateFilter(OffersFilter next) {
    if (next == _filter) return;
    final searchChanged = next.search != _filter.search;
    _filter = next;
    _searchDebounce?.cancel();
    if (searchChanged && next.search.trim().isNotEmpty) {
      _searchDebounce = Timer(const Duration(milliseconds: 250), () {
        if (mounted) _reset(preserveItems: state.items.isNotEmpty);
      });
    } else {
      _reset(preserveItems: searchChanged && state.items.isNotEmpty);
    }
  }

  void _reset({bool preserveItems = false}) {
    final active = _filter;
    _baseOffset = 0;
    _rotationStep = 0;
    _cursorTrack.clear();
    resetWithFetcher(
      _createFetcher(_repository, active, track: _cursorTrack),
      nextCacheLoader: (limit) => _repository.getCachedOffersPage(
        categoryId: active.categoryId,
        search: active.search,
        limit: limit,
      ),
      preserveItemsWhileLoading: preserveItems,
    );
  }

  @override
  Future<void> refresh() {
    _baseOffset = 0;
    _cursorTrack.clear();
    _repository.invalidateCatalogCache();
    return resetWithFetcher(
      _createFetcher(
        _repository,
        _filter,
        forceRefresh: true,
        track: _cursorTrack,
      ),
      nextCacheLoader: null,
      preserveItemsWhileLoading: true,
    );
  }

  /// Pull-to-refresh advancing past already-displayed offers so the user sees
  /// fresh unseen discounted items (wraps cleanly when all offers are seen).
  Future<void> refreshUnseen() async {
    if (_filter.hasActiveFilters || state.items.isEmpty) {
      return refresh();
    }
    final displayed = state.fetchedCount > 0
        ? state.fetchedCount
        : state.items.length;
    final nextCursor = _cursorTrack.cursorAfterDisplayed(displayed);
    final canAdvance = nextCursor != null || (state.hasMore && displayed > 0);

    if (!canAdvance) {
      await refresh();
      if (mounted && !state.hasMore && state.items.length > 2) {
        _rotationStep = (_rotationStep + 1) % state.items.length;
        final shift = (_rotationStep * 4) % state.items.length;
        if (shift > 0) {
          final rotated = [
            ...state.items.sublist(shift),
            ...state.items.sublist(0, shift),
          ];
          state = state.copyWith(items: rotated);
        }
      }
      return;
    }

    final nextOffset = _baseOffset + displayed;
    _baseOffset = nextOffset;
    _repository.invalidateCatalogCache();
    await resetWithFetcher(
      _createFetcher(
        _repository,
        _filter,
        forceRefresh: true,
        track: _cursorTrack,
        initialCursor: nextCursor,
        initialOffset: nextOffset,
      ),
      nextCacheLoader: null,
      preserveItemsWhileLoading: true,
    );

    if (mounted && state.items.isEmpty && state.initialError == null) {
      await refresh();
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    super.dispose();
  }
}

final offersProductsProvider =
    StateNotifierProvider.autoDispose<
      PaginatedOffersNotifier,
      PaginatedListState<CustomerProduct>
    >((ref) {
      ref.cacheFor(const Duration(minutes: 5));
      final notifier = PaginatedOffersNotifier(
        repository: ref.watch(customerRepositoryProvider),
        initialFilter: ref.read(offersFilterProvider),
      );
      ref.listen<OffersFilter>(
        offersFilterProvider,
        (previous, next) => notifier.updateFilter(next),
      );
      ref.recoverReadOnReconnect(reload: notifier.recoverConnection);
      return notifier;
    });

/// Home screen interleaved horizontal offers strip: fetches up to 24 active
/// discounted products so shelves inserted every 20 items show fresh offers.
final homeOffersPreviewProvider =
    StateNotifierProvider.autoDispose<
      PaginatedOffersNotifier,
      PaginatedListState<CustomerProduct>
    >((ref) {
      ref.cacheFor(const Duration(minutes: 5));
      final notifier = PaginatedOffersNotifier(
        repository: ref.watch(customerRepositoryProvider),
        pageSize: 24,
      );
      ref.recoverReadOnReconnect(reload: notifier.recoverConnection);
      return notifier;
    });

// Cart State Notifier (Backed by Supabase public.cart_items)
class CartNotifier extends StateNotifier<List<CartItem>> {
  CartNotifier(this._ref) : super([]) {
    final initialUserId = _ref.read(authControllerProvider).user?.id;
    if (initialUserId != null) {
      Future.microtask(loadFromRemote);
    }
    _ref.listen<String?>(authControllerProvider.select((s) => s.user?.id), (
      previous,
      next,
    ) {
      if (next == null) {
        // Clear local memory only on sign-out so Supabase keeps the user's cart
        state = [];
      } else if (next != previous) {
        loadFromRemote();
      }
    });
  }

  final Ref _ref;

  CustomerRepository get _repo => _ref.read(customerRepositoryProvider);

  Future<void> loadFromRemote() async {
    final remoteItems = await _repo.getCartItems();
    if (!mounted) return;
    state = remoteItems;
  }

  void addItem({
    required CustomerProduct product,
    String? variantId,
    required String color,
    required String size,
    int quantity = 1,
    int maxStock = 999,
  }) {
    final cartItemId = '${product.id}_${color}_$size';
    final existingIndex = state.indexWhere((item) => item.id == cartItemId);
    late final CartItem targetItem;

    if (existingIndex >= 0) {
      final existing = state[existingIndex];
      final newQty = (existing.quantity + quantity).clamp(1, maxStock);
      targetItem = existing.copyWith(quantity: newQty);
      final updated = List<CartItem>.from(state);
      updated[existingIndex] = targetItem;
      state = updated;
    } else {
      targetItem = CartItem(
        id: cartItemId,
        productId: product.id,
        productName: product.name,
        shopId: product.shopId,
        shopName: product.shopName,
        variantId: variantId,
        color: color,
        size: size,
        unitPrice: product.price,
        quantity: quantity.clamp(1, maxStock),
        imagePath: product.coverImage,
        maxStock: maxStock,
      );
      state = [...state, targetItem];
    }

    _repo.upsertCartItem(
      productId: targetItem.productId,
      variantId: targetItem.variantId,
      color: targetItem.color,
      size: targetItem.size,
      quantity: targetItem.quantity,
    );
  }

  void updateQuantity(String cartItemId, int newQty) {
    if (newQty <= 0) {
      removeItem(cartItemId);
      return;
    }
    CartItem? updatedItem;
    state = state.map((item) {
      if (item.id == cartItemId) {
        updatedItem = item.copyWith(quantity: newQty.clamp(1, item.maxStock));
        return updatedItem!;
      }
      return item;
    }).toList();

    if (updatedItem != null) {
      _repo.upsertCartItem(
        productId: updatedItem!.productId,
        variantId: updatedItem!.variantId,
        color: updatedItem!.color,
        size: updatedItem!.size,
        quantity: updatedItem!.quantity,
      );
    }
  }

  void removeItem(String cartItemId) {
    CartItem? removed;
    for (final item in state) {
      if (item.id == cartItemId) {
        removed = item;
        break;
      }
    }
    state = state.where((item) => item.id != cartItemId).toList();
    if (removed != null) {
      _repo.removeCartItem(
        productId: removed.productId,
        color: removed.color,
        size: removed.size,
      );
    }
  }

  void clearCart() {
    state = [];
    _repo.clearCartItems();
  }

  double get totalAmount =>
      state.fold(0.0, (sum, item) => sum + item.totalPrice);

  int get totalItemCount => state.fold(0, (sum, item) => sum + item.quantity);

  Map<String, List<CartItem>> get itemsByShop {
    final map = <String, List<CartItem>>{};
    for (final item in state) {
      map.putIfAbsent(item.shopId, () => []).add(item);
    }
    return map;
  }
}

final cartProvider = StateNotifierProvider<CartNotifier, List<CartItem>>((ref) {
  return CartNotifier(ref);
});

// Product Comparison State Notifier (Backed by Supabase public.comparison_items)
class ProductComparisonNotifier extends StateNotifier<List<CustomerProduct>> {
  ProductComparisonNotifier(this._ref) : super([]) {
    final initialUserId = _ref.read(authControllerProvider).user?.id;
    if (initialUserId != null) {
      Future.microtask(loadFromRemote);
    }
    _ref.listen<String?>(authControllerProvider.select((s) => s.user?.id), (
      previous,
      next,
    ) {
      if (next == null) {
        state = [];
      } else if (next != previous) {
        loadFromRemote();
      }
    });
  }

  final Ref _ref;

  CustomerRepository get _repo => _ref.read(customerRepositoryProvider);

  Future<void> loadFromRemote() async {
    final remoteProducts = await _repo.getComparisonProducts();
    if (!mounted) return;
    state = remoteProducts.take(3).toList();
  }

  bool addProduct(CustomerProduct product) {
    if (state.length >= 3) {
      return false; // Max 3 products to compare side-by-side
    }
    if (state.any((p) => p.id == product.id)) {
      return true;
    }
    state = [...state, product];
    _repo.addComparisonProduct(product.id);
    return true;
  }

  void removeProduct(String productId) {
    state = state.where((p) => p.id != productId).toList();
    _repo.removeComparisonProduct(productId);
  }

  void clear() {
    state = [];
    _repo.clearComparisonProducts();
  }
}

final productComparisonProvider =
    StateNotifierProvider<ProductComparisonNotifier, List<CustomerProduct>>((
      ref,
    ) {
      return ProductComparisonNotifier(ref);
    });

// Customer Orders Provider
final customerOrdersProvider = FutureProvider.autoDispose<List<CustomerOrder>>((
  ref,
) async {
  ref.watch(authControllerProvider.select((state) => state.user?.id));
  ref.recoverReadOnReconnect();
  return ref.watch(customerRepositoryProvider).getCustomerOrders();
});

// Single Order Details Provider
final customerOrderDetailsProvider = FutureProvider.autoDispose
    .family<CustomerOrder?, String>((ref, orderId) async {
      ref.watch(authControllerProvider.select((state) => state.user?.id));
      ref.recoverReadOnReconnect();
      return ref.watch(customerRepositoryProvider).getOrderDetails(orderId);
    });

// Notifications Provider
final customerNotificationsProvider =
    FutureProvider.autoDispose<List<AdminNotification>>((ref) async {
      ref.watch(authControllerProvider.select((state) => state.user?.id));
      ref.recoverReadOnReconnect();
      return ref.watch(customerRepositoryProvider).getCustomerNotifications();
    });

// Unread Customer Notifications Count
final customerUnreadNotificationsCountProvider = Provider.autoDispose<int>((
  ref,
) {
  final readIds = ref.watch(readNotificationIdsProvider);
  final dismissedIds = ref.watch(dismissedNotificationIdsProvider);
  final notifications = ref.watch(customerNotificationsProvider).valueOrNull;
  return countUnreadNotifications(notifications, readIds, dismissedIds);
});
