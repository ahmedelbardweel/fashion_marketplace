import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/network/network_guard.dart';
import '../../../../core/performance/app_performance_profile.dart';
import '../../../../core/theme/app_design.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_filter_bar.dart';
import '../../../../core/widgets/app_pagination_footer.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/loading_fixtures.dart';
import '../../../../core/widgets/product_grid_card.dart';
import '../../../../router/routes.dart';
import '../../domain/models/customer_product.dart';
import '../providers/customer_providers.dart';
import '../widgets/customer_shell.dart';
import '../widgets/product_cart_sheet.dart';
import '../widgets/product_filter_sheet.dart';

class CustomerCatalogScreen extends ConsumerStatefulWidget {
  const CustomerCatalogScreen({super.key});

  @override
  ConsumerState<CustomerCatalogScreen> createState() =>
      _CustomerCatalogScreenState();
}

class _CustomerCatalogScreenState extends ConsumerState<CustomerCatalogScreen> {
  Future<void> _toggleFavorite(CustomerProduct product) async {
    final nextFav = !product.isFavorite;
    AppHaptics.play(
      product.isFavorite ? HapticCue.selection : HapticCue.favorite,
    );
    syncFavoriteAcrossProductLists(ref, product, nextFav);
    try {
      await ref.read(customerRepositoryProvider).toggleFavorite(product.id);
      ref.invalidate(customerProductDetailsProvider(product.id));
    } catch (_) {
      syncFavoriteAcrossProductLists(ref, product, product.isFavorite);
    }
  }

  Future<void> _openFilterBottomSheet() async {
    final currentFilter = ref.read(productFilterProvider);
    final categories = ref.read(customerCategoriesProvider).value ?? const [];
    final shops = ref.read(customerShopsProvider).value ?? const [];
    final loadedProducts = ref.read(catalogProductsProvider).items;

    final updated = await showCustomerProductFilterSheet(
      context: context,
      initial: currentFilter,
      sourceProducts: loadedProducts,
      categories: categories,
      shops: shops,
    );
    if (updated != null) {
      ref.read(productFilterProvider.notifier).state = updated;
    }
  }

