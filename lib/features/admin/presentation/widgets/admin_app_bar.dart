import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_design.dart';
import '../../../../core/widgets/app_bar_circle_button.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/auto_hide_bars_scaffold.dart';
import '../../../../core/widgets/curved_bar_surface.dart';
import 'admin_bottom_nav.dart';

class AdminAppBar extends StatelessWidget implements PreferredSizeWidget {
  const AdminAppBar({
    super.key,
    required this.title,
    this.titleWidget,
    this.showBack = true,
    this.showBottomBorder = true,
    this.actions,
  });

  final String title;
  final Widget? titleWidget;
  final bool showBack;
  final bool showBottomBorder;
  final List<Widget>? actions;

  @override
  Size get preferredSize => Size.fromHeight(
    showBottomBorder ? AppBarDesign.height : AppBarDesign.height - 10,
  );

  @override
  Widget build(BuildContext context) {
    final canPop = showBack && Navigator.of(context).canPop();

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
                  for (var i = 0; i < actions!.length; i++) ...[
                    actions![i],
                    if (i < actions!.length - 1) const SizedBox(width: 6),
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AdminScaffold extends StatelessWidget {
  const AdminScaffold({
    super.key,
    required this.title,
    required this.body,
    this.appBarBottom,
    this.titleWidget,
    this.showBack = true,
    this.showBottomNav = true,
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
                  child: (actions == null || actions!.isEmpty)
                      ? appBarBottom!
                      : DockedToolbarActionsScope(
                          actions: actions!,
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
      topBar: AdminAppBar(
        title: title,
        titleWidget: titleWidget,
        showBack: showBack,
        showBottomBorder: appBarBottom == null,
        actions: actions,
      ),
      pinnedTopBar: pinnedTopBar,
      body: SafeArea(top: false, bottom: false, child: body),
      pinnedBottom: pinnedBottom,
      bottomBar: showBottomNav ? const AdminBottomNav() : null,
      extendBodyUnderTopCorners: extendBodyUnderTopCorners,
      extendBodyBehindTopBar: extendBodyBehindTopBar,
      resetKey: title,
    );
  }
}

/// Clean shadow-free feature tile matching ShopFeatureTile with monochrome
/// Iconsax badge, crisp border, optional value pill, and forward chevron.
class AdminFeatureTile extends StatelessWidget {
  const AdminFeatureTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.icon,
    this.code,
    this.badge,
    this.trailingValue,
    this.badgeTone = BadgeTone.primary,
  });

  final IconData? icon;

  /// Kept optional for backward compatibility; never displayed.
  final String? code;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? badge;
  final String? trailingValue;
  final BadgeTone badgeTone;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(CardDesign.radius),
      child: InkWell(
        onTap: AppHaptics.action(onTap),
        borderRadius: BorderRadius.circular(CardDesign.radius),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: 14,
          ),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(CardDesign.radius),
          ),
          child: Row(
            children: [
              if (icon != null) ...[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.border),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 19, color: AppColors.text),
                ),
                const SizedBox(width: AppSpacing.sm),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLang.tr(title),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
              if (trailingValue != null && trailingValue!.isNotEmpty) ...[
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
                      fontSize: 13,
                      fontWeight: AppFont.extraBold,
                      color: AppColors.text,
                    ),
                  ),
                ),
              ] else if (badge != null && badge!.isNotEmpty) ...[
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
