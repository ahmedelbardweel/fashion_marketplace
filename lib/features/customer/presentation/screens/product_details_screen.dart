import 'dart:async';

import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/brands/fashion_brands.dart';
import '../../../../core/network/network_guard.dart';
import '../../../../core/offline/network_monitor_service.dart';
import '../../../../core/sharing/product_share_service.dart';
import '../../../../core/theme/app_design.dart';
import '../../../../core/utils/fashion_color_palette.dart';
import '../../../../core/utils/snackbar_utils.dart';
import '../../../../core/widgets/app_bottom_sheet.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_filter_bar.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../../core/widgets/curved_bar_surface.dart';
import '../../../../core/widgets/loading_fixtures.dart';
import '../../../../core/widgets/product_card_wave_badges.dart';
import '../../../../core/widgets/product_spotlight_stage.dart';
import '../widgets/product_reviews_section.dart';
import '../widgets/related_products_section.dart';
import '../../../../router/routes.dart';
import '../../../virtual_tryon/domain/tryon_quota.dart';
import '../../../virtual_tryon/presentation/tryon_quota_provider.dart';
import '../../domain/models/customer_product.dart';
import '../providers/customer_providers.dart';
import '../widgets/customer_shell.dart';

class ProductDetailsScreen extends ConsumerStatefulWidget {
  const ProductDetailsScreen({super.key, required this.productId});

  final String productId;

  @override
  ConsumerState<ProductDetailsScreen> createState() =>
      _ProductDetailsScreenState();
}

class _ProductDetailsScreenState extends ConsumerState<ProductDetailsScreen> {
  final ScrollController _scrollController = ScrollController();
  late final PageController _galleryController = PageController();
  CustomerProduct? _anchorProduct;

  int _currentImageIndex = 0;
  String? _selectedColor;
  String? _selectedSize;
  int _quantity = 1;
  bool _togglingFavorite = false;
  bool _sharingProduct = false;
  bool _checkingTryon = false;
  bool _isOnline = NetworkMonitorService.instance.isOnline;
  StreamSubscription<bool>? _networkSub;
  bool _isHeroCollapsed = false;
  bool _isAutoSnapping = false;
  bool _dragStartedCollapsed = false;
  double _heroCollapseExtent = 320;
  double _heroCollapseThreshold = 200;
  late ProductTrendSnapshot _trendSnapshot = ProductTrendTracker.instance
      .snapshotFor(widget.productId);

  void _onTrendTrackerChanged() {
    if (!mounted) return;
    final next = ProductTrendTracker.instance.snapshotFor(widget.productId);
    if (next != _trendSnapshot) {
      setState(() => _trendSnapshot = next);
    }
  }

  @override
  void initState() {
    super.initState();
    ProductTrendTracker.instance.addListener(_onTrendTrackerChanged);
    _scrollController.addListener(_onScroll);
    _networkSub = NetworkMonitorService.instance.onStatusChange.listen((
      online,
    ) {
      if (!mounted || _isOnline == online) return;
      setState(() => _isOnline = online);
      if (online) {
        unawaited(ref.read(tryonQuotaProvider.notifier).refresh(force: false));
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ProductTrendTracker.instance.recordView(widget.productId);
      if (_isOnline) {
        // Defer quota refresh slightly so product details & hero image get
        // 100% network & decode priority on page entry.
        Timer(const Duration(milliseconds: 400), () {
          if (!mounted || !_isOnline) return;
          unawaited(
            ref.read(tryonQuotaProvider.notifier).refresh(force: false),
          );
        });
      }
    });
  }

  @override
  void dispose() {
    ProductTrendTracker.instance.removeListener(_onTrendTrackerChanged);
    _networkSub?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _galleryController.dispose();
    super.dispose();
  }

  Future<void> _snapHeroTo(double target) async {
    if (!mounted || _isAutoSnapping || !_scrollController.hasClients) return;
    final current = _scrollController.offset;
    if ((current - target).abs() < 1.0) return;
    _isAutoSnapping = true;
    try {
      await _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutQuart,
      );
    } finally {
      _isAutoSnapping = false;
    }
  }

  bool _handleHeroSnapNotification(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical ||
        _heroCollapseExtent <= 1.0) {
      return false;
    }

    if (notification is ScrollStartNotification) {
      if (notification.dragDetails != null) {
        _isAutoSnapping = false;
        _dragStartedCollapsed =
            notification.metrics.pixels >= _heroCollapseExtent - 2.0;
      }
      return false;
    }

