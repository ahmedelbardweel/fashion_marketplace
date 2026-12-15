import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/filtering/filter_models.dart';
import '../../../../core/network/network_guard.dart';
import '../../../../core/theme/app_design.dart';
import '../../../../core/utils/app_haptics.dart';
import '../../../../core/utils/snackbar_utils.dart';
import '../../../../core/widgets/app_bottom_sheet.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_filter_bar.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../domain/models/customer_product.dart';
import '../providers/customer_providers.dart';

/// Computes star distribution (5 down to 1) and honest display average.
class _RatingStats {
  const _RatingStats({
    required this.average,
    required this.totalCount,
    required this.countsByStar,
  });

  factory _RatingStats.from({
    required CustomerProduct product,
    required List<ProductReview> reviews,
  }) {
    final counts = <int, int>{5: 0, 4: 0, 3: 0, 2: 0, 1: 0};
    for (final r in reviews) {
      final s = r.rating.clamp(1, 5);
      counts[s] = (counts[s] ?? 0) + 1;
    }
    final total = reviews.isNotEmpty ? reviews.length : product.ratingCount;
    final double avg;
    if (reviews.isNotEmpty) {
      final sum = reviews.fold<int>(0, (acc, r) => acc + r.rating.clamp(1, 5));
      avg = sum / reviews.length;
    } else if (product.ratingCount > 0) {
      avg = product.ratingAvg.clamp(0.0, 5.0);
    } else {
      avg = 0.0;
    }
    return _RatingStats(
      average: avg,
      totalCount: total,
      countsByStar: counts,
    );
  }

  final double average;
  final int totalCount;
  final Map<int, int> countsByStar;

  double fractionFor(int star) {
    if (totalCount <= 0) return 0.0;
    final count = countsByStar[star] ?? 0;
    return (count / totalCount).clamp(0.0, 1.0);
  }
}

/// Editorial reviews summary section shown directly on `ProductDetailsScreen`:
/// - Final rating score beside 5 stars + total review count underneath.
/// - 5 interactive horizontal progress bars (`5 ★` → `1 ★`) scaling with real reviews.
/// - Latest 3 five-star reviews that include a written comment.
/// - Clean entry points for viewing all reviews and writing a new review.
class ProductReviewsSection extends StatelessWidget {
  const ProductReviewsSection({
    super.key,
    required this.product,
    required this.reviews,
    required this.onOpenAllReviews,
    required this.onOpenWriteReview,
  });

  final CustomerProduct product;
  final List<ProductReview> reviews;
  final void Function({int? initialStarFilter}) onOpenAllReviews;
  final void Function({int initialRating}) onOpenWriteReview;

  List<ProductReview> _topThreeFiveStarCommented() {
    final eligible = reviews
        .where(
          (r) => r.rating == 5 && (r.comment?.trim().isNotEmpty ?? false),
        )
        .toList();
    eligible.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (eligible.length <= 3) return eligible;
    return eligible.sublist(0, 3);
  }

