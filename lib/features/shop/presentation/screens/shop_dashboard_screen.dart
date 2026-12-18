import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_design.dart';
import '../../../../core/widgets/app_bar_circle_button.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../../core/widgets/auto_hide_bars_scaffold.dart';
import '../../../../core/widgets/loading_fixtures.dart';
import '../../../../core/widgets/promo_banner_carousel.dart';
import '../../../../router/routes.dart';
import '../../../auth/domain/models/app_user.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../domain/models/shop.dart';
import '../providers/shop_catalog_providers.dart';
import '../providers/shop_providers.dart';
import '../widgets/shop_components.dart';
import '../widgets/shop_quick_action_sheets.dart';
import '../widgets/shop_shell.dart';

class ShopDashboardScreen extends ConsumerWidget {
  const ShopDashboardScreen({super.key});

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shopAsync = ref.watch(myShopProvider);
    final statsAsync = ref.watch(shopStatsProvider);
    final ordersAsync = ref.watch(shopOrdersProvider);
    final bannersAsync = ref.watch(shopBannersProvider);
    final currentUser = ref.watch(authControllerProvider).user;
    final busy = ref.watch(shopCatalogActionProvider).isLoading;

    final shop = shopAsync.valueOrNull;
    final awaitingShop = shopAsync.isLoading && !shopAsync.hasValue;
    final approved = shop?.visibleStatus == ShopStatus.approved;
    final activeBanners =
        bannersAsync.asData?.value
            .where((b) => b.isApproved && b.isActive)
            .toList() ??
        const [];
    final hasHeroBanner = approved && activeBanners.isNotEmpty;
    final heroTopBarHeight =
        MediaQuery.paddingOf(context).top + AppBarDesign.height;

    Future<void> handleRefresh() async {
      await Future.wait([
        ref.refresh(myShopProvider.future),
        ref.refresh(shopStatsProvider.future),
        if (approved) ref.refresh(shopOrdersProvider.future),
        if (approved) ref.refresh(shopBannersProvider.future),
        ref.refresh(shopNotificationsProvider.future),
      ]);
    }

