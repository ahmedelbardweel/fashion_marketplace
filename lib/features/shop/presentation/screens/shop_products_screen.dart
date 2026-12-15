import 'dart:ui' show FontFeature;

import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/filtering/filter_models.dart';
import '../../../../core/performance/app_performance_profile.dart';
import '../../../../core/theme/app_design.dart';
import '../../../../core/utils/snackbar_utils.dart';
import '../../../../core/widgets/app_bottom_sheet.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_filter_bar.dart';
import '../../../../core/widgets/app_pagination_footer.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../../core/widgets/loading_fixtures.dart';
import '../../../../router/routes.dart';
import '../../../admin/domain/models/catalog_models.dart';
import '../../../customer/domain/models/customer_product.dart' show ProductReview;
import '../../domain/models/shop.dart';
import '../../domain/models/shop_product.dart';
import '../providers/shop_catalog_providers.dart';
import '../providers/shop_providers.dart';
import '../widgets/shop_components.dart';
import '../widgets/shop_shell.dart';

class ShopProductsScreen extends ConsumerStatefulWidget {
  const ShopProductsScreen({super.key});

  @override
  ConsumerState<ShopProductsScreen> createState() => _ShopProductsScreenState();
}

class _ShopProductsScreenState extends ConsumerState<ShopProductsScreen> {
  static const _sortChoices = [
    AppSortChoice(
      value: ProductSortOption.newest,
      label: 'الأحدث',
      icon: AppIcons.sparkles,
    ),
    AppSortChoice(
      value: ProductSortOption.topRated,
      label: 'الأعلى تقييماً',
      icon: Icons.star_rounded,
    ),
    AppSortChoice(
      value: ProductSortOption.mostLiked,
      label: 'الأكثر إعجاباً',
      icon: Icons.favorite_rounded,
    ),
    AppSortChoice(
      value: ProductSortOption.stockAsc,
      label: 'الأقل مخزوناً',
      icon: AppIcons.error,
    ),
    AppSortChoice(
      value: ProductSortOption.stockDesc,
      label: 'الأكثر توفراً',
      icon: AppIcons.checkCircle,
    ),
    AppSortChoice(
      value: ProductSortOption.priceAsc,
      label: 'السعر: الأقل أولاً',
      icon: AppIcons.arrowUp,
    ),
    AppSortChoice(
      value: ProductSortOption.priceDesc,
      label: 'السعر: الأعلى أولاً',
      icon: AppIcons.arrowDown,
    ),
    AppSortChoice(
      value: ProductSortOption.nameAsc,
      label: 'الاسم: أ - ي',
      icon: AppIcons.catalog,
    ),
  ];

  static String _statusLabel(String status) {
    return switch (status) {
      'published' => 'منشور',
      'draft' => 'مسودة',
      'hidden' => 'مخفي',
      _ => status,
    };
  }

