import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/network/network_guard.dart';
import '../../../../core/theme/app_design.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_pagination_footer.dart';
import '../../../../core/widgets/product_grid_card.dart';
import '../../../../core/widgets/product_grid_skeleton.dart';
import '../../../../router/routes.dart';
import '../../domain/models/customer_product.dart';
import '../providers/customer_providers.dart';
import 'product_cart_sheet.dart';

class RelatedProductsSection extends ConsumerWidget {
  const RelatedProductsSection({
    super.key,
    required this.productId,
    required this.categoryId,
    required this.onToggleFavorite,
  });
  final String productId;
  final String? categoryId;
  final Future<void> Function(CustomerProduct) onToggleFavorite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final category = categoryId;
    if (category == null || category.isEmpty) return const SizedBox.shrink();
    final provider = relatedProductsProvider((
      categoryId: category,
      productId: productId,
    ));
    final state = ref.watch(provider);
    final notifier = ref.read(provider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSectionHeader(
          padding: EdgeInsets.zero,
          title: 'منتجات من نفس التصنيف'.tr,
        ),
        const SizedBox(height: AppSpacing.sm),
        if (state.isInitialLoading && state.items.isEmpty)
          const ProductGridSkeleton()
        else if (state.initialError != null && state.items.isEmpty)
          AppEmpty(
            icon: AppIcons.error,
            message: AppErrorMapper.message(
              state.initialError!,
              fallback: 'تعذر تحميل المنتجات',
            ),
            actionLabel: 'إعادة المحاولة'.tr,
            onAction: notifier.refresh,
          )
        else if (state.items.isEmpty)
          Text(
            'لا توجد منتجات أخرى في هذا التصنيف'.tr,
            textAlign: TextAlign.center,
          )
        else ...[
          GridView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: ProductGridDelegate(
              textScale: MediaQuery.textScalerOf(context).scale(14) / 14,
            ),
            itemCount: state.items.length,
            itemBuilder: (context, index) {
              final product = state.items[index];
              return ProductGridCard(
                productId: product.id,
                imageUrl: product.coverImage,
                imageUrls: product.galleryImages,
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
                onToggleFavorite: () => onToggleFavorite(product),
                onAddToCart: () => showProductCartSheet(context, product.id),
                onTap: () => context.push(
                  AppRoutes.customerProductDetailsPath(product.id),
                ),
              );
            },
          ),
          AppLoadMoreFooter(
            isLoadingMore: state.isLoadingMore,
            hasMore: state.hasMore,
            itemsCount: state.items.length,
            loadMoreError: state.loadMoreError,
            onLoadMore: notifier.loadMore,
            useProductGridSkeleton: true,
          ),
        ],
      ],
    );
  }
}
