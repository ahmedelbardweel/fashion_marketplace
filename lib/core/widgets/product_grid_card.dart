import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../performance/app_performance_profile.dart';
import '../theme/app_design.dart';
import 'app_skeleton.dart';
import 'product_card_wave_badges.dart';
import 'product_spotlight_stage.dart';

export 'product_card_wave_badges.dart' show ProductTrendSignal;

/// Responsive grid delegate driven by [ProductGridDesign] and [ProductCardDesign].
class ProductGridDelegate extends SliverGridDelegate {
  const ProductGridDelegate({this.textScale = 1});
  final double textScale;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final width = constraints.crossAxisExtent;
    final count = width < 280
        ? 1
        : (width / ProductGridDesign.minCardWidth)
              .floor()
              .clamp(ProductGridDesign.minColumns, ProductGridDesign.maxColumns);
    final cardWidth =
        (width - (count - 1) * ProductGridDesign.crossSpacing) / count;
    final imageHeight = cardWidth / ProductCardDesign.imageAspectRatio;
    final footerHeight = ProductCardDesign.infoHeight + (textScale - 1) * 14;

    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: count,
      crossAxisSpacing: ProductGridDesign.crossSpacing,
      mainAxisSpacing: ProductGridDesign.mainSpacing,
      mainAxisExtent: imageHeight + footerHeight,
    ).getLayout(constraints);
  }

  @override
  bool shouldRelayout(ProductGridDelegate oldDelegate) =>
      textScale != oldDelegate.textScale;
}

/// Minimalist fashion product card:
/// Displays ONLY the product image, favorite button in the top corner,
/// price, and add-to-cart button. All visual styling comes from [ProductCardDesign].
class ProductGridCard extends StatefulWidget {
  const ProductGridCard({
    super.key,
    required this.meta,
    this.productId,
    this.originalMeta,
    this.discountPercent,
    this.offerEndsAt,
    this.isTrending = false,
    this.trendSignal,
    this.title = '',
    this.subtitle = '',
    this.imageUrl,
    this.onTap,
    this.onAddToCart,
    this.onToggleFavorite,
    this.isFavorite = false,
    this.showFavorite = true,
    this.inStock = true,
  });

  /// Kept as optional parameters for backward compatibility across call sites;
  /// not rendered on the card per design specification.
  final String title;
  final String subtitle;

  /// Current / discounted price string (e.g. "120.00 ₪").
  final String meta;

  /// Optional product ID used for live trending wave synchronization.
  final String? productId;

  /// Optional original price before discount (rendered smaller with strikethrough).
  final String? originalMeta;

  /// Optional discount percentage (e.g. 20 -> displays animated red discount wave).
  final int? discountPercent;

  /// Optional offer end timestamp rendered inside the red discount wave.
  final DateTime? offerEndsAt;

  /// Displays the animated electric violet smart-trend wave ribbon (stacked
  /// above the red discount wave when both are active).
  final bool isTrending;

  /// Optional live product signals (views, purchases, stock, rating) used by
  /// the smart trend wave to pick the strongest persuasive reason automatically.
  final ProductTrendSignal? trendSignal;
  final String? imageUrl;
  final VoidCallback? onTap;
  final VoidCallback? onAddToCart;
  final Future<void> Function()? onToggleFavorite;
  final bool isFavorite;
  final bool showFavorite;
  final bool inStock;

  @override
  State<ProductGridCard> createState() => _ProductGridCardState();
}

class _ProductGridCardState extends State<ProductGridCard> {
  late bool _isFavorite = widget.isFavorite;
  bool _togglingFavorite = false;
  late ProductTrendSnapshot _trendSnapshot = ProductTrendTracker.instance
      .snapshotFor(widget.productId);
  bool _subscribedToTracker = false;

  @override
  void initState() {
    super.initState();
    _syncTrackerSubscription();
  }

  void _syncTrackerSubscription() {
    final shouldSubscribe =
        widget.productId != null && widget.productId!.trim().isNotEmpty;
    if (shouldSubscribe && !_subscribedToTracker) {
      ProductTrendTracker.instance.addListener(_onTrendTrackerChanged);
      _subscribedToTracker = true;
    } else if (!shouldSubscribe && _subscribedToTracker) {
      ProductTrendTracker.instance.removeListener(_onTrendTrackerChanged);
      _subscribedToTracker = false;
    }
  }

  void _onTrendTrackerChanged() {
    if (!mounted) return;
    final next = ProductTrendTracker.instance.snapshotFor(widget.productId);
    // Only rebuild THIS card if THIS product's own trending state/rank/views
    // actually changed — zero rebuilds on sibling cards!
    if (next != _trendSnapshot) {
      setState(() => _trendSnapshot = next);
    }
  }