  @override
  Widget build(BuildContext context) {
    final stats = _RatingStats.from(product: product, reviews: reviews);
    final featuredFiveStar = _topThreeFiveStarCommented();
    final isEn = AppLang.isEn;

    return RepaintBoundary(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Main Rating Summary Card (Final score + 5 stars + count + 5 progress bars)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(
                ProductDetailsDesign.reviewCardRadius,
              ),
              border: Border.all(color: ProductDetailsDesign.reviewCardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Row: Final Rating + Beside it (5 stars + review count underneath) + Rate CTA
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      stats.average.toStringAsFixed(1),
                      style: TextStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.w900,
                        color: AppColors.text,
                        height: 1.0,
                        letterSpacing: -1.0,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _StarRatingRow(
                            rating: stats.average,
                            size: 18,
                            spacing: 2,
                          ),
                          const SizedBox(height: 5),
                          Text(
                            _formatReviewCount(stats.totalCount, isEn: isEn),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: AppFont.semiBold,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: AppHaptics.action(() => onOpenWriteReview()),
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7.5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceAlt,
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.rate_review_outlined,
                              size: 14.5,
                              color: AppColors.text,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              isEn ? 'Write review' : 'أضف تقييمك',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: AppFont.bold,
                                color: AppColors.text,
                                height: 1.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                // 5 Horizontal Progress Bars (5★ down to 1★)
                _RatingProgressBars(
                  stats: stats,
                  onTapStar: (star) =>
                      onOpenAllReviews(initialStarFilter: star),
                ),
              ],
            ),
          ),

          // Latest 3 five-star reviews with comments
          if (featuredFiveStar.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            for (var i = 0; i < featuredFiveStar.length; i++) ...[
              ProductReviewTile(review: featuredFiveStar[i]),
              if (i < featuredFiveStar.length - 1)
                const SizedBox(height: AppSpacing.sm),
            ],
          ],

          // View all reviews CTA button when reviews exist
          if (stats.totalCount > 0) ...[
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              height: 44,
              child: OutlinedButton(
                onPressed: AppHaptics.action(() => onOpenAllReviews()),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.text,
                  side: BorderSide(color: AppColors.border),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadii.button),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: AppFont.bold,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isEn
                          ? 'View all reviews (${stats.totalCount})'
                          : 'عرض جميع التقييمات (${stats.totalCount})',
                    ),
                    const SizedBox(width: 6),
                    Icon(AppIcons.forward, size: 15, color: AppColors.icon),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Opens the redesigned full Customer Reviews bottom sheet (summary + 5 bars +
/// filter pills + editorial list + sticky bottom Write Review CTA).
void showProductReviewsSheet({
  required BuildContext context,
  required WidgetRef ref,
  required CustomerProduct product,
  required List<ProductReview> initialReviews,
  int? initialStarFilter,
}) {
  var reviewFilter = initialStarFilter != null
      ? ReviewFilterState(rating: initialStarFilter)
      : ReviewFilterState.empty;

  AppBottomSheet.show(
    context: context,
    isScrollControlled: true,
    child: Consumer(
      builder: (sheetCtx, sheetRef, _) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final reviewsAsync = sheetRef.watch(
              productReviewsProvider(product.id),
            );
            final currentReviews = reviewsAsync.value ?? initialReviews;
            final filteredReviews = filterProductReviews(
              currentReviews,
              reviewFilter,
            );
            final stats = _RatingStats.from(
              product: product,
              reviews: currentReviews,
            );
            final isEn = AppLang.isEn;

            return SafeArea(
              top: true,
              bottom: true,
              child: SizedBox(
                height: MediaQuery.sizeOf(ctx).height * 0.86,
                child: Column(
                  children: [
                    // Drag Handle
                    Container(
                      margin: const EdgeInsets.only(top: AppSpacing.sm),
                      width: SheetDesign.handleWidth,
                      height: SheetDesign.handleHeight,
                      decoration: BoxDecoration(
                        color: SheetDesign.handle,
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                      ),
                    ),

                    // Clean Header
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Text(
                                  isEn
                                      ? 'Customer Reviews'
                                      : 'تقييمات وآراء المشترين',
                                  style: TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: AppFont.extraBold,
                                    color: AppColors.text,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceAlt,
                                    borderRadius: BorderRadius.circular(
                                      AppRadii.pill,
                                    ),
                                  ),
                                  child: Text(
                                    '${stats.totalCount}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: AppFont.bold,
                                      color: AppColors.textSecondary,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: AppHaptics.action(
                              () => Navigator.of(ctx).pop(),
                            ),
                            icon: Icon(
                              AppIcons.close,
                              size: 20,
                              color: AppColors.icon,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),

                    // Scrollable Content
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                        children: [
                          // Summary & Interactive 5-Star Progress Bars
                          Container(
                            padding: const EdgeInsets.all(15),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceSubtle,
                              borderRadius: BorderRadius.circular(
                                ProductDetailsDesign.reviewCardRadius,
                              ),
                              border: Border.all(
                                color: ProductDetailsDesign.reviewCardBorder,
                              ),
                            ),
                            child: Column(
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Text(
                                      stats.average.toStringAsFixed(1),
                                      style: TextStyle(
                                        fontSize: 38,
                                        fontWeight: FontWeight.w900,
                                        color: AppColors.text,
                                        height: 1.0,
                                        letterSpacing: -1.0,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          _StarRatingRow(
                                            rating: stats.average,
                                            size: 18,
                                            spacing: 2,
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            _formatReviewCount(
                                              stats.totalCount,
                                              isEn: isEn,
                                            ),
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: AppFont.semiBold,
                                              color: AppColors.textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                                _RatingProgressBars(
                                  stats: stats,
                                  selectedStar: reviewFilter.rating,
                                  onTapStar: (star) => setSheetState(() {
                                    reviewFilter = reviewFilter.rating == star
                                        ? reviewFilter.copyWith(
                                            clearRating: true,
                                          )
                                        : reviewFilter.copyWith(rating: star);
                                  }),
                                ),
                              ],
                            ),
                          ),

                          if (currentReviews.isNotEmpty) ...[
                            const SizedBox(height: 14),
                            // Filter Pills + Sort Button
                            Row(
                              children: [
                                Expanded(
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(
                                      children: [
                                        _ReviewFilterPill(
                                          label: isEn
                                              ? 'All (${currentReviews.length})'
                                              : 'الكل (${currentReviews.length})',
                                          selected:
                                              reviewFilter.rating == null &&
                                              !reviewFilter.withCommentOnly,
                                          onTap: () => setSheetState(
                                            () => reviewFilter = reviewFilter
                                                .copyWith(
                                                  clearRating: true,
                                                  withCommentOnly: false,
                                                ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        _ReviewFilterPill(
                                          label: isEn
                                              ? 'With comment'
                                              : 'مع تعليق',
                                          selected:
                                              reviewFilter.withCommentOnly,
                                          onTap: () => setSheetState(
                                            () => reviewFilter = reviewFilter
                                                .copyWith(
                                                  withCommentOnly: !reviewFilter
                                                      .withCommentOnly,
                                                ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        for (final star in const [
                                          5,
                                          4,
                                          3,
                                          2,
                                          1,
                                        ]) ...[
                                          _ReviewFilterPill(
                                            label:
                                                '$star (${stats.countsByStar[star] ?? 0})',
                                            showStar: true,
                                            selected:
                                                reviewFilter.rating == star,
                                            onTap: () => setSheetState(() {
                                              reviewFilter =
                                                  reviewFilter.rating == star
                                                  ? reviewFilter.copyWith(
                                                      clearRating: true,
                                                    )
                                                  : reviewFilter.copyWith(
                                                      rating: star,
                                                    );
                                            }),
                                          ),
                                          if (star > 1)
                                            const SizedBox(width: 6),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                InkWell(
                                  onTap: AppHaptics.action(() async {
                                    final picked =
                                        await showAppSortSheet<
                                          ReviewSortOption
                                        >(
                                          context: ctx,
                                          current: reviewFilter.sort,
                                          options: const [
                                            AppSortChoice(
                                              value: ReviewSortOption.newest,
                                              label: 'الأحدث',
                                              icon: AppIcons.arrowDown,
                                            ),
                                            AppSortChoice(
                                              value: ReviewSortOption
                                                  .highestRating,
                                              label: 'الأعلى تقييماً',
                                              icon: AppIcons.starFilled,
                                            ),
                                            AppSortChoice(
                                              value:
                                                  ReviewSortOption.lowestRating,
                                              label: 'الأقل تقييماً',
                                              icon: AppIcons.star,
                                            ),
                                          ],
                                        );
                                    if (picked != null) {
                                      setSheetState(
                                        () => reviewFilter = reviewFilter
                                            .copyWith(sort: picked),
                                      );
                                    }
                                  }),
                                  borderRadius: BorderRadius.circular(
                                    AppRadii.pill,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 7,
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
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.swap_vert_rounded,
                                          size: 15,
                                          color: AppColors.icon,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          reviewFilter.sort.labelAr.tr,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: AppFont.bold,
                                            color: AppColors.text,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],

                          const SizedBox(height: 14),

                          // Reviews List / States
                          if (reviewsAsync.isLoading && !reviewsAsync.hasValue)
                            const AppSkeleton(
                              child: SizedBox(height: 84, child: Card()),
                            )
                          else if (reviewsAsync.hasError &&
                              !reviewsAsync.hasValue)
                            AppEmpty(
                              icon: AppIcons.reviews,
                              message: AppErrorMapper.message(
                                reviewsAsync.error!,
                                fallback:
                                    'تعذر تحميل التقييمات حالياً. حاول مرة أخرى.',
                              ),
                              actionLabel: 'إعادة المحاولة'.tr,
                              onAction: () => sheetRef.invalidate(
                                productReviewsProvider(product.id),
                              ),
                            )
                          else if (currentReviews.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 28),
                              child: AppEmpty(
                                icon: AppIcons.reviews,
                                message: isEn
                                    ? 'No reviews yet. Be the first to share your thoughts.'
                                    : 'لا توجد تقييمات لهذا المنتج بعد. كن أول من يشارك تجربته.',
                              ),
                            )
                          else if (filteredReviews.isEmpty)
                            AppFilterEmptyState(
                              onReset: () => setSheetState(
                                () => reviewFilter = ReviewFilterState.empty,
                              ),
                            )
                          else
                            for (final rev in filteredReviews)
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: AppSpacing.sm,
                                ),
                                child: ProductReviewTile(review: rev),
                              ),
                        ],
                      ),
                    ),

                    // Sticky Bottom Write-Review CTA
                    Container(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        border: Border(
                          top: BorderSide(color: AppColors.border),
                        ),
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: ElevatedButton.icon(
                          onPressed: AppHaptics.action(() {
                            showWriteProductReviewSheet(
                              context: ctx,
                              ref: sheetRef,
                              product: product,
                            );
                          }),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: Text(
                            isEn ? 'Write a Review' : 'أضف تقييمك الآن',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ),
  );
}

/// Dedicated, keyboard-safe Write Review Bottom Sheet with interactive animated
/// stars, live sentiment label, and 1-tap quick fashion tags (zero emojis).
void showWriteProductReviewSheet({
  required BuildContext context,
  required WidgetRef ref,
  required CustomerProduct product,
  int initialRating = 5,
}) {
  AppBottomSheet.show(
    context: context,
    isScrollControlled: true,
    child: _WriteProductReviewSheetContent(
      ref: ref,
      product: product,
      initialRating: initialRating.clamp(1, 5),
    ),
  );
}

class _WriteProductReviewSheetContent extends StatefulWidget {
  const _WriteProductReviewSheetContent({
    required this.ref,
    required this.product,
    required this.initialRating,
  });

  final WidgetRef ref;
  final CustomerProduct product;
  final int initialRating;

  @override
  State<_WriteProductReviewSheetContent> createState() =>
      _WriteProductReviewSheetContentState();
}

class _WriteProductReviewSheetContentState
    extends State<_WriteProductReviewSheetContent> {
  late int _rating = widget.initialRating;
  final TextEditingController _commentController = TextEditingController();
  final Set<String> _selectedTags = <String>{};
  bool _submitting = false;

  static const _tagsAr = <String>[
    'المقاس مضبوط',
    'خامة ممتازة',
    'مطابق للصورة',
    'قيمة مقابل السعر',
    'توصيل سريع',
  ];

  static const _tagsEn = <String>[
    'True to size',
    'Great fabric',
    'Matches photos',
    'Great value',
    'Fast delivery',
  ];

  String _moodLabel(int stars, bool isEn) {
    return switch (stars) {
      1 => isEn ? 'Poor' : 'غير مرضٍ',
      2 => isEn ? 'Fair' : 'مقبول',
      3 => isEn ? 'Good' : 'جيد',
      4 => isEn ? 'Very good' : 'رائع جداً',
      _ => isEn ? 'Excellent, recommended' : 'ممتاز، أنصح به',
    };
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final typed = _commentController.text.trim();
      final tagsPart = _selectedTags.join(' · ');
      final combinedComment = [
        if (tagsPart.isNotEmpty) tagsPart,
        if (typed.isNotEmpty) typed,
      ].join('\n');

      await widget.ref
          .read(customerRepositoryProvider)
          .addReview(
            productId: widget.product.id,
            rating: _rating,
            comment: combinedComment,
          );
      widget.ref.invalidate(customerProductDetailsProvider(widget.product.id));
      widget.ref.invalidate(productReviewsProvider(widget.product.id));

      if (!mounted) return;
      Navigator.of(context).pop();
      showAppSnackBar(context, 'تمت إضافة تقييمك بنجاح'.tr);
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showAppSnackBar(context, 'تعذر إضافة التقييم'.tr, isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEn = AppLang.isEn;
    final tags = isEn ? _tagsEn : _tagsAr;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: SheetDesign.handleWidth,
                  height: SheetDesign.handleHeight,
                  decoration: BoxDecoration(
                    color: SheetDesign.handle,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Header
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isEn ? 'Rate this piece' : 'قيّم تجربتك مع القطعة',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: AppFont.extraBold,
                            color: AppColors.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.product.localizedName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: AppHaptics.action(
                      () => Navigator.of(context).pop(),
                    ),
                    icon: Icon(AppIcons.close, size: 20, color: AppColors.icon),
                  ),
                ],
              ),

              const SizedBox(height: 14),

              // Interactive Star Picker + Live Sentiment Pill
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 16,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(AppRadii.md),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(5, (i) {
                        final starNum = i + 1;
                        final active = starNum <= _rating;
                        return GestureDetector(
                          onTap: () {
                            AppHaptics.selection();
                            setState(() => _rating = starNum);
                          },
                          behavior: HitTestBehavior.opaque,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            child: AnimatedScale(
                              scale: starNum == _rating ? 1.14 : 1.0,
                              duration: const Duration(milliseconds: 140),
                              curve: Curves.easeOutBack,
                              child: Icon(
                                active
                                    ? Icons.star_rounded
                                    : Icons.star_outline_rounded,
                                size: 38,
                                color: active
                                    ? ProductDetailsDesign.ratingStar
                                    : AppColors.textMuted.withValues(
                                        alpha: 0.45,
                                      ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceAlt,
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(
                        _moodLabel(_rating, isEn),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: AppFont.bold,
                          color: AppColors.text,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // 1-Tap Quick Fashion Tags (zero emojis)
              Text(
                isEn ? 'Quick highlights (optional)' : 'نقاط سريعة (اختياري)',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: AppFont.bold,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  for (final tag in tags)
                    _QuickTagChip(
                      label: tag,
                      selected: _selectedTags.contains(tag),
                      onTap: () {
                        AppHaptics.selection();
                        setState(() {
                          if (!_selectedTags.remove(tag)) {
                            _selectedTags.add(tag);
                          }
                        });
                      },
                    ),
                ],
              ),

              const SizedBox(height: 14),

              // Dark/Light-Safe Comment Input
              TextField(
                controller: _commentController,
                maxLines: 3,
                minLines: 2,
                textInputAction: TextInputAction.done,
                onTapOutside: (_) =>
                    FocusManager.instance.primaryFocus?.unfocus(),
                onSubmitted: (_) =>
                    FocusManager.instance.primaryFocus?.unfocus(),
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: AppColors.text),
                decoration: InputDecoration(
                  hintText: isEn
                      ? 'Share your thoughts on fit, fabric, and quality...'
                      : 'اكتب رأيك وتجربتك مع المقاس والجودة والخامة...',
                  hintStyle: TextStyle(
                    fontSize: 13,
                    color: AppColors.textMuted,
                  ),
                  filled: true,
                  fillColor: AppColors.surfaceSubtle,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(InputDesign.radius),
                    borderSide: BorderSide(color: AppColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(InputDesign.radius),
                    borderSide: BorderSide(color: AppColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(InputDesign.radius),
                    borderSide: BorderSide(
                      color: AppColors.borderStrong,
                      width: 1.4,
                    ),
                  ),
                  contentPadding: const EdgeInsets.all(12),
                ),
              ),

              const SizedBox(height: 14),

              SizedBox(
                height: 46,
                child: ElevatedButton(
                  onPressed: _submitting ? null : AppHaptics.action(_submit),
                  child: _submitting
                      ? AppBusyLabel(
                          label: isEn ? 'Submitting...' : 'جارٍ نشر التقييم...',
                        )
                      : Text(isEn ? 'Publish Review' : 'نشر التقييم'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 5 horizontal progress bars (`5 ★` down to `1 ★`) driven by real review counts.
class _RatingProgressBars extends StatelessWidget {
  const _RatingProgressBars({
    required this.stats,
    this.selectedStar,
    this.onTapStar,
  });

  final _RatingStats stats;
  final int? selectedStar;
  final ValueChanged<int>? onTapStar;

  @override
  Widget build(BuildContext context) {
    final trackColor = AppColors.border.withValues(
      alpha: AppColors.isDark ? 0.5 : 0.75,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var star = 5; star >= 1; star--) ...[
          _RatingProgressBarRow(
            star: star,
            count: stats.countsByStar[star] ?? 0,
            fraction: stats.fractionFor(star),
            trackColor: trackColor,
            selected: selectedStar == star,
            onTap: onTapStar == null ? null : () => onTapStar!(star),
          ),
          if (star > 1) const SizedBox(height: 7),
        ],
      ],
    );
  }
}

class _RatingProgressBarRow extends StatelessWidget {
  const _RatingProgressBarRow({
    required this.star,
    required this.count,
    required this.fraction,
    required this.trackColor,
    required this.selected,
    this.onTap,
  });

  final int star;
  final int count;
  final double fraction;
  final Color trackColor;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$star',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? AppFont.extraBold : AppFont.bold,
                    color: selected ? AppColors.text : AppColors.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 3),
                Icon(
                  Icons.star_rounded,
                  size: 13,
                  color: ProductDetailsDesign.ratingStar,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.pill),
              child: SizedBox(
                height: 7,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: trackColor),
                    if (fraction > 0)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: FractionallySizedBox(
                          widthFactor: fraction,
                          heightFactor: 1.0,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: selected
                                  ? AppColors.primary
                                  : ProductDetailsDesign.ratingStar,
                              borderRadius: BorderRadius.circular(
                                AppRadii.pill,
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
          const SizedBox(width: 10),
          SizedBox(
            width: 28,
            child: Text(
              '$count',
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? AppFont.bold : AppFont.medium,
                color: selected ? AppColors.text : AppColors.textMuted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return row;
    return InkWell(
      onTap: AppHaptics.action(onTap),
      borderRadius: BorderRadius.circular(AppRadii.xs),
      child: row,
    );
  }
}

/// Crisp 5-star display supporting full, half, and empty stars.
class _StarRatingRow extends StatelessWidget {
  const _StarRatingRow({
    required this.rating,
    this.size = 16,
    this.spacing = 1.5,
  });

  final double rating;
  final double size;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (i) {
        final threshold = i + 1;
        final IconData icon;
        final Color color;
        if (rating >= threshold - 0.25) {
          icon = Icons.star_rounded;
          color = ProductDetailsDesign.ratingStar;
        } else if (rating >= threshold - 0.75) {
          icon = Icons.star_half_rounded;
          color = ProductDetailsDesign.ratingStar;
        } else {
          icon = Icons.star_outline_rounded;
          color = AppColors.textMuted.withValues(alpha: 0.45);
        }
        return Padding(
          padding: EdgeInsetsDirectional.only(end: i < 4 ? spacing : 0),
          child: Icon(icon, size: size, color: color),
        );
      }),
    );
  }
}

class _ReviewFilterPill extends StatelessWidget {
  const _ReviewFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.showStar = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool showStar;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: AppHaptics.action(onTap),
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(AppRadii.pill),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showStar) ...[
              Icon(
                Icons.star_rounded,
                size: 13.5,
                color: selected
                    ? AppColors.onPrimary
                    : ProductDetailsDesign.ratingStar,
              ),
              const SizedBox(width: 3),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: AppFont.bold,
                color: selected ? AppColors.onPrimary : AppColors.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickTagChip extends StatelessWidget {
  const _QuickTagChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.surfaceSubtle,
          borderRadius: BorderRadius.circular(AppRadii.pill),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              Icon(Icons.check_rounded, size: 14, color: AppColors.onPrimary),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: AppFont.bold,
                color: selected ? AppColors.onPrimary : AppColors.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Editorial customer review card used both on the product page preview
/// (top 3 five-star commented reviews) and inside the full reviews sheet.
class ProductReviewTile extends StatelessWidget {
  const ProductReviewTile({super.key, required this.review});

  final ProductReview review;

  String _relativeDate(DateTime createdAt, bool isEn) {
    final diff = DateTime.now().difference(createdAt.toLocal());
    if (diff.inMinutes < 1) return isEn ? 'Just now' : 'الآن';
    if (diff.inHours < 1) {
      return isEn ? '${diff.inMinutes}m ago' : 'منذ ${diff.inMinutes} د';
    }
    if (diff.inDays < 1) {
      return isEn ? '${diff.inHours}h ago' : 'منذ ${diff.inHours} س';
    }
    if (diff.inDays == 1) return isEn ? 'Yesterday' : 'أمس';
    if (diff.inDays < 7) {
      return isEn ? '${diff.inDays}d ago' : 'منذ ${diff.inDays} أيام';
    }
    final local = createdAt.toLocal();
    final d = local.day.toString().padLeft(2, '0');
    final m = local.month.toString().padLeft(2, '0');
    return '$d/$m/${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    final isEn = AppLang.isEn;
    final cleanName = review.customerName.trim();
    final initial = cleanName.isNotEmpty
        ? cleanName.characters.first.toUpperCase()
        : (isEn ? 'C' : 'ع');

    return RepaintBoundary(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(
            ProductDetailsDesign.reviewCardRadius,
          ),
          border: Border.all(color: ProductDetailsDesign.reviewCardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: ProductDetailsDesign.reviewAvatarBackground,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    initial,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: AppFont.extraBold,
                      color: ProductDetailsDesign.reviewAvatarText,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cleanName.isNotEmpty
                            ? cleanName
                            : (isEn ? 'Customer' : 'عميل'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: AppFont.bold,
                          color: AppColors.text,
                        ),
                      ),
                      const SizedBox(height: 1.5),
                      Text(
                        _relativeDate(review.createdAt, isEn),
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                _StarRatingRow(
                  rating: review.rating.toDouble(),
                  size: 14.5,
                  spacing: 1,
                ),
              ],
            ),
            if (review.comment != null && review.comment!.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                review.comment!.trim(),
                style: TextStyle(
                  fontSize: 13,
                  color: ProductDetailsDesign.bodyTextColor,
                  height: 1.5,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _formatReviewCount(int count, {required bool isEn}) {
  if (count <= 0) {
    return isEn ? 'No reviews yet' : 'لا توجد تقييمات بعد';
  }
  if (isEn) {
    return count == 1 ? '1 review' : '$count reviews';
  }
  if (count == 1) return 'تقييم واحد';
  if (count == 2) return 'تقييمان';
  if (count <= 10) return '$count تقييمات';
  return '$count تقييم';
}
