import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_design.dart';
import '../../../../core/ai/assistant_button.dart';
import '../../../../core/widgets/app_bar_circle_button.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/auto_hide_bars_scaffold.dart';
import '../../../../core/widgets/curved_bar_surface.dart';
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

    return CurvedBarSurface(
      edge: CurvedBarEdge.bottom,
      radius: AppBarDesign.bottomRadius,
      backgroundColor: AppBarDesign.background,
      borderColor: AppBarDesign.borderColor,
      showBorder: showBottomBorder,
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
                  const SizedBox(width: 6),
                ],
                AppBarCircleButton(
                  tooltip: 'الإشعارات'.tr,
                  icon: AppIcons.bell,
                  badgeCount: unreadNotificationsCount,
                  onTap: () => context.push(AppRoutes.customerNotifications),
                ),
                const SizedBox(width: 6),
                AppBarCircleButton(
                  tooltip: 'سلة المشتريات'.tr,
                  icon: AppIcons.bag,
                  badgeCount: cartCount,
                  onTap: () => context.push(AppRoutes.customerCart),
                ),
                const AssistantAppBarDownloadIndicator(),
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
    if (location.startsWith(AppRoutes.customerProfile)) return 5;
    if (location.startsWith(AppRoutes.customerOrders)) return 4;
    if (location.startsWith(AppRoutes.customerFavorites)) return 3;
    if (location.startsWith(AppRoutes.customerOffers)) return 2;
    if (location.startsWith(AppRoutes.customerCatalog) ||
        location.startsWith('/customer/products')) {
      return 1;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final location = GoRouterState.of(context).uri.path;
    final current = _indexFor(location);

    return CurvedBarSurface(
      edge: CurvedBarEdge.top,
      radius: BottomNavDesign.topRadius,
      backgroundColor: BottomNavDesign.background,
      borderColor: BottomNavDesign.borderColor,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: BottomNavDesign.height,
          child: Row(
              children: [
                _CustomerNavItem(
                  label: 'الرئيسية'.tr,
                  icon: AppIcons.home,
                  activeIcon: AppIcons.homeActive,
                  selected: current == 0,
                  onTap: () => AppRefreshIndicator.handleBottomNavTap(
                    targetRoute: AppRoutes.customerHome,
                    selected: current == 0,
                    currentLocation: location,
                    onNavigate: () => context.go(AppRoutes.customerHome),
                  ),
                ),
                _CustomerNavItem(
                  label: 'المنتجات'.tr,
                  icon: AppIcons.grid,
                  activeIcon: AppIcons.gridActive,
                  selected: current == 1,
                  onTap: () => AppRefreshIndicator.handleBottomNavTap(
                    targetRoute: AppRoutes.customerCatalog,
                    selected: current == 1,
                    currentLocation: location,
                    onNavigate: () => context.go(AppRoutes.customerCatalog),
                  ),
                ),
                _CustomerNavItem(
                  label: 'العروض'.tr,
                  icon: AppIcons.offers,
                  activeIcon: AppIcons.offersActive,
                  selected: current == 2,
                  onTap: () => AppRefreshIndicator.handleBottomNavTap(
                    targetRoute: AppRoutes.customerOffers,
                    selected: current == 2,
                    currentLocation: location,
                    onNavigate: () => context.go(AppRoutes.customerOffers),
                  ),
                ),
                const AssistantBottomNavItem(),
                _CustomerNavItem(
                  label: 'المفضلة'.tr,
                  icon: AppIcons.heart,
                  activeIcon: AppIcons.heartFilled,
                  selected: current == 3,
                  onTap: () => AppRefreshIndicator.handleBottomNavTap(
                    targetRoute: AppRoutes.customerFavorites,
                    selected: current == 3,
                    currentLocation: location,
                    onNavigate: () => context.go(AppRoutes.customerFavorites),
                  ),
                ),
                _CustomerNavItem(
                  label: 'طلباتي'.tr,
                  icon: AppIcons.orders,
                  activeIcon: AppIcons.ordersActive,
                  selected: current == 4,
                  onTap: () => AppRefreshIndicator.handleBottomNavTap(
                    targetRoute: AppRoutes.customerOrders,
                    selected: current == 4,
                    currentLocation: location,
                    onNavigate: () => context.go(AppRoutes.customerOrders),
                  ),
                ),
                _CustomerNavItem(
                  label: 'حسابي'.tr,
                  icon: AppIcons.user,
                  activeIcon: AppIcons.userActive,
                  selected: current == 5,
                  onTap: () => AppRefreshIndicator.handleBottomNavTap(
                    targetRoute: AppRoutes.customerProfile,
                    selected: current == 5,
                    currentLocation: location,
                    onNavigate: () => context.go(AppRoutes.customerProfile),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
  }
}

class _CustomerNavItem extends StatelessWidget {
  const _CustomerNavItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: AppHaptics.action(onTap),
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
        child: Center(
          child: AnimatedContainer(
            duration: AppMotion.fast,
            constraints: const BoxConstraints(
              minWidth: 42,
              minHeight: BottomNavDesign.indicatorHeight,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
            decoration: BoxDecoration(
              color: selected ? BottomNavDesign.indicator : Colors.transparent,
              borderRadius: BorderRadius.circular(
                BottomNavDesign.indicatorRadius,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  selected ? activeIcon : icon,
                  size: BottomNavDesign.iconSize,
                  color: selected
                      ? BottomNavDesign.selectedIcon
                      : BottomNavDesign.unselectedIcon,
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    AppLang.tr(label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: BottomNavDesign.labelSize,
                      color: selected
                          ? BottomNavDesign.selectedLabel
                          : BottomNavDesign.unselectedLabel,
                      fontWeight: selected
                          ? BottomNavDesign.selectedWeight
                          : BottomNavDesign.unselectedWeight,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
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
        : CurvedBarSurface(
            edge: CurvedBarEdge.bottom,
            radius: AppBarDesign.bottomRadius,
            backgroundColor: AppBarDesign.background,
            borderColor: AppBarDesign.borderColor,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: appBarBottom!,
            ),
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
      resetKey: currentNavIndex ?? title,
    );
  }
}
