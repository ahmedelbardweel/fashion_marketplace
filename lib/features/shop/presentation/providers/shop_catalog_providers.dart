import '../../../customer/data/catalog_feed_service.dart'
    show cursorPageFetcher;
import '../../../../core/offline/read_recovery.dart';
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

export '../../../../core/notifications/read_notifications_provider.dart';
export '../../../../core/pagination/paginated_state.dart';

import '../../../../core/banners/banner_style_config.dart';
import '../../../admin/domain/models/catalog_models.dart';
import '../../../admin/domain/models/revenue_models.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../customer/domain/models/customer_product.dart' show ProductReview;
import '../../../customer/presentation/providers/customer_providers.dart';
import '../../data/shop_catalog_repository.dart';
import '../../data/shop_storage_repository.dart';
import '../../domain/models/shop_product.dart';
import 'shop_providers.dart';

final shopCatalogRepositoryProvider = Provider<ShopCatalogRepository>((ref) {
  return ShopCatalogRepository();
});

final shopStorageRepositoryProvider = Provider<ShopStorageRepository>((ref) {
  return ShopStorageRepository();
});

bool _isShop(Ref ref) {
  final auth = ref.watch(
    authControllerProvider.select(
      (s) => (s.isAuthenticated, s.user?.id, s.user?.role),
    ),
  );
  return auth.$1 && auth.$3 == UserRole.shop;
}

final shopStatsProvider = FutureProvider.autoDispose<ShopStats>((ref) async {
  ref.watch(authControllerProvider.select((state) => state.user?.id));
  ref.recoverReadOnReconnect();
  if (!_isShop(ref)) {
    return const ShopStats(
      products: 0,
      publishedProducts: 0,
      orders: 0,
      pendingOrders: 0,
      salesTotal: 0,
      stockUnits: 0,
    );
  }
  return ref.watch(shopCatalogRepositoryProvider).fetchStats();
});

final shopCategoriesProvider =
    FutureProvider.autoDispose<List<CatalogCategory>>((ref) async {
      ref.watch(authControllerProvider.select((state) => state.user?.id));
      ref.recoverReadOnReconnect();
      if (!_isShop(ref)) return const [];
      return ref.watch(shopCatalogRepositoryProvider).fetchActiveCategories();
    });

final shopProductReviewsProvider = FutureProvider.autoDispose
    .family<List<ProductReview>, String>((ref, productId) async {
      ref.watch(authControllerProvider.select((state) => state.user?.id));
      ref.recoverReadOnReconnect();
      if (!_isShop(ref) || productId.trim().isEmpty) return const [];
      return ref
          .watch(shopCatalogRepositoryProvider)
          .fetchProductReviews(productId);
    });

final shopProductFilterProvider = StateProvider<ShopProductFilterState>((ref) {
  return ShopProductFilterState.empty;
});

/// Paginated shop product controller fetching [kProductPageSize] items per
/// request with Stale-While-Revalidate cache hydration, keyset cursor pages,
/// and 350ms debounced search (matching Customer Home).
class PaginatedShopProductsNotifier extends PaginatedListNotifier<ShopProduct> {
  PaginatedShopProductsNotifier({
    required ShopCatalogRepository repository,
    required bool isShop,
    ShopProductFilterState initialFilter = ShopProductFilterState.empty,
    String? initialOfferFilter,
  }) : _repository = repository,
       _isShop = isShop,
       _filter = initialFilter,
       _offerFilter = initialOfferFilter,
       super(
         fetcher: _createFetcher(
           repository: repository,
           isShop: isShop,
           filter: initialFilter,
           offerFilter: initialOfferFilter,
         ),
         initialCacheLoader: (limit) => _loadCachedFirstPage(
           repository: repository,
           isShop: isShop,
           limit: limit,
           filter: initialFilter,
           offerFilter: initialOfferFilter,
         ),
         itemId: (item) => item.id,
       );

  final ShopCatalogRepository _repository;
  final bool _isShop;
  ShopProductFilterState _filter;
  String? _offerFilter;
  Timer? _searchDebounce;

