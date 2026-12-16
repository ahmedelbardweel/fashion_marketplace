import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';

import '../../features/admin/domain/models/catalog_models.dart';
import '../theme/app_design.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_skeleton.dart';
import '../widgets/promo_banner_carousel.dart';
import 'banner_style_config.dart';

/// Shared monochrome action sheet for managing a single banner
/// (customize/edit, pause/activate, or delete).
Future<void> showBannerManagementActionsSheet({
  required BuildContext context,
  required AdminBanner banner,
  required VoidCallback onEdit,
  required ValueChanged<bool> onToggleActive,
  VoidCallback? onDelete,
  String? originLabel,
  bool showSortOrder = false,
}) async {
  String fmt(DateTime dt) =>
      '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}';
  String scheduleSummary() {
    final s = banner.startsAt;
    final e = banner.endsAt;
    if (s != null && e != null) return '${fmt(s)} – ${fmt(e)}';
    if (s != null) return '${'من'.tr} ${fmt(s)}';
    if (e != null) return '${'حتى'.tr} ${fmt(e)}';
    return '';
  }

  final now = DateTime.now();
  final isScheduledFuture =
      banner.isActive &&
      banner.startsAt != null &&
      now.isBefore(banner.startsAt!);
  final isExpired = banner.endsAt != null && now.isAfter(banner.endsAt!);
  final statusLabel = !banner.isActive
      ? 'متوقف'.tr
      : isExpired
      ? 'منتهي'.tr
      : isScheduledFuture
      ? 'مجدول'.tr
      : 'نشط'.tr;
  final statusDotColor = !banner.isActive || isExpired
      ? AppColors.textMuted
      : isScheduledFuture
      ? AppColors.warning
      : AppColors.success;
  final scheduleText = scheduleSummary();
  final hasCustomTarget =
      banner.targetType != BannerTargetType.defaultAction;
  final hasAudienceFilter = banner.audienceStyle != BannerAudienceStyle.all;

  await AppBottomSheet.show<void>(
    context: context,
    child: AppBottomSheetScaffold(
      title: banner.localizedTitle.trim().isNotEmpty
          ? banner.localizedTitle
          : 'إدارة البنر'.tr,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: [
              _MetaPill(label: statusLabel, dotColor: statusDotColor),
              if (originLabel != null && originLabel.isNotEmpty)
                _MetaPill(label: originLabel.tr),
              _MetaPill(label: banner.styleConfig.layout.labelAr.tr),
              if (hasAudienceFilter)
                _MetaPill(
                  label: banner.audienceStyle.labelAr.tr,
                  accent: true,
                ),
              if (hasCustomTarget)
                _MetaPill(label: banner.targetType.labelAr.tr),
              if (scheduleText.isNotEmpty) _MetaPill(label: scheduleText),
              if (showSortOrder && banner.sortOrder != 0)
                _MetaPill(label: '#${banner.sortOrder}'),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Container(
            decoration: BoxDecoration(
              color: AppColors.surfaceAlt,
              borderRadius: BorderRadius.circular(AppRadii.lg),
              border: Border.all(color: AppColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _BannerActionRow(
                  icon: AppIcons.edit,
                  title: 'تخصيص البنر'.tr,
                  subtitle: 'تعديل العنوان، الصورة، الألوان والوجهة'.tr,
                  onTap: () {
                    Navigator.of(context).pop();
                    onEdit();
                  },
                ),
                Divider(height: 1, thickness: 1, color: AppColors.border),
                _BannerActionRow(
                  icon: banner.isActive ? AppIcons.eyeOff : AppIcons.eye,
                  title: banner.isActive
                      ? 'إيقاف البنر مؤقتاً'.tr
                      : 'تفعيل البنر'.tr,
                  subtitle: banner.isActive
                      ? 'إخفاء البنر مؤقتاً من واجهة العملاء'.tr
                      : 'إظهار البنر مجدداً في واجهة العملاء'.tr,
                  onTap: () {
                    Navigator.of(context).pop();
                    onToggleActive(!banner.isActive);
                  },
                ),
                if (onDelete != null) ...[
                  Divider(height: 1, thickness: 1, color: AppColors.border),
                  _BannerActionRow(
                    icon: AppIcons.delete,
                    title: 'حذف البنر'.tr,
                    subtitle: 'إزالة البنر نهائياً من المتجر'.tr,
                    destructive: true,
                    onTap: () {
                      Navigator.of(context).pop();
                      onDelete();
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _BannerActionRow extends StatelessWidget {
  const _BannerActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final fgColor = destructive ? AppColors.error : AppColors.text;
    final badgeBg = destructive
        ? AppColors.error.withValues(alpha: 0.12)
        : AppColors.surface;
    final badgeBorder = destructive
        ? AppColors.error.withValues(alpha: 0.25)
        : AppColors.border;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: AppHaptics.action(onTap),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: badgeBg,
                  shape: BoxShape.circle,
                  border: Border.all(color: badgeBorder),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 18, color: fgColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: AppFont.bold,
                        color: fgColor,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textMuted,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                AppIcons.forward,
                size: 15,
                color: destructive
                    ? AppColors.error.withValues(alpha: 0.7)
                    : AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Clean, pure WYSIWYG banner preview matching the exact Home screen banner
/// with zero visual clutter overlaid on top. Tapping the banner opens an
/// INSHOW monochrome action sheet to edit/customize, toggle active, or delete.
class BannerManagementCard extends StatelessWidget {
  const BannerManagementCard({
    super.key,
    required this.banner,
    required this.onEdit,
    required this.onToggleActive,
    this.onDelete,
    this.originLabel,
    this.fallbackBadgeLabel,
    this.showSortOrder = false,
    this.busy = false,
  });

  final AdminBanner banner;
  final VoidCallback onEdit;
  final ValueChanged<bool> onToggleActive;
  final VoidCallback? onDelete;
  final String? originLabel;
  final String? fallbackBadgeLabel;
  final bool showSortOrder;
  final bool busy;

  Future<void> _openActionsSheet(BuildContext context) async {
    if (busy) return;
    await showBannerManagementActionsSheet(
      context: context,
      banner: banner,
      onEdit: onEdit,
      onToggleActive: onToggleActive,
      onDelete: onDelete,
      originLabel: originLabel,
      showSortOrder: showSortOrder,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isSkeleton = AppSkeleton.isActive(context);
    final isInactive = !isSkeleton && !banner.isActive;

    return Opacity(
      opacity: isInactive ? 0.58 : 1.0,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadii.lg),
          border: Border.all(color: AppColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: PromoBannerSlideCard(
          banner: banner,
          height: HomeDesign.bannerHeight,
          fallbackBadgeLabel: fallbackBadgeLabel ?? originLabel,
          borderRadius: BorderRadius.circular(AppRadii.lg - 1),
          onTap: busy || isSkeleton ? null : () => _openActionsSheet(context),
        ),
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({
    required this.label,
    this.dotColor,
    this.accent = false,
  });

  final String label;
  final Color? dotColor;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: accent ? AppColors.primarySoft : AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(
          color: accent
              ? AppColors.primary.withValues(alpha: 0.28)
              : AppColors.border,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dotColor != null) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: AppFont.semiBold,
              color: accent ? AppColors.primary : AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
