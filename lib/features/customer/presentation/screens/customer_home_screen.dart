import 'dart:math' as math;

import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/banners/banner_style_config.dart';
import '../../../../core/network/network_guard.dart';
import '../../../../core/performance/app_performance_profile.dart';
import '../../../../core/theme/app_design.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_pagination_footer.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../../core/widgets/auto_hide_bars_scaffold.dart';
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
import '../widgets/global_brands_marquee.dart';
import '../widgets/product_cart_sheet.dart';

import '../../../../core/widgets/app_filter_bar.dart';
import '../widgets/product_filter_sheet.dart';

class CustomerHomeScreen extends ConsumerStatefulWidget {
  const CustomerHomeScreen({super.key});

  @override
  ConsumerState<CustomerHomeScreen> createState() => _CustomerHomeScreenState();
}

class _CustomerHomeScreenState extends ConsumerState<CustomerHomeScreen> {
  final ValueNotifier<bool> _categoriesPinned = ValueNotifier<bool>(false);
  final ScrollController _inlineCategoryScroll = ScrollController();
  final ScrollController _pinnedCategoryScroll = ScrollController();

  double _categoryScrollOffset = 0.0;
  double _pinThreshold = 332.0;
  double _unpinThreshold = 290.0;
  double _lastVerticalPixels = 0.0;
  bool _pendingPinCheck = false;

  @override
  void initState() {
    super.initState();
    _inlineCategoryScroll.addListener(_onInlineCategoryScroll);
    _pinnedCategoryScroll.addListener(_onPinnedCategoryScroll);
  }

  @override
  void dispose() {
    _inlineCategoryScroll.removeListener(_onInlineCategoryScroll);
    _pinnedCategoryScroll.removeListener(_onPinnedCategoryScroll);
    _inlineCategoryScroll.dispose();
    _pinnedCategoryScroll.dispose();
    _categoriesPinned.dispose();
    super.dispose();
  }

  void _onInlineCategoryScroll() {
    if (_inlineCategoryScroll.hasClients) {
      _categoryScrollOffset = _inlineCategoryScroll.offset;
    }
  }

  void _onPinnedCategoryScroll() {
    if (_pinnedCategoryScroll.hasClients) {
      _categoryScrollOffset = _pinnedCategoryScroll.offset;
    }
  }