  @override
  void didUpdateWidget(covariant ProductGridCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isFavorite != widget.isFavorite && !_togglingFavorite) {
      _isFavorite = widget.isFavorite;
    }
    if (oldWidget.productId != widget.productId) {
      _trendSnapshot = ProductTrendTracker.instance.snapshotFor(
        widget.productId,
      );
      _syncTrackerSubscription();
    }
  }

  @override
  void dispose() {
    if (_subscribedToTracker) {
      ProductTrendTracker.instance.removeListener(_onTrendTrackerChanged);
    }
    super.dispose();
  }

  Future<void> _handleFavoriteTap() async {
    if (_togglingFavorite || widget.onToggleFavorite == null) return;
    final previous = _isFavorite;
    setState(() {
      _isFavorite = !previous;
      _togglingFavorite = true;
    });
    try {
      await widget.onToggleFavorite!();
    } catch (_) {
      if (mounted) {
        setState(() => _isFavorite = previous);
      }
    } finally {
      if (mounted) {
        setState(() => _togglingFavorite = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final imageRadius = BorderRadius.circular(ProductCardDesign.imageRadius);
    final canAddToCart = widget.inStock && widget.onAddToCart != null;
    final isSkeleton = AppSkeleton.isActive(context);
    final wavePhase = (((widget.imageUrl ?? widget.meta).hashCode & 0xFF) /
            255.0) *
        6.28318;

    final effectiveTrending = widget.isTrending || _trendSnapshot.isTrending;
    final mergedTrendSignal = (widget.trendSignal ?? const ProductTrendSignal())
        .mergeServerMetrics(
          serverViews: _trendSnapshot.serverViews,
          serverPurchases: _trendSnapshot.serverPurchases,
        );
    final waveBadges = ProductCardWaveBadges(
      isTrending: effectiveTrending,
      discountPercent: widget.discountPercent,
      offerEndsAt: widget.offerEndsAt,
      trendSignal: mergedTrendSignal,
      trendRank: _trendSnapshot.rank,
      sessionViews: _trendSnapshot.sessionViews,
      phaseOffset: wavePhase,
    );
    // Lift the garment upward cleanly above active bottom wave ribbons so the
    // product is never covered.
    final effectiveImagePadding = waveBadges.hasAny
        ? EdgeInsets.fromLTRB(16, 10, 16, waveBadges.totalHeight + 4)
        : ProductCardDesign.imageInnerPadding;

    return RepaintBoundary(
      child: Container(
        padding: ProductCardDesign.cardPadding,
        decoration: BoxDecoration(
          color: ProductCardDesign.cardBackground,
          borderRadius: BorderRadius.circular(ProductCardDesign.cardRadius),
          boxShadow: AppPerformanceProfile.instance.isLowEnd
              ? null
              : ProductCardDesign.cardShadow,
          border: ProductCardDesign.cardBorderWidth > 0
              ? Border.all(
                  color: ProductCardDesign.cardBorderColor,
                  width: ProductCardDesign.cardBorderWidth,
                )
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1) Image + Favorite Corner Button + Out-of-stock Badge
            Expanded(
              child: GestureDetector(
                onTap: AppHaptics.action(widget.onTap, cue: HapticCue.soft),
                behavior: HitTestBehavior.opaque,
                child: Container(
                  decoration: BoxDecoration(
                    color: isSkeleton
                        ? SkeletonDesign.base
                        : ProductCardDesign.imageBackground,
                    gradient: isSkeleton
                        ? null
                        : ProductDetailsDesign.studioGradient,
                    borderRadius: imageRadius,
                    border: Border.all(
                      color: isSkeleton
                          ? AppColors.border
                          : ProductCardDesign.imageBorderColor,
                      width: ProductCardDesign.imageBorderWidth,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: isSkeleton
                      ? Bone(
                          width: double.infinity,
                          height: double.infinity,
                          borderRadius: imageRadius,
                        )
                      : Stack(
                          fit: StackFit.expand,
                          children: [
                                Opacity(
                                  opacity: widget.inStock
                                      ? 1
                                      : ProductCardDesign
                                            .outOfStockImageOpacity,
                                  child: widget.imageUrl == null ||
                                          widget.imageUrl!.isEmpty
                                      ? Center(
                                          child: Icon(
                                            AppIcons.garment,
                                            size: 32,
                                            color: ProductCardDesign
                                                .placeholderIcon,
                                          ),
                                        )
                                      : ProductSpotlightStage(
                                          imageUrl: widget.imageUrl,
                                          fixtureScale: 0.88,
                                          shadowBuilder: (_) => AppNetworkImage(
                                            widget.imageUrl!,
                                            fit: ProductCardDesign.imageFit,
                                            alignment: Alignment.center,
                                            contentPadding:
                                                effectiveImagePadding,
                                            width: double.infinity,
                                            height: double.infinity,
                                            cacheWidth: 96,
                                            errorBuilder: (_, _, _) =>
                                                const SizedBox.shrink(),
                                          ),
                                          child: AppNetworkImage(
                                            widget.imageUrl!,
                                            fit: ProductCardDesign.imageFit,
                                            alignment: Alignment.center,
                                            contentPadding:
                                                effectiveImagePadding,
                                            width: double.infinity,
                                            height: double.infinity,
                                            cacheWidth: 420,
                                            errorBuilder: (_, _, _) => Center(
                                              child: Icon(
                                                AppIcons.imageBroken,
                                                size: 28,
                                                color: ProductCardDesign
                                                    .placeholderIcon,
                                              ),
                                            ),
                                          ),
                                        ),
                                ),

                                if (waveBadges.hasAny)
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    child: IgnorePointer(child: waveBadges),
                                  ),

                                if (!widget.inStock)
                                  PositionedDirectional(
                                    bottom: waveBadges.hasAny
                                        ? waveBadges.totalHeight + 6
                                        : ProductCardDesign.favoriteInset,
                                    start: ProductCardDesign.favoriteInset,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: ProductCardDesign
                                            .outOfStockBadgeBackground,
                                        borderRadius: BorderRadius.circular(
                                          AppRadii.pill,
                                        ),
                                      ),
                                      child: Text(
                                        ProductCardDesign.outOfStockLabel,
                                        style: const TextStyle(
                                          color: ProductCardDesign
                                              .outOfStockBadgeText,
                                          fontSize: 10,
                                          fontWeight: AppFont.bold,
                                        ),
                                      ),
                                    ),
                                  ),

                                // Favorite button in top-right corner
                                if (widget.showFavorite &&
                                    widget.onToggleFavorite != null)
                                  Align(
                                    alignment:
                                        ProductCardDesign.favoriteAlignment,
                                    child: Padding(
                                      padding: const EdgeInsets.all(
                                        ProductCardDesign.favoriteInset,
                                      ),
                                      child: Material(
                                        color: Colors.transparent,
                                        child: InkWell(
                                          onTap: AppHaptics.action(
                                            _handleFavoriteTap,
                                          ),
                                          customBorder: const CircleBorder(),
                                          child: Container(
                                            width:
                                                ProductCardDesign.favoriteSize,
                                            height:
                                                ProductCardDesign.favoriteSize,
                                            decoration: BoxDecoration(
                                              color: ProductCardDesign
                                                  .favoriteBackground,
                                              shape: BoxShape.circle,
                                              boxShadow: ProductCardDesign
                                                  .favoriteShadow,
                                            ),
                                            alignment: Alignment.center,
                                            child: Icon(
                                              _isFavorite
                                                  ? AppIcons.heartFilled
                                                  : AppIcons.heart,
                                              size: ProductCardDesign
                                                  .favoriteIconSize,
                                              color: _isFavorite
                                                  ? ProductCardDesign
                                                        .favoriteActiveIcon
                                                  : ProductCardDesign
                                                        .favoriteIcon,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                ),
              ),
            ),

            const SizedBox(height: ProductCardDesign.infoTopSpacing),

            // 2) New Price + Old Price (strikethrough) + Add to Cart Button
            SizedBox(
              height: ProductCardDesign.cartButtonSize,
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: AppHaptics.action(widget.onTap, cue: HapticCue.soft),
                      behavior: HitTestBehavior.opaque,
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              AppLang.tr(widget.meta),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: ProductCardDesign.priceSize,
                                fontWeight: ProductCardDesign.priceWeight,
                                color: ProductCardDesign.priceColor,
                              ),
                            ),
                          ),
                          if (widget.originalMeta != null &&
                              widget.originalMeta!.isNotEmpty) ...[
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                AppLang.tr(widget.originalMeta!),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: ProductCardDesign.priceSize - 3.5,
                                  fontWeight: AppFont.medium,
                                  color: AppColors.textMuted,
                                  decoration: TextDecoration.lineThrough,
                                  decorationColor: AppColors.textMuted,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (widget.onAddToCart != null) ...[
                    const SizedBox(width: AppSpacing.xs),
                    Material(
                      color: canAddToCart
                          ? ProductCardDesign.cartButtonBackground
                          : ProductCardDesign.cartButtonDisabledBackground,
                      borderRadius: BorderRadius.circular(
                        ProductCardDesign.cartButtonRadius,
                      ),
                      child: InkWell(
                        onTap: AppHaptics.action(
                          canAddToCart ? widget.onAddToCart : null,
                        ),
                        borderRadius: BorderRadius.circular(
                          ProductCardDesign.cartButtonRadius,
                        ),
                        child: SizedBox(
                          width: ProductCardDesign.cartButtonSize,
                          height: ProductCardDesign.cartButtonSize,
                          child: Icon(
                            AppIcons.addToCart,
                            size: ProductCardDesign.cartIconSize,
                            color: canAddToCart
                                ? ProductCardDesign.cartButtonIcon
                                : ProductCardDesign.cartButtonDisabledIcon,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