  Future<void> _openSortSheet() async {
    final currentFilter = ref.read(productFilterProvider);
    final selected = await showAppSortSheet<ProductSortOption>(
      context: context,
      current: currentFilter.sort,
      options: kCustomerProductSortChoices,
    );
    if (selected != null) {
      ref.read(productFilterProvider.notifier).state = currentFilter.copyWith(
        sort: selected,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(productFilterProvider);
    final categories = ref.watch(customerCategoriesProvider).value ?? const [];
    final shops = ref.watch(customerShopsProvider).value ?? const [];
    final productsState = ref.watch(catalogProductsProvider);
    final compareList = ref.watch(productComparisonProvider);
    final catalogQuick = buildHierarchicalCategoryQuickOptions(
      categories: categories,
      selectedCategoryId: filter.categoryId,
      idPrefix: 'cat',
      leadingOptions: [
        AppQuickFilterOption(
          id: 'in_stock',
          label: 'متوفر فقط',
          icon: AppIcons.checkCircle,
          selected: filter.inStockOnly,
          onTap: () {
            ref.read(productFilterProvider.notifier).state = filter.copyWith(
              inStockOnly: !filter.inStockOnly,
            );
          },
        ),
      ],
      onSelectCategory: (catId) {
        ref.read(productFilterProvider.notifier).state = catId == null
            ? filter.copyWith(clearCategory: true)
            : filter.copyWith(categoryId: catId);
      },
    );

    final activeTags = buildCustomerProductActiveTags(
      filter: filter,
      categories: categories,
      shops: shops,
      includeCategoryTag: true,
      includeShopTag: true,
      onChanged: (next) =>
          ref.read(productFilterProvider.notifier).state = next,
    );

    return CustomerScaffold(
      title: 'المنتجات'.tr,
      currentNavIndex: 1,
      showBack: false,
      appBarBottom: AppFilterToolbar(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, AppSpacing.xs),
        searchValue: filter.search ?? '',
        searchHint: 'بحث في الكتالوج، الماركة، اللون...',
        enableSearchHistory: true,
        showPopularSearches: true,
        onFetchSuggestions: ref
            .read(customerRepositoryProvider)
            .getSearchSuggestions,
        onProductSuggestionTap: (product) =>
            context.push(AppRoutes.customerProductDetailsPath(product.id)),
        onCategorySuggestionTap: (category) {
          ref.read(productFilterProvider.notifier).state = filter.copyWith(
            categoryId: category.id,
            clearSearch: true,
          );
        },
        onShopSuggestionTap: (shop) =>
            context.push(AppRoutes.customerShopProfilePath(shop.id)),
        onSearchChanged: (value) {
          ref.read(productFilterProvider.notifier).state = value.isEmpty
              ? filter.copyWith(clearSearch: true)
              : filter.copyWith(search: value);
        },
        onVoiceIntent: (intent) {
          ref.read(productFilterProvider.notifier).state = intent
              .applyToProductFilter(filter);
        },
        quickOptions: catalogQuick.mainOptions,
        subQuickOptions: catalogQuick.subOptions,
        activeTags: activeTags,
        activeFacetCount: filter.activeFacetCount,
        onOpenAdvancedFilter: _openFilterBottomSheet,
        sortLabel: filter.sort.labelAr,
        isDefaultSort: filter.sort == ProductSortOption.newest,
        onOpenSort: _openSortSheet,
        totalCount:
            productsState.totalCount ??
            (productsState.hasMore ? null : productsState.items.length),
        filteredCount: productsState.isInitialLoading
            ? null
            : productsState.items.length,
        hasActiveCustomization: filter.hasActiveFilters,
        showingSimilarFallback: productsState.isSimilarFallback,
        onClearAll: () =>
            ref.read(productFilterProvider.notifier).state = ProductFilter.empty,
        showCountWhenUnfiltered:
            !productsState.isInitialLoading &&
            (productsState.totalCount != null || !productsState.hasMore),
      ),
      body: Column(
        children: [
          // Products Grid
          Expanded(
            child: productsState.skeletonWhen(
              placeholder: LoadingFixtures.products,
              data: (products) {
                Future<void> handleRefresh() async {
                  ref
                      .read(customerRepositoryProvider)
                      .invalidateCatalogCache(includeStatic: true);
                  await Future.wait([
                    ref.refresh(customerCategoriesProvider.future),
                    ref.refresh(customerShopsProvider.future),
                    ref.read(catalogProductsProvider.notifier).refreshUnseen(),
                  ]);
                }

                if (products.isEmpty && !productsState.isInitialLoading) {
                  if (filter.hasActiveFilters) {
                    return AppRefreshIndicator(
                      onRefresh: handleRefresh,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: AppSpacing.page,
                        children: [
                          AppFilterEmptyState(
                            onReset: () =>
                                ref.read(productFilterProvider.notifier).state =
                                    ProductFilter.empty,
                          ),
                          if (productsState.hasMore)
                            AppLoadMoreFooter(
                              isLoadingMore: productsState.isLoadingMore,
                              hasMore: productsState.hasMore,
                              itemsCount: products.length,
                              loadMoreError: productsState.loadMoreError,
                              onLoadMore: ref
                                  .read(catalogProductsProvider.notifier)
                                  .loadMore,
                              useProductGridSkeleton: true,
                            ),
                        ],
                      ),
                    );
                  }
                  return AppRefreshIndicator(
                    onRefresh: handleRefresh,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(
                          height: MediaQuery.sizeOf(context).height * 0.55,
                          child: AppEmpty(
                            icon: AppIcons.searchOff,
                            title: 'لا توجد منتجات منشورة حالياً'.tr,
                            message: 'يرجى المحاولة لاحقاً.'.tr,
                          ),
                        ),
                      ],
                    ),
                  );
                }

                final showFooter = !productsState.isInitialLoading;
                return AppRefreshIndicator(
                  onRefresh: handleRefresh,
                  child: AppPaginationScrollListener(
                    hasMore: productsState.hasMore,
                    loadMoreError: productsState.loadMoreError,
                    isLoadingMore: productsState.isLoadingMore,
                    onLoadMore: ref
                        .read(catalogProductsProvider.notifier)
                        .loadMore,
                    child: CustomScrollView(
                      cacheExtent:
                          AppPerformanceProfile.instance.listCacheExtent,
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          sliver: SliverGrid(
                            gridDelegate: ProductGridDelegate(
                              textScale:
                                  MediaQuery.textScalerOf(context).scale(14) /
                                  14,
                            ),
                            delegate: SliverChildBuilderDelegate((
                              context,
                              index,
                            ) {
                              final product = products[index];
                              return ProductGridCard(
                                productId: product.id,
                                imageUrl: product.coverImage,
                                meta: AppFormat.price(product.price),
                                originalMeta: product.hasOffer
                                    ? AppFormat.price(product.originalPrice!)
                                    : null,
                                discountPercent: product.hasOffer
                                    ? product.discountPercent
                                    : null,
                                offerEndsAt: product.hasOffer
                                    ? product.offerEndsAt
                                    : null,
                                isTrending: product.isTrending,
                                trendSignal: ProductTrendSignal.fromProduct(
                                  product,
                                ),
                                inStock: product.totalStock > 0,
                                isFavorite: product.isFavorite,
                                onToggleFavorite: () =>
                                    _toggleFavorite(product),
                                onAddToCart: () =>
                                    showProductCartSheet(context, product.id),
                                onTap: () => context.push(
                                  AppRoutes.customerProductDetailsPath(
                                    product.id,
                                  ),
                                ),
                              );
                            }, childCount: products.length),
                          ),
                        ),
                        if (showFooter)
                          SliverToBoxAdapter(
                            child: AppLoadMoreFooter(
                              isLoadingMore: productsState.isLoadingMore,
                              hasMore: productsState.hasMore,
                              itemsCount: products.length,
                              loadMoreError: productsState.loadMoreError,
                              onLoadMore: ref
                                  .read(catalogProductsProvider.notifier)
                                  .loadMore,
                              useProductGridSkeleton: true,
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
              error: (err) => AppEmpty(
                icon: AppIcons.error,
                message: AppErrorMapper.message(
                  err,
                  fallback: 'تعذر تحميل المنتجات حالياً. حاول مرة أخرى.',
                ),
                actionLabel: 'إعادة المحاولة'.tr,
                onAction: ref.read(catalogProductsProvider.notifier).refresh,
              ),
            ),
          ),

          // Quick Compare Bottom Banner
          if (compareList.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                border: Border(top: BorderSide(color: AppColors.primaryBorder)),
              ),
              child: Row(
                children: [
                  Icon(AppIcons.compare, color: AppColors.icon),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    'تم تحديد ${compareList.length} منتجات للمقارنة'.tr,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: AppFont.bold,
                      color: AppColors.text,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: AppHaptics.action(
                      () => context.push(AppRoutes.customerCompare),
                    ),
                    child: Text(
                      'فتح المقارنة'.tr,
                      style: TextStyle(
                        color: AppColors.primaryDark,
                        fontWeight: AppFont.extraBold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