  static Future<PaginatedPage<ShopProduct>?> _loadCachedFirstPage({
    required ShopCatalogRepository repository,
    required bool isShop,
    required int limit,
    required ShopProductFilterState filter,
    String? offerFilter,
  }) async {
    if (!isShop) return null;
    final cached = await repository.getCachedMyProductsPage(
      limit: limit,
      offset: 0,
      status: filter.status,
      categoryId: filter.categoryId,
      minPrice: filter.minPrice,
      maxPrice: filter.maxPrice,
      search: filter.search,
      sort: filter.sort,
    );
    if (cached == null || cached.items.isEmpty) return null;
    var refined = filterShopProducts(cached.items, filter);
    if (offerFilter == 'with_offer') {
      refined = refined.where((p) => p.hasAnyOfferConfig).toList();
    } else if (offerFilter == 'without_offer') {
      refined = refined.where((p) => !p.hasAnyOfferConfig).toList();
    }
    return refined.isEmpty
        ? null
        : PaginatedPage<ShopProduct>(
            items: refined,
            rawCount: cached.rawCount ?? cached.items.length,
          );
  }

  static PageFetcher<ShopProduct> _createFetcher({
    required ShopCatalogRepository repository,
    required bool isShop,
    required ShopProductFilterState filter,
    String? offerFilter,
    bool forceRefresh = false,
  }) => cursorPageFetcher(
    (offset, limit, cursor) => _fetchFilteredPage(
      repository: repository,
      isShop: isShop,
      offset: offset,
      cursor: cursor,
      limit: limit,
      filter: filter,
      offerFilter: offerFilter,
      forceRefresh: forceRefresh && offset == 0,
    ),
  );

  static Future<PaginatedPage<ShopProduct>> _fetchFilteredPage({
    required ShopCatalogRepository repository,
    required bool isShop,
    required int offset,
    Map<String, dynamic>? cursor,
    required int limit,
    required ShopProductFilterState filter,
    String? offerFilter,
    bool forceRefresh = false,
  }) async {
    if (!isShop) {
      return const PaginatedPage<ShopProduct>(items: [], rawCount: 0);
    }
    final page = await repository.fetchMyProductsPage(
      limit: limit,
      offset: offset,
      cursor: cursor,
      status: filter.status,
      categoryId: filter.categoryId,
      minPrice: filter.minPrice,
      maxPrice: filter.maxPrice,
      search: filter.search,
      offerFilter: offerFilter,
      sort: filter.sort,
      forceRefresh: forceRefresh,
    );
    final refined = filterShopProducts(page.items, filter);
    return PaginatedPage<ShopProduct>(
      items: refined,
      rawCount: page.rawCount ?? page.items.length,
      totalCount: page.totalCount,
      nextCursor: page.nextCursor,
    );
  }

