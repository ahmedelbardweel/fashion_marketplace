import 'dart:async';

import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';

import '../../features/admin/domain/models/catalog_models.dart';
import '../banners/banner_studio_canvas.dart';
import '../banners/banner_style_config.dart';
import '../theme/app_design.dart';
import 'app_skeleton.dart';

/// Full-width or framed promotional banner carousel shared between Customer
/// Home, Shop Dashboard, and Admin Dashboard.
class PromoBannerCarousel extends StatefulWidget {
  const PromoBannerCarousel({
    super.key,
    required this.banners,
    required this.onBannerTap,
    this.topOverlap = 0,
    this.bottomSheetCapRadius = 0,
  });

  final List<AdminBanner> banners;
  final ValueChanged<AdminBanner> onBannerTap;

  /// Extra top height painted underneath a curved/transparent AppBar so the
  /// banner extends seamlessly to the top while foreground text stays visible.
  final double topOverlap;

  /// Subtle top corner radius (`10` by default) of the content surface curving
  /// cleanly over the bottom edge of full-bleed banners.
  final double bottomSheetCapRadius;

  @override
  State<PromoBannerCarousel> createState() => _PromoBannerCarouselState();
}

class _PromoBannerCarouselState extends State<PromoBannerCarousel> {
  final PageController _controller = PageController();
  Timer? _autoPlayTimer;
  int _index = 0;
  bool _tickerEnabled = true;

  @override
  void initState() {
    super.initState();
    _startAutoPlay();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.of(context);
    if (enabled != _tickerEnabled) {
      _tickerEnabled = enabled;
      if (enabled) {
        _startAutoPlay();
      } else {
        _autoPlayTimer?.cancel();
        _autoPlayTimer = null;
      }
    }
  }

  @override
  void didUpdateWidget(covariant PromoBannerCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.banners.length != widget.banners.length) {
      if (widget.banners.isNotEmpty && _index >= widget.banners.length) {
        _index = widget.banners.length - 1;
      } else if (widget.banners.isEmpty) {
        _index = 0;
      }
      _startAutoPlay();
    }
  }

  void _startAutoPlay() {
    _autoPlayTimer?.cancel();
    if (!_tickerEnabled || widget.banners.length <= 1) return;
    _autoPlayTimer = Timer.periodic(HomeDesign.bannerAutoPlay, (_) {
      if (!mounted ||
          !_tickerEnabled ||
          !_controller.hasClients ||
          widget.banners.isEmpty) {
        return;
      }
      final next = (_index + 1) % widget.banners.length;
      _controller.animateToPage(
        next,
        duration: AppMotion.normal,
        curve: AppMotion.curve,
      );
    });
  }

  @override
  void dispose() {
    _autoPlayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.banners.isEmpty) return const SizedBox.shrink();
    final isSkeleton = AppSkeleton.isActive(context);
    final activeBanner = widget.banners[_index.clamp(0, widget.banners.length - 1)];
    final isActiveFramed =
        activeBanner.styleConfig.layout == BannerLayoutStyle.framed;

    return RepaintBoundary(
      child: SizedBox(
        height: HomeDesign.bannerHeight +
            widget.topOverlap +
            (widget.topOverlap > 0 ? 16 : 0),
        child: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: _controller,
            itemCount: widget.banners.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, index) {
              final b = widget.banners[index];
              final isFramed = b.styleConfig.layout == BannerLayoutStyle.framed;
              return Padding(
                padding: isFramed
                    ? EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.xs + widget.topOverlap,
                        AppSpacing.md,
                        AppSpacing.xs,
                      )
                    : EdgeInsets.zero,
                child: PromoBannerSlideCard(
                  banner: b,
                  extraTopPadding: isFramed ? 0 : widget.topOverlap,
                  borderRadius: isFramed
                      ? BorderRadius.circular(AppRadii.lg)
                      : BorderRadius.zero,
                  onTap: () => widget.onBannerTap(b),
                ),
              );
            },
          ),
          if (!isSkeleton && widget.banners.length > 1)
            Positioned(
              left: 0,
              right: 0,
              bottom: isActiveFramed
                  ? 14
                  : 10 + widget.bottomSheetCapRadius,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0x80000000),
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    border: Border.all(
                      color: const Color(0x33FFFFFF),
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(widget.banners.length, (i) {
                      final active = i == _index;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          AppHaptics.selection();
                          _controller.animateToPage(
                            i,
                            duration: AppMotion.fast,
                            curve: AppMotion.curve,
                          );
                        },
                        child: AnimatedContainer(
                          duration: AppMotion.fast,
                          width: active ? 18 : 5.5,
                          height: 5.5,
                          margin: const EdgeInsets.symmetric(horizontal: 2.5),
                          decoration: BoxDecoration(
                            color: active
                                ? AppPalette.white
                                : const Color(0x88FFFFFF),
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ),
            ),
          if (!isActiveFramed && widget.bottomSheetCapRadius > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: -0.5,
              height: widget.bottomSheetCapRadius + 0.5,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(widget.bottomSheetCapRadius),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      ),
    );
  }
}

