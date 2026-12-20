import '../../../operations/operations_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_design.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/liquid_glass_bottom_nav.dart';
import '../../../../router/routes.dart';

class AdminBottomNav extends ConsumerWidget {
  const AdminBottomNav({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = GoRouterState.of(context).uri.path;
    const tabs = [
      (
        'الرئيسية',
        AppIcons.dashboard,
        AppIcons.dashboardActive,
        AppRoutes.adminHome,
        null,
      ),
      (
        'المحلات',
        AppIcons.shop,
        AppIcons.shopActive,
        AppRoutes.adminShopsManage,
        null,
      ),
      (
        'البنرات',
        AppIcons.banners,
        AppIcons.bannersActive,
        AppRoutes.adminBanners,
        null,
      ),
      (
        'الطلبات',
        AppIcons.orders,
        AppIcons.ordersActive,
        AppRoutes.adminOrders,
        '1',
      ),
      (
        'التوصيل',
        AppIcons.truck,
        AppIcons.truckActive,
        AppRoutes.adminDelivery,
        '2',
      ),
      (
        'المحفظة',
        AppIcons.wallet,
        AppIcons.walletActive,
        AppRoutes.adminFinance,
        '3',
      ),
      (
        'المزيد',
        AppIcons.grid,
        AppIcons.gridActive,
        AppRoutes.adminSettings,
        null,
      ),
    ];
    final found = tabs.indexWhere((t) => location.startsWith(t.$4));
    final current = found < 0 ? 6 : found;
    final counts = ref.watch(operationCountsProvider(true)).valueOrNull;
    return LiquidGlassBottomNav(
      currentIndex: current,
      items: [
        for (final (i, t) in tabs.indexed)
          LiquidGlassNavItem(
            label: t.$1.tr,
            icon: t.$2,
            activeIcon: t.$3,
            badgeCount: t.$5 == null ? 0 : (counts?[t.$5] as int? ?? 0),
            onTap: () => AppRefreshIndicator.handleBottomNavTap(
              targetRoute: t.$4,
              selected: current == i,
              currentLocation: location,
              onNavigate: () => context.go(t.$4),
            ),
          ),
      ],
    );
  }
}