  Future<void> _openFilterSheet(List<ShopProduct> items) async {
    var draft = ref.read(shopProductFilterProvider);
    final shopCategories = ref.read(shopCategoriesProvider).value ?? const [];
    final allCategories = <CatalogCategory>[...shopCategories];
    final knownIds = {for (final c in allCategories) c.id};
    for (final item in items) {
      if (item.categoryId != null &&
          item.categoryId!.isNotEmpty &&
          item.categoryName != null &&
          item.categoryName!.isNotEmpty &&
          knownIds.add(item.categoryId!)) {
        allCategories.add(
          CatalogCategory(
            id: item.categoryId!,
            name: item.categoryName!,
            isActive: true,
          ),
        );
      }
    }
    final minCtrl = TextEditingController(
      text: draft.minPrice?.toStringAsFixed(0) ?? '',
    );
    final maxCtrl = TextEditingController(
      text: draft.maxPrice?.toStringAsFixed(0) ?? '',
    );

    final updated = await AppBottomSheet.show<ShopProductFilterState>(
      context: context,
      isScrollControlled: true,
      child: StatefulBuilder(
        builder: (ctx, setModalState) {
          ShopProductFilterState resolved() {
            final minP = double.tryParse(minCtrl.text.trim());
            final maxP = double.tryParse(maxCtrl.text.trim());
            return ShopProductFilterState(
              search: draft.search,
              status: draft.status,
              categoryId: draft.categoryId,
              stockFilter: draft.stockFilter,
              minPrice: minP,
              maxPrice: maxP,
              sort: draft.sort,
            );
          }

          final current = resolved();
          return AppFilterSheetScaffold(
            title: 'تصفية المنتجات',
            activeCount: current.activeFacetCount,
            onReset: () {
              minCtrl.clear();
              maxCtrl.clear();
              setModalState(
                () => draft = ShopProductFilterState(search: draft.search),
              );
            },
            onApply: () => Navigator.of(ctx).pop(resolved()),
            children: [
              AppFilterSection(
                title: 'ترتيب النتائج',
                child: AppFilterChoiceWrap<ProductSortOption>(
                  options: _sortChoices.map((e) => e.value).toList(),
                  selectedValue: draft.sort,
                  allowDeselect: false,
                  labelBuilder: (s) => s.labelAr,
                  onSelected: (s) {
                    if (s != null) {
                      setModalState(() => draft = draft.copyWith(sort: s));
                    }
                  },
                ),
              ),
              AppFilterSection(
                title: 'الحالة',
                child: AppFilterChoiceWrap<String>(
                  options: const ['published', 'draft', 'hidden'],
                  selectedValue: draft.status,
                  allLabel: 'الكل',
                  labelBuilder: _statusLabel,
                  onSelected: (st) => setModalState(
                    () => draft = st == null
                        ? draft.copyWith(clearStatus: true)
                        : draft.copyWith(status: st),
                  ),
                ),
              ),
              AppFilterSection(
                title: 'حالة المخزون',
                child: AppFilterChoiceWrap<StockFilter>(
                  options: StockFilter.values,
                  selectedValue: draft.stockFilter,
                  allowDeselect: false,
                  labelBuilder: (sf) => sf.labelAr,
                  onSelected: (sf) {
                    if (sf != null) {
                      setModalState(
                        () => draft = draft.copyWith(stockFilter: sf),
                      );
                    }
                  },
                ),
              ),
              if (allCategories.isNotEmpty)
                AppFilterSection(
                  title: 'التصنيف',
                  child: AppHierarchicalCategorySelector(
                    categories: allCategories,
                    selectedCategoryId: draft.categoryId,
                    onSelected: (id) => setModalState(
                      () => draft = id == null
                          ? draft.copyWith(clearCategory: true)
                          : draft.copyWith(categoryId: id),
                    ),
                  ),
                ),
              AppFilterSection(
                title: 'نطاق السعر',
                child: AppFilterRangeInputs(
                  minController: minCtrl,
                  maxController: maxCtrl,
                  presets: const [
                    ('أقل من 150', null, 150),
                    ('150 - 350', 150, 350),
                    ('أكثر من 350', 350, null),
                  ],
                  onPresetSelected: (min, max) => setModalState(() {
                    draft = ShopProductFilterState(
                      search: draft.search,
                      status: draft.status,
                      categoryId: draft.categoryId,
                      stockFilter: draft.stockFilter,
                      minPrice: min,
                      maxPrice: max,
                      sort: draft.sort,
                    );
                  }),
                ),
              ),
            ],
          );
        },
      ),
    );
    minCtrl.dispose();
    maxCtrl.dispose();
    if (updated != null && mounted) {
      ref.read(shopProductFilterProvider.notifier).state = updated;
    }
  }

  Future<void> _showProductReviewsSheet(
    BuildContext context,
    ShopProduct product,
  ) async {
    await AppBottomSheet.show<void>(
      context: context,
      isScrollControlled: true,
      child: _ShopProductReviewsSheet(product: product),
    );
  }

