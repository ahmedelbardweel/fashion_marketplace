import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_design.dart';
import '../../../../core/widgets/app_bar_circle_button.dart';
import '../../../../core/widgets/app_bottom_sheet.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/auto_hide_bars_scaffold.dart';
import '../../../../core/widgets/curved_bar_surface.dart';
import '../../../../core/widgets/liquid_glass_bottom_nav.dart';
import '../../../../router/routes.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../providers/shop_catalog_providers.dart';

class ShopAppBar extends ConsumerWidget implements PreferredSizeWidget {
  const ShopAppBar({
    super.key,
    required this.title,
    this.titleWidget,
    this.showBack = true,
    this.showNotifications = true,
    this.showBottomBorder = true,
    this.actions,
  });

  final String title;
  final Widget? titleWidget;
  final bool showBack;
  final bool showNotifications;
  final bool showBottomBorder;
  final List<Widget>? actions;

  @override
  Size get preferredSize => Size.fromHeight(
    showBottomBorder ? AppBarDesign.height : AppBarDesign.height - 10,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canPop = showBack && Navigator.of(context).canPop();
    final unreadCount = showNotifications
        ? ref.watch(shopUnreadNotificationsCountProvider)
        : 0;

    final heroScope = HeroTopBarOverlayScope.maybeOf(context);
    final isHero = heroScope != null && heroScope.active;
    final heroSolidness = isHero ? heroScope.solidness : 1.0;
    final overHero = heroScope?.useHeroForeground ?? false;
    final onWhiteBar = heroScope?.useLightSurfaceForeground ?? false;
    final titleColor = overHero
        ? AppPalette.white
        : onWhiteBar
        ? AppPalette.ink
        : AppBarDesign.titleColor;
    final baseBg = isHero
        ? HeroTopBarOverlayScope.scrolledBackground
        : AppBarDesign.background;
    final baseBorder = isHero
        ? HeroTopBarOverlayScope.scrolledBorder
        : AppBarDesign.borderColor;
    final barHeight = showBottomBorder
        ? AppBarDesign.height
        : AppBarDesign.height - 10;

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
          height: barHeight,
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
                          color: titleColor,
                        ),
                      ),
                ),
                const SizedBox(width: AppSpacing.xs),
                if (actions != null)
                  for (final action in actions!) ...[
                    action,
                    const SizedBox(width: 6),
                  ],
                if (showNotifications)
                  AppBarCircleButton(
                    tooltip: 'الإشعارات'.tr,
                    icon: AppIcons.bell,
                    badgeCount: unreadCount,
                    onTap: () => context.push(AppRoutes.shopNotifications),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ShopBottomNav extends ConsumerWidget {
  const ShopBottomNav({super.key});

  int _indexFor(String location) {
    if (location.startsWith(AppRoutes.shopProfile)) return 5;
    if (location.startsWith(AppRoutes.shopOrders)) return 4;
    if (location.startsWith(AppRoutes.shopBanners)) return 3;
    if (location.startsWith(AppRoutes.shopOffers)) return 2;
    if (location.startsWith(AppRoutes.shopProducts) ||
        location.startsWith('/shop/product')) {
      return 1;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = GoRouterState.of(context).uri.path;
    final current = _indexFor(location);
    final pendingOrders =
        ref.watch(shopStatsProvider).asData?.value.pendingOrders ?? 0;

    return LiquidGlassBottomNav(
      currentIndex: current,
      items: [
        LiquidGlassNavItem(
          label: 'الرئيسية'.tr,
          icon: AppIcons.dashboard,
          activeIcon: AppIcons.dashboardActive,
          onTap: () => AppRefreshIndicator.handleBottomNavTap(
            targetRoute: AppRoutes.shopHome,
            selected: current == 0,
            currentLocation: location,
            onNavigate: () => context.go(AppRoutes.shopHome),
          ),
        ),
        LiquidGlassNavItem(
          label: 'المنتجات'.tr,
          icon: AppIcons.garment,
          activeIcon: AppIcons.garmentFilled,
          onTap: () => AppRefreshIndicator.handleBottomNavTap(
            targetRoute: AppRoutes.shopProducts,
            selected: current == 1,
            currentLocation: location,
            onNavigate: () => context.go(AppRoutes.shopProducts),
          ),
        ),
        LiquidGlassNavItem(
          label: 'العروض'.tr,
          icon: AppIcons.offers,
          activeIcon: AppIcons.offersActive,
          onTap: () => AppRefreshIndicator.handleBottomNavTap(
            targetRoute: AppRoutes.shopOffers,
            selected: current == 2,
            currentLocation: location,
            onNavigate: () => context.go(AppRoutes.shopOffers),
          ),
        ),
        LiquidGlassNavItem(
          label: 'البنرات'.tr,
          icon: AppIcons.banners,
          activeIcon: AppIcons.bannersActive,
          onTap: () => AppRefreshIndicator.handleBottomNavTap(
            targetRoute: AppRoutes.shopBanners,
            selected: current == 3,
            currentLocation: location,
            onNavigate: () => context.go(AppRoutes.shopBanners),
          ),
        ),
        LiquidGlassNavItem(
          label: 'الطلبات'.tr,
          icon: AppIcons.orders,
          activeIcon: AppIcons.ordersActive,
          badgeCount: pendingOrders,
          onTap: () => AppRefreshIndicator.handleBottomNavTap(
            targetRoute: AppRoutes.shopOrders,
            selected: current == 4,
            currentLocation: location,
            onNavigate: () => context.go(AppRoutes.shopOrders),
          ),
        ),
        LiquidGlassNavItem(
          label: 'المتجر'.tr,
          icon: AppIcons.shop,
          activeIcon: AppIcons.shopActive,
          onTap: () => AppRefreshIndicator.handleBottomNavTap(
            targetRoute: AppRoutes.shopProfile,
            selected: current == 5,
            currentLocation: location,
            onNavigate: () => context.go(AppRoutes.shopProfile),
          ),
        ),
      ],
    );
  }
}

class ShopScaffold extends StatelessWidget {
  const ShopScaffold({
    super.key,
    required this.title,
    required this.body,
    this.appBarBottom,
    this.titleWidget,
    this.showBack = true,
    this.showBottomNav = true,
    this.showNotifications = true,
    this.extendBodyUnderTopCorners = false,
    this.extendBodyBehindTopBar = false,
    this.actions,
    this.bottom,
  });

  final String title;
  final Widget? titleWidget;
  final Widget body;
  final Widget? appBarBottom;
  final bool showBack;
  final bool showBottomNav;
  final bool showNotifications;
  final bool extendBodyUnderTopCorners;
  final bool extendBodyBehindTopBar;
  final List<Widget>? actions;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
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
                  child: _ShopDockedActionsHost(
                    showNotifications: showNotifications,
                    extraActions: actions,
                    child: appBarBottom!,
                  ),
                ),
              );
            },
          );

    final pinnedBottom = bottom == null
        ? null
        : CurvedBarSurface(
            edge: CurvedBarEdge.top,
            radius: BottomNavDesign.topRadius,
            backgroundColor: AppColors.surface,
            borderColor: AppColors.border,
            child: SafeArea(
              top: false,
              bottom: !showBottomNav,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  14,
                  AppSpacing.md,
                  AppSpacing.sm,
                ),
                child: bottom,
              ),
            ),
          );

    return AutoHideBarsScaffold(
      backgroundColor: AppColors.background,
      topBarBackgroundColor: AppBarDesign.background,
      topBar: ShopAppBar(
        title: title,
        titleWidget: titleWidget,
        showBack: showBack,
        showNotifications: showNotifications,
        showBottomBorder: appBarBottom == null,
        actions: actions,
      ),
      pinnedTopBar: pinnedTopBar,
      body: SafeArea(top: false, bottom: false, child: body),
      pinnedBottom: pinnedBottom,
      bottomBar: showBottomNav ? const ShopBottomNav() : null,
      extendBodyUnderTopCorners: extendBodyUnderTopCorners,
      extendBodyBehindTopBar: extendBodyBehindTopBar,
      resetKey: title,
    );
  }
}

