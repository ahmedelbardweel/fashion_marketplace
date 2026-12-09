import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/banners/banner_style_config.dart';
import '../../../../core/network/network_guard.dart';
import '../../../../core/theme/app_design.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_pagination_footer.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../../core/widgets/loading_fixtures.dart';
import '../../../../core/widgets/product_grid_card.dart';
import '../../../../core/widgets/promo_banner_carousel.dart';
import '../../../../router/routes.dart';
import '../../../auth/domain/models/app_user.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../domain/models/customer_product.dart';
import '../../domain/models/customer_shop.dart';
import '../providers/customer_providers.dart';
import '../widgets/customer_shell.dart';
import '../widgets/category_department_grid.dart';
import '../widgets/product_cart_sheet.dart';

import '../../../../core/widgets/app_filter_bar.dart';
import '../widgets/product_filter_sheet.dart';

class CustomerHomeScreen extends ConsumerWidget {
  const CustomerHomeScreen({super.key});

  Future<void> _toggleFavorite(WidgetRef ref, CustomerProduct product) async {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final bannersAsync = ref.watch(customerBannersProvider);
    final brandStyle = ref.watch(brandStyleProvider);
    final categoriesAsync = ref.watch(customerCategoriesProvider);
    final shopsAsync = ref.watch(customerShopsProvider);
    final homeOffersState = ref.watch(homeOffersPreviewProvider);
    final productsState = ref.watch(homeProductsProvider);
    final homeFilter = ref.watch(homeProductFilterProvider);
    final currentUser = ref.watch(authControllerProvider).user;

    return CustomerScaffold(
      title: 'مرحباً'.tr,
      titleWidget: _HomeGreetingHeader(user: currentUser),
      currentNavIndex: 0,
      showBack: false,
      showProfile: true,
      body: AppRefreshIndicator(
        onRefresh: () async {
          final repo = ref.read(customerRepositoryProvider);
          repo.invalidateCatalogCache(includeStatic: true);
          await Future.wait([
            ref.refresh(customerBannersProvider.future),
            ref.refresh(customerCategoriesProvider.future),
            ref.refresh(customerShopsProvider.future),
            ref.refresh(customerNotificationsProvider.future),
            ref.read(homeOffersPreviewProvider.notifier).refresh(),
            ref.read(homeProductsProvider.notifier).refresh(),
          ]);
        },
        child: AppPaginationScrollListener(
          hasMore: homeFilter.hasActiveFilters && productsState.hasMore,
                    loadMoreError: productsState.loadMoreError,
          isLoadingMore: productsState.isLoadingMore,
          onLoadMore: ref.read(homeProductsProvider.notifier).loadMore,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                // 1) Promotional Hero Banners
                bannersAsync.skeletonWhen(
              onRetry: () => ref.invalidate(customerBannersProvider),
                  placeholder: LoadingFixtures.banners,
                  data: (banners) {
                    final isSkeleton = AppSkeleton.isActive(context);
                    final visibleBanners = isSkeleton
                        ? banners
                        : banners
                              .where(
                                (b) => b.isVisibleToCustomer(
                                  currentBrandStyle: brandStyle,
                                ),
                              )
                              .toList();
                    if (visibleBanners.isEmpty) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: PromoBannerCarousel(
                        banners: visibleBanners,
                        onBannerTap: (b) {
                          switch (b.targetType) {
                            case BannerTargetType.product:
                              final id = b.targetId;
                              if (id != null && id.isNotEmpty) {
                                context.push(
                                  AppRoutes.customerProductDetailsPath(id),
                                );
                                return;
                              }
                            case BannerTargetType.category:
                              final id = b.targetId;
                              if (id != null && id.isNotEmpty) {
                                ref.read(productFilterProvider.notifier).state =
                                    ProductFilter(categoryId: id);
                                context.push(AppRoutes.customerCatalog);
                                return;
                              }
                            case BannerTargetType.offers:
                              context.go(AppRoutes.customerOffers);
                              return;
                            case BannerTargetType.shop:
                              final sid = b.targetId ?? b.shopId;
                              if (sid != null && sid.isNotEmpty) {
                                context.push(
                                  AppRoutes.customerShopProfilePath(sid),
                                );
                                return;
                              }
                            case BannerTargetType.catalog:
                              context.push(AppRoutes.customerCatalog);
                              return;
                            case BannerTargetType.defaultAction:
                              break;
                          }
                          if (b.isShopBanner) {
                            context.push(
                              AppRoutes.customerShopProfilePath(b.shopId!),
                            );
                          } else {
                            context.push(AppRoutes.customerCatalog);
                          }
                        },
                      ),
                    );
                  },
                  error: (_, _) => const SizedBox.shrink(),
                ),

                // 2) Search Toolbar (below banner, above categories)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: AppFilterToolbar(
                    searchValue: homeFilter.search ?? '',
                    searchHint: 'ابحث باسم المنتج، المتجر، اللون...',
                    enableSearchHistory: true,
                    showPopularSearches: true,
                    onFetchSuggestions: ref
                        .read(customerRepositoryProvider)
                        .getSearchSuggestions,
                    onProductSuggestionTap: (product) => context.push(
                      AppRoutes.customerProductDetailsPath(product.id),
                    ),
                    onCategorySuggestionTap: (category) {
                      ref.read(homeProductFilterProvider.notifier).state =
                          homeFilter.copyWith(
                            categoryId: category.id,
                            clearSearch: true,
                          );
                    },
                    onShopSuggestionTap: (shop) => context.push(
                      AppRoutes.customerShopProfilePath(shop.id),
                    ),
                    onSearchChanged: (val) {
                      ref.read(homeProductFilterProvider.notifier).state =
                          val.isEmpty
                              ? homeFilter.copyWith(clearSearch: true)
                              : homeFilter.copyWith(search: val);
                    },
                    onVoiceIntent: (intent) {
                      ref.read(homeProductFilterProvider.notifier).state =
                          intent.applyToProductFilter(homeFilter);
                    },
                    quickOptions: const [],
                    activeTags: buildCustomerProductActiveTags(
                      filter: homeFilter,
                      categories: categoriesAsync.value ?? const [],
                      shops: shopsAsync.value ?? const [],
                      onChanged: (next) =>
                          ref.read(homeProductFilterProvider.notifier).state =
                              next,
                    ),
                    activeFacetCount: homeFilter.activeFacetCount,
                    onOpenAdvancedFilter: () async {
                      final updated = await showCustomerProductFilterSheet(
                        context: context,
                        initial: homeFilter,
                        sourceProducts: productsState.items,
                        categories: categoriesAsync.value ?? const [],
                        shops: shopsAsync.value ?? const [],
                      );
                      if (updated != null) {
                        ref.read(homeProductFilterProvider.notifier).state =
                            updated;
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
                    hasActiveCustomization: homeFilter.hasActiveFilters,
                    showingSimilarFallback: productsState.isSimilarFallback,
                    onClearAll: () =>
                        ref.read(homeProductFilterProvider.notifier).state =
                            ProductFilter.empty,
                  ),
                ),

                // 3) Category Department Strip (top 6 categories)
                categoriesAsync.skeletonWhen(
              onRetry: () => ref.invalidate(customerCategoriesProvider),
                  placeholder: LoadingFixtures.categories,
                  data: (categories) => CategoryDepartmentGrid(
                    categories: categories,
                    onSelected: (category) {
                      ref.read(productFilterProvider.notifier).state =
                          ProductFilter(categoryId: category.id);
                      context.push(AppRoutes.customerCatalog);
                    },
                  ),
                  error: (_, _) => const SizedBox.shrink(),
                ),

                // 3) Approved Shops (below categories) (Rounded-square logo tiles matching department strip)
                shopsAsync.skeletonWhen(
              onRetry: () => ref.invalidate(customerShopsProvider),
                  placeholder: LoadingFixtures.customerShops,
                  data: (shops) {
                    if (shops.isEmpty) return const SizedBox.shrink();
                    final rootCategoriesCount = (categoriesAsync.asData?.value ??
                            const [])
                        .where((c) => c.parentId == null)
                        .length;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppSectionHeader(
                          title: 'المتاجر المعتمدة'.tr,
                          actionLabel: 'عرض المزيد'.tr,
                          onAction: AppHaptics.action(
                            () => context.push(AppRoutes.customerShops),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(
                            top: AppSpacing.sm,
                            bottom: AppSpacing.md,
                          ),
                          child: _ApprovedShopsStrip(
                            shops: shops,
                            referenceSlots: rootCategoriesCount >= 2
                                ? rootCategoriesCount
                                : 6,
                            onSelected: (shop) => context.push(
                              AppRoutes.customerShopProfilePath(shop.id),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                  error: (_, _) => const SizedBox.shrink(),
                ),

                // 5) Offers Horizontal Carousel (8 discounted products + View More card)
                if (!homeFilter.hasActiveFilters)
                  _HomeHorizontalProductsSection(
                    title: 'عروض وخصومات'.tr,
                    viewMoreSubtitle: 'تصفح جميع العروض'.tr,
                    productsState: homeOffersState,
                    onToggleFavorite: (product) =>
                        _toggleFavorite(ref, product),
                    onViewMore: () {
                      ref.read(offersFilterProvider.notifier).state =
                          const OffersFilter();
                      context.go(AppRoutes.customerOffers);
                    },
                  ),

                // 6) Latest Fashion Horizontal Carousel (8 products + View More card)
                if (!homeFilter.hasActiveFilters)
                  _HomeHorizontalProductsSection(
                    title: 'أحدث الأزياء'.tr,
                    viewMoreSubtitle: 'تصفح جميع المنتجات'.tr,
                    productsState: productsState,
                    onToggleFavorite: (product) =>
                        _toggleFavorite(ref, product),
                    onRetry: ref.read(homeProductsProvider.notifier).refresh,
                    onViewMore: () {
                      ref.read(productFilterProvider.notifier).state =
                          ProductFilter.empty;
                      context.go(AppRoutes.customerCatalog);
                    },
                  )
                else ...[
                  AppSectionHeader(
                    title: 'أحدث الأزياء'.tr,
                    actionLabel: 'عرض المزيد'.tr,
                    onAction: AppHaptics.action(
                      () => context.go(AppRoutes.customerCatalog),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                ],
                  ],
                ),
              ),
              if (homeFilter.hasActiveFilters)
                ..._buildHomeProductsSlivers(
                  context: context,
                  ref: ref,
                  productsState: productsState,
                  homeFilter: homeFilter,
                ),
              const SliverToBoxAdapter(
                child: SizedBox(height: AppSpacing.xs),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildHomeProductsSlivers({
    required BuildContext context,
    required WidgetRef ref,
    required PaginatedListState<CustomerProduct> productsState,
    required ProductFilter homeFilter,
  }) {
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;

    if (productsState.isInitialLoading && productsState.items.isEmpty) {
      final placeholder = LoadingFixtures.products;
      return [
        SliverToBoxAdapter(
          child: AppSkeleton(
            child: Padding(
              padding: AppSpacing.pageHorizontal,
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: placeholder.length,
                gridDelegate: ProductGridDelegate(textScale: textScale),
                itemBuilder: (context, index) {
                  final product = placeholder[index];
                  return ProductGridCard(
                    imageUrl: product.coverImage,
                    meta: AppFormat.price(product.price),
                    originalMeta: product.hasOffer
                        ? AppFormat.price(product.originalPrice!)
                        : null,
                    discountPercent: product.hasOffer
                        ? product.discountPercent
                        : null,
                    inStock: product.totalStock > 0,
                    isFavorite: product.isFavorite,
                    onToggleFavorite: () => _toggleFavorite(ref, product),
                    onAddToCart: () => showProductCartSheet(context, product.id),
                    onTap: () => context.push(
                      AppRoutes.customerProductDetailsPath(product.id),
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
          child: AppEmpty(
            icon: AppIcons.error,
            message: AppErrorMapper.message(
              productsState.initialError!,
              fallback: 'تعذر تحميل المنتجات حالياً. حاول مرة أخرى.',
            ),
            actionLabel: 'إعادة المحاولة'.tr,
            onAction: ref.read(homeProductsProvider.notifier).refresh,
          ),
        ),
      ];
    }

    final products = productsState.items;
    if (products.isEmpty && !productsState.isInitialLoading) {
      if (homeFilter.hasActiveFilters) {
        return [
          SliverToBoxAdapter(
            child: Padding(
              padding: AppSpacing.pageHorizontal,
              child: Column(
                children: [
                  AppFilterEmptyState(
                    onReset: () =>
                        ref.read(homeProductFilterProvider.notifier).state =
                            ProductFilter.empty,
                  ),
                  if (productsState.hasMore)
                    AppLoadMoreFooter(
                      isLoadingMore: productsState.isLoadingMore,
                      hasMore: productsState.hasMore,
                      itemsCount: products.length,
                      loadMoreError: productsState.loadMoreError,
                      onLoadMore: ref
                          .read(homeProductsProvider.notifier)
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
          child: AppEmpty(
            icon: AppIcons.garment,
            message: 'لا توجد منتجات منشورة حالياً'.tr,
          ),
        ),
      ];
    }

    return [
      SliverPadding(
        padding: AppSpacing.pageHorizontal,
        sliver: SliverGrid(
          gridDelegate: ProductGridDelegate(textScale: textScale),
          delegate: SliverChildBuilderDelegate((context, index) {
            final product = products[index];
            return ProductGridCard(
              imageUrl: product.coverImage,
              meta: AppFormat.price(product.price),
              originalMeta: product.hasOffer
                  ? AppFormat.price(product.originalPrice!)
                  : null,
              discountPercent: product.hasOffer ? product.discountPercent : null,
              inStock: product.totalStock > 0,
              isFavorite: product.isFavorite,
              onToggleFavorite: () => _toggleFavorite(ref, product),
              onAddToCart: () => showProductCartSheet(context, product.id),
              onTap: () => context.push(
                AppRoutes.customerProductDetailsPath(product.id),
              ),
            );
          }, childCount: products.length),
        ),
      ),
      if (!productsState.isInitialLoading)
        SliverToBoxAdapter(
          child: AppLoadMoreFooter(
            isLoadingMore: productsState.isLoadingMore,
            hasMore: productsState.hasMore,
            itemsCount: products.length,
            loadMoreError: productsState.loadMoreError,
            onLoadMore: ref.read(homeProductsProvider.notifier).loadMore,
            useProductGridSkeleton: true,
          ),
        ),
    ];
  }
}

class _HomeGreetingHeader extends StatelessWidget {
  const _HomeGreetingHeader({required this.user});

  final AppUser? user;

  @override
  Widget build(BuildContext context) {
    final fullName = user?.fullName?.trim();
    final email = user?.email.trim() ?? '';
    final city = user?.city?.trim() ?? '';
    final address = user?.address?.trim() ?? '';
    final location = city.isNotEmpty ? city : address;

    final greetingName = (fullName != null && fullName.isNotEmpty)
        ? fullName
        : (email.contains('@') ? email.split('@').first : 'بك'.tr);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          '${'مرحباً'.tr}${AppLang.isEn ? ',' : '،'} $greetingName 👋',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            fontWeight: AppBarDesign.titleWeight,
            color: AppBarDesign.titleColor,
            height: 1.15,
          ),
        ),
        if (email.isNotEmpty || location.isNotEmpty) ...[
          const SizedBox(height: 2),
          Row(
            children: [
              if (email.isNotEmpty)
                Flexible(
                  flex: 3,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        AppIcons.mail,
                        size: 11.5,
                        color: AppColors.textMuted,
                      ),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: AppFont.medium,
                            color: AppColors.textMuted,
                            height: 1.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (email.isNotEmpty && location.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Text(
                    '•',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textMuted,
                      height: 1.2,
                    ),
                  ),
                ),
              if (location.isNotEmpty)
                Flexible(
                  flex: 2,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        AppIcons.location,
                        size: 11.5,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 2),
                      Flexible(
                        child: Text(
                          location,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: AppFont.semiBold,
                            color: AppColors.textSecondary,
                            height: 1.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _ApprovedShopsStrip extends StatelessWidget {
  const _ApprovedShopsStrip({
    required this.shops,
    required this.referenceSlots,
    required this.onSelected,
  });

  final List<CustomerShop> shops;
  final int referenceSlots;
  final ValueChanged<CustomerShop> onSelected;

  @override
  Widget build(BuildContext context) {
    final isSkeleton = AppSkeleton.isActive(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth =
            (constraints.maxWidth - (AppSpacing.pageGutter * 2)).clamp(
              0.0,
              double.infinity,
            );
        const tileSize = HomeDesign.departmentSquareSize;
        final refSlots = referenceSlots < 2 ? 6 : referenceSlots;
        final rawGap =
            (availableWidth - (refSlots * tileSize)) / (refSlots - 1);
        final gap = rawGap >= 3.0 ? rawGap : HomeDesign.departmentGridGap;
        final contentWidth =
            (shops.length * tileSize) + ((shops.length - 1) * gap);
        final needsScroll = contentWidth > availableWidth + 0.5;

        final row = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < shops.length; i++) ...[
              if (i > 0) SizedBox(width: gap),
              _buildTile(context, shops[i], isSkeleton),
            ],
          ],
        );

        if (!needsScroll) {
          return Padding(
            padding: AppSpacing.pageHorizontal,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: row,
            ),
          );
        }

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: AppSpacing.pageHorizontal,
          child: row,
        );
      },
    );
  }

  Widget _buildTile(BuildContext context, CustomerShop shop, bool isSkeleton) {
    final hasLogo = shop.logoPath != null && shop.logoPath!.trim().isNotEmpty;
    final label = shop.localizedName.trim();
    final labelStyle = TextStyle(
      fontSize: HomeDesign.departmentLabelSize,
      fontWeight: FontWeight.w700,
      height: 1.2,
      color: AppColors.text,
    );

    final labelWidget = isSkeleton
        ? Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.clip,
            textAlign: TextAlign.center,
            style: labelStyle,
          )
        : label.contains(' ')
        ? Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: labelStyle,
          )
        : FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, maxLines: 1, style: labelStyle),
          );

    return SizedBox(
      width: HomeDesign.departmentSquareSize,
      child: Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(
            HomeDesign.departmentCornerRadius,
          ),
          onTap: isSkeleton
              ? null
              : AppHaptics.action(() => onSelected(shop)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              isSkeleton
                  ? Bone.square(
                      size: HomeDesign.departmentSquareSize,
                      borderRadius: BorderRadius.circular(
                        HomeDesign.departmentCornerRadius,
                      ),
                    )
                  : Container(
                      width: HomeDesign.departmentSquareSize,
                      height: HomeDesign.departmentSquareSize,
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(
                          HomeDesign.departmentCornerRadius,
                        ),
                        color: AppColors.surfaceAlt,
                        border: Border.all(color: AppColors.border),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          HomeDesign.departmentCornerRadius - 4,
                        ),
                        child: hasLogo
                            ? AppNetworkImage(
                                shop.logoPath!,
                                fit: BoxFit.contain,
                                width: double.infinity,
                                height: double.infinity,
                                errorBuilder: (_, _, _) => Center(
                                  child: Icon(
                                    AppIcons.shopActive,
                                    size: HomeDesign.departmentIconSize - 2,
                                    color: AppColors.primary,
                                  ),
                                ),
                              )
                            : Center(
                                child: Icon(
                                  AppIcons.shopActive,
                                  size: HomeDesign.departmentIconSize - 2,
                                  color: AppColors.primary,
                                ),
                              ),
                      ),
                    ),
              const SizedBox(height: AppSpacing.xs),
              labelWidget,
            ],
          ),
        ),
      ),
    );
  }
}

/// Horizontal carousel of up to 8 products with a "View More" card at the end
/// that navigates to the full target list (Offers or Catalog).
class _HomeHorizontalProductsSection extends StatelessWidget {
  const _HomeHorizontalProductsSection({
    required this.title,
    required this.viewMoreSubtitle,
    required this.productsState,
    required this.onToggleFavorite,
    required this.onViewMore,
    this.onRetry,
  });

  final String title;
  final String viewMoreSubtitle;
  final PaginatedListState<CustomerProduct> productsState;
  final Future<void> Function(CustomerProduct) onToggleFavorite;
  final VoidCallback onViewMore;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final isLoading =
        productsState.isInitialLoading && productsState.items.isEmpty;
    final items = isLoading
        ? LoadingFixtures.products.take(4).toList()
        : productsState.items.take(8).toList();

    if (!isLoading && items.isEmpty) {
      if (productsState.initialError != null && onRetry != null) {
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.md),
          child: AppEmpty(
            icon: AppIcons.error,
            message: AppErrorMapper.message(
              productsState.initialError!,
              fallback: 'تعذر تحميل المنتجات حالياً. حاول مرة أخرى.',
            ),
            actionLabel: 'إعادة المحاولة'.tr,
            onAction: onRetry,
          ),
        );
      }
      return const SizedBox.shrink();
    }

    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    const cardWidth = 158.0;
    final imageHeight = cardWidth / ProductCardDesign.imageAspectRatio;
    final footerHeight = ProductCardDesign.infoHeight + (textScale - 1) * 14;
    final listHeight = imageHeight + footerHeight;

    final list = SizedBox(
      height: listHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: AppSpacing.pageHorizontal,
        itemCount: isLoading ? items.length : items.length + 1,
        separatorBuilder: (_, _) =>
            const SizedBox(width: ProductGridDesign.crossSpacing),
        itemBuilder: (context, index) {
          if (!isLoading && index == items.length) {
            return _ViewMoreProductsCard(
              width: cardWidth,
              imageHeight: imageHeight,
              subtitle: viewMoreSubtitle,
              onTap: onViewMore,
            );
          }
          final product = items[index];
          return SizedBox(
            width: cardWidth,
            child: ProductGridCard(
              imageUrl: product.coverImage,
              meta: AppFormat.price(product.price),
              originalMeta: product.hasOffer
                  ? AppFormat.price(product.originalPrice!)
                  : null,
              discountPercent:
                  product.hasOffer ? product.discountPercent : null,
              inStock: product.totalStock > 0,
              isFavorite: product.isFavorite,
              onToggleFavorite: () => onToggleFavorite(product),
              onAddToCart: () => showProductCartSheet(context, product.id),
              onTap: () => context.push(
                AppRoutes.customerProductDetailsPath(product.id),
              ),
            ),
          );
        },
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSectionHeader(
          title: title,
          actionLabel: 'عرض المزيد'.tr,
          onAction: AppHaptics.action(onViewMore),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (isLoading) AppSkeleton(child: list) else list,
        const SizedBox(height: AppSpacing.md),
      ],
    );
  }
}

class _ViewMoreProductsCard extends StatelessWidget {
  const _ViewMoreProductsCard({
    required this.width,
    required this.imageHeight,
    required this.subtitle,
    required this.onTap,
  });

  final double width;
  final double imageHeight;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: imageHeight,
            child: Material(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(ProductCardDesign.imageRadius),
              child: InkWell(
                borderRadius: BorderRadius.circular(
                  ProductCardDesign.imageRadius,
                ),
                onTap: AppHaptics.action(onTap),
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(
                      ProductCardDesign.imageRadius,
                    ),
                    border: Border.all(color: AppColors.primaryBorder),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          AppIcons.arrowForward,
                          size: 22,
                          color: AppColors.onPrimary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'عرض المزيد'.tr,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppFont.body,
                          fontWeight: AppFont.extraBold,
                          color: AppColors.primaryDark,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        subtitle,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppFont.small,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
