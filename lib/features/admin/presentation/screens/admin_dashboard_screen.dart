import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_design.dart';
import '../../../../core/widgets/app_bar_circle_button.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../../core/widgets/loading_fixtures.dart';
import '../../../../router/routes.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../shop/presentation/providers/shop_providers.dart';
import '../providers/admin_providers.dart';
import '../widgets/admin_app_bar.dart';
import '../widgets/admin_components.dart';
import '../widgets/decart_credits_badge.dart';

class AdminDashboardScreen extends ConsumerWidget {
  const AdminDashboardScreen({super.key});

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statsAsync = ref.watch(adminStatsProvider);
    final bannersAsync = ref.watch(adminBannersProvider);
    final ordersAsync = ref.watch(adminOrdersProvider);
    final subOverviewAsync = ref.watch(adminSubscriptionPayoutOverviewProvider);
    final busy = ref.watch(adminActionProvider.select((state) => state.isLoading));

    final hasScreenError = statsAsync.hasError && !statsAsync.hasValue;
    final allLoadedBanners = bannersAsync.asData?.value ?? const [];
    final pendingBannersCount = allLoadedBanners
        .where((b) => b.isPendingApproval)
        .length;

    final pendingShopsCount = statsAsync.asData?.value.pendingShops ?? 0;
    final pendingSubsCount =
        subOverviewAsync.asData?.value.pendingSubscriptionsCount ?? 0;

    Future<void> handleRefresh() async {
      await Future.wait([
        ref.refresh(adminStatsProvider.future),
        ref.refresh(adminBannersProvider.future),
        ref.refresh(adminOrdersProvider.future),
        ref.refresh(adminGazaRegionsProvider.future),
        ref.refresh(adminSubscriptionPayoutOverviewProvider.future),
        ref.refresh(adminShopApplicationsProvider.future),
        ref.refresh(adminTryonControlsProvider.future),
        ref.refresh(adminDecartCreditsProvider.future),
        ref.refresh(adminViduCreditsProvider.future),
      ]);
    }

