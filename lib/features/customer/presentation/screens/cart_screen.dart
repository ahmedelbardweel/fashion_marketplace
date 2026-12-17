import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_design.dart';
import '../../../../core/widgets/app_bar_circle_button.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../../core/widgets/curved_bar_surface.dart';
import '../../../../core/widgets/product_spotlight_stage.dart';
import '../../../../router/routes.dart';
import '../../domain/models/cart_item.dart';
import '../../domain/models/customer_shop.dart';
import '../providers/customer_providers.dart';
import '../widgets/customer_shell.dart';

class CartScreen extends ConsumerWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cartItems = ref.watch(cartProvider);
    final cartNotifier = ref.read(cartProvider.notifier);
    final shops =
        ref.watch(customerShopsProvider).asData?.value ??
        const <CustomerShop>[];
    final shopById = <String, CustomerShop>{for (final s in shops) s.id: s};
    final itemsByShop = cartNotifier.itemsByShop;
    final shopsCount = itemsByShop.length;
    final subtotal = cartNotifier.totalAmount;
    final estimatedDelivery = itemsByShop.keys.fold<double>(
      0.0,
      (sum, shopId) => sum + (shopById[shopId]?.deliveryFee ?? 0.0),
    );
    final estimatedTotal = subtotal + estimatedDelivery;

    return CustomerScaffold(
      title: 'سلة المشتريات'.tr,
      showBottomNav: false,
      actions: [
        if (cartItems.isNotEmpty)
          AppBarCircleButton(
            tooltip: 'تفريغ'.tr,
            icon: AppIcons.delete,
            onTap: () {
              AppHaptics.heavy();
              cartNotifier.clearCart();
            },
          ),
      ],
      bottomNavigationBar: cartItems.isEmpty
          ? null
          : CurvedBarSurface(
              edge: CurvedBarEdge.top,
              radius: BottomNavDesign.topRadius,
              backgroundColor: CartDesign.summaryBackground,
              borderColor: CartDesign.summaryBorder,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    14,
                    AppSpacing.md,
                    AppSpacing.md,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'المجموع الفرعي'.tr,
                            style: TextStyle(color: CartDesign.summaryLabel),
                          ),
                          Text(
                            AppFormat.price(subtotal),
                            style: TextStyle(
                              fontWeight: AppFont.semiBold,
                              color: AppColors.text,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              shopsCount > 1
                                  ? (AppLang.isEn
                                        ? 'Delivery ($shopsCount shops)'
                                        : 'التوصيل ($shopsCount متاجر)')
                                  : 'التوصيل'.tr,
                              style: TextStyle(color: CartDesign.summaryLabel),
                            ),
                          ),
                          Text(
                            estimatedDelivery > 0
                                ? AppFormat.price(estimatedDelivery)
                                : 'مجاناً'.tr,
                            style: TextStyle(
                              color: estimatedDelivery > 0
                                  ? AppColors.text
                                  : AppColors.success,
                              fontWeight: AppFont.bold,
                            ),
                          ),
                        ],
                      ),
                      if (estimatedDelivery > 0) ...[
                        const SizedBox(height: 2),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            shopsCount > 1
                                ? 'يمكنك اختيار التوصيل أو الاستلام لكل محل في الخطوة التالية.'
                                      .tr
                                : 'يمكنك اختيار الاستلام الشخصي (مجاناً) في الخطوة التالية.'
                                      .tr,
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                      ],
                      const Divider(height: AppSpacing.lg),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'الإجمالي النهائي'.tr,
                            style: TextStyle(
                              fontSize: CartDesign.totalSize,
                              fontWeight: CartDesign.totalWeight,
                              color: AppColors.text,
                            ),
                          ),
                          Text(
                            AppFormat.price(estimatedTotal),
                            style: TextStyle(
                              fontSize: CartDesign.totalSize,
                              fontWeight: CartDesign.totalWeight,
                              color: AppColors.text,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppButton(
                        label: 'إتمام الشراء (${cartItems.length})'.tr,
                        onPressed: () =>
                            context.push(AppRoutes.customerCheckout),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      body: AppRefreshIndicator(
        onRefresh: cartNotifier.loadFromRemote,
        child: cartItems.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  SizedBox(
                    height: MediaQuery.sizeOf(context).height * 0.65,
                    child: AppEmpty(
                      icon: AppIcons.bag,
                      title: 'سلة المشتريات فارغة'.tr,
                      message:
                          'تصفح أحدث الأزياء وأضف القطع المفضلة إلى سلتك'.tr,
                    ),
                  ),
                ],
              )
            : GridView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(AppSpacing.md),
                gridDelegate: _CartGridDelegate(
                  textScale: MediaQuery.textScalerOf(context).scale(1),
                ),
                itemCount: cartItems.length,
                itemBuilder: (context, index) {
                  final item = cartItems[index];
                  return _CartProductCard(
                    item: item,
                    onTap: () => context.push(
                      AppRoutes.customerProductDetailsPath(item.productId),
                    ),
                    onRemove: () {
                      AppHaptics.medium();
                      cartNotifier.removeItem(item.id);
                    },
                    onDecrement: () {
                      if (item.quantity == 1) {
                        AppHaptics.medium();
                      } else {
                        AppHaptics.selection();
                      }
                      cartNotifier.updateQuantity(item.id, item.quantity - 1);
                    },
                    onIncrement: () {
                      if (item.quantity >= item.maxStock) {
                        AppHaptics.warning();
                        return;
                      }
                      AppHaptics.selection();
                      cartNotifier.updateQuantity(item.id, item.quantity + 1);
                    },
                  );
                },
              ),
      ),
    );
  }
}