  void updateFilter(ShopProductFilterState next, {bool force = false}) {
    if (!force && next == _filter) return;
    final searchChanged = next.search != _filter.search;
    _filter = next;
    _searchDebounce?.cancel();

    if (searchChanged && next.search.trim().isNotEmpty) {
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

  void updateOfferFilter(String? next) {
    if (next == _offerFilter) return;
    _offerFilter = next;
    _searchDebounce?.cancel();
    _resetForCurrentFilter();
  }

  void _resetForCurrentFilter({bool preserveItems = false}) {
    final activeFilter = _filter;
    final activeOffer = _offerFilter;
    resetWithFetcher(
      _createFetcher(
        repository: _repository,
        isShop: _isShop,
        filter: activeFilter,
        offerFilter: activeOffer,
      ),
      nextCacheLoader: (limit) => _loadCachedFirstPage(
        repository: _repository,
        isShop: _isShop,
        limit: limit,
        filter: activeFilter,
        offerFilter: activeOffer,
      ),
      preserveItemsWhileLoading: preserveItems,
    );
  }

  @override
  Future<void> refresh() {
    _repository.invalidateCatalogCache();
    return resetWithFetcher(
      _createFetcher(
        repository: _repository,
        isShop: _isShop,
        filter: _filter,
        offerFilter: _offerFilter,
        forceRefresh: true,
      ),
      nextCacheLoader: null,
      preserveItemsWhileLoading: true,
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    super.dispose();
  }
}

final shopProductsPaginatedProvider =
    StateNotifierProvider.autoDispose<
      PaginatedShopProductsNotifier,
      PaginatedListState<ShopProduct>
    >((ref) {
      ref.cacheFor(const Duration(minutes: 5));
      final isShop = _isShop(ref);
      final repository = ref.watch(shopCatalogRepositoryProvider);
      final initialFilter = ref.read(shopProductFilterProvider);
      final notifier = PaginatedShopProductsNotifier(
        repository: repository,
        isShop: isShop,
        initialFilter: initialFilter,
      );
      ref.listen<ShopProductFilterState>(
        shopProductFilterProvider,
        (previous, next) => notifier.updateFilter(next),
      );
      ref.recoverReadOnReconnect(reload: notifier.recoverConnection);
      return notifier;
    });

// Offers have an independent search, offer-mode filter, and pagination lifecycle.
final shopOfferSearchProvider = StateProvider<ShopProductFilterState>(
  (ref) => ShopProductFilterState.empty,
);

/// Server-side filter for Shop Offers screen: null ('الكل'), 'with_offer', or 'without_offer'.
final shopOfferFilterModeProvider = StateProvider<String?>((ref) => null);

final shopOfferProductsProvider =
    StateNotifierProvider.autoDispose<
      PaginatedShopProductsNotifier,
      PaginatedListState<ShopProduct>
    >((ref) {
      ref.cacheFor(const Duration(minutes: 5));
      final isShop = _isShop(ref);
      final repository = ref.watch(shopCatalogRepositoryProvider);
      final initialFilter = ref.read(shopOfferSearchProvider);
      final initialOfferMode = ref.read(shopOfferFilterModeProvider);
      final notifier = PaginatedShopProductsNotifier(
        repository: repository,
        isShop: isShop,
        initialFilter: initialFilter,
        initialOfferFilter: initialOfferMode,
      );
      ref.listen<ShopProductFilterState>(
        shopOfferSearchProvider,
        (previous, next) => notifier.updateFilter(next),
      );
      ref.listen<String?>(
        shopOfferFilterModeProvider,
        (previous, next) => notifier.updateOfferFilter(next),
      );
      ref.recoverReadOnReconnect(reload: notifier.recoverConnection);
      return notifier;
    });

final shopProductProvider = FutureProvider.autoDispose
    .family<ShopProduct?, String>((ref, id) async {
      ref.watch(authControllerProvider.select((state) => state.user?.id));
      ref.recoverReadOnReconnect();
      if (!_isShop(ref)) return null;
      return ref.watch(shopCatalogRepositoryProvider).fetchProduct(id);
    });

final shopOrdersProvider = FutureProvider.autoDispose<List<ShopOrder>>((
  ref,
) async {
  ref.watch(authControllerProvider.select((state) => state.user?.id));
  ref.recoverReadOnReconnect();
  if (!_isShop(ref)) return const [];
  return ref.watch(shopCatalogRepositoryProvider).fetchOrders();
});

final shopOrderDetailsProvider = FutureProvider.autoDispose
    .family<ShopOrder?, String>((ref, orderId) async {
      ref.watch(authControllerProvider.select((state) => state.user?.id));
      ref.recoverReadOnReconnect();
      if (!_isShop(ref)) return null;
      return ref
          .watch(shopCatalogRepositoryProvider)
          .fetchOrderDetails(orderId);
    });

final shopNotificationsProvider =
    FutureProvider.autoDispose<List<AdminNotification>>((ref) async {
      ref.watch(authControllerProvider.select((state) => state.user?.id));
      ref.recoverReadOnReconnect();
      if (!_isShop(ref)) return const [];
      return ref.watch(shopCatalogRepositoryProvider).fetchNotifications();
    });

final shopUnreadNotificationsCountProvider = Provider.autoDispose<int>((ref) {
  final readIds = ref.watch(readNotificationIdsProvider);
  final dismissedIds = ref.watch(dismissedNotificationIdsProvider);
  final notifications = ref.watch(shopNotificationsProvider).valueOrNull;
  return countUnreadNotifications(notifications, readIds, dismissedIds);
});

final shopImagesProvider = FutureProvider.autoDispose<List<ShopMediaItem>>((
  ref,
) async {
  ref.watch(authControllerProvider.select((state) => state.user?.id));
  ref.recoverReadOnReconnect();
  if (!_isShop(ref)) return const [];
  return ref.watch(shopCatalogRepositoryProvider).fetchShopImages();
});

final shopDocumentsProvider = FutureProvider.autoDispose<List<ShopMediaItem>>((
  ref,
) async {
  ref.watch(authControllerProvider.select((state) => state.user?.id));
  ref.recoverReadOnReconnect();
  if (!_isShop(ref)) return const [];
  return ref.watch(shopCatalogRepositoryProvider).fetchDocuments();
});

final shopBannersProvider = FutureProvider.autoDispose<List<AdminBanner>>((
  ref,
) async {
  ref.watch(authControllerProvider.select((state) => state.user?.id));
  ref.recoverReadOnReconnect();
  if (!_isShop(ref)) return const [];
  return ref.watch(shopCatalogRepositoryProvider).fetchMyBanners();
});

final shopFinanceSummaryProvider =
    FutureProvider.autoDispose<ShopFinanceSummary?>((ref) async {
      ref.watch(authControllerProvider.select((state) => state.user?.id));
      ref.recoverReadOnReconnect();
      if (!_isShop(ref)) return null;
      return ref.watch(shopCatalogRepositoryProvider).fetchMyFinanceSummary();
    });

final shopCatalogActionProvider =
    StateNotifierProvider<ShopCatalogActionController, AsyncValue<void>>(
      (ref) => ShopCatalogActionController(ref),
    );

class ShopCatalogActionController extends StateNotifier<AsyncValue<void>> {
  ShopCatalogActionController(this._ref) : super(const AsyncValue.data(null));

  final Ref _ref;

  ShopCatalogRepository get _repo => _ref.read(shopCatalogRepositoryProvider);

  Future<bool> _run(Future<void> Function() action) async {
    state = const AsyncValue.loading();
    try {
      await action();
      state = const AsyncValue.data(null);
      return true;
    } catch (error, stack) {
      state = AsyncValue.error(error, stack);
      return false;
    }
  }

  String errorMessage(Object error) => _repo.mapError(error);

  Future<ShopProduct?> saveProductForm(Map<String, dynamic> data) async {
    state = const AsyncValue.loading();
    try {
      final product = await _repo.saveProductForm(data);
      _repo.invalidateCatalogCache();
      if (_ref.exists(shopOfferProductsProvider)) {
        _ref.read(shopOfferProductsProvider.notifier).refresh();
      }
      if (_ref.exists(shopProductsPaginatedProvider)) {
        _ref.read(shopProductsPaginatedProvider.notifier).refresh();
      }
      _ref.invalidate(shopStatsProvider);
      _ref.invalidate(shopCategoriesProvider);
      _ref.invalidate(shopProductProvider(product.id));
      state = const AsyncValue.data(null);
      return product;
    } catch (error, stack) {
      state = AsyncValue.error(error, stack);
      return null;
    }
  }

  Future<bool> setProductStatus({
    required String productId,
    required String status,
  }) {
    return _run(() async {
      await _repo.setProductStatus(productId: productId, status: status);
      _repo.invalidateCatalogCache();
      if (_ref.exists(shopOfferProductsProvider)) {
        _ref.read(shopOfferProductsProvider.notifier).refresh();
      }
      if (_ref.exists(shopProductsPaginatedProvider)) {
        _ref.read(shopProductsPaginatedProvider.notifier).refresh();
      }
      _ref.invalidate(shopStatsProvider);
      _ref.invalidate(shopProductProvider(productId));
    });
  }

  Future<bool> setProductOffer({
    required String productId,
    required double discountAmount,
    DateTime? startsAt,
    DateTime? endsAt,
    String? offerTitle,
  }) {
    return _run(() async {
      await _repo.setProductOffer(
        productId: productId,
        discountAmount: discountAmount,
        startsAt: startsAt,
        endsAt: endsAt,
        offerTitle: offerTitle,
      );
      _repo.invalidateCatalogCache();
      if (_ref.exists(shopOfferProductsProvider)) {
        _ref.read(shopOfferProductsProvider.notifier).refresh();
      }
      if (_ref.exists(shopProductsPaginatedProvider)) {
        _ref.read(shopProductsPaginatedProvider.notifier).refresh();
      }
      _ref.invalidate(shopStatsProvider);
      _ref.invalidate(shopProductProvider(productId));
      _ref.invalidate(shopBannersProvider);
      _ref.invalidate(customerBannersProvider);
    });
  }

  Future<bool> upsertBanner({
    required String title,
    String? subtitle,
    String? imagePath,
    bool isActive = true,
    String? ctaLabel,
    String? id,
    BannerStyleConfig styleConfig = BannerStyleConfig.defaults,
    BannerTargetType targetType = BannerTargetType.defaultAction,
    String? targetId,
    BannerAudienceStyle audienceStyle = BannerAudienceStyle.all,
    DateTime? startsAt,
    DateTime? endsAt,
  }) {
    return _run(() async {
      await _repo.upsertBanner(
        title: title,
        subtitle: subtitle,
        imagePath: imagePath,
        isActive: isActive,
        ctaLabel: ctaLabel,
        id: id,
        styleConfig: styleConfig,
        targetType: targetType,
        targetId: targetId,
        audienceStyle: audienceStyle,
        startsAt: startsAt,
        endsAt: endsAt,
      );
      _ref.invalidate(shopBannersProvider);
      _ref.invalidate(customerBannersProvider);
    });
  }

  Future<bool> deleteBanner(String bannerId) {
    return _run(() async {
      await _repo.deleteBanner(bannerId);
      _ref.invalidate(shopBannersProvider);
      _ref.invalidate(customerBannersProvider);
    });
  }

  Future<bool> acceptCommissionAgreement() {
    return _run(() async {
      await _repo.acceptCommissionAgreement();
      _ref.invalidate(shopFinanceSummaryProvider);
    });
  }

  Future<bool> submitSettlement({
    required double amount,
    required String paymentMethod,
    String? referenceNumber,
    String? receiptUrl,
    String? notes,
  }) {
    return _run(() async {
      await _repo.submitSettlement(
        amount: amount,
        paymentMethod: paymentMethod,
        referenceNumber: referenceNumber,
        receiptUrl: receiptUrl,
        notes: notes,
      );
      _ref.invalidate(shopFinanceSummaryProvider);
    });
  }

  Future<bool> updateOrderStatus({
    required String orderId,
    required String status,
  }) {
    return _run(() async {
      await _repo.updateOrderStatus(orderId: orderId, status: status);
      _ref.invalidate(shopOrdersProvider);
      _ref.invalidate(shopOrderDetailsProvider(orderId));
      _ref.invalidate(shopStatsProvider);
    });
  }

  Future<bool> setOrderDeliverySchedule({
    required String orderId,
    DateTime? scheduledAt,
    String? timeWindow,
    String? shopNote,
  }) {
    return _run(() async {
      await _repo.setOrderDeliverySchedule(
        orderId: orderId,
        scheduledAt: scheduledAt,
        timeWindow: timeWindow,
        shopNote: shopNote,
      );
      _ref.invalidate(shopOrdersProvider);
      _ref.invalidate(shopOrderDetailsProvider(orderId));
    });
  }

  Future<bool> verifyOrderPayment({
    required String orderId,
    required bool approved,
    String? issueNote,
  }) {
    return _run(() async {
      await _repo.verifyOrderPayment(
        orderId: orderId,
        approved: approved,
        issueNote: issueNote,
      );
      _ref.invalidate(shopOrdersProvider);
      _ref.invalidate(shopOrderDetailsProvider(orderId));
      _ref.invalidate(shopStatsProvider);
    });
  }

  Future<bool> updateDeliveryFee(double deliveryFee) {
    return _run(() async {
      await _repo.updateDeliveryFee(deliveryFee);
      _ref.invalidate(myShopProvider);
      _ref.invalidate(customerShopsProvider);
    });
  }

  Future<bool> updateProfile({
    required String shopName,
    required String description,
    required String city,
    required String address,
    required String commercialRegister,
    required String ownerName,
    required String phone,
    double? deliveryFee,
  }) {
    return _run(() async {
      await _repo.updateProfile(
        shopName: shopName,
        description: description,
        city: city,
        address: address,
        commercialRegister: commercialRegister,
        ownerName: ownerName,
        phone: phone,
        deliveryFee: deliveryFee,
      );
      _ref.invalidate(myShopProvider);
      _ref.invalidate(customerShopsProvider);
      await _ref.read(authControllerProvider.notifier).refreshProfile();
    });
  }

  Future<bool> setLogo(String url) {
    return _run(() async {
      await _repo.setMedia(logoPath: url);
      _ref.invalidate(myShopProvider);
    });
  }

  Future<bool> setCover(String url) {
    return _run(() async {
      await _repo.setMedia(coverPath: url);
      _ref.invalidate(myShopProvider);
    });
  }

  Future<bool> addShopImage(String url) {
    return _run(() async {
      await _repo.addShopImage(filePath: url);
      _ref.invalidate(shopImagesProvider);
    });
  }

  Future<bool> addDocument({required String docType, required String path}) {
    return _run(() async {
      await _repo.addDocument(docType: docType, filePath: path);
      _ref.invalidate(shopDocumentsProvider);
    });
  }

  Future<bool> sendNotification({
    required String title,
    required String body,
    String scope = 'shop_customers',
  }) {
    return _run(() async {
      await _repo.sendNotification(title: title, body: body, scope: scope);
      _ref.invalidate(shopNotificationsProvider);
    });
  }
}
