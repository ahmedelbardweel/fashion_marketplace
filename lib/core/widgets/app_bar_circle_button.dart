import 'package:flutter/material.dart';

import '../theme/app_design.dart';
import '../utils/app_haptics.dart';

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
    this.size = 40,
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
    final resolvedIconColor = iconColor ??
        (onTap == null
            ? AppColors.iconMuted
            : (isActive ? AppColors.primaryDark : AppBarDesign.iconColor));

    Widget button = Tooltip(
      message: tooltip,
      child: Material(
        color: isActive ? AppColors.primarySoft : AppColors.surfaceAlt,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap == null ? null : AppHaptics.action(onTap!),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: isActive ? AppColors.primaryBorder : AppColors.border,
              ),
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
        backgroundColor: AppBarDesign.badgeBackground,
        textColor: AppBarDesign.badgeText,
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
