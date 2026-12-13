import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_design.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/liquid_glass_bottom_nav.dart';
import '../../../../router/routes.dart';
import '../providers/admin_providers.dart';

class AdminBottomNav extends ConsumerWidget {
  const AdminBottomNav({super.key});

  int _indexFor(String location) {
    if (location.startsWith(AppRoutes.adminSettings)) return 4;
    if (location.startsWith(AppRoutes.adminBanners)) return 3;
    if (location.startsWith(AppRoutes.adminOrders)) return 2;
    if (location.startsWith(AppRoutes.adminShopsManage) ||
        location.startsWith(AppRoutes.adminShopApplications) ||
        location.startsWith('/admin/shops/')) {
      return 1;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = GoRouterState.of(context).uri.path;
    final current = _indexFor(location);
    final pendingShops =
        ref.watch(adminStatsProvider).asData?.value.pendingShops ?? 0;

    return LiquidGlassBottomNav(
      currentIndex: current,
      items: [
        LiquidGlassNavItem(
          label: 'الرئيسية'.tr,
          icon: AppIcons.dashboard,
          activeIcon: AppIcons.dashboardActive,
          onTap: () => AppRefreshIndicator.handleBottomNavTap(
            targetRoute: AppRoutes.adminHome,
            selected: current == 0,
            currentLocation: location,
            onNavigate: () => context.go(AppRoutes.adminHome),
          ),
        ),
        LiquidGlassNavItem(
          label: 'المحلات'.tr,
          icon: AppIcons.shop,
          activeIcon: AppIcons.shopActive,
          badgeCount: pendingShops,
          onTap: () => AppRefreshIndicator.handleBottomNavTap(
            targetRoute: AppRoutes.adminShopsManage,
            selected: current == 1,
            currentLocation: location,
            onNavigate: () => context.go(AppRoutes.adminShopsManage),
          ),
        ),
        LiquidGlassNavItem(
          label: 'الطلبات'.tr,
          icon: AppIcons.orders,
          activeIcon: AppIcons.ordersActive,
          onTap: () => AppRefreshIndicator.handleBottomNavTap(
            targetRoute: AppRoutes.adminOrders,
            selected: current == 2,
            currentLocation: location,
            onNavigate: () => context.go(AppRoutes.adminOrders),
          ),
        ),
        LiquidGlassNavItem(
          label: 'البنرات'.tr,
          icon: AppIcons.banners,
          activeIcon: AppIcons.bannersActive,
          onTap: () => AppRefreshIndicator.handleBottomNavTap(
            targetRoute: AppRoutes.adminBanners,
            selected: current == 3,
            currentLocation: location,
            onNavigate: () => context.go(AppRoutes.adminBanners),
          ),
        ),
        LiquidGlassNavItem(
          label: 'الإعدادات'.tr,
          icon: AppIcons.settings,
          activeIcon: AppIcons.settingsActive,
          onTap: () => AppRefreshIndicator.handleBottomNavTap(
            targetRoute: AppRoutes.adminSettings,
            selected: current == 4,
            currentLocation: location,
            onNavigate: () => context.go(AppRoutes.adminSettings),
          ),
        ),
      ],
    );
  }
}
