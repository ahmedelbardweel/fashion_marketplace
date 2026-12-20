import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_design.dart';
import '../../../../core/widgets/app_bar_circle_button.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/auto_hide_bars_scaffold.dart';
import '../../../../core/widgets/curved_bar_surface.dart';
import '../../../../core/widgets/liquid_glass_bottom_nav.dart';
import '../../../../router/routes.dart';
import '../providers/customer_providers.dart';

class CustomerAppBar extends ConsumerWidget implements PreferredSizeWidget {
  const CustomerAppBar({
    super.key,
    required this.title,
    this.titleWidget,
    this.showBack = true,
    this.showProfile = false,
    this.showBottomBorder = true,
    this.actions,
  });

  final String title;
  final Widget? titleWidget;
  final bool showBack;
  final bool showProfile;
  final bool showBottomBorder;
  final List<Widget>? actions;

  @override
  Size get preferredSize => Size.fromHeight(
    showBottomBorder ? AppBarDesign.height : AppBarDesign.height - 10,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canPop = showBack && Navigator.of(context).canPop();
    final cartCount = ref.watch(cartProvider.notifier).totalItemCount;
    final compareCount = ref.watch(productComparisonProvider).length;
    final unreadNotificationsCount = ref.watch(
      customerUnreadNotificationsCountProvider,
    );

    final heroScope = HeroTopBarOverlayScope.maybeOf(context);
    final isHero = heroScope != null && heroScope.active;
    final heroSolidness = isHero ? heroScope.solidness : 1.0;
    final baseBg = isHero
        ? HeroTopBarOverlayScope.scrolledBackground
        : AppBarDesign.background;
    final baseBorder = isHero
        ? HeroTopBarOverlayScope.scrolledBorder
        : AppBarDesign.borderColor;

    return CurvedBarSurface(
      edge: CurvedBarEdge.bottom,
      radius: AppBarDesign.bottomRadius,
      backgroundColor: isHero
          ? baseBg.withValues(alpha: baseBg.a * heroSolidness)
          : baseBg,
      borderColor: isHero
          ? baseBorder.withValues(alpha: baseBorder.a * heroSolidness)
          : baseBorder,
      showBorder: showBottomBorder && heroSolidness > 0.05,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: showBottomBorder
              ? AppBarDesign.height
              : AppBarDesign.height - 10,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                if (canPop) ...[
                  AppBarCircleButton(
                    tooltip: 'رجوع'.tr,
                    icon: AppIcons.back,
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                ],
                Expanded(
                  child:
                      titleWidget ??
                      Text(
                        AppLang.tr(title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppBarDesign.titleSize,
                          fontWeight: AppBarDesign.titleWeight,
                          color: AppBarDesign.titleColor,
                        ),
                      ),
                ),
                const SizedBox(width: AppSpacing.xs),
                if (actions != null)
                  for (final action in actions!) ...[
                    action,
                    const SizedBox(width: 6),
                  ],
                if (compareCount > 0) ...[
                  AppBarCircleButton(
                    tooltip: 'مقارنة المنتجات'.tr,
                    icon: AppIcons.compare,
                    badgeCount: compareCount,
                    onTap: () => context.push(AppRoutes.customerCompare),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                ],
                AppBarCircleButton(
                  tooltip: 'الإشعارات'.tr,
                  icon: AppIcons.bell,
                  badgeCount: unreadNotificationsCount,
                  onTap: () => context.push(AppRoutes.customerNotifications),
                ),
                const SizedBox(width: AppSpacing.xs),
                AppBarCircleButton(
                  tooltip: 'سلة المشتريات'.tr,
                  icon: AppIcons.bag,
                  badgeCount: cartCount,
                  onTap: () => context.push(AppRoutes.customerCart),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CustomerBottomNav extends StatelessWidget {
  const CustomerBottomNav({super.key, this.currentIndex});

  final int? currentIndex;

  int _indexFor(String location) {
    if (currentIndex != null) return currentIndex!;
    if (location.startsWith(AppRoutes.customerProfile)) return 6;
    if (location.startsWith(AppRoutes.customerOrders)) return 5;
    if (location.startsWith(AppRoutes.customerFavorites)) return 4;
    if (location.startsWith(AppRoutes.customerOffers)) return 3;
    if (location.startsWith(AppRoutes.customerCatalog) ||
        location.startsWith('/customer/products')) {
      return 2;
    }
    if (location.startsWith(AppRoutes.customerShops)) return 1;
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final location = GoRouterState.of(context).uri.path;
    final current = _indexFor(location);

    return LiquidGlassBottomNav(
      currentIndex: current,
      items: [
        LiquidGlassNavItem(
          label: 'الرئيسية'.tr,
          icon: AppIcons.home,
          activeIcon: AppIcons.homeActive,
          onTap: () => AppRefreshIndicator.handleBottomNavTap(
            targetRoute: AppRoutes.customerHome,
            selected: current == 0,
            currentLocation: location,
            onNavigate: () => context.go(AppRoutes.customerHome),
          ),
        ),
        LiquidGlassNavItem(
          label: 'المحلات'.tr,
          icon: AppIcons.shop,
          activeIcon: AppIcons.shopActive,
          onTap: () => AppRefreshIndicator.handleBottomNavTap(
            targetRoute: AppRoutes.customerShops,
            selected: current == 1,
            currentLocation: location,
            onNavigate: () => context.go(AppRoutes.customerShops),
          ),
        ),
        LiquidGlassNavItem(
          label: 'المنتجات'.tr,
          icon: AppIcons.grid,
          activeIcon: AppIcons.gridActive,
          onTap: () => AppRefreshIndicator.handleBottomNavTap(
            targetRoute: AppRoutes.customerCatalog,
            selected: current == 2,
            currentLocation: location,
            onNavigate: () => context.go(AppRoutes.customerCatalog),
          ),
        ),
        LiquidGlassNavItem(
          label: 'العروض'.tr,
          icon: AppIcons.offers,
          activeIcon: AppIcons.offersActive,
          onTap: () => AppRefreshIndicator.handleBottomNavTap(
            targetRoute: AppRoutes.customerOffers,
            selected: current == 3,
            currentLocation: location,
            onNavigate: () => context.go(AppRoutes.customerOffers),
          ),
        ),
        LiquidGlassNavItem(
          label: 'المفضلة'.tr,
          icon: AppIcons.heart,
          activeIcon: AppIcons.heartFilled,
          onTap: () => AppRefreshIndicator.handleBottomNavTap(
            targetRoute: AppRoutes.customerFavorites,
            selected: current == 4,
            currentLocation: location,
            onNavigate: () => context.go(AppRoutes.customerFavorites),
          ),
        ),
        LiquidGlassNavItem(
          label: 'طلباتي'.tr,
          icon: AppIcons.orders,
          activeIcon: AppIcons.ordersActive,
          onTap: () => AppRefreshIndicator.handleBottomNavTap(
            targetRoute: AppRoutes.customerOrders,
            selected: current == 5,
            currentLocation: location,
            onNavigate: () => context.go(AppRoutes.customerOrders),
          ),
        ),
        LiquidGlassNavItem(
          label: 'حسابي'.tr,
          icon: AppIcons.user,
          activeIcon: AppIcons.userActive,
          onTap: () => AppRefreshIndicator.handleBottomNavTap(
            targetRoute: AppRoutes.customerProfile,
            selected: current == 6,
            currentLocation: location,
            onNavigate: () => context.go(AppRoutes.customerProfile),
          ),
        ),
      ],
    );
  }
}

class CustomerScaffold extends StatelessWidget {
  const CustomerScaffold({
    super.key,
    required this.title,
    this.titleWidget,
    required this.body,
    this.appBarBottom,
    this.currentNavIndex,
    this.showBack = true,
    this.showProfile = false,
    this.actions,
    this.floatingActionButton,
    this.showBottomNav = true,
    this.extendBodyUnderTopCorners = false,
    this.extendBodyBehindTopBar = false,
    this.bottomSheet,
    this.bottomNavigationBar,
  });

  final String title;
  final Widget? titleWidget;
  final Widget body;
  final Widget? appBarBottom;
  final int? currentNavIndex;
  final bool showBack;
  final bool showProfile;
  final List<Widget>? actions;
  final Widget? floatingActionButton;
  final bool showBottomNav;
  final bool extendBodyUnderTopCorners;
  final bool extendBodyBehindTopBar;
  final Widget? bottomSheet;
  final Widget? bottomNavigationBar;

  @override
  Widget build(BuildContext context) {
    final topBar = CustomerAppBar(
      title: title,
      titleWidget: titleWidget,
      showBack: showBack,
      showProfile: showProfile,
      showBottomBorder: appBarBottom == null,
      actions: actions,
    );

    final pinnedTopBar = appBarBottom == null
        ? null
        : Builder(
            builder: (ctx) {
              final heroScope = HeroTopBarOverlayScope.maybeOf(ctx);
              final isHero = heroScope != null && heroScope.active;
              final solidness = isHero ? heroScope.solidness : 1.0;
              final baseBg = isHero
                  ? HeroTopBarOverlayScope.scrolledBackground
                  : AppBarDesign.background;
              final baseBorder = isHero
                  ? HeroTopBarOverlayScope.scrolledBorder
                  : AppBarDesign.borderColor;
              return CurvedBarSurface(
                edge: CurvedBarEdge.bottom,
                radius: AppBarDesign.bottomRadius,
                backgroundColor: isHero
                    ? baseBg.withValues(alpha: baseBg.a * solidness)
                    : baseBg,
                borderColor: isHero
                    ? baseBorder.withValues(alpha: baseBorder.a * solidness)
                    : baseBorder,
                showBorder: solidness > 0.05,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: _CustomerDockedActionsHost(child: appBarBottom!),
                ),
              );
            },
          );

    return AutoHideBarsScaffold(
      backgroundColor: AppColors.background,
      topBarBackgroundColor: AppBarDesign.background,
      topBar: topBar,
      pinnedTopBar: pinnedTopBar,
      body: SafeArea(
        top: false,
        bottom: !showBottomNav && bottomNavigationBar == null,
        child: body,
      ),
      pinnedBottom: bottomNavigationBar,
      bottomBar: showBottomNav
          ? CustomerBottomNav(currentIndex: currentNavIndex)
          : null,
      floatingActionButton: floatingActionButton,
      bottomSheet: bottomSheet,
      extendBodyUnderTopCorners: extendBodyUnderTopCorners,
      extendBodyBehindTopBar: extendBodyBehindTopBar,
      resetKey: currentNavIndex ?? title,
    );
  }
}

/// Supplies live Notifications & Cart circular buttons to the pinned search
/// toolbar so they smoothly drop in beside the Camera button when the primary
/// top AppBar collapses on scroll.
class _CustomerDockedActionsHost extends ConsumerWidget {
  const _CustomerDockedActionsHost({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(cartProvider);
    final cartCount = ref.read(cartProvider.notifier).totalItemCount;
    final unreadNotificationsCount = ref.watch(
      customerUnreadNotificationsCountProvider,
    );

    return DockedToolbarActionsScope(
      actions: [
        AppBarCircleButton(
          tooltip: 'الإشعارات'.tr,
          icon: AppIcons.bell,
          badgeCount: unreadNotificationsCount,
          onTap: () => context.push(AppRoutes.customerNotifications),
        ),
        AppBarCircleButton(
          tooltip: 'سلة المشتريات'.tr,
          icon: AppIcons.bag,
          badgeCount: cartCount,
          onTap: () => context.push(AppRoutes.customerCart),
        ),
      ],
      child: child,
    );
  }
}