/// Supplies live Shop action & Notifications buttons to pinned search toolbars
/// when the primary top AppBar collapses on scroll, matching Customer's docked behavior.
class _ShopDockedActionsHost extends ConsumerWidget {
  const _ShopDockedActionsHost({
    required this.showNotifications,
    this.extraActions,
    required this.child,
  });

  final bool showNotifications;
  final List<Widget>? extraActions;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final docked = <Widget>[
      ...?extraActions,
      if (showNotifications)
        AppBarCircleButton(
          tooltip: 'الإشعارات'.tr,
          icon: AppIcons.bell,
          badgeCount: ref.watch(shopUnreadNotificationsCountProvider),
          onTap: () => context.push(AppRoutes.shopNotifications),
        ),
    ];
    if (docked.isEmpty) return child;
    return DockedToolbarActionsScope(actions: docked, child: child);
  }
}

class ShopFeatureTile extends StatelessWidget {
  const ShopFeatureTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.icon,
    this.badge,
    this.trailingValue,
    this.badgeTone = BadgeTone.primary,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final IconData? icon;
  final String? badge;
  final String? trailingValue;
  final BadgeTone badgeTone;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadii.card),
      child: InkWell(
        onTap: AppHaptics.action(onTap),
        borderRadius: BorderRadius.circular(AppRadii.card),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(AppRadii.card),
          ),
          child: Row(
            children: [
              if (icon != null) ...[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.border),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 19, color: AppColors.text),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLang.tr(title),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: AppFont.bold,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      AppLang.tr(subtitle),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailingValue != null) ...[
                const SizedBox(width: AppSpacing.sm),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Text(
                    trailingValue!,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: AppFont.extraBold,
                      color: AppColors.text,
                    ),
                  ),
                ),
              ] else if (badge != null) ...[
                const SizedBox(width: AppSpacing.sm),
                AppStatusBadge(label: badge!, tone: badgeTone),
              ],
              const SizedBox(width: 6),
              Icon(AppIcons.forward, size: 15, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> confirmShopLogout(BuildContext context, WidgetRef ref) async {
  final confirmed = await AppBottomSheet.show<bool>(
    context: context,
    child: AppBottomSheetScaffold(
      title: 'تسجيل الخروج'.tr,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'هل تريد تسجيل الخروج من حساب المحل؟'.tr,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: AppSpacing.lg),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: AppPalette.white,
            ),
            onPressed: AppHaptics.action(() => Navigator.of(context).pop(true)),
            child: Text('تسجيل الخروج'.tr),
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
  if (confirmed == true) {
    await ref.read(authControllerProvider.notifier).signOut();
  }
}