    return ShopScaffold(
      title: 'لوحة المحل'.tr,
      titleWidget: _ShopGreetingHeader(shop: shop, user: currentUser),
      showBack: false,
      extendBodyUnderTopCorners: !hasHeroBanner,
      extendBodyBehindTopBar: hasHeroBanner,
      actions: [
        if (approved)
          AppBarCircleButton(
            tooltip: 'تقييمات وإعجابات المتجر'.tr,
            icon: AppIcons.star,
            onTap: () => showShopQuickRatingsSheet(context, ref),
          ),
      ],
      body: shopAsync.hasError && !shopAsync.hasValue
          ? AppEmpty(
              icon: AppIcons.error,
              message: ref.read(shopRepositoryProvider).mapError(shopAsync.error!),
              actionLabel: 'إعادة المحاولة'.tr,
              onAction: () => ref.invalidate(myShopProvider),
            )
          : AppRefreshIndicator(
              inlineSlot: hasHeroBanner,
              edgeOffset: hasHeroBanner ? 0 : AppBarDesign.bottomRadius,
              onRefresh: handleRefresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: AppSpacing.withBottomClearance(context),
                children: [
                  // 1) Full-bleed Hero Banner behind Top Bar (identical to Customer Home)
                  if (approved)
                    bannersAsync.skeletonWhen(
                      onRetry: () => ref.invalidate(shopBannersProvider),
                      placeholder: LoadingFixtures.banners,
                      skipLoadingOnReload: true,
                      error: (_, _) => const SizedBox.shrink(),
                      data: (banners) {
                        final visible = banners
                            .where((b) => b.isApproved && b.isActive)
                            .toList();
                        if (visible.isEmpty) {
                          return const SizedBox(
                            height: AppBarDesign.bottomRadius,
                          );
                        }
                        return PromoBannerCarousel(
                          banners: visible,
                          topOverlap: hasHeroBanner
                              ? heroTopBarHeight
                              : AppBarDesign.bottomRadius,
                          onBannerTap: (_) => context.go(AppRoutes.shopBanners),
                        );
                      },
                    )
                  else
                    const SizedBox(height: AppBarDesign.bottomRadius),

                  if (hasHeroBanner) const AppRefreshInlineSlot(),

                  // 2) Top Instant Shop Actions Strip (exact CategoryDepartmentGrid design —
                  //    every button executes a direct 1-tap action right from the Dashboard!)
                  if (approved && shop != null)
                    _ShopQuickActionsStrip(
                      canAddProduct: !shop.isSubscriptionExpired,
                      onAddProduct: () =>
                          context.push(AppRoutes.shopProductForm),
                      onAddOffer: () => showShopQuickOfferSheet(context, ref),
                      onAddBanner: () =>
                          showShopQuickBannerEditor(context, ref),
                      onSendNotification: () =>
                          showShopQuickSendNotificationSheet(context, ref),
                      onDeliveryFee: () =>
                          showShopQuickDeliveryFeeSheet(context, ref, shop),
                      onOpenSales: () => context.push(AppRoutes.shopSales),
                    ),

                  Padding(
                    padding: AppSpacing.page,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!awaitingShop && shop != null && !approved) ...[
                          _buildApprovalBanner(context, shop),
                          const SizedBox(height: AppSpacing.md),
                        ] else if (!awaitingShop &&
                            shop != null &&
                            approved &&
                            shop.isSubscriptionExpired) ...[
                          ShopNoticeBanner(
                            title: 'انتهت مدة اشتراك متجرك'.tr,
                            message:
                                'تم إيقاف نشر المنتجات الجديدة مؤقتاً حتى تجديد الاشتراك وإرسال إشعار التحويل.'
                                    .tr,
                            tone: BadgeTone.error,
                            actionLabel: 'تجديد الاشتراك الآن'.tr,
                            onAction: () => context.push(AppRoutes.shopSales),
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ] else if (!awaitingShop &&
                            shop != null &&
                            approved &&
                            shop.isSubscriptionActive &&
                            shop.subscriptionDaysRemaining > 0 &&
                            shop.subscriptionDaysRemaining <= 5) ...[
                          ShopNoticeBanner(
                            title: 'اقترب موعد تجديد اشتراكك'.tr,
                            message: AppLang.isEn
                                ? '${shop.subscriptionDaysRemaining} days remaining in your subscription. Renew early to keep publishing.'
                                : 'متبقي ${shop.subscriptionDaysRemaining} أيام على انتهاء اشتراكك. يمكنك التجديد مبكراً دون انقطاع.',
                            tone: BadgeTone.warning,
                            actionLabel: 'تجديد الاشتراك'.tr,
                            onAction: () => context.push(AppRoutes.shopSales),
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],

                        // 3) 3-Per-Row Uniform Monochrome KPI Grid (Today + Overall + Catalog)
                        statsAsync.skeletonWhen(
                          onRetry: () => ref.invalidate(shopStatsProvider),
                          placeholder: LoadingFixtures.shopStats,
                          skipLoadingOnReload: true,
                          error: (_, _) => ShopNoticeBanner(
                            title: 'تعذر تحميل الإحصائيات',
                            message: 'اسحب للأسفل لتحديث بيانات المتجر.',
                            tone: BadgeTone.error,
                          ),
                          data: (stats) {
                            final allOrders =
                                ordersAsync.valueOrNull ?? const [];
                            final now = DateTime.now();
                            final todayList = allOrders
                                .where(
                                  (o) => _isSameDay(o.createdAt.toLocal(), now),
                                )
                                .toList();
                            final todaySales = todayList
                                .where((o) => o.status != 'cancelled')
                                .fold<double>(0, (sum, o) => sum + o.total);
                            final deliveredCount = allOrders
                                .where((o) => o.status == 'delivered')
                                .length;

                            const gridGap = 10.0;

                            return Column(
                              children: [
                                // Row 1: Today & Pending
                                Row(
                                  children: [
                                    Expanded(
                                      child: _ShopCompactStatTile(
                                        icon: AppIcons.wallet,
                                        label: 'مبيعات اليوم'.tr,
                                        value: AppFormat.price(todaySales),
                                        onTap: () =>
                                            context.push(AppRoutes.shopSales),
                                      ),
                                    ),
                                    const SizedBox(width: gridGap),
                                    Expanded(
                                      child: _ShopCompactStatTile(
                                        icon: AppIcons.orders,
                                        label: 'طلبات اليوم'.tr,
                                        value: '${todayList.length}',
                                        onTap: () =>
                                            context.go(AppRoutes.shopOrders),
                                      ),
                                    ),
                                    const SizedBox(width: gridGap),
                                    Expanded(
                                      child: _ShopCompactStatTile(
                                        icon: IconsaxPlusLinear.clock,
                                        label: 'طلبات معلّقة'.tr,
                                        value: '${stats.pendingOrders}',
                                        onTap: () =>
                                            context.go(AppRoutes.shopOrders),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: gridGap),
                                // Row 2: Overall Performance
                                Row(
                                  children: [
                                    Expanded(
                                      child: _ShopCompactStatTile(
                                        icon: AppIcons.dashboard,
                                        label: 'إجمالي المبيعات'.tr,
                                        value: AppFormat.price(
                                          stats.salesTotal,
                                        ),
                                        onTap: () =>
                                            context.push(AppRoutes.shopSales),
                                      ),
                                    ),
                                    const SizedBox(width: gridGap),
                                    Expanded(
                                      child: _ShopCompactStatTile(
                                        icon: AppIcons.checkCircle,
                                        label: 'إجمالي الطلبات'.tr,
                                        value: '${stats.orders}',
                                        onTap: () =>
                                            context.go(AppRoutes.shopOrders),
                                      ),
                                    ),
                                    const SizedBox(width: gridGap),
                                    Expanded(
                                      child: _ShopCompactStatTile(
                                        icon: AppIcons.verified,
                                        label: 'طلبات مكتملة'.tr,
                                        value: '$deliveredCount',
                                        onTap: () =>
                                            context.go(AppRoutes.shopOrders),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: gridGap),
                                // Row 3: Catalog & Inventory
                                Row(
                                  children: [
                                    Expanded(
                                      child: _ShopCompactStatTile(
                                        icon: AppIcons.garment,
                                        label: 'كل المنتجات'.tr,
                                        value: '${stats.products}',
                                        onTap: () =>
                                            context.go(AppRoutes.shopProducts),
                                      ),
                                    ),
                                    const SizedBox(width: gridGap),
                                    Expanded(
                                      child: _ShopCompactStatTile(
                                        icon: AppIcons.eye,
                                        label: 'المنشورة'.tr,
                                        value: '${stats.publishedProducts}',
                                        onTap: () =>
                                            context.go(AppRoutes.shopProducts),
                                      ),
                                    ),
                                    const SizedBox(width: gridGap),
                                    Expanded(
                                      child: _ShopCompactStatTile(
                                        icon: AppIcons.inbox,
                                        label: 'قطع المخزون'.tr,
                                        value: '${stats.stockUnits}',
                                        onTap: () =>
                                            context.go(AppRoutes.shopProducts),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            );
                          },
                        ),

                        // 4) Today's Orders
                        if (approved) ...[
                          const SizedBox(height: AppSpacing.lg),
                          AppSectionHeader(
                            title: 'طلبات اليوم'.tr,
                            actionLabel: 'عرض الكل'.tr,
                            onAction: () => context.go(AppRoutes.shopOrders),
                            padding: EdgeInsets.zero,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          ordersAsync.skeletonWhen(
                            onRetry: () => ref.invalidate(shopOrdersProvider),
                            placeholder: LoadingFixtures.shopOrders,
                            skipLoadingOnReload: true,
                            error: (_, _) => ShopNoticeBanner(
                              title: 'تعذر تحميل الطلبات',
                              message: 'افتح صفحة الطلبات لإعادة المحاولة.',
                              tone: BadgeTone.error,
                              actionLabel: 'الطلبات',
                              onAction: () => context.go(AppRoutes.shopOrders),
                            ),
                            data: (orders) {
                              final now = DateTime.now();
                              final todayOrders =
                                  orders
                                      .where(
                                        (o) => _isSameDay(
                                          o.createdAt.toLocal(),
                                          now,
                                        ),
                                      )
                                      .toList()
                                    ..sort(
                                      (a, b) =>
                                          b.createdAt.compareTo(a.createdAt),
                                    );

                              if (todayOrders.isEmpty) {
                                return const ShopEmptyState(
                                  icon: AppIcons.orders,
                                  title: 'لا توجد طلبات اليوم',
                                  message:
                                      'ستظهر هنا جميع طلبات اليوم منذ بداية الدوام وحتى نهاية اليوم.',
                                );
                              }

                              final todayTotal = todayOrders.fold<double>(
                                0,
                                (sum, o) => sum + o.total,
                              );

                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  ShopKpiCard(
                                    icon: AppIcons.wallet,
                                    label:
                                        '${'إجمالي اليوم'.tr} (${todayOrders.length})',
                                    value: AppFormat.price(todayTotal),
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                  for (final order in todayOrders)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: AppSpacing.sm,
                                      ),
                                      child: ShopOrderCard(
                                        order: order,
                                        onTap: busy
                                            ? null
                                            : () => context.push(
                                                AppRoutes.shopOrderDetailsPath(
                                                  order.id,
                                                ),
                                              ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ],
                        const SizedBox(height: AppSpacing.md),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildApprovalBanner(BuildContext context, Shop shop) {
    switch (shop.visibleStatus) {
      case ShopStatus.draft:
        return ShopNoticeBanner(
          title: 'أكمل ملف متجرك للبدء',
          message:
              'استكمل بيانات المتجر وأرسل طلب الانضمام لتتمكن من نشر منتجاتك واستقبال الطلبات.',
          tone: BadgeTone.primary,
          actionLabel: 'استكمال البيانات',
          onAction: () => context.push(AppRoutes.shopCompleteProfile),
        );
      case ShopStatus.pending:
        return ShopNoticeBanner(
          title: 'طلبك قيد المراجعة',
          message:
              'تقوم الإدارة بمراجعة بيانات متجرك حالياً. ستتمكن من البيع فور الموافقة.',
          tone: BadgeTone.warning,
          actionLabel: 'متابعة الحالة',
          onAction: () => context.push(AppRoutes.shopStatus),
        );
      case ShopStatus.rejected:
        return ShopNoticeBanner(
          title: 'يحتاج طلبك إلى تعديل',
          message:
              shop.visibleRejectionReason ??
              'يرجى مراجعة بيانات المتجر وتحديثها ثم إعادة التقديم.',
          tone: BadgeTone.error,
          actionLabel: 'تعديل وإعادة التقديم',
          onAction: () => context.push(AppRoutes.shopCompleteProfile),
        );
      case ShopStatus.suspended:
        return ShopNoticeBanner(
          title: 'المتجر موقوف مؤقتاً',
          message: 'يرجى التواصل مع الإدارة لمراجعة حالة المتجر.',
          tone: BadgeTone.error,
          actionLabel: 'عرض الحالة',
          onAction: () => context.push(AppRoutes.shopStatus),
        );
      case ShopStatus.approved:
        return const SizedBox.shrink();
    }
  }
}

/// Organized top strip of 1-tap INSTANT shop actions styled identically to
/// Customer Home's `CategoryDepartmentGrid` (uniform rounded tiles, identical
/// height/radius/spacing/colors/typography).
class _ShopQuickActionsStrip extends StatelessWidget {
  const _ShopQuickActionsStrip({
    required this.canAddProduct,
    required this.onAddProduct,
    required this.onAddOffer,
    required this.onAddBanner,
    required this.onSendNotification,
    required this.onDeliveryFee,
    required this.onOpenSales,
  });

  final bool canAddProduct;
  final VoidCallback onAddProduct;
  final VoidCallback onAddOffer;
  final VoidCallback onAddBanner;
  final VoidCallback onSendNotification;
  final VoidCallback onDeliveryFee;
  final VoidCallback onOpenSales;

  @override
  Widget build(BuildContext context) {
    final items = <({IconData icon, String label, VoidCallback onTap})>[
      if (canAddProduct)
        (
          icon: AppIcons.add,
          label: 'إضافة منتج'.tr,
          onTap: onAddProduct,
        ),
      (
        icon: AppIcons.offers,
        label: 'عرض جديد'.tr,
        onTap: onAddOffer,
      ),
      (
        icon: AppIcons.banners,
        label: 'بنر جديد'.tr,
        onTap: onAddBanner,
      ),
      (
        icon: AppIcons.bell,
        label: 'إرسال إشعار'.tr,
        onTap: onSendNotification,
      ),
      (
        icon: IconsaxPlusLinear.truck_fast,
        label: 'سعر التوصيل'.tr,
        onTap: onDeliveryFee,
      ),
      (
        icon: AppIcons.wallet,
        label: 'الكشف المالي'.tr,
        onTap: onOpenSales,
      ),
    ];

    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.xs),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final availableWidth =
                (constraints.maxWidth - (AppSpacing.pageGutter * 2)).clamp(
                  0.0,
                  double.infinity,
                );
            const gap = HomeDesign.departmentGridGap;
            final sixSlotWidth = ((availableWidth - (5 * gap)) / 6).clamp(
              HomeDesign.departmentSquareSize,
              68.0,
            );
            const tileHeight = 46.0;
            final radius = HomeDesign.departmentCornerRadius;

            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: AppSpacing.pageHorizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) const SizedBox(width: gap),
                    _buildTile(
                      items[i],
                      tileWidth: sixSlotWidth,
                      tileHeight: tileHeight,
                      radius: radius,
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildTile(
    ({IconData icon, String label, VoidCallback onTap}) item, {
    required double tileWidth,
    required double tileHeight,
    required double radius,
  }) {
    return SizedBox(
      width: tileWidth,
      child: Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: AppHaptics.action(item.onTap),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: tileWidth,
                height: tileHeight,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  color: AppColors.surfaceAlt,
                  border: Border.all(color: AppColors.border),
                ),
                alignment: Alignment.center,
                child: Icon(
                  item.icon,
                  size: 22,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              SizedBox(
                width: tileWidth,
                child: Text(
                  item.label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: HomeDesign.departmentLabelSize,
                    fontWeight: FontWeight.w700,
                    height: 1.15,
                    color: AppColors.text,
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

/// Uniform single-row monochrome stat tile so all 4 shop KPIs sit side-by-side
/// with identical size, color, and typography.
class _ShopCompactStatTile extends StatelessWidget {
  const _ShopCompactStatTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadii.md),
      child: InkWell(
        onTap: AppHaptics.action(onTap),
        borderRadius: BorderRadius.circular(AppRadii.md),
        child: Container(
          constraints: const BoxConstraints(minHeight: 104),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.md),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 17, color: AppColors.text),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 20,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: AppFont.extraBold,
                      color: AppColors.text,
                      height: 1.1,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: AppFont.semiBold,
                  color: AppColors.textSecondary,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shop greeting header in the AppBar with Hero-overlay foreground adaptation
/// identical to Customer's `_HomeGreetingHeader`.
class _ShopGreetingHeader extends StatelessWidget {
  const _ShopGreetingHeader({required this.shop, required this.user});

  final Shop? shop;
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

    final rawName = shop?.name.trim() ?? '';
    final shopName = rawName.isNotEmpty ? rawName : 'متجري'.tr;
    final email = (user?.email.trim().isNotEmpty ?? false)
        ? user!.email.trim()
        : (shop?.ownerEmail?.trim() ?? '');
    final city = shop?.city?.trim() ?? '';
    final address = shop?.address?.trim() ?? '';
    final location = city.isNotEmpty ? city : address;
    final status = shop?.visibleStatus;
    final statusColor = overHero
        ? AppPalette.white
        : status == null
        ? AppColors.textMuted
        : switch (status) {
            ShopStatus.approved => AppColors.success,
            ShopStatus.pending => AppColors.warning,
            ShopStatus.rejected || ShopStatus.suspended => AppColors.error,
            ShopStatus.draft => AppColors.textMuted,
          };

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          '${'مرحباً'.tr}${AppLang.isEn ? ',' : '،'} $shopName',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            fontWeight: AppBarDesign.titleWeight,
            color: titleColor,
            height: 1.15,
          ),
        ),
        if (email.isNotEmpty || location.isNotEmpty || status != null) ...[
          const SizedBox(height: 2),
          Row(
            children: [
              if (email.isNotEmpty)
                Flexible(
                  flex: 3,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(AppIcons.mail, size: 11.5, color: mutedColor),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: mutedColor,
                            height: 1.15,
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
                    '·',
                    style: TextStyle(
                      fontSize: 11,
                      color: mutedColor,
                      fontWeight: AppFont.bold,
                    ),
                  ),
                ),
              if (location.isNotEmpty)
                Flexible(
                  flex: 2,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(AppIcons.location, size: 11.5, color: mutedColor),
                      const SizedBox(width: 2),
                      Flexible(
                        child: Text(
                          location,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: mutedColor,
                            height: 1.15,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (status != null && (email.isNotEmpty || location.isNotEmpty))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Text(
                    '·',
                    style: TextStyle(
                      fontSize: 11,
                      color: mutedColor,
                      fontWeight: AppFont.bold,
                    ),
                  ),
                ),
              if (status != null)
                Text(
                  status.labelAr.tr,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: AppFont.bold,
                    color: statusColor,
                    height: 1.15,
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
