import 'package:flutter/material.dart';

import '../theme/app_design.dart';
import '../utils/app_haptics.dart';
import 'auto_hide_bars_scaffold.dart';

/// Circular AppBar icon button matching the exact visual language of the search
/// toolbar's voice/camera buttons (`AppColors.surfaceAlt` fill, subtle border,
/// 19px icon, optional count badge).
class AppBarCircleButton extends StatelessWidget {
  const AppBarCircleButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.badgeCount = 0,
    this.isActive = false,
    this.size = AppBarDesign.searchHeight,
    this.iconSize = 19,
    this.iconColor,
    this.margin,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;
  final int badgeCount;
  final bool isActive;
  final double size;
  final double iconSize;
  final Color? iconColor;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final heroScope = HeroTopBarOverlayScope.maybeOf(context);
    final overHero = heroScope?.useHeroForeground ?? false;
    final onWhiteBar = heroScope?.useLightSurfaceForeground ?? false;

    final resolvedIconColor = overHero
        ? AppPalette.white
        : onWhiteBar
        ? (onTap == null ? AppPalette.gray500 : AppPalette.ink)
        : (iconColor ??
              (onTap == null
                  ? AppColors.iconMuted
                  : (isActive ? AppColors.primaryDark : AppBarDesign.iconColor)));

    final resolvedFill = overHero
        ? const Color(0x45000000)
        : onWhiteBar
        ? (isActive ? AppPalette.gray200 : AppPalette.gray100)
        : (isActive ? AppColors.primarySoft : AppColors.surfaceAlt);

    final resolvedBorder = overHero
        ? const Color(0x40FFFFFF)
        : onWhiteBar
        ? (isActive ? AppPalette.gray400 : AppPalette.gray200)
        : (isActive ? AppColors.primaryBorder : AppColors.border);

    Widget button = Tooltip(
      message: tooltip,
      child: Material(
        color: resolvedFill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.button),
        ),
        child: InkWell(
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.button),
          ),
          onTap: onTap == null ? null : AppHaptics.action(onTap!),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadii.button),
              border: Border.all(color: resolvedBorder),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: iconSize, color: resolvedIconColor),
          ),
        ),
      ),
    );

    if (badgeCount > 0) {
      button = Badge(
        label: Text(badgeCount > 99 ? '99+' : '$badgeCount'),
        backgroundColor: onWhiteBar
            ? AppPalette.ink
            : AppBarDesign.badgeBackground,
        textColor: onWhiteBar ? AppPalette.white : AppBarDesign.badgeText,
        offset: const Offset(-2, 2),
        child: button,
      );
    }

    if (margin != null) {
      button = Padding(padding: margin!, child: button);
    }

    return Center(child: button);
  }
}