  Future<void> _manage(
    BuildContext context,
    WidgetRef ref,
    ShopProduct product,
  ) async {
    final inStock = product.totalStock > 0;
    final hasRatings = product.hasRatings;
    final isEn = AppLang.isEn;
    final ratingSummaryLabel = hasRatings
        ? (isEn
              ? '${product.ratingCount} ${product.ratingCount == 1 ? 'review' : 'reviews'}'
              : (product.ratingCount == 1
                    ? 'تقييم واحد'
                    : '${product.ratingCount} تقييم'))
        : 'بدون تقييم'.tr;
    final likesSummaryLabel = isEn
        ? '${product.favoritesCount} ${product.favoritesCount == 1 ? 'like' : 'likes'}'
        : '${product.favoritesCount} ${'إعجاب'.tr}';

    final action = await AppBottomSheet.show<String>(
      context: context,
      child: AppBottomSheetScaffold(
        title: product.localizedName,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                borderRadius: BorderRadius.circular(AppRadii.md),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadii.sm),
                        child: Container(
                          width: 60,
                          height: 60,
                          color: AppColors.surface,
                          child:
                              product.coverImage != null &&
                                  product.coverImage!.isNotEmpty
                              ? AppNetworkImage(
                                  product.coverImage!,
                                  fit: BoxFit.cover,
                                  width: 60,
                                  height: 60,
                                  errorBuilder: (_, _, _) =>
                                      const SizedBox.shrink(),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppFormat.price(product.price),
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    fontWeight: AppFont.extraBold,
                                    color: AppColors.primaryDark,
                                  ),
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Wrap(
                              spacing: AppSpacing.xs,
                              runSpacing: AppSpacing.xs,
                              children: [
                                AppStatusBadge(
                                  label: product.statusLabel,
                                  tone: productStatusTone(product.status),
                                ),
                                AppStatusBadge(
                                  label: inStock
                                      ? '${'المخزون'.tr}: ${product.totalStock}'
                                      : 'نفد المخزون'.tr,
                                  tone: !inStock
                                      ? BadgeTone.error
                                      : product.totalStock <= 5
                                      ? BadgeTone.warning
                                      : BadgeTone.neutral,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(AppRadii.sm),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                hasRatings
                                    ? Icons.star_rounded
                                    : Icons.star_outline_rounded,
                                size: 18,
                                color: hasRatings
                                    ? const Color(0xFFF59E0B)
                                    : AppColors.textMuted,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      hasRatings
                                          ? product.displayRating
                                                .toStringAsFixed(1)
                                          : '0.0',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: AppFont.extraBold,
                                        color: AppColors.text,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      ratingSummaryLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(AppRadii.sm),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                product.favoritesCount > 0
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                size: 17,
                                color: product.favoritesCount > 0
                                    ? AppColors.error
                                    : AppColors.textMuted,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${product.favoritesCount}',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: AppFont.extraBold,
                                        color: AppColors.text,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      likesSummaryLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: 'تعديل المنتج'.tr,
              onPressed: () => Navigator.of(context).pop('edit'),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              label: product.ratingCount > 0
                  ? '${'عرض تقييمات العملاء'.tr} (${product.ratingCount})'
                  : 'عرض تقييمات العملاء'.tr,
              variant: AppButtonVariant.secondary,
              onPressed: () => Navigator.of(context).pop('reviews'),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (product.status != 'published')
              AppButton(
                label: 'نشر المنتج'.tr,
                variant: AppButtonVariant.secondary,
                onPressed: () => Navigator.of(context).pop('published'),
              ),
            if (product.status == 'published')
              AppButton(
                label: 'إيقاف النشر مؤقتاً'.tr,
                variant: AppButtonVariant.secondary,
                onPressed: () => Navigator.of(context).pop('hidden'),
              ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                backgroundColor: AppColors.errorSoft,
                foregroundColor: AppColors.error,
                side: BorderSide(
                  color: AppColors.error.withValues(alpha: 0.25),
                ),
                minimumSize: const Size(double.infinity, ButtonDesign.height),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(ButtonDesign.radius),
                ),
              ),
              onPressed: AppHaptics.action(
                () => Navigator.of(context).pop('deleted'),
              ),
              child: Text('حذف المنتج'.tr),
            ),
          ],
        ),
      ),
    );

    if (action == null || !context.mounted) return;
    if (action == 'reviews') {
      await _showProductReviewsSheet(context, product);
      return;
    }
    if (action == 'edit') {
      context.push(AppRoutes.shopProductEditPath(product.id));
      return;
    }