    if (notification is ScrollEndNotification && !_isAutoSnapping) {
      final offset = notification.metrics.pixels;
      final maxExtent = notification.metrics.maxScrollExtent;
      if (offset > 0.5 &&
          offset < _heroCollapseExtent - 0.5 &&
          maxExtent > 1.0) {
        final shouldCollapse = _dragStartedCollapsed
            ? offset > _heroCollapseExtent * 0.70
            : offset >= _heroCollapseExtent * 0.30;
        final target = (shouldCollapse ? _heroCollapseExtent : 0.0).clamp(
          0.0,
          maxExtent,
        );
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _snapHeroTo(target);
        });
      }
    }
    return false;
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final current = _scrollController.position.pixels;
    final collapsed = current >= _heroCollapseThreshold;
    if (collapsed != _isHeroCollapsed) {
      setState(() => _isHeroCollapsed = collapsed);
    }
    if (current >= maxScroll - 350) {
      _loadMoreProducts();
    }
  }

  void _ensureRecommendationsStarted(CustomerProduct product) {
    _anchorProduct = product;
  }

  void _loadMoreProducts() {
    final product = _anchorProduct;
    final category = product?.categoryId;
    if (product == null || category == null || category.isEmpty) return;
    final provider = relatedProductsProvider((
      categoryId: category,
      productId: product.id,
    ));
    if (ref.exists(provider) && ref.read(provider).loadMoreError == null) {
      unawaited(ref.read(provider.notifier).loadMore());
    }
  }

  void _setRecommendedFavorite(String productId, bool isFavorite) {
    final product = _anchorProduct;
    final category = product?.categoryId;
    if (product == null || category == null || category.isEmpty) return;
    final provider = relatedProductsProvider((
      categoryId: category,
      productId: product.id,
    ));
    if (ref.exists(provider)) {
      ref
          .read(provider.notifier)
          .updateWhere(
            (item) => item.id == productId,
            (item) => item.copyWith(isFavorite: isFavorite),
          );
    }
  }

  Future<void> _toggleFavorite(CustomerProduct product) async {
    final nextFav = !product.isFavorite;
    AppHaptics.play(
      product.isFavorite ? HapticCue.selection : HapticCue.favorite,
    );
    syncFavoriteAcrossProductLists(ref, product, nextFav);
    _setRecommendedFavorite(product.id, nextFav);
    try {
      await ref.read(customerRepositoryProvider).toggleFavorite(product.id);
      ref.invalidate(customerProductDetailsProvider(product.id));
    } catch (_) {
      syncFavoriteAcrossProductLists(ref, product, product.isFavorite);
      if (mounted) {
        _setRecommendedFavorite(product.id, product.isFavorite);
      }
    }
  }

  void _openFullScreenGallery(
    BuildContext context,
    List<ProductImage> images,
    int initialIndex,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) =>
            _FullscreenGalleryPage(images: images, initialIndex: initialIndex),
      ),
    );
  }

  void _openFullReviewsBottomSheet(
    BuildContext context,
    CustomerProduct product,
    List<ProductReview> reviews, {
    int? initialStarFilter,
  }) {
    showProductReviewsSheet(
      context: context,
      ref: ref,
      product: product,
      initialReviews: reviews,
      initialStarFilter: initialStarFilter,
    );
  }

  void _showTryonNoticeSnackBar(
    BuildContext context, {
    required IconData icon,
    required Color accentColor,
    required String title,
    required String message,
  }) {
    AppHaptics.error();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: SnackBarDesign.background,
          elevation: 6,
          duration: const Duration(seconds: 5),
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(0),
            side: BorderSide(color: accentColor.withValues(alpha: 0.35)),
          ),
          content: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(0),
                ),
                child: Icon(icon, color: accentColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title.tr,
                      style: const TextStyle(
                        color: SnackBarDesign.text,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      message.tr,
                      style: TextStyle(
                        color: SnackBarDesign.text.withValues(alpha: 0.88),
                        fontSize: 12.2,
                        height: 1.38,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
  }

  void _showTryonOfflineSnackBar(BuildContext context) {
    _showTryonNoticeSnackBar(
      context,
      icon: Icons.wifi_off_rounded,
      accentColor: const Color(0xFFF59E0B),
      title: 'لا يوجد اتصال بالإنترنت',
      message:
          'ميزة تجربة الملابس الافتراضية تحتاج إلى اتصال نشط بالإنترنت. يرجى الاتصال بالإنترنت ثم المحاولة مجدداً.',
    );
  }

  void _showTryonBlockedSnackBar(BuildContext context, TryonQuota quota) {
    final reason = quota.blockReason;
    if (reason == null) return;
    final isDailyLimit = reason == TryonBlockReason.dailyLimitReached;
    _showTryonNoticeSnackBar(
      context,
      icon: isDailyLimit
          ? Icons.schedule_rounded
          : Icons.pause_circle_outline_rounded,
      accentColor: isDailyLimit
          ? const Color(0xFFF59E0B)
          : const Color(0xFFFB7185),
      title: quota.friendlyBlockedTitle ?? 'التجربة متوقفة مؤقتاً',
      message:
          quota.friendlyBlockedMessage ??
          'ميزة تجربة الملابس الافتراضية متوقفة مؤقتاً من قبل الإدارة. يرجى المحاولة لاحقاً.',
    );
  }

  Future<void> _handleTryOnTap(CustomerProduct product) async {
    if (_checkingTryon) return;

    // 1) Instant OS interface check first so offline tap responds immediately.
    final hasInterface = await NetworkMonitorService.instance
        .hasNetworkInterface();
    if (!hasInterface) {
      NetworkMonitorService.instance.reportNetworkFailure();
      if (mounted) {
        if (_isOnline) setState(() => _isOnline = false);
        _showTryonOfflineSnackBar(context);
      }
      return;
    }

    final notifier = ref.read(tryonQuotaProvider.notifier);
    final cached = ref.read(tryonQuotaProvider).valueOrNull;

    setState(() => _checkingTryon = true);
    bool online = false;
    TryonQuota quota = cached ?? const TryonQuota();
    try {
      // 2) Active reachability verification so Wi-Fi with no internet also blocks navigation.
      online = await NetworkMonitorService.instance.checkNow(force: true);
      if (online) {
        if (cached != null && cached.isBlocked && notifier.isFresh) {
          quota = cached;
        } else {
          quota = await notifier.refresh();
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _checkingTryon = false;
          _isOnline = online;
        });
      }
    }

    if (!mounted) return;
    if (!online) {
      _showTryonOfflineSnackBar(context);
      return;
    }

    if (quota.isBlocked) {
      _showTryonBlockedSnackBar(context, quota);
      return;
    }

    await context.push(AppRoutes.customerRealtimeTryonPath(product.id));
    if (mounted) {
      unawaited(ref.read(tryonQuotaProvider.notifier).refresh());
    }
  }

  @override
  Widget build(BuildContext context) {
    final productAsync = ref.watch(
      customerProductDetailsProvider(widget.productId),
    );
    final reviewsAsync = ref.watch(productReviewsProvider(widget.productId));
    // Start the first related page with the details, even before its sliver
    // enters the viewport. This also keeps the provider alive while scrolling.
    ref.watch(productRelatedWarmupProvider(widget.productId));
    final isInCompare = ref.watch(
      productComparisonProvider.select(
        (list) => list.any((p) => p.id == widget.productId),
      ),
    );
    final cartCount = ref.watch(cartProvider.notifier).totalItemCount;
    final tryonQuota =
        ref.watch(tryonQuotaProvider.select((a) => a.valueOrNull)) ??
        const TryonQuota();

    return productAsync.skeletonWhen(
      placeholder: LoadingFixtures.product,
      data: (product) {
        if (product == null) {
          return CustomerScaffold(
            showBottomNav: false,
            title: 'تفاصيل المنتج'.tr,
            body: AppEmpty(
              icon: AppIcons.garment,
              message: 'المنتج غير موجود'.tr,
            ),
          );
        }

        // Initialize default selections & load category-matched recommendations
        if (productAsync.hasValue) {
          _ensureRecommendationsStarted(product);
        }
        if (productAsync.hasValue &&
            _selectedColor == null &&
            product.availableColors.isNotEmpty) {
          _selectedColor = product.availableColors.first;
        }

        final allSizes = product.variants.map((v) => v.size).toSet().toList();
        final matchingSizes = product.variants
            .where((v) => v.color == _selectedColor && v.stock > 0)
            .map((v) => v.size)
            .toList();

        if (productAsync.hasValue &&
            (_selectedSize == null || !matchingSizes.contains(_selectedSize))) {
          if (matchingSizes.isNotEmpty) {
            _selectedSize = matchingSizes.first;
          }
        }

        final currentVariant = product.variants
            .cast<ProductVariant?>()
            .firstWhere(
              (v) => v?.color == _selectedColor && v?.size == _selectedSize,
              orElse: () => null,
            );

        final currentStock = currentVariant?.stock ?? 0;
        if (_quantity > currentStock && currentStock > 0) {
          _quantity = currentStock;
        }
        final reviews = reviewsAsync.value ?? <ProductReview>[];
        final isLoadingSkeleton =
            productAsync.isLoading && !productAsync.hasValue;
        final effectiveTrending =
            !isLoadingSkeleton &&
            (product.isTrending || _trendSnapshot.isTrending);
        final trendSignal = ProductTrendSignal.fromProduct(product)
            .mergeServerMetrics(
              serverViews: _trendSnapshot.serverViews,
              serverPurchases: _trendSnapshot.serverPurchases,
            );
        final hasActiveOffer = !isLoadingSkeleton && product.hasOffer;
        final heroWaveHeight = effectiveTrending && hasActiveOffer
            ? 66.0
            : (hasActiveOffer ? 40.0 : (effectiveTrending ? 34.0 : 0.0));
        final screenHeight = MediaQuery.sizeOf(context).height;
        final topPadding = MediaQuery.paddingOf(context).top;
        final minGalleryHeight =
            topPadding +
            ProductDetailsDesign.floatingButtonSize +
            (AppSpacing.sm * 2);
        final stageHeight =
            ((screenHeight * 0.36) + (heroWaveHeight * 0.42)).clamp(
              240.0,
              385.0,
            );
        final galleryHeight =
            minGalleryHeight +
            stageHeight +
            ProductDetailsDesign.contentOverlap;
        _heroCollapseExtent = (galleryHeight - minGalleryHeight).clamp(
          1.0,
          double.infinity,
        );
        _heroCollapseThreshold = _heroCollapseExtent * 0.68;

        final specFields = <MapEntry<String, String>>[];
        if (product.categoryName != null &&
            product.categoryName!.trim().isNotEmpty) {
          specFields.add(
            MapEntry('التصنيف'.tr, product.localizedCategoryName!.trim()),
          );
        }
        for (final field in {
          'brand': 'الماركة'.tr,
          'material': 'الخامة'.tr,
          'care': 'طريقة العناية'.tr,
          'fit': 'القَصّة'.tr,
          'origin': 'بلد الصنع'.tr,
        }.entries) {
          final val = product.details[field.key]?.toString().trim() ?? '';
          if (val.isNotEmpty) {
            specFields.add(MapEntry(field.value, val.tr));
          }
        }

        final useDarkStatusIcons =
            !isLoadingSkeleton && (!_isHeroCollapsed || !AppColors.isDark);
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: useDarkStatusIcons
                ? Brightness.dark
                : Brightness.light,
            statusBarBrightness: useDarkStatusIcons
                ? Brightness.light
                : Brightness.dark,
          ),
          child: Scaffold(
            backgroundColor: ProductDetailsDesign.pageBackground,
            extendBody: true,
            body: Stack(
              children: [
                // 1) Main Scrollable Content (Collapsing Hero Gallery + Editorial Sheet)
                AppRefreshIndicator(
                  edgeOffset:
                      topPadding +
                      ProductDetailsDesign.floatingButtonSize +
                      AppSpacing.sm,
                  onRefresh: () => Future.wait([
                    ref.refresh(
                      customerProductDetailsProvider(widget.productId).future,
                    ),
                    ref.refresh(
                      productReviewsProvider(widget.productId).future,
                    ),
                    ref.read(tryonQuotaProvider.notifier).refresh(),
                  ]),
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _handleHeroSnapNotification,
                    child: CustomScrollView(
                      controller: _scrollController,
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        SliverPersistentHeader(
                          pinned: true,
                          delegate: _HeroGallerySliverDelegate(
                            maxHeight: galleryHeight,
                            minHeight: minGalleryHeight,
                            product: product,
                            isTrending: effectiveTrending,
                            hasActiveOffer: hasActiveOffer,
                            trendSignal: trendSignal,
                            trendRank: _trendSnapshot.rank,
                            sessionViews: _trendSnapshot.sessionViews,
                            galleryController: _galleryController,
                            currentImageIndex: _currentImageIndex,
                            onPageChanged: (index) =>
                                setState(() => _currentImageIndex = index),
                            onOpenFullscreen: (index) => _openFullScreenGallery(
                              context,
                              product.images,
                              index,
                            ),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: Container(
                            color: ProductDetailsDesign.contentBackground,
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Thumbnail Strip (when multiple images exist)
                                if (product.images.length > 1) ...[
                                  SizedBox(
                                    height: ProductDetailsDesign.thumbSize,
                                    child: ListView.separated(
                                      scrollDirection: Axis.horizontal,
                                      itemCount: product.images.length,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(
                                            width: ProductDetailsDesign
                                                .thumbSpacing,
                                          ),
                                      itemBuilder: (context, idx) {
                                        final active =
                                            idx == _currentImageIndex;
                                        return GestureDetector(
                                          onTap: AppHaptics.action(() {
                                            setState(
                                              () => _currentImageIndex = idx,
                                            );
                                            _galleryController.animateToPage(
                                              idx,
                                              duration: AppMotion.normal,
                                              curve: AppMotion.curve,
                                            );
                                          }),
                                          child: AnimatedContainer(
                                            duration: AppMotion.fast,
                                            width:
                                                ProductDetailsDesign.thumbSize,
                                            height:
                                                ProductDetailsDesign.thumbSize,
                                            decoration: BoxDecoration(
                                              gradient: ProductDetailsDesign
                                                  .studioGradient,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    ProductDetailsDesign
                                                        .thumbRadius,
                                                  ),
                                            ),
                                            foregroundDecoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    ProductDetailsDesign
                                                        .thumbRadius,
                                                  ),
                                              border: Border.all(
                                                color: active
                                                    ? ProductDetailsDesign
                                                          .thumbActiveBorder
                                                    : ProductDetailsDesign
                                                          .thumbBorder,
                                                width: active
                                                    ? ProductDetailsDesign
                                                          .thumbActiveBorderWidth
                                                    : 1,
                                              ),
                                            ),
                                            clipBehavior: Clip.antiAlias,
                                            child: AppNetworkImage(
                                              product.images[idx].filePath,
                                              fit: BoxFit.contain,
                                              width: double.infinity,
                                              height: double.infinity,
                                              cacheWidth: 160,
                                              contentPadding:
                                                  const EdgeInsets.all(4),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                ],

                                // Brand / Shop Row + Rating Pill
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  alignment: WrapAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        InkWell(
                                          onTap: AppHaptics.action(
                                            () => context.push(
                                              AppRoutes.customerShopProfilePath(
                                                product.shopId,
                                              ),
                                            ),
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            AppRadii.xs,
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 2,
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  AppIcons.shop,
                                                  size: 16,
                                                  color: AppColors.icon,
                                                ),
                                                const SizedBox(width: 5),
                                                Text(
                                                  product.localizedShopName,
                                                  style: TextStyle(
                                                    fontSize:
                                                        ProductDetailsDesign
                                                            .shopNameSize,
                                                    fontWeight:
                                                        ProductDetailsDesign
                                                            .shopNameWeight,
                                                    color: ProductDetailsDesign
                                                        .shopNameColor,
                                                  ),
                                                ),
                                                const SizedBox(width: 2),
                                                Icon(
                                                  AppIcons.forward,
                                                  size: 16,
                                                  color: ProductDetailsDesign
                                                      .shopNameColor,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        if ((product.details['brand']
                                                    ?.toString()
                                                    .trim() ??
                                                '')
                                            .isNotEmpty) ...[
                                          const SizedBox(width: 8),
                                          _ProductBrandChip(
                                            brandRaw: product.details['brand']
                                                .toString()
                                                .trim(),
                                            onTap: (query) {
                                              ref
                                                  .read(
                                                    productFilterProvider
                                                        .notifier,
                                                  )
                                                  .state = ProductFilter(
                                                search: query,
                                              );
                                              context.push(
                                                AppRoutes.customerCatalog,
                                              );
                                            },
                                          ),
                                        ],
                                      ],
                                    ),
                                    InkWell(
                                      onTap: AppHaptics.action(
                                        () => _openFullReviewsBottomSheet(
                                          context,
                                          product,
                                          reviews,
                                        ),
                                      ),
                                      borderRadius: BorderRadius.circular(
                                        AppRadii.pill,
                                      ),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.surfaceAlt,
                                          borderRadius: BorderRadius.circular(
                                            AppRadii.pill,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              AppIcons.starFilled,
                                              size: ProductDetailsDesign
                                                  .ratingStarSize,
                                              color: ProductDetailsDesign
                                                  .ratingStar,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              (product.ratingCount > 0
                                                      ? product.ratingAvg
                                                      : 0.0)
                                                  .toStringAsFixed(1),
                                              style: TextStyle(
                                                fontSize: ProductDetailsDesign
                                                    .ratingTextSize,
                                                fontWeight: AppFont.bold,
                                                color: AppColors.text,
                                              ),
                                            ),
                                            Text(
                                              ' (${product.ratingCount})',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: AppColors.textMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),

                                const SizedBox(height: AppSpacing.xs),

                                // Product Title
                                Text(
                                  product.localizedName,
                                  style: TextStyle(
                                    fontSize: ProductDetailsDesign.titleSize,
                                    fontWeight:
                                        ProductDetailsDesign.titleWeight,
                                    color: ProductDetailsDesign.titleColor,
                                    height: 1.35,
                                  ),
                                ),

                                const SizedBox(height: AppSpacing.sm),

                                // Price + Original Price + Discount Badge + Stock Status Pill
                                Wrap(
                                  spacing: AppSpacing.sm,
                                  runSpacing: AppSpacing.xs,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      AppFormat.price(product.price),
                                      style: TextStyle(
                                        fontSize:
                                            ProductDetailsDesign.priceSize,
                                        fontWeight:
                                            ProductDetailsDesign.priceWeight,
                                        color: ProductDetailsDesign.priceColor,
                                      ),
                                    ),
                                    if (product.hasOffer &&
                                        product.originalPrice != null) ...[
                                      Text(
                                        AppFormat.price(product.originalPrice!),
                                        style: TextStyle(
                                          fontSize:
                                              ProductDetailsDesign.priceSize -
                                              8,
                                          fontWeight: AppFont.medium,
                                          color: AppColors.textMuted,
                                          decoration:
                                              TextDecoration.lineThrough,
                                          decorationColor: AppColors.textMuted,
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.error,
                                          borderRadius: BorderRadius.circular(
                                            AppRadii.pill,
                                          ),
                                        ),
                                        child: Text(
                                          '-${product.discountPercent}%',
                                          style: const TextStyle(
                                            color: AppPalette.white,
                                            fontSize: 11.5,
                                            fontWeight: AppFont.bold,
                                            height: 1.1,
                                          ),
                                        ),
                                      ),
                                    ],
                                    _StockBadge(stock: currentStock),
                                    if (product.categoryName != null &&
                                        product.categoryName!.trim().isNotEmpty)
                                      InkWell(
                                        onTap: product.categoryId == null
                                            ? null
                                            : AppHaptics.action(() {
                                                ref
                                                    .read(
                                                      productFilterProvider
                                                          .notifier,
                                                    )
                                                    .state = ProductFilter(
                                                  categoryId:
                                                      product.categoryId,
                                                );
                                                context.push(
                                                  AppRoutes.customerCatalog,
                                                );
                                              }),
                                        borderRadius: BorderRadius.circular(
                                          AppRadii.pill,
                                        ),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.surfaceAlt,
                                            borderRadius: BorderRadius.circular(
                                              AppRadii.pill,
                                            ),
                                            border: Border.all(
                                              color: AppColors.border,
                                            ),
                                          ),
                                          child: Text(
                                            product.localizedCategoryName!.trim(),
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: AppFont.semiBold,
                                              color: AppColors.textSecondary,
                                              height: 1.1,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),

                                const SizedBox(
                                  height: ProductDetailsDesign.sectionSpacing,
                                ),
                                const Divider(height: 1),

                                // Color & Size Selection (circles only, 50/50 split with full-height centered divider)
                                if (product.availableColors.isNotEmpty ||
                                    allSizes.isNotEmpty)
                                  IntrinsicHeight(
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        if (product.availableColors.isNotEmpty)
                                          Expanded(
                                            child: Padding(
                                              padding:
                                                  EdgeInsetsDirectional.fromSTEB(
                                                    0,
                                                    14,
                                                    allSizes.isNotEmpty
                                                        ? 14
                                                        : 0,
                                                    14,
                                                  ),
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'حدد اللون'.tr,
                                                    style: TextStyle(
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          AppFont.semiBold,
                                                      color:
                                                          AppColors.textMuted,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 10),
                                                  Wrap(
                                                    spacing: 8,
                                                    runSpacing: 8,
                                                    children: product
                                                        .availableColors
                                                        .map((clr) {
                                                          final isSelected =
                                                              _selectedColor ==
                                                              clr;
                                                          return ColorSwatchCircle(
                                                            colorName: clr,
                                                            selected:
                                                                isSelected,
                                                            size: 30,
                                                            onTap: () {
                                                              setState(() {
                                                                _selectedColor =
                                                                    clr;
                                                                _selectedSize =
                                                                    null;
                                                              });
                                                            },
                                                          );
                                                        })
                                                        .toList(),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        if (product
                                                .availableColors
                                                .isNotEmpty &&
                                            allSizes.isNotEmpty)
                                          VerticalDivider(
                                            width: 1,
                                            thickness: 1,
                                            color: AppColors.divider,
                                          ),
                                        if (allSizes.isNotEmpty)
                                          Expanded(
                                            child: Padding(
                                              padding:
                                                  EdgeInsetsDirectional.fromSTEB(
                                                    product
                                                            .availableColors
                                                            .isNotEmpty
                                                        ? 14
                                                        : 0,
                                                    14,
                                                    0,
                                                    14,
                                                  ),
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'حدد القياس'.tr,
                                                    style: TextStyle(
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          AppFont.semiBold,
                                                      color:
                                                          AppColors.textMuted,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 10),
                                                  Wrap(
                                                    spacing: 6,
                                                    runSpacing: 8,
                                                    children: allSizes.map((
                                                      sz,
                                                    ) {
                                                      final available =
                                                          matchingSizes
                                                              .contains(sz);
                                                      final isSelected =
                                                          _selectedSize == sz;
                                                      return SizeSwatchCircle(
                                                        label: sz,
                                                        selected: isSelected,
                                                        enabled: available,
                                                        size: 36,
                                                        onTap: available
                                                            ? () => setState(
                                                                () =>
                                                                    _selectedSize =
                                                                        sz,
                                                              )
                                                            : null,
                                                      );
                                                    }).toList(),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),

                                // Accordion Sections: Description & Specifications
                                const Divider(height: 1),
                                if (product.description?.trim().isNotEmpty ??
                                    false)
                                  Builder(
                                    builder: (_) {
                                      final rawDesc =
                                          (product.localizedDescription ??
                                                  product.description!)
                                              .trim();
                                      final isArabicDesc = RegExp(
                                        r'[\u0600-\u06FF]',
                                      ).hasMatch(rawDesc);
                                      return _DetailAccordion(
                                        title: 'وصف القطعة'.tr,
                                        icon: AppIcons.notes,
                                        initiallyExpanded: true,
                                        child: SizedBox(
                                          width: double.infinity,
                                          child: Text(
                                            rawDesc,
                                            textDirection: isArabicDesc
                                                ? TextDirection.rtl
                                                : TextDirection.ltr,
                                            textAlign: TextAlign.start,
                                            style: TextStyle(
                                              fontSize: ProductDetailsDesign
                                                  .bodyTextSize,
                                              color: ProductDetailsDesign
                                                  .bodyTextColor,
                                              height: 1.65,
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                if (specFields.isNotEmpty)
                                  _DetailAccordion(
                                    title: 'المواصفات والخامة والعناية'.tr,
                                    icon: AppIcons.ruler,
                                    initiallyExpanded:
                                        product.description?.trim().isEmpty ??
                                        true,
                                    child: Column(
                                      children: [
                                        for (final entry in specFields)
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 6,
                                            ),
                                            child: Row(
                                              children: [
                                                SizedBox(
                                                  width: 110,
                                                  child: Text(
                                                    entry.key,
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      color:
                                                          ProductDetailsDesign
                                                              .specLabelColor,
                                                    ),
                                                  ),
                                                ),
                                                Expanded(
                                                  child: Text(
                                                    entry.value,
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          ProductDetailsDesign
                                                              .specValueWeight,
                                                      color:
                                                          ProductDetailsDesign
                                                              .specValueColor,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),

                                const SizedBox(height: AppSpacing.lg),

                                // Seller Card
                                InkWell(
                                  onTap: AppHaptics.action(
                                    () => context.push(
                                      AppRoutes.customerShopProfilePath(
                                        product.shopId,
                                      ),
                                    ),
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    ProductDetailsDesign.shopCardRadius,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.all(
                                      AppSpacing.md,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.surfaceSubtle,
                                      borderRadius: BorderRadius.circular(
                                        ProductDetailsDesign.reviewCardRadius,
                                      ),
                                      border: Border.all(
                                        color: ProductDetailsDesign
                                            .reviewCardBorder,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width:
                                              ProductDetailsDesign.shopLogoSize,
                                          height:
                                              ProductDetailsDesign.shopLogoSize,
                                          decoration: BoxDecoration(
                                            color: AppColors.surfaceAlt,
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            AppIcons.shopActive,
                                            color: AppColors.icon,
                                            size: 22,
                                          ),
                                        ),
                                        const SizedBox(width: AppSpacing.md),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'يباع بواسطة'.tr,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: AppColors.textMuted,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                product.localizedShopName,
                                                style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: AppFont.bold,
                                                  color: AppColors.text,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 7.5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.surfaceAlt,
                                            borderRadius: BorderRadius.circular(
                                              AppRadii.pill,
                                            ),
                                            border: Border.all(
                                              color: AppColors.border,
                                            ),
                                          ),
                                          child: Text(
                                            'زيارة المتجر'.tr,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: AppFont.bold,
                                              color: AppColors.text,
                                              height: 1.1,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),

                                const SizedBox(
                                  height: ProductDetailsDesign.sectionSpacing,
                                ),

                                // Redesigned Customer Reviews Section:
                                // Final rating + 5 stars + count + 5 progress bars + latest 3 five-star commented reviews
                                ProductReviewsSection(
                                  product: product,
                                  reviews: reviews,
                                  onOpenAllReviews: ({initialStarFilter}) =>
                                      _openFullReviewsBottomSheet(
                                        context,
                                        product,
                                        reviews,
                                        initialStarFilter: initialStarFilter,
                                      ),
                                  onOpenWriteReview: ({initialRating = 5}) =>
                                      showWriteProductReviewSheet(
                                        context: context,
                                        ref: ref,
                                        product: product,
                                        initialRating: initialRating,
                                      ),
                                ),

                                const SizedBox(height: AppSpacing.lg),

                                RelatedProductsSection(
                                  productId: product.id,
                                  categoryId: product.categoryId,
                                  onToggleFavorite: _toggleFavorite,
                                ),
                                SizedBox(
                                  height:
                                      156 + MediaQuery.paddingOf(context).bottom,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // 2) Floating Top Bar over the Gallery (Back, Logo, Compare, Favorite, Cart)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.sm,
                      ),
                      child: Row(
                        children: [
                          _FloatingCircleButton(
                            icon: AppIcons.back,
                            tooltip: 'رجوع'.tr,
                            onTap: () => Navigator.of(context).maybePop(),
                          ),
                          const Spacer(),
                          Builder(
                            builder: (btnContext) => _FloatingCircleButton(
                              icon: AppIcons.share,
                              tooltip: 'مشاركة المنتج'.tr,
                              onTap: _sharingProduct
                                  ? null
                                  : () async {
                                      setState(() => _sharingProduct = true);
                                      try {
                                        final currentImg =
                                            product.images.isNotEmpty &&
                                                _currentImageIndex <
                                                    product.images.length
                                            ? product
                                                .images[_currentImageIndex]
                                                .filePath
                                            : product.coverImage;
                                        await ProductShareService.shareProduct(
                                          btnContext,
                                          product,
                                          preferredImageUrl: currentImg,
                                        );
                                      } catch (_) {
                                        if (btnContext.mounted) {
                                          showAppSnackBar(
                                            btnContext,
                                            'تعذر مشاركة المنتج حالياً'.tr,
                                            isError: true,
                                          );
                                        }
                                      } finally {
                                        if (mounted) {
                                          setState(
                                            () => _sharingProduct = false,
                                          );
                                        }
                                      }
                                    },
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          _FloatingCircleButton(
                            icon: AppIcons.compare,
                            tooltip: isInCompare
                                ? 'إزالة من المقارنة'.tr
                                : 'إضافة للمقارنة'.tr,
                            selected: isInCompare,
                            onTap: () {
                              final notifier = ref.read(
                                productComparisonProvider.notifier,
                              );
                              if (isInCompare) {
                                notifier.removeProduct(product.id);
                                showAppSnackBar(
                                  context,
                                  'تمت الإزالة من المقارنة'.tr,
                                );
                              } else {
                                final added = notifier.addProduct(product);
                                if (added) {
                                  showAppSnackBar(
                                    context,
                                    'تمت الإضافة للمقارنة'.tr,
                                    actionLabel: 'عرض المقارنة'.tr,
                                    onAction: () =>
                                        context.push(AppRoutes.customerCompare),
                                  );
                                } else {
                                  showAppSnackBar(
                                    context,
                                    'الحد الأقصى للمقارنة هو 3 منتجات'.tr,
                                    isError: true,
                                  );
                                }
                              }
                            },
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          _FloatingCircleButton(
                            icon: product.isFavorite
                                ? AppIcons.heartFilled
                                : AppIcons.heart,
                            tooltip: 'المفضلة'.tr,
                            onTap: _togglingFavorite
                                ? null
                                : () async {
                                    setState(() => _togglingFavorite = true);
                                    try {
                                      await _toggleFavorite(product);
                                    } finally {
                                      if (mounted) {
                                        setState(
                                          () => _togglingFavorite = false,
                                        );
                                      }
                                    }
                                  },
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          _FloatingCircleButton(
                            icon: AppIcons.bag,
                            tooltip: 'سلة المشتريات'.tr,
                            badgeCount: cartCount,
                            onTap: () => context.push(AppRoutes.customerCart),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),

            // 3) Sticky Bottom Action Bar: Try-On CTA + Quantity Stepper & Add to Cart CTA
            bottomNavigationBar: RepaintBoundary(
              child: CurvedBarSurface(
                edge: CurvedBarEdge.top,
                radius: BottomNavDesign.topRadius,
                backgroundColor: ProductDetailsDesign.bottomBarBackground,
                borderColor: ProductDetailsDesign.bottomBarBorder,
                child: SafeArea(
                top: false,
                child: Padding(
                  padding: ProductDetailsDesign.bottomBarPadding,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Subtle Light-Gray Try-On Button above Add to Cart
                      SizedBox(
                        height: 44,
                        child: Builder(
                          builder: (context) {
                            final isOffline = !_isOnline;
                            final isBlocked = isOffline || tryonQuota.isBlocked;
                            final badgeLabel = isOffline
                                ? 'بدون إنترنت'
                                : tryonQuota.blockedBadgeLabel;
                            return ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: isBlocked
                                    ? AppColors.surfaceSubtle
                                    : AppColors.surfaceAlt,
                                foregroundColor: isBlocked
                                    ? AppColors.textMuted
                                    : AppColors.text,
                                elevation: 0,
                                shadowColor: Colors.transparent,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppRadii.button,
                                  ),
                                  side: BorderSide(
                                    color: isBlocked
                                        ? AppColors.border.withValues(
                                            alpha: 0.6,
                                          )
                                        : AppColors.border,
                                  ),
                                ),
                                textStyle: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: AppFont.bold,
                                ),
                              ),
                              onPressed: AppHaptics.action(
                                () => unawaited(_handleTryOnTap(product)),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_checkingTryon)
                                    SizedBox(
                                      width: 17,
                                      height: 17,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: isBlocked
                                            ? AppColors.textMuted
                                            : AppColors.text,
                                      ),
                                    )
                                  else
                                    Icon(
                                      isOffline
                                          ? Icons.wifi_off_rounded
                                          : isBlocked
                                          ? Icons.pause_circle_outline_rounded
                                          : AppIcons.tryOn,
                                      size: 19,
                                      color: isBlocked
                                          ? AppColors.textMuted.withValues(
                                              alpha: 0.8,
                                            )
                                          : AppColors.text,
                                    ),
                                  const SizedBox(width: 8),
                                  Text('جرب الملابس'.tr),
                                  if (isBlocked && badgeLabel != null) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.border.withValues(
                                          alpha: 0.5,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          AppRadii.pill,
                                        ),
                                      ),
                                      child: Text(
                                        badgeLabel.tr,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: AppFont.semiBold,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Row(
                        children: [
                          // Quantity Stepper
                          Container(
                            height: ProductDetailsDesign.bottomBarButtonHeight,
                            width: ProductDetailsDesign.stepperWidth,
                            decoration: BoxDecoration(
                              color: ProductDetailsDesign.stepperBackground,
                              borderRadius: BorderRadius.circular(
                                ProductDetailsDesign.stepperRadius,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  onPressed: AppHaptics.action(
                                    _quantity > 1
                                        ? () {
                                            AppHaptics.selection();
                                            setState(() => _quantity--);
                                          }
                                        : null,
                                  ),
                                  icon: Icon(
                                    AppIcons.remove,
                                    size: 18,
                                    color: _quantity > 1
                                        ? ProductDetailsDesign.stepperIcon
                                        : ProductDetailsDesign
                                              .stepperIconDisabled,
                                  ),
                                ),
                                Text(
                                  '$_quantity',
                                  style: TextStyle(
                                    fontSize:
                                        ProductDetailsDesign.stepperValueSize,
                                    fontWeight: AppFont.extraBold,
                                    color: AppColors.text,
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  onPressed: AppHaptics.action(
                                    _quantity < currentStock
                                        ? () {
                                            AppHaptics.selection();
                                            setState(() => _quantity++);
                                          }
                                        : null,
                                  ),
                                  icon: Icon(
                                    AppIcons.add,
                                    size: 18,
                                    color: _quantity < currentStock
                                        ? ProductDetailsDesign.stepperIcon
                                        : ProductDetailsDesign
                                              .stepperIconDisabled,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),

                          // Primary Add to Cart Button
                          Expanded(
                            child: SizedBox(
                              height:
                                  ProductDetailsDesign.bottomBarButtonHeight,
                              child: ElevatedButton.icon(
                                icon: const Icon(AppIcons.bag, size: 20),
                                label: Text(
                                  currentStock > 0
                                      ? 'إضافة إلى السلة · ${AppFormat.price(product.price * _quantity)}'
                                            .tr
                                      : 'نفدت الكمية'.tr,
                                ),
                                onPressed: AppHaptics.action(
                                  currentStock > 0 &&
                                          _selectedColor != null &&
                                          _selectedSize != null
                                      ? () {
                                          ref
                                              .read(cartProvider.notifier)
                                              .addItem(
                                                product: product,
                                                variantId: currentVariant?.id,
                                                color: _selectedColor!,
                                                size: _selectedSize!,
                                                quantity: _quantity,
                                                maxStock: currentStock,
                                              );
                                          AppHaptics.play(HapticCue.cart);
                                          showAppSnackBar(
                                            context,
                                            'تمت إضافة القطعة إلى سلة المشتريات'
                                                .tr,
                                            actionLabel: 'عرض السلة'.tr,
                                            onAction: () => context.push(
                                              AppRoutes.customerCart,
                                            ),
                                          );
                                        }
                                      : null,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              ),
            ),
          ),
        );
      },
      error: (err, _) => CustomerScaffold(
        showBottomNav: false,
        title: 'تفاصيل المنتج'.tr,
        body: AppEmpty(
          icon: AppIcons.error,
          title: 'تعذر تحميل تفاصيل المنتج'.tr,
          actionLabel: 'إعادة المحاولة'.tr,
          onAction: () =>
              ref.invalidate(customerProductDetailsProvider(widget.productId)),
          message: AppErrorMapper.message(
            err,
            fallback: 'تعذر تحميل تفاصيل المنتج حالياً. حاول مرة أخرى.',
          ),
        ),
      ),
    );
  }
}

class _FloatingCircleButton extends StatelessWidget {
  const _FloatingCircleButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.badgeCount = 0,
    this.selected = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final int badgeCount;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final size = AppBarDesign.searchHeight;
    final iconWidget = Icon(
      icon,
      size: 19,
      color: selected ? AppColors.onPrimary : AppBarDesign.iconColor,
    );

    Widget button = Tooltip(
      message: tooltip,
      child: Material(
        color: selected ? AppColors.primary : AppColors.surfaceAlt,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        child: InkWell(
          onTap: AppHaptics.action(onTap),
          customBorder: const RoundedRectangleBorder(
            borderRadius: BorderRadius.zero,
          ),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.zero,
              border: Border.all(
                color: selected ? AppColors.primary : AppColors.border,
              ),
            ),
            alignment: Alignment.center,
            child: iconWidget,
          ),
        ),
      ),
    );

    if (badgeCount > 0) {
      button = Badge(
        label: Text(badgeCount > 99 ? '99+' : '$badgeCount'),
        backgroundColor: AppBarDesign.badgeBackground,
        textColor: AppBarDesign.badgeText,
        offset: const Offset(-2, 2),
        child: button,
      );
    }

    return button;
  }
}

class _StockBadge extends StatelessWidget {
  const _StockBadge({required this.stock});

  final int stock;

  @override
  Widget build(BuildContext context) {
    if (stock <= 0) {
      return AppStatusBadge(label: 'نفدت الكمية'.tr, tone: BadgeTone.error);
    }
    if (stock <= ProductDetailsDesign.lowStockThreshold) {
      return AppStatusBadge(
        label: 'متبقي $stock فقط'.tr,
        tone: BadgeTone.warning,
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        'متوفر في المخزون'.tr,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: AppFont.semiBold,
          color: AppColors.textSecondary,
          height: 1.1,
        ),
      ),
    );
  }
}

class _DetailAccordion extends StatelessWidget {
  const _DetailAccordion({
    required this.title,
    required this.icon,
    required this.child,
    this.initiallyExpanded = false,
  });

  final String title;
  final IconData icon;
  final Widget child;
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: ProductDetailsDesign.expandableDivider),
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            initiallyExpanded: initiallyExpanded,
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: AppSpacing.md),
            iconColor: ProductDetailsDesign.expandableIcon,
            collapsedIconColor: ProductDetailsDesign.expandableIcon,
            leading: Icon(icon, size: 20, color: AppColors.icon),
            title: Text(
              title,
              style: TextStyle(
                fontSize: ProductDetailsDesign.expandableTitleSize,
                fontWeight: ProductDetailsDesign.expandableTitleWeight,
                color: AppColors.text,
              ),
            ),
            children: [
              Align(alignment: AlignmentDirectional.centerStart, child: child),
            ],
          ),
        ),
      ),
    );
  }
}

class _FullscreenGalleryPage extends StatefulWidget {
  const _FullscreenGalleryPage({
    required this.images,
    required this.initialIndex,
  });

  final List<ProductImage> images;
  final int initialIndex;

  @override
  State<_FullscreenGalleryPage> createState() => _FullscreenGalleryPageState();
}

class _FullscreenGalleryPageState extends State<_FullscreenGalleryPage> {
  late final PageController _controller = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Stack(
            children: [
              PageView.builder(
                controller: _controller,
                itemCount: widget.images.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, index) {
                  final path = widget.images[index].filePath;
                  return Container(
                    decoration: BoxDecoration(
                      gradient: ProductDetailsDesign.studioGradient,
                    ),
                    child: ProductSpotlightStage(
                      imageUrl: path,
                      mountStyle: SpotlightMountStyle.leftWall,
                      fixtureTopOffset: 56,
                      fixtureLeftOffset: 0,
                      fixtureScale: 1.28,
                      shadowBuilder: (_) => Center(
                        child: AppNetworkImage(
                          path,
                          fit: BoxFit.contain,
                          width: double.infinity,
                          height: double.infinity,
                          cacheWidth: 140,
                          contentPadding: const EdgeInsets.all(AppSpacing.lg),
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                      child: InteractiveViewer(
                        maxScale: GalleryViewerDesign.maxZoom,
                        child: Center(
                          child: AppNetworkImage(
                            path,
                            fit: BoxFit.contain,
                            fullResolution: true,
                            width: double.infinity,
                            height: double.infinity,
                            contentPadding: const EdgeInsets.all(AppSpacing.lg),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              PositionedDirectional(
                top: AppSpacing.sm,
                start: AppSpacing.md,
                end: AppSpacing.md,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton.filledTonal(
                      style: IconButton.styleFrom(
                        backgroundColor: GalleryViewerDesign.closeBackground,
                        foregroundColor: GalleryViewerDesign.closeIcon,
                      ),
                      onPressed: AppHaptics.action(
                        () => Navigator.of(context).pop(),
                      ),
                      icon: const Icon(AppIcons.close),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceAlt,
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                      ),
                      child: Text(
                        '${_index + 1} / ${widget.images.length}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: AppFont.bold,
                          color: AppColors.text,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroGallerySliverDelegate extends SliverPersistentHeaderDelegate {
  const _HeroGallerySliverDelegate({
    required this.maxHeight,
    required this.minHeight,
    required this.product,
    required this.isTrending,
    required this.hasActiveOffer,
    required this.trendSignal,
    required this.trendRank,
    required this.sessionViews,
    required this.galleryController,
    required this.currentImageIndex,
    required this.onPageChanged,
    required this.onOpenFullscreen,
  });

  final double maxHeight;
  final double minHeight;
  final CustomerProduct product;
  final bool isTrending;
  final bool hasActiveOffer;
  final ProductTrendSignal trendSignal;
  final int? trendRank;
  final int sessionViews;
  final PageController galleryController;
  final int currentImageIndex;
  final ValueChanged<int> onPageChanged;
  final void Function(int index) onOpenFullscreen;

  @override
  double get maxExtent => maxHeight;

  @override
  double get minExtent => minHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final range = (maxExtent - minExtent).clamp(1.0, double.infinity);
    final raw = (shrinkOffset / range).clamp(0.0, 1.0);
    final curved = Curves.easeOutCubic.transform(raw);
    final imageScale = 1.0 - 0.16 * curved;
    final imageOpacity = (1.0 - 1.15 * Curves.easeInCubic.transform(raw)).clamp(
      0.0,
      1.0,
    );
    final headerFade = Curves.easeInOutCubic.transform(
      ((raw - 0.35) / 0.65).clamp(0.0, 1.0),
    );
    final controlsOpacity = (1.0 - raw * 2.4).clamp(0.0, 1.0);
    final sheetProgress = Curves.easeInOutCubic.transform(raw);
    final capHeight =
        ProductDetailsDesign.contentOverlap * (1.0 - sheetProgress);
    final capRadius =
        ProductDetailsDesign.contentRadius * (1.0 - sheetProgress);
    final heroWaves = ProductCardWaveBadges(
      isTrending: isTrending,
      discountPercent: hasActiveOffer ? product.discountPercent : null,
      offerEndsAt: hasActiveOffer ? product.offerEndsAt : null,
      trendSignal: trendSignal,
      trendRank: trendRank,
      sessionViews: sessionViews,
      liveCountdown: true,
      phaseOffset: 0.7,
    );
    final waveHeight = heroWaves.totalHeight;

    return DecoratedBox(
      decoration: BoxDecoration(gradient: ProductDetailsDesign.studioGradient),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Full-bleed studio stage stays 100% full screen width even while
          // scrolling; Offstage skips 100% of layout & GPU paint once collapsed
          // while keeping PageController safely attached.
          Offstage(
            offstage: imageOpacity <= 0.01,
            child: RepaintBoundary(
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  minHeight: 0,
                  maxHeight: maxExtent,
                  child: SizedBox(
                    height: maxExtent,
                    child: product.images.isNotEmpty
                        ? PageView.builder(
                            controller: galleryController,
                            itemCount: product.images.length,
                            onPageChanged: onPageChanged,
                            itemBuilder: (context, index) {
                              final img = product.images[index];
                              final galleryPadding = EdgeInsets.fromLTRB(
                                AppSpacing.xs,
                                (minExtent - 26).clamp(0.0, double.infinity),
                                AppSpacing.xs,
                                ProductDetailsDesign.contentOverlap +
                                    (waveHeight > 0 ? waveHeight + 4 : 4),
                              );
                              return ProductSpotlightStage(
                                imageUrl: img.filePath,
                                mountStyle: SpotlightMountStyle.leftWall,
                                fixtureTopOffset: minExtent + 4,
                                fixtureLeftOffset: 0,
                                fixtureScale: 1.24,
                                fixtureOpacity: controlsOpacity,
                                contentTranslateY: -shrinkOffset * 0.48,
                                contentScale: imageScale,
                                contentOpacity: imageOpacity,
                                shadowBuilder: (_) => AppNetworkImage(
                                  img.filePath,
                                  fit: ProductDetailsDesign.galleryImageFit,
                                  width: double.infinity,
                                  height: double.infinity,
                                  cacheWidth: 140,
                                  contentPadding: galleryPadding,
                                  errorBuilder: (_, _, _) =>
                                      const SizedBox.shrink(),
                                ),
                                child: GestureDetector(
                                  onTap: AppHaptics.action(
                                    () => onOpenFullscreen(index),
                                  ),
                                  behavior: HitTestBehavior.opaque,
                                  child: AppNetworkImage(
                                    img.filePath,
                                    fit: ProductDetailsDesign.galleryImageFit,
                                    width: double.infinity,
                                    height: double.infinity,
                                    cacheWidth: 900,
                                    contentPadding: galleryPadding,
                                    errorBuilder: (_, _, _) => Center(
                                      child: Icon(
                                        AppIcons.garment,
                                        size: 48,
                                        color: AppColors.iconMuted,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          )
                        : Transform.translate(
                            offset: Offset(0, -shrinkOffset * 0.48),
                            child: Transform.scale(
                              scale: imageScale,
                              alignment: Alignment.center,
                              child: Opacity(
                                opacity: imageOpacity,
                                child: Center(
                                  child: Icon(
                                    AppIcons.garment,
                                    size: 54,
                                    color: AppColors.iconMuted,
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),

          // Cross-fade into solid header surface as the hero collapses upward
          if (headerFade > 0.01)
            IgnorePointer(
              child: ColoredBox(
                color: ProductDetailsDesign.contentBackground.withValues(
                  alpha: headerFade,
                ),
              ),
            ),

          // Full-width Liquid Wave Ribbons anchored cleanly at the bottom of
          // the hero studio image (identical to ProductGridCard), with a matching
          // color skirt tucked behind the 8px curved top corners of the sheet.
          // Avoids expensive Opacity saveLayer when fully visible at rest.
          if (heroWaves.hasAny && controlsOpacity > 0.02) ...[
            if (capHeight > 0.5)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: capHeight + 2,
                child: IgnorePointer(
                  child: ColoredBox(
                    color: (hasActiveOffer
                            ? const Color(0xFA7A0712)
                            : const Color(0xFA4C1D95))
                        .withValues(alpha: 0.98 * controlsOpacity),
                  ),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: capHeight,
              child: IgnorePointer(
                child: controlsOpacity >= 0.99
                    ? heroWaves
                    : Opacity(opacity: controlsOpacity, child: heroWaves),
              ),
            ),
          ],

          if (controlsOpacity > 0.02 && product.images.isNotEmpty)
            PositionedDirectional(
              start: AppSpacing.md,
              end: AppSpacing.md,
              bottom:
                  ProductDetailsDesign.contentOverlap +
                  (waveHeight > 0 ? waveHeight + 6 : 14),
              child: IgnorePointer(
                ignoring: controlsOpacity < 0.35,
                child: Opacity(
                  opacity: controlsOpacity,
                  child: Row(
                    children: [
                      const Spacer(),
                      if (product.images.length > 1)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: ProductDetailsDesign.counterBackground,
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                          ),
                          child: Text(
                            '${currentImageIndex + 1} / ${product.images.length}',
                            style: const TextStyle(
                              color: ProductDetailsDesign.counterText,
                              fontSize: ProductDetailsDesign.counterTextSize,
                              fontWeight: AppFont.bold,
                            ),
                          ),
                        ),
                      const SizedBox(width: AppSpacing.xs),
                      _FloatingCircleButton(
                        icon: AppIcons.fullscreen,
                        tooltip: 'تكبير الصورة'.tr,
                        onTap: () => onOpenFullscreen(currentImageIndex),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          if (capHeight > 0.5)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: capHeight,
              child: CurvedBarSurface(
                edge: CurvedBarEdge.top,
                radius: capRadius,
                backgroundColor: ProductDetailsDesign.contentBackground,
                borderColor: BottomNavDesign.borderColor,
                child: const SizedBox.expand(),
              ),
            ),

          if (curved > 0.85)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Opacity(
                opacity: ((curved - 0.85) / 0.15).clamp(0.0, 1.0),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: AppBarDesign.borderColor,
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _HeroGallerySliverDelegate oldDelegate) {
    return oldDelegate.maxHeight != maxHeight ||
        oldDelegate.minHeight != minHeight ||
        oldDelegate.product != product ||
        oldDelegate.isTrending != isTrending ||
        oldDelegate.hasActiveOffer != hasActiveOffer ||
        oldDelegate.trendRank != trendRank ||
        oldDelegate.sessionViews != sessionViews ||
        oldDelegate.currentImageIndex != currentImageIndex;
  }
}

class _ProductBrandChip extends StatelessWidget {
  const _ProductBrandChip({
    required this.brandRaw,
    required this.onTap,
  });

  final String brandRaw;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final matched = FashionBrands.findByName(brandRaw);
    final display = matched?.name ?? brandRaw;
    final query = matched?.searchQuery ?? brandRaw;

    return Material(
      color: AppColors.surfaceAlt,
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.pill),
        onTap: AppHaptics.action(() => onTap(query)),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (matched != null && matched.hasVectorLogo) ...[
                BrandLogoMark(
                  brand: matched,
                  width: 17,
                  height: 12,
                  color: AppColors.text,
                ),
                const SizedBox(width: 5),
              ],
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 120),
                child: Text(
                  display,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: AppFont.bold,
                    color: AppColors.text,
                    height: 1.1,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