/// Single pixel-accurate banner renderer shared across Customer Home,
/// Banner Management Cards, and the Live Editor Preview.
class PromoBannerSlideCard extends StatelessWidget {
  const PromoBannerSlideCard({
    super.key,
    required this.banner,
    this.height,
    this.extraTopPadding = 0,
    this.borderRadius = BorderRadius.zero,
    this.fallbackBadgeLabel,
    this.onTap,
  });

  final AdminBanner banner;
  final double? height;
  final double extraTopPadding;
  final BorderRadius borderRadius;
  final String? fallbackBadgeLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isSkeleton = AppSkeleton.isActive(context);
    final cfg = banner.styleConfig;

    // Studio-designed banner: render the exact pixel-accurate Photoshop scene
    if (!isSkeleton && cfg.studioScene != null) {
      Widget studioContent = Material(
        color: Colors.transparent,
        borderRadius: borderRadius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap == null ? null : AppHaptics.action(onTap!),
          child: BannerStudioCanvasRenderer(
            scene: cfg.studioScene!,
            extraTopPadding: extraTopPadding,
            borderRadius: borderRadius,
          ),
        ),
      );
      if (height != null) {
        studioContent = SizedBox(height: height, child: studioContent);
      }
      return studioContent;
    }

    final hasImage =
        !isSkeleton &&
        banner.imagePath != null &&
        banner.imagePath!.trim().isNotEmpty;
    final isImageOnly = cfg.layout == BannerLayoutStyle.imageOnly && hasImage;
    final isCentered = cfg.layout == BannerLayoutStyle.centered;
    final gradientColors = cfg.colorPreset.gradientColors();

    final badgeLabel =
        (cfg.localizedBadgeText != null && cfg.localizedBadgeText!.isNotEmpty)
        ? cfg.localizedBadgeText!
        : (fallbackBadgeLabel != null && fallbackBadgeLabel!.trim().isNotEmpty)
        ? fallbackBadgeLabel!.trim().tr
        : (banner.isShopBanner && banner.isAutoOffer
              ? 'عروض المحل'.tr
              : 'عرض خاص'.tr);

    final ctaText =
        (banner.localizedCtaLabel != null &&
            banner.localizedCtaLabel!.trim().isNotEmpty)
        ? banner.localizedCtaLabel!.trim()
        : (banner.isShopBanner ? 'تصفح المحل'.tr : 'تسوق الآن'.tr);

    final Color ctaBg;
    final Color ctaFg;
    final Border? ctaBorder;
    switch (cfg.ctaStyle) {
      case BannerCtaStyle.solidWhite:
        ctaBg = isSkeleton
            ? SkeletonDesign.highlight
            : HomeDesign.bannerButtonBackground;
        ctaFg = HomeDesign.bannerButtonText;
        ctaBorder = null;
      case BannerCtaStyle.glass:
        ctaBg = AppPalette.white.withValues(alpha: 0.22);
        ctaFg = AppPalette.white;
        ctaBorder = Border.all(
          color: AppPalette.white.withValues(alpha: 0.45),
        );
      case BannerCtaStyle.brand:
        ctaBg = AppColors.primary;
        ctaFg = AppColors.onPrimary;
        ctaBorder = null;
    }

    Widget content = Material(
      color: isSkeleton ? SkeletonDesign.base : gradientColors.first,
      borderRadius: borderRadius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap == null ? null : AppHaptics.action(onTap!),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Background: photo or sleek custom preset gradient
            if (hasImage) ...[
              AppNetworkImage(
                banner.imagePath!,
                fit: BoxFit.cover,
                alignment: cfg.imageFocus.alignment,
                errorBuilder: (_, _, _) => DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: AlignmentDirectional.topStart,
                      end: AlignmentDirectional.bottomEnd,
                      colors: gradientColors,
                    ),
                  ),
                ),
              ),
              if (!isImageOnly &&
                  cfg.overlayStrength != BannerOverlayStrength.none)
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: isCentered
                          ? Alignment.topCenter
                          : AlignmentDirectional.centerStart,
                      end: isCentered
                          ? Alignment.bottomCenter
                          : AlignmentDirectional.centerEnd,
                      colors: isCentered
                          ? [
                              Colors.black.withValues(
                                alpha: cfg.overlayStrength.endAlpha,
                              ),
                              Colors.black.withValues(
                                alpha: cfg.overlayStrength.startAlpha,
                              ),
                            ]
                          : [
                              Colors.black.withValues(
                                alpha: cfg.overlayStrength.startAlpha,
                              ),
                              Colors.black.withValues(
                                alpha: cfg.overlayStrength.endAlpha,
                              ),
                            ],
                    ),
                  ),
                ),
            ] else if (!isSkeleton) ...[
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: AlignmentDirectional.topStart,
                    end: AlignmentDirectional.bottomEnd,
                    colors: gradientColors,
                  ),
                ),
              ),
              PositionedDirectional(
                end: -28,
                top: -28,
                child: Container(
                  width: 140,
                  height: 140,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppPalette.white.withValues(alpha: 0.10),
                  ),
                ),
              ),
              PositionedDirectional(
                end: 40,
                bottom: -40,
                child: Container(
                  width: 110,
                  height: 110,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppPalette.white.withValues(alpha: 0.08),
                  ),
                ),
              ),
            ],

            // Foreground Typography & CTA (omitted completely for clean Image-Only banners)
            if (!isImageOnly)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md + extraTopPadding + (extraTopPadding > 0 ? 4 : 0),
                  AppSpacing.lg,
                  AppSpacing.md + (extraTopPadding > 0 ? 16 : 6),
                ),
                child: Column(
                  crossAxisAlignment: isCentered
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  mainAxisAlignment: isCentered
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: isCentered
                          ? CrossAxisAlignment.center
                          : CrossAxisAlignment.start,
                      children: [
                        if (cfg.showBadge) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3.5,
                            ),
                            decoration: BoxDecoration(
                              color: isSkeleton
                                  ? SkeletonDesign.highlight
                                  : cfg.textColor.badgeBackground,
                              borderRadius: BorderRadius.circular(
                                AppRadii.pill,
                              ),
                            ),
                            child: Text(
                              badgeLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: AppFont.bold,
                                color: cfg.textColor.titleColor,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                        ],
                        Text(
                          banner.localizedTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: isCentered
                              ? TextAlign.center
                              : TextAlign.start,
                          style: TextStyle(
                            fontSize: cfg.titleSize.fontSize,
                            fontWeight: cfg.titleWeight.fontWeight,
                            color: cfg.textColor.titleColor,
                            height: 1.18,
                            shadows: cfg.textShadow
                                ? [
                                    Shadow(
                                      color: Colors.black.withValues(
                                        alpha: cfg.textColor.isDarkText
                                            ? 0.22
                                            : 0.52,
                                      ),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                        if (banner.localizedSubtitle != null &&
                            banner.localizedSubtitle!.trim().isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            banner.localizedSubtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: isCentered
                                ? TextAlign.center
                                : TextAlign.start,
                            style: TextStyle(
                              fontSize: cfg.subtitleSize.fontSize,
                              fontWeight: cfg.subtitleBold
                                  ? AppFont.bold
                                  : AppFont.medium,
                              color: cfg.textColor.subtitleColor,
                              shadows: cfg.textShadow
                                  ? [
                                      Shadow(
                                        color: Colors.black.withValues(
                                          alpha: cfg.textColor.isDarkText
                                              ? 0.18
                                              : 0.45,
                                        ),
                                        blurRadius: 6,
                                        offset: const Offset(0, 1),
                                      ),
                                    ]
                                  : null,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (cfg.showCta) ...[
                      SizedBox(height: isCentered ? AppSpacing.sm : 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: ctaBg,
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          border: ctaBorder,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              ctaText,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: AppFont.bold,
                                color: ctaFg,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              AppIcons.arrowForward,
                              size: 14,
                              color: ctaFg,
                            ),
                          ],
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

    if (height != null) {
      content = SizedBox(height: height, child: content);
    }
    return content;
  }
}