    if (action == 'deleted') {
      final confirmed = await AppBottomSheet.show<bool>(
        context: context,
        child: AppBottomSheetScaffold(
          title: 'تأكيد حذف المنتج'.tr,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'هل أنت متأكد من حذف "${product.localizedName}"؟ لن يظهر للعملاء بعد الحذف.'
                    .tr,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.error,
                  foregroundColor: AppPalette.white,
                ),
                onPressed: AppHaptics.action(
                  () => Navigator.of(context).pop(true),
                ),
                child: Text('حذف نهائياً'.tr),
              ),
              const SizedBox(height: AppSpacing.sm),
              AppButton(
                label: 'إلغاء'.tr,
                variant: AppButtonVariant.secondary,
                onPressed: () => Navigator.of(context).pop(false),
              ),
            ],
          ),
        ),
      );
      if (confirmed != true || !context.mounted) return;
    }

    final actions = ref.read(shopCatalogActionProvider.notifier);
    final ok = await actions.setProductStatus(
      productId: product.id,
      status: action,
    );
    if (!context.mounted) return;
    if (!ok) {
      final error = ref.read(shopCatalogActionProvider).error;
      showAppSnackBar(
        context,
        error == null ? 'تعذر التحديث'.tr : actions.errorMessage(error),
        isError: true,
      );
      return;
    }
    showAppSnackBar(context, 'تم تحديث المنتج'.tr);
  }

  @override
  Widget build(BuildContext context) {
    final shopState = ref.watch(myShopProvider);
    final shop = shopState.valueOrNull;
    final awaitingShop = shopState.isLoading && shop == null;
    final filter = ref.watch(shopProductFilterProvider);
    final productsState = awaitingShop
        ? const PaginatedListState<ShopProduct>(isInitialLoading: true)
        : ref.watch(shopProductsPaginatedProvider);
    final shopCategories = ref.watch(shopCategoriesProvider).value ?? const [];
    final busy = ref.watch(shopCatalogActionProvider).isLoading;
    final approved = shop?.visibleStatus == ShopStatus.approved;

    final loadedItems = productsState.items;
    final loadedStatusCounts = <String, int>{};
    var loadedLowStockCount = 0;
    var loadedOutOfStockCount = 0;
    for (final item in loadedItems) {
      loadedStatusCounts[item.status] =
          (loadedStatusCounts[item.status] ?? 0) + 1;
      if (item.totalStock <= 0) {
        loadedOutOfStockCount++;
      } else if (item.totalStock <= 5) {
        loadedLowStockCount++;
      }
    }
    final showLoadedCounts =
        !productsState.isInitialLoading && !productsState.hasMore;
    final loadedCategoryName = filter.categoryId == null
        ? null
        : shopCategories
                  .where((c) => c.id == filter.categoryId)
                  .map((c) => c.name)
                  .firstOrNull ??
              loadedItems
                  .where((i) => i.categoryId == filter.categoryId)
                  .map((i) => i.categoryName)
                  .firstOrNull ??
              filter.categoryId!;
    final showProductsToolbar =
        approved &&
        !(loadedItems.isEmpty &&
            !productsState.isInitialLoading &&
            !filter.hasActiveFilters &&
            !productsState.hasMore);

    return ShopScaffold(
      title: 'المنتجات'.tr,
      showBack: false,
      appBarBottom: !showProductsToolbar
          ? null
          : AppFilterToolbar(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, AppSpacing.xs),
              searchValue: filter.search,
              searchHint: 'ابحث باسم المنتج، التصنيف، اللون...',
              enableSearchHistory: true,
              onSearchChanged: (val) {
                ref.read(shopProductFilterProvider.notifier).state = filter
                    .copyWith(search: val);
              },
              onVoiceIntent: (intent) {
                ref.read(shopProductFilterProvider.notifier).state = intent
                    .applyToShopFilter(filter);
              },
              sortLabel: filter.sort.labelAr,
              isDefaultSort: filter.sort == ProductSortOption.newest,
              onOpenSort: () async {
                final selected = await showAppSortSheet<ProductSortOption>(
                  context: context,
                  current: filter.sort,
                  options: _sortChoices,
                );
                if (selected != null && mounted) {
                  ref.read(shopProductFilterProvider.notifier).state = filter
                      .copyWith(sort: selected);
                }
              },
              onOpenAdvancedFilter: () => _openFilterSheet(loadedItems),
              activeFacetCount: filter.activeFacetCount,
              quickOptions: [
                AppQuickFilterOption(
                  id: 'shop_prod_all',
                  label: 'الكل',
                  count: showLoadedCounts ? loadedItems.length : null,
                  selected:
                      filter.status == null &&
                      filter.stockFilter == StockFilter.all &&
                      filter.sort != ProductSortOption.topRated &&
                      filter.sort != ProductSortOption.mostLiked,
                  onTap: () {
                    ref.read(shopProductFilterProvider.notifier).state = filter
                        .copyWith(
                          clearStatus: true,
                          stockFilter: StockFilter.all,
                          sort: ProductSortOption.newest,
                        );
                  },
                ),
                AppQuickFilterOption(
                  id: 'shop_sort_top_rated',
                  label: ProductSortOption.topRated.labelAr,
                  selected: filter.sort == ProductSortOption.topRated,
                  onTap: () {
                    final same = filter.sort == ProductSortOption.topRated;
                    ref.read(shopProductFilterProvider.notifier).state = filter
                        .copyWith(
                          sort: same
                              ? ProductSortOption.newest
                              : ProductSortOption.topRated,
                        );
                  },
                ),
                AppQuickFilterOption(
                  id: 'shop_sort_most_liked',
                  label: ProductSortOption.mostLiked.labelAr,
                  selected: filter.sort == ProductSortOption.mostLiked,
                  onTap: () {
                    final same = filter.sort == ProductSortOption.mostLiked;
                    ref.read(shopProductFilterProvider.notifier).state = filter
                        .copyWith(
                          sort: same
                              ? ProductSortOption.newest
                              : ProductSortOption.mostLiked,
                        );
                  },
                ),
                for (final st in const ['published', 'draft', 'hidden'])
                  AppQuickFilterOption(
                    id: 'shop_prod_$st',
                    label: _statusLabel(st),
                    count: showLoadedCounts
                        ? (loadedStatusCounts[st] ?? 0)
                        : null,
                    selected: filter.status == st,
                    onTap: () {
                      final same = filter.status == st;
                      ref.read(shopProductFilterProvider.notifier).state = same
                          ? filter.copyWith(clearStatus: true)
                          : filter.copyWith(status: st);
                    },
                  ),
                AppQuickFilterOption(
                  id: 'shop_stock_low',
                  label: StockFilter.lowStock.labelAr,
                  count: showLoadedCounts ? loadedLowStockCount : null,
                  selected: filter.stockFilter == StockFilter.lowStock,
                  onTap: () {
                    final same = filter.stockFilter == StockFilter.lowStock;
                    ref.read(shopProductFilterProvider.notifier).state = filter
                        .copyWith(
                          stockFilter: same
                              ? StockFilter.all
                              : StockFilter.lowStock,
                        );
                  },
                ),
                AppQuickFilterOption(
                  id: 'shop_stock_out',
                  label: StockFilter.outOfStock.labelAr,
                  count: showLoadedCounts ? loadedOutOfStockCount : null,
                  selected: filter.stockFilter == StockFilter.outOfStock,
                  onTap: () {
                    final same = filter.stockFilter == StockFilter.outOfStock;
                    ref.read(shopProductFilterProvider.notifier).state = filter
                        .copyWith(
                          stockFilter: same
                              ? StockFilter.all
                              : StockFilter.outOfStock,
                        );
                  },
                ),
              ],
              activeTags: [
                if (loadedCategoryName != null)
                  AppActiveFilterTag(
                    label: 'التصنيف: $loadedCategoryName'.tr,
                    onRemove: () {
                      ref.read(shopProductFilterProvider.notifier).state =
                          filter.copyWith(clearCategory: true);
                    },
                  ),
                if (filter.stockFilter != StockFilter.all)
                  AppActiveFilterTag(
                    label: filter.stockFilter.labelAr.tr,
                    onRemove: () {
                      ref.read(shopProductFilterProvider.notifier).state =
                          filter.copyWith(stockFilter: StockFilter.all);
                    },
                  ),
                if (filter.minPrice != null || filter.maxPrice != null)
                  AppActiveFilterTag(
                    label: filter.minPrice != null && filter.maxPrice != null
                        ? 'السعر: من ${filter.minPrice!.toStringAsFixed(0)} إلى ${filter.maxPrice!.toStringAsFixed(0)}'
                              .tr
                        : filter.minPrice != null
                        ? 'السعر: من ${filter.minPrice!.toStringAsFixed(0)}'.tr
                        : 'السعر: حتى ${filter.maxPrice!.toStringAsFixed(0)}'
                              .tr,
                    onRemove: () {
                      ref.read(shopProductFilterProvider.notifier).state =
                          filter.copyWith(clearPriceRange: true);
                    },
                  ),
              ],
              totalCount:
                  productsState.totalCount ??
                  (productsState.hasMore ? null : loadedItems.length),
              filteredCount: productsState.isInitialLoading
                  ? null
                  : loadedItems.length,
              hasActiveCustomization: filter.hasActiveFilters,
              showingSimilarFallback: productsState.isSimilarFallback,
              onClearAll: () =>
                  ref.read(shopProductFilterProvider.notifier).state =
                      ShopProductFilterState.empty,
              showCountWhenUnfiltered:
                  !productsState.isInitialLoading &&
                  (productsState.totalCount != null || !productsState.hasMore),
            ),
      body: shopState.hasError && shop == null
          ? AppEmpty(
              icon: AppIcons.error,
              message: ref
                  .read(shopRepositoryProvider)
                  .mapError(shopState.error!),
              actionLabel: 'إعادة المحاولة'.tr,
              onAction: () => ref.invalidate(myShopProvider),
            )
          : !approved && !awaitingShop
          ? ListView(
              padding: AppSpacing.page,
              children: [
                ShopNoticeBanner(
                  title: 'إدارة المنتجات غير مفعّلة بعد'.tr,
                  message:
                      'لا يمكن إضافة أو إدارة المنتجات قبل موافقة الإدارة على متجرك.'
                          .tr,
                  tone: BadgeTone.warning,
                  actionLabel: 'متابعة حالة الطلب'.tr,
                  onAction: () => context.push(AppRoutes.shopStatus),
                ),
              ],
            )
          : productsState.skeletonWhen(
              placeholder: LoadingFixtures.shopProducts,
              error: (error) => ListView(
                padding: AppSpacing.page,
                children: [
                  ShopNoticeBanner(
                    title: 'تعذر تحميل المنتجات'.tr,
                    message: ref
                        .read(shopCatalogRepositoryProvider)
                        .mapError(error),
                    tone: BadgeTone.error,
                    actionLabel: 'إعادة المحاولة'.tr,
                    onAction: ref
                        .read(shopProductsPaginatedProvider.notifier)
                        .refresh,
                  ),
                ],
              ),
              data: (items) {
                if (items.isEmpty &&
                    !productsState.isInitialLoading &&
                    !filter.hasActiveFilters &&
                    !productsState.hasMore) {
                  return ShopCenteredEmptyView(
                    onRefresh: ref
                        .read(shopProductsPaginatedProvider.notifier)
                        .refresh,
                    title: 'لا توجد منتجات في متجرك بعد',
                    message:
                        'ابدأ بإضافة أول منتج مع الصور والمقاسات ليظهر للعملاء في المتجر.',
                  );
                }

                return items.isEmpty && !productsState.isInitialLoading
                    ? AppRefreshIndicator(
                        onRefresh: ref
                            .read(shopProductsPaginatedProvider.notifier)
                            .refresh,
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: AppSpacing.page,
                          children: [
                            AppFilterEmptyState(
                              onReset: () =>
                                  ref
                                          .read(
                                            shopProductFilterProvider.notifier,
                                          )
                                          .state =
                                      ShopProductFilterState.empty,
                            ),
                            if (productsState.hasMore)
                              AppLoadMoreFooter(
                                      isLoadingMore:
                                          productsState.isLoadingMore,
                                      hasMore: productsState.hasMore,
                                      itemsCount: items.length,
                                      loadMoreError:
                                          productsState.loadMoreError,
                                      onLoadMore: ref
                                          .read(
                                            shopProductsPaginatedProvider
                                                .notifier,
                                          )
                                          .loadMore,
                                      useProductGridSkeleton: true,
                                    ),
                                ],
                              ),
                            )
                          : AppRefreshIndicator(
                              onRefresh: ref
                                  .read(shopProductsPaginatedProvider.notifier)
                                  .refresh,
                              child: AppPaginationScrollListener(
                                hasMore: productsState.hasMore,
                    loadMoreError: productsState.loadMoreError,
                                isLoadingMore: productsState.isLoadingMore,
                                onLoadMore: ref
                                    .read(
                                      shopProductsPaginatedProvider.notifier,
                                    )
                                    .loadMore,
                                child: CustomScrollView(
                                  cacheExtent: AppPerformanceProfile
                                      .instance
                                      .listCacheExtent,
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  slivers: [
                                    SliverPadding(
                                      padding: AppSpacing.page,
                                      sliver: SliverGrid(
                                        gridDelegate:
                                            ShopProductManageGridDelegate(
                                              textScale:
                                                  MediaQuery.textScalerOf(
                                                    context,
                                                  ).scale(14) /
                                                  14,
                                            ),
                                        delegate: SliverChildBuilderDelegate((
                                          context,
                                          index,
                                        ) {
                                          final item = items[index];
                                          return ShopProductManageCard(
                                            product: item,
                                            onTap: busy
                                                ? null
                                                : () => _manage(
                                                    context,
                                                    ref,
                                                    item,
                                                  ),
                                          );
                                        }, childCount: items.length),
                                      ),
                                    ),
                                    if (!productsState.isInitialLoading)
                                      SliverToBoxAdapter(
                                        child: AppLoadMoreFooter(
                                          isLoadingMore:
                                              productsState.isLoadingMore,
                                          hasMore: productsState.hasMore,
                                          itemsCount: items.length,
                                          loadMoreError:
                                              productsState.loadMoreError,
                                          onLoadMore: ref
                                              .read(
                                                shopProductsPaginatedProvider
                                                    .notifier,
                                              )
                                              .loadMore,
                                          useProductGridSkeleton: true,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
              },
            ),
      bottom: approved
          ? AppButton(
              label: 'إضافة منتج'.tr,
              isLoading: busy,
              onPressed: () => context.push(AppRoutes.shopProductForm),
            )
          : null,
    );
  }
}

class _ShopProductReviewsSheet extends ConsumerWidget {
  const _ShopProductReviewsSheet({required this.product});

  final ShopProduct product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reviewsAsync = ref.watch(shopProductReviewsProvider(product.id));
    final screenHeight = MediaQuery.sizeOf(context).height;
    final isEn = AppLang.isEn;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: screenHeight * 0.82),
      child: AppBottomSheetScaffold(
        title: 'تقييمات العملاء'.tr,
        child: reviewsAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
          ),
          error: (_, _) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: AppEmpty(
              title: 'تعذر تحميل التقييمات'.tr,
              message: product.localizedName,
              icon: AppIcons.error,
              actionLabel: 'إعادة المحاولة'.tr,
              onAction: () =>
                  ref.invalidate(shopProductReviewsProvider(product.id)),
            ),
          ),
          data: (reviews) {
            final counts = <int, int>{5: 0, 4: 0, 3: 0, 2: 0, 1: 0};
            for (final r in reviews) {
              final s = r.rating.clamp(1, 5);
              counts[s] = (counts[s] ?? 0) + 1;
            }
            final total = reviews.isNotEmpty
                ? reviews.length
                : product.ratingCount;
            final double avg = reviews.isNotEmpty
                ? reviews.fold<int>(0, (acc, r) => acc + r.rating.clamp(1, 5)) /
                      reviews.length
                : product.displayRating;
            final countLabel = total == 0
                ? 'بدون تقييم'.tr
                : isEn
                ? '$total ${total == 1 ? 'review' : 'reviews'}'
                : (total == 1 ? 'تقييم واحد' : '$total تقييم');
            final likesLabel = isEn
                ? '${product.favoritesCount} ${product.favoritesCount == 1 ? 'like' : 'likes'}'
                : '${product.favoritesCount} ${'إعجاب'.tr}';

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  product.localizedName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: AppFont.semiBold,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppRadii.md),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Text(
                            avg.toStringAsFixed(1),
                            style: TextStyle(
                              fontSize: 36,
                              fontWeight: FontWeight.w900,
                              color: AppColors.text,
                              height: 1.0,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: List.generate(5, (i) {
                                    final starIndex = i + 1;
                                    final icon = avg >= starIndex - 0.25
                                        ? Icons.star_rounded
                                        : avg >= starIndex - 0.75
                                        ? Icons.star_half_rounded
                                        : Icons.star_outline_rounded;
                                    return Icon(
                                      icon,
                                      size: 18,
                                      color: avg >= starIndex - 0.75
                                          ? const Color(0xFFF59E0B)
                                          : AppColors.border,
                                    );
                                  }),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  countLabel,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                    fontWeight: AppFont.medium,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(
                                AppRadii.pill,
                              ),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  product.favoritesCount > 0
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  size: 14,
                                  color: product.favoritesCount > 0
                                      ? AppColors.error
                                      : AppColors.textMuted,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  likesLabel,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: AppFont.bold,
                                    color: AppColors.text,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      for (var star = 5; star >= 1; star--) ...[
                        _ShopStarDistributionBar(
                          star: star,
                          count: counts[star] ?? 0,
                          fraction: total > 0
                              ? ((counts[star] ?? 0) / total).clamp(0.0, 1.0)
                              : 0.0,
                        ),
                        if (star > 1) const SizedBox(height: 6),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                if (reviews.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Column(
                      children: [
                        Icon(
                          Icons.rate_review_outlined,
                          size: 32,
                          color: AppColors.textMuted,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'لا توجد تقييمات لهذا المنتج بعد'.tr,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(fontWeight: AppFont.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'سيظهر هنا رأي العملاء فور تقييم هذا المنتج'.tr,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: reviews.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.sm),
                      itemBuilder: (context, index) {
                        return _ShopCustomerReviewCard(review: reviews[index]);
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ShopStarDistributionBar extends StatelessWidget {
  const _ShopStarDistributionBar({
    required this.star,
    required this.count,
    required this.fraction,
  });

  final int star;
  final int count;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 24,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$star',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: AppFont.bold,
                  color: AppColors.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 2),
              const Icon(
                Icons.star_rounded,
                size: 11,
                color: Color(0xFFF59E0B),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: Container(
              height: 6,
              color: AppColors.border.withValues(alpha: 0.45),
              alignment: AlignmentDirectional.centerStart,
              child: FractionallySizedBox(
                widthFactor: fraction,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 26,
          child: Text(
            '$count',
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 11,
              fontWeight: AppFont.semiBold,
              color: AppColors.textMuted,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _ShopCustomerReviewCard extends StatelessWidget {
  const _ShopCustomerReviewCard({required this.review});

  final ProductReview review;

  static String _formatDate(DateTime raw) {
    final local = raw.toLocal();
    final now = DateTime.now();
    final diff = now.difference(local);
    if (diff.inMinutes < 1) return AppLang.isEn ? 'Just now' : 'الآن';
    if (diff.inHours < 1) {
      return AppLang.isEn ? '${diff.inMinutes}m ago' : 'منذ ${diff.inMinutes} د';
    }
    if (diff.inDays < 1) {
      return AppLang.isEn ? '${diff.inHours}h ago' : 'منذ ${diff.inHours} س';
    }
    if (diff.inDays == 1) return AppLang.isEn ? 'Yesterday' : 'أمس';
    if (diff.inDays < 7) {
      return AppLang.isEn ? '${diff.inDays}d ago' : 'منذ ${diff.inDays} أيام';
    }
    final d = local.day.toString().padLeft(2, '0');
    final m = local.month.toString().padLeft(2, '0');
    return '$d/$m/${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    final comment = review.comment?.trim();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  review.customerName.trim().isEmpty
                      ? 'عميل'.tr
                      : review.customerName.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: AppFont.bold,
                    color: AppColors.text,
                  ),
                ),
              ),
              Text(
                _formatDate(review.createdAt),
                style: TextStyle(fontSize: 11, color: AppColors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: List.generate(5, (i) {
              final filled = i < review.rating;
              return Icon(
                filled ? Icons.star_rounded : Icons.star_outline_rounded,
                size: 14,
                color: filled ? const Color(0xFFF59E0B) : AppColors.border,
              );
            }),
          ),
          if (comment != null && comment.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              comment,
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
