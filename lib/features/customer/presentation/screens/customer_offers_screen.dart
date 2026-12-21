import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/network/network_guard.dart';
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

/// Customer "Offers" tab: active discounts only, biggest discount first,
/// with incremental loading, cache hydration and retry like the catalog.
class CustomerOffersScreen extends ConsumerWidget {
  const CustomerOffersScreen({super.key});

  static const navIndex = 3;

  Future<void> _toggleFavorite(WidgetRef ref, CustomerProduct product) async {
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(offersFilterProvider);
    final categories = ref.watch(customerCategoriesProvider).value ?? const [];
    final state = ref.watch(offersProductsProvider);
    final notifier = ref.read(offersProductsProvider.notifier);
    void setFilter(OffersFilter next) =>
        ref.read(offersFilterProvider.notifier).state = next;

    final quick = buildHierarchicalCategoryQuickOptions(
      categories: categories,
      selectedCategoryId: filter.categoryId,
      idPrefix: 'offer_cat',
      leadingOptions: const [],
      onSelectCategory: (catId) => setFilter(
        catId == null
            ? filter.copyWith(clearCategory: true)
            : filter.copyWith(categoryId: catId),
      ),
    );

    Future<void> handleRefresh() async {
      ref
          .read(customerRepositoryProvider)
          .invalidateCatalogCache(includeStatic: true);
      await Future.wait([
        ref.refresh(customerCategoriesProvider.future),
        notifier.refreshUnseen(),
      ]);
    }

    return CustomerScaffold(
      title: 'العروض'.tr,
      currentNavIndex: navIndex,
      showBack: false,
      appBarBottom: AppFilterToolbar(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, AppSpacing.xs),
        searchValue: filter.search,
        searchHint: 'ابحث في العروض...',
        enableSearchHistory: true,
        showPopularSearches: true,
        onFetchSuggestions: ref
            .read(customerRepositoryProvider)
            .getSearchSuggestions,
        onProductSuggestionTap: (product) =>
            context.push(AppRoutes.customerProductDetailsPath(product.id)),
        onCategorySuggestionTap: (category) => setFilter(
          filter.copyWith(categoryId: category.id, search: ''),
        ),
        onShopSuggestionTap: (shop) =>
            context.push(AppRoutes.customerShopProfilePath(shop.id)),
        onSearchChanged: (value) => setFilter(filter.copyWith(search: value)),
        quickOptions: quick.mainOptions,
        subQuickOptions: quick.subOptions,
        activeTags: const [],
        activeFacetCount: 0,
        totalCount:
            state.totalCount ?? (state.hasMore ? null : state.items.length),
        filteredCount: state.isInitialLoading ? null : state.items.length,
        hasActiveCustomization: filter.hasActiveFilters,
        onClearAll: () => setFilter(const OffersFilter()),
        showCountWhenUnfiltered:
            !state.isInitialLoading &&
            (state.totalCount != null || !state.hasMore),
      ),
      body: state.skeletonWhen(
              placeholder: LoadingFixtures.products,
              error: (err) => AppEmpty(
                icon: AppIcons.error,
                message: AppErrorMapper.message(
                  err,
                  fallback: 'تعذر تحميل العروض حالياً. حاول مرة أخرى.',
                ),
                actionLabel: 'إعادة المحاولة'.tr,
                onAction: notifier.refresh,
              ),
              data: (products) {
                if (products.isEmpty && !state.isInitialLoading && !state.hasMore) {
                  return AppRefreshIndicator(
                    onRefresh: handleRefresh,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: AppSpacing.page,
                      children: [
                        if (filter.hasActiveFilters)
                          AppFilterEmptyState(
                            onReset: () => setFilter(const OffersFilter()),
                          )
                        else
                          SizedBox(
                            height: MediaQuery.sizeOf(context).height * 0.5,
                            child: AppEmpty(
                              icon: AppIcons.offers,
                              title: 'لا توجد عروض حالياً'.tr,
                              message: 'تابعنا قريباً لعروض وخصومات جديدة.'.tr,
                            ),
                          ),
                      ],
                    ),
                  );
                }

                return AppRefreshIndicator(
                  onRefresh: handleRefresh,
                  child: AppPaginationScrollListener(
                    hasMore: state.hasMore,
                    loadMoreError: state.loadMoreError,
                    isLoadingMore: state.isLoadingMore,
                    onLoadMore: notifier.loadMore,
                    child: CustomScrollView(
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
                                imageUrls: product.galleryImages,
                                meta: AppFormat.price(product.price),
                                originalMeta:
                                    product.hasOffer &&
                                        product.originalPrice != null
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
                                    _toggleFavorite(ref, product),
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
                        if (!state.isInitialLoading)
                          SliverToBoxAdapter(
                            child: AppLoadMoreFooter(
                              isLoadingMore: state.isLoadingMore,
                              hasMore: state.hasMore,
                              itemsCount: products.length,
                              loadMoreError: state.loadMoreError,
                              onLoadMore: notifier.loadMore,
                              useProductGridSkeleton: true,
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
