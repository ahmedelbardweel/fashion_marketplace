import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/ai/assistant_button.dart';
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
    final overlayStyle = AppColors.isDark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark;

    final barHeight = showBottomBorder
        ? AppBarDesign.height
        : AppBarDesign.height - 10;

    return CurvedBarSurface(
      edge: CurvedBarEdge.bottom,
      radius: AppBarDesign.bottomRadius,
      backgroundColor: AdminDesign.appBarBackground,
      borderColor: AppBarDesign.borderColor,
      showBorder: showBottomBorder,
      child: AppBar(
        toolbarHeight: barHeight,
        backgroundColor: Colors.transparent,
        foregroundColor: AppBarDesign.titleColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: overlayStyle,
        shape: const Border(),
        automaticallyImplyLeading: false,
        leading: canPop
            ? Padding(
                padding: const EdgeInsetsDirectional.only(start: AppSpacing.sm),
                child: AppBarCircleButton(
                  tooltip: 'رجوع'.tr,
                  icon: AppIcons.back,
                  onTap: () => Navigator.of(context).maybePop(),
                ),
              )
            : null,
        leadingWidth: canPop ? 56 : null,
        titleSpacing: canPop ? AppSpacing.xs : AppSpacing.md,
        centerTitle: false,
        title:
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
        actions: [
          for (final action in actions ?? <Widget>[]) ...[
            action,
            const SizedBox(width: 6),
          ],
          const AssistantAppBarDownloadIndicator(
            padding: EdgeInsetsDirectional.only(end: 6),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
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
    this.actions,
    this.bottom,
  });

  final String title;
  final Widget? titleWidget;
  final Widget body;
  final Widget? appBarBottom;
  final bool showBack;
  final bool showBottomNav;
  final List<Widget>? actions;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    final pinnedTopBar = appBarBottom == null
        ? null
        : CurvedBarSurface(
            edge: CurvedBarEdge.bottom,
            radius: AppBarDesign.bottomRadius,
            backgroundColor: AdminDesign.appBarBackground,
            borderColor: AppBarDesign.borderColor,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: appBarBottom!,
            ),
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
      backgroundColor: SellerDesign.pageBackground,
      topBarBackgroundColor: AdminDesign.appBarBackground,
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
      resetKey: title,
    );
  }
}

/// Clean shadow-free feature tile matching ShopFeatureTile (zero dev codes, zero body icons).
class AdminFeatureTile extends StatelessWidget {
  const AdminFeatureTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.code,
    this.badge,
    this.trailingValue,
    this.badgeTone = BadgeTone.primary,
  });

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
      color: SellerDesign.statCardBackground,
      borderRadius: BorderRadius.circular(CardDesign.radius),
      child: InkWell(
        onTap: AppHaptics.action(onTap),
        borderRadius: BorderRadius.circular(CardDesign.radius),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            border: Border.all(color: SellerDesign.statCardBorder),
            borderRadius: BorderRadius.circular(CardDesign.radius),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLang.tr(title),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: AppFont.bold,
                      ),
                    ),
                    const SizedBox(height: 3),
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
              if (badge != null && badge!.isNotEmpty) ...[
                const SizedBox(width: AppSpacing.sm),
                AppStatusBadge(label: badge!, tone: badgeTone),
              ],
              if (trailingValue != null && trailingValue!.isNotEmpty) ...[
                const SizedBox(width: AppSpacing.sm),
                Text(
                  trailingValue!,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: AppFont.extraBold,
                    color: AppColors.text,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