class _CartGridDelegate extends SliverGridDelegate {
  const _CartGridDelegate({this.textScale = 1});
  final double textScale;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final width = constraints.crossAxisExtent;
    final count = width < 280
        ? 1
        : (width / ProductGridDesign.minCardWidth).floor().clamp(
            ProductGridDesign.minColumns,
            ProductGridDesign.maxColumns,
          );
    final cardWidth =
        (width - (count - 1) * ProductGridDesign.crossSpacing) / count;
    final imageHeight = cardWidth / ProductCardDesign.imageAspectRatio;
    final footerHeight = 78.0 + (textScale - 1) * 18;

    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: count,
      crossAxisSpacing: ProductGridDesign.crossSpacing,
      mainAxisSpacing: ProductGridDesign.mainSpacing,
      mainAxisExtent: imageHeight + footerHeight,
    ).getLayout(constraints);
  }

  @override
  bool shouldRelayout(covariant _CartGridDelegate oldDelegate) =>
      textScale != oldDelegate.textScale;
}

class _CartProductCard extends StatelessWidget {
  const _CartProductCard({
    required this.item,
    required this.onTap,
    required this.onRemove,
    required this.onDecrement,
    required this.onIncrement,
  });

  final CartItem item;
  final VoidCallback onTap;
  final VoidCallback onRemove;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;

  @override
  Widget build(BuildContext context) {
    final imageRadius = BorderRadius.circular(ProductCardDesign.imageRadius);

    return RepaintBoundary(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1) Portrait Product Image Stage + Floating Remove Circle
          Expanded(
            child: GestureDetector(
              onTap: AppHaptics.action(onTap),
              behavior: HitTestBehavior.opaque,
              child: Container(
                decoration: BoxDecoration(
                  color: ProductCardDesign.imageBackground,
                  gradient: ProductDetailsDesign.studioGradient,
                  borderRadius: imageRadius,
                  border: Border.all(
                    color: ProductCardDesign.imageBorderColor,
                    width: ProductCardDesign.imageBorderWidth,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (item.imagePath != null && item.imagePath!.isNotEmpty)
                      ProductSpotlightStage(
                        imageUrl: item.imagePath,
                        fixtureScale: 0.88,
                        shadowBuilder: (_) => AppNetworkImage(
                          item.imagePath!,
                          fit: ProductCardDesign.imageFit,
                          alignment: Alignment.center,
                          contentPadding: ProductCardDesign.imageInnerPadding,
                          width: double.infinity,
                          height: double.infinity,
                          cacheWidth: 96,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                        child: AppNetworkImage(
                          item.imagePath!,
                          fit: ProductCardDesign.imageFit,
                          alignment: Alignment.center,
                          contentPadding: ProductCardDesign.imageInnerPadding,
                          width: double.infinity,
                          height: double.infinity,
                          cacheWidth: 420,
                          errorBuilder: (_, _, _) => Center(
                            child: Icon(
                              AppIcons.garment,
                              size: 28,
                              color: ProductCardDesign.placeholderIcon,
                            ),
                          ),
                        ),
                      )
                    else
                      Center(
                        child: Icon(
                          AppIcons.garment,
                          size: 32,
                          color: ProductCardDesign.placeholderIcon,
                        ),
                      ),

                    // Floating Remove Circle matching ProductGridCard's favorite button
                    Align(
                      alignment: ProductCardDesign.favoriteAlignment,
                      child: Padding(
                        padding: const EdgeInsets.all(
                          ProductCardDesign.favoriteInset,
                        ),
                        child: GestureDetector(
                          onTap: AppHaptics.action(onRemove),
                          behavior: HitTestBehavior.opaque,
                          child: Container(
                            width: ProductCardDesign.favoriteSize,
                            height: ProductCardDesign.favoriteSize,
                            decoration: BoxDecoration(
                              color: ProductCardDesign.favoriteBackground,
                              shape: BoxShape.circle,
                              boxShadow: ProductCardDesign.favoriteShadow,
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              AppIcons.delete,
                              size: ProductCardDesign.favoriteIconSize,
                              color: CartDesign.removeIcon,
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

          const SizedBox(height: 6),

          // 2) Title + Variant/Shop Meta
          GestureDetector(
            onTap: AppHaptics.action(onTap),
            behavior: HitTestBehavior.opaque,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.productName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: CartDesign.itemTitleWeight,
                    color: AppColors.text,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${item.shopName} · ${item.variantDescription}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: CartDesign.itemMetaColor,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 6),

          // 3) Price + Compact Pill Quantity Stepper
          SizedBox(
            height: 30,
            child: Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      AppFormat.price(item.totalPrice),
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: ProductCardDesign.priceSize,
                        fontWeight: ProductCardDesign.priceWeight,
                        color: ProductCardDesign.priceColor,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  height: 30,
                  decoration: BoxDecoration(
                    color: CartDesign.stepperBackground,
                    borderRadius: BorderRadius.circular(
                      CartDesign.stepperRadius,
                    ),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        onTap: AppHaptics.action(onDecrement),
                        borderRadius: BorderRadius.circular(
                          CartDesign.stepperRadius,
                        ),
                        child: SizedBox(
                          width: 26,
                          height: 30,
                          child: Icon(
                            AppIcons.remove,
                            size: 14,
                            color: AppColors.icon,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          '${item.quantity}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: AppFont.bold,
                            color: AppColors.text,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: AppHaptics.action(onIncrement),
                        borderRadius: BorderRadius.circular(
                          CartDesign.stepperRadius,
                        ),
                        child: SizedBox(
                          width: 26,
                          height: 30,
                          child: Icon(
                            AppIcons.add,
                            size: 14,
                            color: AppColors.icon,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