  void _syncHorizontalController(ScrollController target) {
    if (_categoryScrollOffset <= 0.5) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !target.hasClients) return;
      final max = target.position.maxScrollExtent;
      final clamped = _categoryScrollOffset.clamp(0.0, max);
      if ((target.offset - clamped).abs() > 1.0) {
        target.jumpTo(clamped);
      }
    });
  }

  bool _onVerticalScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    final pixels = notification.metrics.pixels;
    _lastVerticalPixels = pixels;

    // Fast O(1) float check — zero RenderBox lookups or layout walks!
    final pinned = _categoriesPinned.value;
    final shouldPin = pinned
        ? pixels > _unpinThreshold
        : pixels >= _pinThreshold;
    if (shouldPin == pinned) return false;

    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.transientCallbacks) {
      _applyPinState(shouldPin);
    } else if (!_pendingPinCheck) {
      _pendingPinCheck = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _pendingPinCheck = false;
        if (!mounted) return;
        final currentPinned = _categoriesPinned.value;
        final nextPin = currentPinned
            ? _lastVerticalPixels > _unpinThreshold
            : _lastVerticalPixels >= _pinThreshold;
        _applyPinState(nextPin);
      });
    }
    return false;
  }

  void _applyPinState(bool shouldPin) {
    if (!mounted || shouldPin == _categoriesPinned.value) return;
    _categoriesPinned.value = shouldPin;
    if (shouldPin) {
      _syncHorizontalController(_pinnedCategoryScroll);
    } else {
      _syncHorizontalController(_inlineCategoryScroll);
    }
  }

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
  Widget build(BuildContext context) {
    final bannersAsync = ref.watch(customerBannersProvider);
    final brandStyle = ref.watch(brandStyleProvider);
    final categoriesAsync = ref.watch(customerCategoriesProvider);
    final shopsAsync = ref.watch(customerShopsProvider);
    final homeOffersState = ref.watch(homeOffersPreviewProvider);
    final productsState = ref.watch(homeProductsProvider);
    final homeFilter = ref.watch(homeProductFilterProvider);
    final currentUser = ref.watch(authControllerProvider).user;
    final bannersList = bannersAsync.asData?.value;
    final hasHeroBanner =
        bannersList == null ||
        bannersList.any(
          (b) => b.isVisibleToCustomer(currentBrandStyle: brandStyle),
        );
    final heroTopBarHeight =
        MediaQuery.paddingOf(context).top + (AppBarDesign.height - 10) + 58.0;
    final loadedCategories = categoriesAsync.asData?.value ?? const [];

    // Pin ONLY after the bottom edge of the inline categories strip has
    // completely passed underneath the collapsed AppBar, with clean hysteresis
    // on upward scroll so there is zero overlap, zero bounce, and zero lag.
    _pinThreshold = hasHeroBanner
        ? (HomeDesign.bannerHeight + (AppBarDesign.height - 10) + 58.0 + 16.0 + 68.0 - 60.0)
        : (AppBarDesign.bottomRadius + 68.0);
    _unpinThreshold = math.max(8.0, _pinThreshold - 42.0);

    return CustomerScaffold(
      title: 'مرحباً'.tr,
      titleWidget: _HomeGreetingHeader(user: currentUser),
      currentNavIndex: 0,
      showBack: false,
      showProfile: true,
      extendBodyUnderTopCorners: !hasHeroBanner,
      extendBodyBehindTopBar: hasHeroBanner,
      appBarBottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppFilterToolbar(
            padding: const EdgeInsets.fromLTRB(
              12,
              0,
              12,
              AppSpacing.xs,
            ),
            searchValue: homeFilter.search ?? '',
            searchHint: 'ابحث باسم المنتج، المتجر، اللون...',
            enableSearchHistory: true,
            showPopularSearches: true,
            onFetchSuggestions: ref
                .read(customerRepositoryProvider)
                .getSearchSuggestions,
            onProductSuggestionTap: (product) =>
                context.push(AppRoutes.customerProductDetailsPath(product.id)),
            onCategorySuggestionTap: (category) {
              ref.read(homeProductFilterProvider.notifier).state = homeFilter
                  .copyWith(categoryId: category.id, clearSearch: true);
            },
            onShopSuggestionTap: (shop) =>
                context.push(AppRoutes.customerShopProfilePath(shop.id)),
            onSearchChanged: (val) {
              ref.read(homeProductFilterProvider.notifier).state = val.isEmpty
                  ? homeFilter.copyWith(clearSearch: true)
                  : homeFilter.copyWith(search: val);
            },
            onVoiceIntent: (intent) {
              ref.read(homeProductFilterProvider.notifier).state = intent
                  .applyToProductFilter(homeFilter);
            },
            quickOptions: const [],
            activeTags: buildCustomerProductActiveTags(
              filter: homeFilter,
              categories: categoriesAsync.value ?? const [],
              shops: shopsAsync.value ?? const [],
              onChanged: (next) =>
                  ref.read(homeProductFilterProvider.notifier).state = next,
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
                ref.read(homeProductFilterProvider.notifier).state = updated;
              }
            },
            totalCount:
                productsState.totalCount ??
                (productsState.hasMore ? null : productsState.items.length),
            filteredCount: productsState.isInitialLoading
                ? null
                : productsState.items.length,
            hasActiveCustomization: homeFilter.hasActiveFilters,
            showingSimilarFallback: productsState.isSimilarFallback,
            onClearAll: () => ref.read(homeProductFilterProvider.notifier).state =
                ProductFilter.empty,
          ),
          if (loadedCategories.isNotEmpty)
            ValueListenableBuilder<bool>(
              valueListenable: _categoriesPinned,
              builder: (context, pinned, child) {
                return TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: pinned ? 1.0 : 0.0),
                  duration: Duration(milliseconds: pinned ? 200 : 150),
                  curve: pinned ? Curves.easeOutCubic : Curves.easeOut,
                  child: child,
                  builder: (context, t, cachedStrip) {
                    if (t <= 0.005) {
                      return const SizedBox(width: double.infinity, height: 0);
                    }
                    final opacity = Curves.easeOut.transform(t).clamp(0.0, 1.0);
                    return RepaintBoundary(
                      child: ClipRect(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          heightFactor: t.clamp(0.0, 1.0),
                          child: IgnorePointer(
                            ignoring: !pinned || t < 0.4,
                            child: Opacity(
                              opacity: opacity,
                              child: Transform.translate(
                                offset: Offset(0, -6.0 * (1.0 - t)),
                                child: cachedStrip,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
              child: CategoryDepartmentGrid(
                categories: loadedCategories,
                compact: false,
                inAppBar: true,
                scrollController: _pinnedCategoryScroll,
                onSelected: (category) {
                  ref.read(productFilterProvider.notifier).state =
                      ProductFilter(categoryId: category.id);
                  context.push(AppRoutes.customerCatalog);
                },
              ),
            ),
        ],
      ),
      body: NotificationListener<ScrollNotification>(
        onNotification: _onVerticalScroll,
        child: AppRefreshIndicator(
        inlineSlot: hasHeroBanner,
        edgeOffset: hasHeroBanner ? 0 : AppBarDesign.bottomRadius,
        onRefresh: () async {
          final repo = ref.read(customerRepositoryProvider);
          repo.invalidateCatalogCache(includeStatic: true);
          await Future.wait([
            ref.refresh(customerBannersProvider.future),
            ref.refresh(customerCategoriesProvider.future),
            ref.refresh(customerShopsProvider.future),
            ref.refresh(customerNotificationsProvider.future),
            ref.read(homeOffersPreviewProvider.notifier).refreshUnseen(),
            ref.read(homeProductsProvider.notifier).refreshUnseen(),
          ]);
        },
        child: AppPaginationScrollListener(
          hasMore: productsState.hasMore,
          loadMoreError: productsState.loadMoreError,
          isLoadingMore: productsState.isLoadingMore,
          onLoadMore: ref.read(homeProductsProvider.notifier).loadMore,
          child: CustomScrollView(
            cacheExtent: AppPerformanceProfile.instance.listCacheExtent,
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
                        if (visibleBanners.isEmpty) {
                          return const SizedBox(
                            height: AppBarDesign.bottomRadius,
                          );
                        }
                        return PromoBannerCarousel(
                          banners: visibleBanners,
                          topOverlap: hasHeroBanner
                              ? heroTopBarHeight
                              : AppBarDesign.bottomRadius,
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
                                  ref
                                      .read(productFilterProvider.notifier)
                                      .state = ProductFilter(
                                    categoryId: id,
                                  );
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
                        );
                      },
                      error: (_, _) =>
                          const SizedBox(height: AppBarDesign.bottomRadius),
                    ),

                    if (hasHeroBanner) const AppRefreshInlineSlot(),

                    // 2) Category Department Strip (scrolls naturally under AppBar, then docks cleanly)
                    categoriesAsync.skeletonWhen(
                      onRetry: () =>
                          ref.invalidate(customerCategoriesProvider),
                      placeholder: LoadingFixtures.categories,
                      data: (categories) => CategoryDepartmentGrid(
                        categories: categories,
                        scrollController: _inlineCategoryScroll,
                        onSelected: (category) {
                          ref.read(productFilterProvider.notifier).state =
                              ProductFilter(categoryId: category.id);
                          context.push(AppRoutes.customerCatalog);
                        },
                      ),
                      error: (_, _) => const SizedBox.shrink(),
                    ),

                    // 3) Approved Shops
                    shopsAsync.skeletonWhen(
                      onRetry: () => ref.invalidate(customerShopsProvider),
                      placeholder: LoadingFixtures.customerShops,
                      data: (shops) {
                        if (shops.isEmpty) return const SizedBox.shrink();
                        final rootCategoriesCount =
                            (categoriesAsync.asData?.value ?? const [])
                                .where((c) => c.parentId == null)
                                .length;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _HomeSectionHeader(title: 'المتاجر'.tr),
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.sm,
                                bottom: AppSpacing.md,
                              ),
                              child: _ApprovedShopsStrip(
                                shops: shops,
                                referenceSlots: rootCategoriesCount >= 2
                                    ? math.min(rootCategoriesCount, 6)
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

                    // 4) Global Fashion Brands Auto-Scrolling Marquee Strip
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: GlobalBrandsMarquee(
                        onBrandTap: (brandQuery) {
                          ref.read(productFilterProvider.notifier).state =
                              ProductFilter(search: brandQuery);
                          context.push(AppRoutes.customerCatalog);
                        },
                      ),
                    ),

                    // 5) Latest Products Vertical Grid (all products with offers interleaved every 20 items)
                    _HomeSectionHeader(title: 'أحدث الأزياء'.tr),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                ),
              ),
              ..._buildHomeProductsSlivers(
                context: context,
                ref: ref,
                productsState: productsState,
                homeOffersState: homeOffersState,
                homeFilter: homeFilter,
              ),
              const SliverToBoxAdapter(
                child: SizedBox(height: AppSpacing.xs),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  List<Widget> _buildHomeProductsSlivers({
    required BuildContext context,
    required WidgetRef ref,
    required PaginatedListState<CustomerProduct> productsState,
    required PaginatedListState<CustomerProduct> homeOffersState,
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
                    productId: product.id,
                    imageUrl: product.coverImage,
                    meta: AppFormat.price(product.price),
                    originalMeta: product.hasOffer
                        ? AppFormat.price(product.originalPrice!)
                        : null,
                    discountPercent: product.hasOffer
                        ? product.discountPercent
                        : null,
                    offerEndsAt: product.hasOffer ? product.offerEndsAt : null,
                    isTrending: product.isTrending,
                    trendSignal: ProductTrendSignal.fromProduct(product),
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

    const chunkSize = 20;
    const offersPerShelf = 8;
    final slivers = <Widget>[];
    var shelfIndex = 0;

    for (var start = 0; start < products.length; start += chunkSize) {
      final end = math.min(start + chunkSize, products.length);
      final chunkLength = end - start;
      final chunkStart = start;

      slivers.add(
        SliverPadding(
          padding: AppSpacing.pageHorizontal,
          sliver: SliverGrid(
            gridDelegate: ProductGridDelegate(textScale: textScale),
            delegate: SliverChildBuilderDelegate((context, index) {
              final product = products[chunkStart + index];
              return ProductGridCard(
                productId: product.id,
                imageUrl: product.coverImage,
                meta: AppFormat.price(product.price),
                originalMeta: product.hasOffer
                    ? AppFormat.price(product.originalPrice!)
                    : null,
                discountPercent:
                    product.hasOffer ? product.discountPercent : null,
                offerEndsAt: product.hasOffer ? product.offerEndsAt : null,
                isTrending: product.isTrending,
                trendSignal: ProductTrendSignal.fromProduct(product),
                inStock: product.totalStock > 0,
                isFavorite: product.isFavorite,
                onToggleFavorite: () => _toggleFavorite(ref, product),
                onAddToCart: () => showProductCartSheet(context, product.id),
                onTap: () => context.push(
                  AppRoutes.customerProductDetailsPath(product.id),
                ),
              );
            }, childCount: chunkLength),
          ),
        ),
      );

      final shouldInsertOffers =
          !homeFilter.hasActiveFilters &&
          chunkLength == chunkSize &&
          (end < products.length || productsState.hasMore);

      if (shouldInsertOffers) {
        final currentShelf = shelfIndex++;
        slivers.add(
          SliverToBoxAdapter(
            child: _HomeHorizontalProductsSection(
              title: 'عروض وخصومات'.tr,
              productsState: homeOffersState,
              shelfIndex: currentShelf,
              showTopSpacing: true,
              showBottomDivider: true,
              onToggleFavorite: (product) => _toggleFavorite(ref, product),
              onBrandTap: (brandQuery) {
                ref.read(productFilterProvider.notifier).state = ProductFilter(
                  search: brandQuery,
                );
                context.push(AppRoutes.customerCatalog);
              },
            ),
          ),
        );
      }
    }

    // Automatically prefetch fresh offer pages so every interleaved shelf gets
    // 8 completely unique offers without ever repeating previously shown ones.
    if (!homeFilter.hasActiveFilters && shelfIndex > 0) {
      final neededOffers = (shelfIndex + 1) * offersPerShelf;
      if (homeOffersState.items.length < neededOffers &&
          homeOffersState.hasMore &&
          !homeOffersState.isInitialLoading &&
          !homeOffersState.isLoadingMore &&
          homeOffersState.loadMoreError == null) {
        Future.microtask(
          () => ref.read(homeOffersPreviewProvider.notifier).loadMore(),
        );
      }
    }

    if (!productsState.isInitialLoading) {
      slivers.add(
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
      );
    }

    return slivers;
  }
}

class _HomeGreetingHeader extends StatelessWidget {
  const _HomeGreetingHeader({required this.user});

  final AppUser? user;

  @override
  Widget build(BuildContext context) {
    final heroScope = HeroTopBarOverlayScope.maybeOf(context);
    final overHero = heroScope?.useHeroForeground ?? false;
    final onWhiteBar = heroScope?.useLightSurfaceForeground ?? false;

    final titleColor = overHero
        ? AppPalette.white
        : onWhiteBar
        ? AppPalette.ink
        : AppBarDesign.titleColor;
    final mutedColor = overHero
        ? const Color(0xCCFFFFFF)
        : onWhiteBar
        ? AppPalette.gray500
        : AppColors.textMuted;
    final secondaryColor = overHero
        ? const Color(0xEBFFFFFF)
        : onWhiteBar
        ? AppPalette.gray700
        : AppColors.textSecondary;
    final locIconColor = overHero
        ? AppPalette.white
        : onWhiteBar
        ? AppPalette.ink
        : AppColors.primary;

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
            color: titleColor,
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
                        color: mutedColor,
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
                            color: mutedColor,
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
                      color: mutedColor,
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
                        color: locIconColor,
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
                            color: secondaryColor,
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
        const gap = HomeDesign.departmentGridGap;
        final refSlots = referenceSlots < 2 ? 6 : referenceSlots;
        final computedWidth =
            (availableWidth - ((refSlots - 1) * gap)) / refSlots;
        final tileWidth = computedWidth < HomeDesign.departmentSquareSize
            ? HomeDesign.departmentSquareSize
            : computedWidth;
        const tileHeight = 46.0;
        final contentWidth =
            (shops.length * tileWidth) + ((shops.length - 1) * gap);
        final needsScroll = contentWidth > availableWidth + 0.5;

        final row = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < shops.length; i++) ...[
              if (i > 0) const SizedBox(width: gap),
              _buildTile(
                context,
                shops[i],
                isSkeleton,
                tileWidth: tileWidth,
                tileHeight: tileHeight,
              ),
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

  Widget _buildTile(
    BuildContext context,
    CustomerShop shop,
    bool isSkeleton, {
    required double tileWidth,
    required double tileHeight,
  }) {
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
      width: tileWidth,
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
                  ? Bone(
                      width: tileWidth,
                      height: tileHeight,
                      borderRadius: BorderRadius.circular(
                        HomeDesign.departmentCornerRadius,
                      ),
                    )
                  : Container(
                      width: tileWidth,
                      height: tileHeight,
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

/// Horizontal carousel of up to 8 discounted products interleaved in the home feed.
class _HomeHorizontalProductsSection extends StatelessWidget {
  const _HomeHorizontalProductsSection({
    required this.title,
    required this.productsState,
    required this.onToggleFavorite,
    required this.onBrandTap,
    this.shelfIndex = 0,
    this.showTopSpacing = false,
    this.showBottomDivider = false,
  });

  final String title;
  final PaginatedListState<CustomerProduct> productsState;
  final Future<void> Function(CustomerProduct) onToggleFavorite;
  final ValueChanged<String> onBrandTap;
  final int shelfIndex;
  final bool showTopSpacing;
  final bool showBottomDivider;

  List<CustomerProduct> _selectUniqueShelfItems(List<CustomerProduct> all) {
    const shelfSize = 8;
    final start = shelfIndex * shelfSize;
    if (start >= all.length) return const [];
    final end = math.min(start + shelfSize, all.length);
    return all.sublist(start, end);
  }

  @override
  Widget build(BuildContext context) {
    final shelfItems = _selectUniqueShelfItems(productsState.items);
    final isWaitingForPage =
        shelfItems.isEmpty &&
        productsState.loadMoreError == null &&
        (productsState.isInitialLoading ||
            productsState.isLoadingMore ||
            productsState.hasMore);
    final items = isWaitingForPage
        ? LoadingFixtures.products.take(4).toList()
        : shelfItems;

    if (!isWaitingForPage && items.isEmpty) {
      return const SizedBox.shrink();
    }

    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final availableWidth =
        (MediaQuery.sizeOf(context).width - (AppSpacing.pageGutter * 2)).clamp(
          160.0,
          double.infinity,
        );
    final columns = availableWidth < 280
        ? 1
        : (availableWidth / ProductGridDesign.minCardWidth).floor().clamp(
            ProductGridDesign.minColumns,
            ProductGridDesign.maxColumns,
          );
    final cardWidth =
        (availableWidth - (columns - 1) * ProductGridDesign.crossSpacing) /
        columns;
    final imageHeight = cardWidth / ProductCardDesign.imageAspectRatio;
    final footerHeight = ProductCardDesign.infoHeight + (textScale - 1) * 14;
    final listHeight = imageHeight + footerHeight;

    final list = SizedBox(
      height: listHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: AppSpacing.pageHorizontal,
        itemCount: items.length,
        separatorBuilder: (_, _) =>
            const SizedBox(width: ProductGridDesign.crossSpacing),
        itemBuilder: (context, index) {
          final product = items[index];
          return SizedBox(
            width: cardWidth,
            child: ProductGridCard(
              productId: product.id,
              imageUrl: product.coverImage,
              meta: AppFormat.price(product.price),
              originalMeta: product.hasOffer
                  ? AppFormat.price(product.originalPrice!)
                  : null,
              discountPercent:
                  product.hasOffer ? product.discountPercent : null,
              offerEndsAt: product.hasOffer ? product.offerEndsAt : null,
              isTrending: product.isTrending,
              trendSignal: ProductTrendSignal.fromProduct(product),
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
        if (showTopSpacing) const SizedBox(height: AppSpacing.md),
        GlobalBrandsMarquee(
          onBrandTap: onBrandTap,
          startIndex: (shelfIndex * 5) + 3,
        ),
        const SizedBox(height: AppSpacing.md),
        _HomeSectionHeader(title: title),
        const SizedBox(height: AppSpacing.sm),
        if (isWaitingForPage) AppSkeleton(child: list) else list,
        const SizedBox(height: AppSpacing.md),
        if (showBottomDivider) ...[
          GlobalBrandsMarquee(
            onBrandTap: onBrandTap,
            startIndex: (shelfIndex * 7) + 9,
            reverse: true,
          ),
          const SizedBox(height: AppSpacing.md),
        ],
      ],
    );
  }
}

/// Minimal, high-clarity section header strictly adhering to our design system.
class _HomeSectionHeader extends StatelessWidget {
  const _HomeSectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: AppSpacing.pageHorizontal,
      child: Row(
        children: [
          Container(
            width: 3,
            height: 17,
            decoration: BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(AppRadii.pill),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: SectionDesign.titleSize,
                fontWeight: SectionDesign.titleWeight,
                color: SectionDesign.titleColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