    return AdminScaffold(
      title: 'لوحة الإدارة'.tr,
      titleWidget: Consumer(
        builder: (context, ref, _) => AdminGreetingHeader(
          user: ref.watch(authControllerProvider.select((state) => state.user)),
        ),
      ),
      showBack: false,
      extendBodyUnderTopCorners: false,
      extendBodyBehindTopBar: false,
      actions: [
        const DecartCreditsAppBarChip(),
        AppBarCircleButton(
          tooltip: 'الإشعارات'.tr,
          icon: AppIcons.bell,
          onTap: () => context.push(AppRoutes.adminNotifications),
        ),
      ],
      body: hasScreenError
          ? Center(
              child: AppErrorView.fromError(
                error: statsAsync.error,
                onRetry: () {
                  ref.invalidate(adminStatsProvider);
                  ref.invalidate(adminBannersProvider);
                  ref.invalidate(adminOrdersProvider);
                },
              ),
            )
          : AppRefreshIndicator(
              onRefresh: handleRefresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: AppSpacing.withBottomClearance(context),
                children: [
                  const SizedBox(height: AppSpacing.xs),

                  // 1) Top Fixed 5 Daily Admin Quick Actions Strip
                  _AdminQuickActionsStrip(
                    pendingShopsCount: pendingShopsCount,
                    pendingSubsCount: pendingSubsCount,
                    pendingBannersCount: pendingBannersCount,
                    onApplications: () =>
                        context.push(AppRoutes.adminShopApplications),
                    onFinance: () => context.push(AppRoutes.adminRevenue),
                    onNotifications: () =>
                        context.push(AppRoutes.adminNotifications),
                    onBanners: () => context.go(AppRoutes.adminBanners),
                    onProducts: () => context.push(AppRoutes.adminProducts),
                  ),

                  Padding(
                    padding: AppSpacing.page,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 3) Pending Alert (only when action is needed)
                        if (pendingShopsCount > 0) ...[
                          AdminNoticeBanner(
                            title:
                                '${'طلبات انضمام بانتظار المراجعة'.tr} ($pendingShopsCount)',
                            message:
                                'هناك متاجر جديدة تنتظر قرار الإدارة بالقبول أو الرفض.',
                            tone: BadgeTone.warning,
                            actionLabel: 'مراجعة الطلبات',
                            onAction: () =>
                                context.push(AppRoutes.adminShopApplications),
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],
                        if (pendingBannersCount > 0) ...[
                          AdminNoticeBanner(
                            title:
                                '${'بنرات محلات بانتظار الموافقة'.tr} ($pendingBannersCount)',
                            message:
                                'هناك بنرات صمّمتها المحلات وتنتظر موافقة الإدارة لنشرها للعملاء.',
                            tone: BadgeTone.warning,
                            actionLabel: 'مراجعة البنرات',
                            onAction: () => context.go(AppRoutes.adminBanners),
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],

                        // 4) Uniform 3x3 Monochrome KPI Grid (1:1 parity with Shop Dashboard)
                        statsAsync.skeletonWhen(
                          onRetry: () => ref.invalidate(adminStatsProvider),
                          placeholder: LoadingFixtures.adminStats,
                          skipLoadingOnReload: true,
                          error: (_, _) => const AdminNoticeBanner(
                            title: 'تعذر تحميل إحصائيات المنصة',
                            message: 'اسحب للأسفل لإعادة تحميل البيانات.',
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
                            final pendingOrdersCount = allOrders
                                .where((o) => o.status == 'pending')
                                .length;

                            const gridGap = 10.0;

                            return Column(
                              children: [
                                // Row 1: Today & Pending
                                Row(
                                  children: [
                                    Expanded(
                                      child: _AdminCompactStatTile(
                                        icon: AppIcons.wallet,
                                        label: 'مبيعات اليوم'.tr,
                                        value: AppFormat.price(todaySales),
                                        onTap: () =>
                                            context.go(AppRoutes.adminFinance),
                                      ),
                                    ),
                                    const SizedBox(width: gridGap),
                                    Expanded(
                                      child: _AdminCompactStatTile(
                                        icon: AppIcons.orders,
                                        label: 'طلبات اليوم'.tr,
                                        value: '${todayList.length}',
                                        onTap: () =>
                                            context.go(AppRoutes.adminOrders),
                                      ),
                                    ),
                                    const SizedBox(width: gridGap),
                                    Expanded(
                                      child: _AdminCompactStatTile(
                                        icon: IconsaxPlusLinear.clock,
                                        label: 'طلبات معلّقة'.tr,
                                        value: '$pendingOrdersCount',
                                        onTap: () =>
                                            context.go(AppRoutes.adminOrders),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: gridGap),
                                // Row 2: Overall Platform Performance
                                Row(
                                  children: [
                                    Expanded(
                                      child: _AdminCompactStatTile(
                                        icon: AppIcons.dashboard,
                                        label: 'إجمالي المبيعات'.tr,
                                        value: AppFormat.price(
                                          stats.totalSales,
                                        ),
                                        onTap: () => context.go(
                                          AppRoutes.adminFinance,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: gridGap),
                                    Expanded(
                                      child: _AdminCompactStatTile(
                                        icon: AppIcons.shop,
                                        label: 'المحلات المعتمدة'.tr,
                                        value: '${stats.approvedShops}',
                                        onTap: () => context.go(
                                          AppRoutes.adminShopsManage,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: gridGap),
                                    Expanded(
                                      child: _AdminCompactStatTile(
                                        icon: AppIcons.user,
                                        label: 'العملاء'.tr,
                                        value: '${stats.customers}',
                                        onTap: () =>
                                            context.push(AppRoutes.adminUsers),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            );
                          },
                        ),

                        const SizedBox(height: AppSpacing.lg),

                        // 5) Today's Orders across the platform
                        AppSectionHeader(
                          title: 'طلبات اليوم'.tr,
                          actionLabel: 'عرض الكل'.tr,
                          onAction: () => context.go(AppRoutes.adminOrders),
                          padding: EdgeInsets.zero,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        ordersAsync.skeletonWhen(
                          onRetry: () => ref.invalidate(adminOrdersProvider),
                          placeholder: LoadingFixtures.adminOrders,
                          skipLoadingOnReload: true,
                          error: (_, _) => AdminNoticeBanner(
                            title: 'تعذر تحميل الطلبات',
                            message: 'افتح صفحة الطلبات لإعادة المحاولة.',
                            tone: BadgeTone.error,
                            actionLabel: 'الطلبات',
                            onAction: () => context.go(AppRoutes.adminOrders),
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
                              return const AdminEmptyState(
                                icon: AppIcons.orders,
                                title: 'لا توجد طلبات اليوم',
                                message:
                                    'ستظهر هنا جميع طلبات المنصة المسجلة خلال اليوم.',
                              );
                            }

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final order in todayOrders.take(10))
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      bottom: AppSpacing.sm,
                                    ),
                                    child: AdminOrderCard(
                                      order: order,
                                      onTap: busy
                                          ? null
                                          : () => showAdminOrderStatusSheet(
                                              context,
                                              ref,
                                              order,
                                            ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

/// Organized top strip of 1-tap Admin actions styled identically to Customer
/// Home's `CategoryDepartmentGrid` and Shop Dashboard's `_ShopQuickActionsStrip`.
class _AdminQuickActionsStrip extends StatelessWidget {
  const _AdminQuickActionsStrip({
    required this.pendingShopsCount,
    required this.pendingSubsCount,
    required this.pendingBannersCount,
    required this.onApplications,
    required this.onFinance,
    required this.onNotifications,
    required this.onBanners,
    required this.onProducts,
  });

  final int pendingShopsCount;
  final int pendingSubsCount;
  final int pendingBannersCount;
  final VoidCallback onApplications;
  final VoidCallback onFinance;
  final VoidCallback onNotifications;
  final VoidCallback onBanners;
  final VoidCallback onProducts;

  @override
  Widget build(BuildContext context) {
    final items =
        <({IconData icon, String label, int badge, VoidCallback onTap})>[
          (
            icon: AppIcons.shieldTick,
            label: 'طلبات المحلات'.tr,
            badge: pendingShopsCount,
            onTap: onApplications,
          ),
          (
            icon: AppIcons.payment,
            label: 'الاشتراكات'.tr,
            badge: pendingSubsCount,
            onTap: onFinance,
          ),
          (
            icon: AppIcons.bell,
            label: 'إرسال إشعار'.tr,
            badge: 0,
            onTap: onNotifications,
          ),
          (
            icon: AppIcons.banners,
            label: 'البنرات'.tr,
            badge: pendingBannersCount,
            onTap: onBanners,
          ),
          (
            icon: AppIcons.garment,
            label: 'المنتجات'.tr,
            badge: 0,
            onTap: onProducts,
          ),
        ];

    const tileHeight = 46.0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: InkWell(
                onTap: AppHaptics.action(items[i].onTap),
                borderRadius: BorderRadius.zero,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: double.infinity,
                          height: tileHeight,
                          decoration: BoxDecoration(
                            color: AppColors.surfaceAlt,
                            borderRadius: BorderRadius.zero,
                            border: Border.all(
                              color: AppColors.border,
                              width: 1.0,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            items[i].icon,
                            size: HomeDesign.departmentSquareSize * 0.44,
                            color: AppColors.primary,
                          ),
                        ),
                        if (items[i].badge > 0)
                          PositionedDirectional(
                            top: -4,
                            end: -4,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primary,
                                borderRadius: BorderRadius.zero,
                              ),
                              child: Text(
                                items[i].badge > 99
                                    ? '99+'
                                    : '${items[i].badge}',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: AppFont.extraBold,
                                  color: AppColors.onPrimary,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      items[i].label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: AppFont.bold,
                        color: AppColors.text,
                        height: 1.15,
                      ),
                    ),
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

/// Uniform monochrome stat tile matching `_ShopCompactStatTile` 1:1.
class _AdminCompactStatTile extends StatelessWidget {
  const _AdminCompactStatTile({
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(CardDesign.radius);
    return Material(
      color: AppColors.surface,
      borderRadius: radius,
      child: InkWell(
        onTap: onTap == null ? null : AppHaptics.action(onTap!),
        borderRadius: radius,
        child: Container(
          constraints: const BoxConstraints(minHeight: 104),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 17, color: AppColors.text),
              ),
              const SizedBox(height: 9),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: AppFont.extraBold,
                    color: AppColors.text,
                    height: 1.2,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: AppFont.medium,
                  color: AppColors.textMuted,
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
