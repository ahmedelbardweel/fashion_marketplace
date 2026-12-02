import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/network/network_guard.dart';
import '../../../../core/theme/app_design.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_filter_bar.dart';
import '../../../../core/widgets/app_pagination_footer.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../../core/widgets/loading_fixtures.dart';
import '../../../../core/widgets/product_grid_card.dart';
import '../../../../router/routes.dart';
import '../../domain/models/customer_product.dart';
import '../providers/customer_providers.dart';
import '../widgets/customer_shell.dart';
import '../widgets/product_cart_sheet.dart';
import '../widgets/product_filter_sheet.dart';

class ShopPublicProfileScreen extends ConsumerStatefulWidget {
  const ShopPublicProfileScreen({super.key, required this.shopId});

  final String shopId;

  @override
  ConsumerState<ShopPublicProfileScreen> createState() =>
      _ShopPublicProfileScreenState();
}

class _ShopPublicProfileScreenState
    extends ConsumerState<ShopPublicProfileScreen> {
  Future<void> _toggleFavorite(CustomerProduct product) async {
    final nextFav = !product.isFavorite;
    syncFavoriteAcrossProductLists(ref, product, nextFav);
    try {
      await ref.read(customerRepositoryProvider).toggleFavorite(product.id);
      ref.invalidate(customerProductDetailsProvider(product.id));
    } catch (_) {
      syncFavoriteAcrossProductLists(ref, product, product.isFavorite);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shopId = widget.shopId;
    final shopAsync = ref.watch(customerShopDetailsProvider(shopId));
    final productsState = ref.watch(shopPublicProductsProvider(shopId));
    final filter = ref.watch(shopPublicProductFilterProvider(shopId));
    final categories = ref.watch(customerCategoriesProvider).value ?? const [];

    return shopAsync.skeletonWhen(
      placeholder: LoadingFixtures.customerShop,
      data: (shop) {
        if (shop == null) {
          return CustomerScaffold(
            title: 'المتجر'.tr,
            body: AppEmpty(
              icon: AppIcons.shop,
              message: 'المتجر غير موجود'.tr,
            ),
          );
        }

        final locationText = [
          shop.city,
          shop.address,
        ].whereType<String>().where((s) => s.trim().isNotEmpty).join(' · ');

        return CustomerScaffold(
          title: shop.localizedName,
          body: AppRefreshIndicator(
            onRefresh: () async {
              ref.read(customerRepositoryProvider).invalidateCatalogCache(
                    includeStatic: true,
                  );
              await Future.wait([
                ref.refresh(customerShopDetailsProvider(shopId).future),
                ref.read(shopPublicProductsProvider(shopId).notifier).refresh(),
              ]);
            },
            child: AppPaginationScrollListener(
              hasMore: productsState.hasMore,
                    loadMoreError: productsState.loadMoreError,
              isLoadingMore: productsState.isLoadingMore,
              onLoadMore: ref
                  .read(shopPublicProductsProvider(shopId).notifier)
                  .loadMore,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Cover + Overlapping Avatar Header
                Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.bottomCenter,
                  children: [
                    Container(
                      height: ShopProfileDesign.coverHeight,
                      width: double.infinity,
                      color: ShopProfileDesign.coverBackground,
                      child:
                          shop.coverPath != null && shop.coverPath!.isNotEmpty
                          ? AppNetworkImage(
                              shop.coverPath!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Center(
                                child: Icon(
                                  AppIcons.shopActive,
                                  size: 48,
                                  color: AppColors.icon,
                                ),
                              ),
                            )
                          : Center(
                              child: Icon(
                                AppIcons.shopActive,
                                size: 48,
                                color: AppColors.icon,
                              ),
                            ),
                    ),
                    Positioned(
                      bottom: -(ShopProfileDesign.logoSize / 2),
                      child: Container(
                        width: ShopProfileDesign.logoSize,
                        height: ShopProfileDesign.logoSize,
                        decoration: BoxDecoration(
                          color: ShopProfileDesign.logoBackground,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: ShopProfileDesign.logoBorder,
                            width: ShopProfileDesign.logoBorderWidth,
                          ),
                          boxShadow: AppShadows.soft,
                        ),
                        clipBehavior: Clip.antiAlias,
                        child:
                            shop.logoPath != null && shop.logoPath!.isNotEmpty
                            ? AppNetworkImage(
                                shop.logoPath!,
                                fit: BoxFit.cover,
                              )
                            : Icon(
                                AppIcons.shopActive,
                                size: 34,
                                color: AppColors.icon,
                              ),
                      ),
                    ),
                  ],
                ),

                SizedBox(height: (ShopProfileDesign.logoSize / 2) + 12),

                // Shop Info
                Padding(
                  padding: AppSpacing.pageHorizontal,
                  child: Column(
                    children: [
                      Text(
                        shop.localizedName,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: ShopProfileDesign.nameSize,
                          fontWeight: ShopProfileDesign.nameWeight,
                          color: AppColors.text,
                        ),
                      ),
                      if (locationText.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              AppIcons.location,
                              size: 15,
                              color: AppColors.icon,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                locationText,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: ShopProfileDesign.metaColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (shop.description != null &&
                          shop.description!.trim().isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          shop.localizedDescription!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: AppSpacing.lg),
                const Divider(height: 1),
                const SizedBox(height: AppSpacing.lg),

                AppSectionHeader(title: 'تشكيلة المتجر'.tr),
                const SizedBox(height: AppSpacing.sm),

                // Products Filter Toolbar
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    0,
                    AppSpacing.md,
                    0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!productsState.isInitialLoading &&
                          (productsState.items.isNotEmpty ||
                              filter.hasActiveFilters))
                        Builder(
                          builder: (context) {
                            final shopQuick =
                                buildHierarchicalCategoryQuickOptions(
                                  categories: categories,
                                  selectedCategoryId: filter.categoryId,
                                  idPrefix: 'shop_cat',
                                  leadingOptions: [
                                    AppQuickFilterOption(
                                      id: 'shop_in_stock',
                                      label: 'متوفر فقط',
                                      icon: AppIcons.checkCircle,
                                      selected: filter.inStockOnly,
                                      onTap: () {
                                        ref
                                            .read(
                                              shopPublicProductFilterProvider(
                                                shopId,
                                              ).notifier,
                                            )
                                            .state = filter.copyWith(
                                          inStockOnly: !filter.inStockOnly,
                                        );
                                      },
                                    ),
                                  ],
                                  onSelectCategory: (catId) {
                                    ref
                                        .read(
                                          shopPublicProductFilterProvider(
                                            shopId,
                                          ).notifier,
                                        )
                                        .state = catId == null
                                        ? filter.copyWith(clearCategory: true)
                                        : filter.copyWith(categoryId: catId);
                                  },
                                );
                            return AppFilterToolbar(
                              padding: const EdgeInsets.only(
                                bottom: AppSpacing.sm,
                              ),
                              searchValue: filter.search ?? '',
                              searchHint:
                                  'ابحث في تشكيلة المتجر، اللون، المقاس...',
                              onSearchChanged: (val) {
                                ref
                                    .read(shopPublicProductFilterProvider(shopId)
                                        .notifier)
                                    .state = val.isEmpty
                                    ? filter.copyWith(clearSearch: true)
                                    : filter.copyWith(search: val);
                              },
                              quickOptions: shopQuick.mainOptions,
                              subQuickOptions: shopQuick.subOptions,
                              activeTags: buildCustomerProductActiveTags(
                                filter: filter,
                                categories: categories,
                                includeShopTag: false,
                                onChanged: (next) =>
                                    ref
                                        .read(shopPublicProductFilterProvider(
                                          shopId,
                                        ).notifier)
                                        .state = next,
                              ),
                              activeFacetCount: filter.activeFacetCount,
                              sortLabel: filter.sort.labelAr,
                              isDefaultSort:
                                  filter.sort == ProductSortOption.newest,
                              onOpenSort: () async {
                                final selected =
                                    await showAppSortSheet<ProductSortOption>(
                                      context: context,
                                      current: filter.sort,
                                      options: kCustomerProductSortChoices,
                                    );
                                if (selected != null && mounted) {
                                  ref
                                      .read(shopPublicProductFilterProvider(
                                        shopId,
                                      ).notifier)
                                      .state = filter.copyWith(
                                    sort: selected,
                                  );
                                }
                              },
                              onOpenAdvancedFilter: () async {
                                final updated =
                                    await showCustomerProductFilterSheet(
                                      context: context,
                                      initial: filter,
                                      sourceProducts: productsState.items,
                                      categories: categories,
                                      showShopSection: false,
                                    );
                                if (updated != null && mounted) {
                                  ref
                                      .read(shopPublicProductFilterProvider(
                                        shopId,
                                      ).notifier)
                                      .state = updated;
                                }
                              },
                              totalCount:
                                  productsState.totalCount ??
                                  (productsState.hasMore
                                      ? null
                                      : productsState.items.length),
                              filteredCount: productsState.isInitialLoading
                                  ? null
                                  : productsState.items.length,
                              hasActiveCustomization: filter.hasActiveFilters,
                              showingSimilarFallback:
                                  productsState.isSimilarFallback,
                              onClearAll: () =>
                                  ref
                                      .read(shopPublicProductFilterProvider(
                                        shopId,
                                      ).notifier)
                                      .state = ProductFilter.empty,
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          ..._buildShopProductsSlivers(
            context: context,
            shopId: shopId,
            productsState: productsState,
            filter: filter,
          ),
          const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xl)),
        ],
      ),
        ),
      ),
    );
      },
      error: (e, _) => CustomerScaffold(
        title: 'المتجر'.tr,
        body: AppEmpty(
          actionLabel: 'إعادة المحاولة'.tr,
          onAction: () => ref.invalidate(customerShopDetailsProvider(widget.shopId)),
          icon: AppIcons.error,
          message: AppErrorMapper.message(
            e,
            fallback: 'تعذر تحميل بيانات المتجر حالياً. حاول مرة أخرى.',
          ),
        ),
      ),
    );
  }

  List<Widget> _buildShopProductsSlivers({
    required BuildContext context,
    required String shopId,
    required PaginatedListState<CustomerProduct> productsState,
    required ProductFilter filter,
  }) {
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;

    if (productsState.isInitialLoading && productsState.items.isEmpty) {
      final placeholder = LoadingFixtures.products;
      return [
        SliverToBoxAdapter(
          child: AppSkeleton(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: placeholder.length,
                gridDelegate: ProductGridDelegate(textScale: textScale),
                itemBuilder: (context, index) {
                  final p = placeholder[index];
                  return ProductGridCard(
                    imageUrl: p.coverImage,
                    meta: AppFormat.price(p.price),
                    originalMeta: p.hasOffer
                        ? AppFormat.price(p.originalPrice!)
                        : null,
                    discountPercent: p.hasOffer ? p.discountPercent : null,
                    inStock: p.totalStock > 0,
                    isFavorite: p.isFavorite,
                    onToggleFavorite: () => _toggleFavorite(p),
                    onAddToCart: () => showProductCartSheet(context, p.id),
                    onTap: () => context.push(
                      AppRoutes.customerProductDetailsPath(p.id),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ];
    }

    if (productsState.initialError != null && productsState.items.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: AppEmpty(
              icon: AppIcons.error,
              message: AppErrorMapper.message(
                productsState.initialError!,
                fallback: 'تعذر تحميل المنتجات حالياً. حاول مرة أخرى.',
              ),
              actionLabel: 'إعادة المحاولة'.tr,
              onAction: ref
                  .read(shopPublicProductsProvider(shopId).notifier)
                  .refresh,
            ),
          ),
        ),
      ];
    }

    final items = productsState.items;
    if (items.isEmpty && !productsState.isInitialLoading) {
      if (filter.hasActiveFilters) {
        return [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: Column(
                children: [
                  AppFilterEmptyState(
                    onReset: () =>
                        ref
                            .read(
                              shopPublicProductFilterProvider(shopId).notifier,
                            )
                            .state = ProductFilter.empty,
                  ),
                  if (productsState.hasMore)
                    AppLoadMoreFooter(
                      isLoadingMore: productsState.isLoadingMore,
                      hasMore: productsState.hasMore,
                      itemsCount: items.length,
                      loadMoreError: productsState.loadMoreError,
                      onLoadMore: ref
                          .read(shopPublicProductsProvider(shopId).notifier)
                          .loadMore,
                      useProductGridSkeleton: true,
                    ),
                ],
              ),
            ),
          ),
        ];
      }
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: AppEmpty(
              icon: AppIcons.garment,
              message: 'لا توجد منتجات منشورة لهذا المتجر حالياً'.tr,
            ),
          ),
        ),
      ];
    }

    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        sliver: SliverGrid(
          gridDelegate: ProductGridDelegate(textScale: textScale),
          delegate: SliverChildBuilderDelegate((context, index) {
            final p = items[index];
            return ProductGridCard(
              imageUrl: p.coverImage,
              meta: AppFormat.price(p.price),
              originalMeta: p.hasOffer ? AppFormat.price(p.originalPrice!) : null,
              discountPercent: p.hasOffer ? p.discountPercent : null,
              inStock: p.totalStock > 0,
              isFavorite: p.isFavorite,
              onToggleFavorite: () => _toggleFavorite(p),
              onAddToCart: () => showProductCartSheet(context, p.id),
              onTap: () => context.push(
                AppRoutes.customerProductDetailsPath(p.id),
              ),
            );
          }, childCount: items.length),
        ),
      ),
      if (!productsState.isInitialLoading)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: AppLoadMoreFooter(
              isLoadingMore: productsState.isLoadingMore,
              hasMore: productsState.hasMore,
              itemsCount: items.length,
              loadMoreError: productsState.loadMoreError,
              onLoadMore: ref
                  .read(shopPublicProductsProvider(shopId).notifier)
                  .loadMore,
              useProductGridSkeleton: true,
            ),
          ),
        ),
    ];
  }
}
