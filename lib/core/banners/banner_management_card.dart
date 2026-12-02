import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';

import '../../features/admin/domain/models/catalog_models.dart';
import '../theme/app_design.dart';
import '../widgets/app_skeleton.dart';
import '../widgets/promo_banner_carousel.dart';
import 'banner_style_config.dart';

/// Unified, design-system-native management card for Shop & Admin banner lists.
/// Shows the real WYSIWYG [PromoBannerSlideCard] preview paired with a calm
/// neutral metadata + controls footer.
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

  String _scheduleSummary() {
    String fmt(DateTime dt) =>
        '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}';
    final s = banner.startsAt;
    final e = banner.endsAt;
    if (s != null && e != null) return '${fmt(s)} – ${fmt(e)}';
    if (s != null) return '${'من'.tr} ${fmt(s)}';
    if (e != null) return '${'حتى'.tr} ${fmt(e)}';
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final isSkeleton = AppSkeleton.isActive(context);
    final now = DateTime.now();
    final isScheduledFuture =
        banner.isActive &&
        banner.startsAt != null &&
        now.isBefore(banner.startsAt!);
    final isExpired =
        banner.endsAt != null && now.isAfter(banner.endsAt!);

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

    final scheduleText = _scheduleSummary();
    final hasCustomTarget =
        banner.targetType != BannerTargetType.defaultAction;
    final hasAudienceFilter =
        banner.audienceStyle != BannerAudienceStyle.all;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(CardDesign.radius),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Live WYSIWYG Preview (tapping opens customizer)
          PromoBannerSlideCard(
            banner: banner,
            height: 146,
            fallbackBadgeLabel: fallbackBadgeLabel ?? originLabel,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(CardDesign.radius - 1),
            ),
            onTap: busy ? null : onEdit,
          ),

          // Clean neutral metadata + controls footer
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm + 2,
              AppSpacing.md,
              AppSpacing.sm + 2,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Metadata pills row
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _MetaPill(
                      label: statusLabel,
                      dotColor: isSkeleton ? null : statusDotColor,
                    ),
                    if (originLabel != null && originLabel!.isNotEmpty)
                      _MetaPill(label: originLabel!.tr),
                    _MetaPill(label: banner.styleConfig.layout.labelAr.tr),
                    if (hasAudienceFilter)
                      _MetaPill(
                        label: banner.audienceStyle.labelAr.tr,
                        accent: true,
                      ),
                    if (hasCustomTarget)
                      _MetaPill(label: banner.targetType.labelAr.tr),
                    if (scheduleText.isNotEmpty)
                      _MetaPill(label: scheduleText),
                    if (showSortOrder && banner.sortOrder != 0)
                      _MetaPill(label: '#${banner.sortOrder}'),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Divider(height: 1, color: AppColors.border),
                const SizedBox(height: AppSpacing.xs),

                // Controls row
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: busy ? null : AppHaptics.action(onEdit),
                        borderRadius: BorderRadius.circular(AppRadii.sm),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                AppIcons.edit,
                                size: 15,
                                color: AppColors.primary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'تخصيص البنر'.tr,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: AppFont.bold,
                                  color: AppColors.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (onDelete != null) ...[
                      Tooltip(
                        message: 'حذف البنر'.tr,
                        child: InkWell(
                          onTap: busy ? null : AppHaptics.action(onDelete!),
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: AppColors.surfaceSubtle,
                              shape: BoxShape.circle,
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Icon(
                              AppIcons.delete,
                              size: 16,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                    ],
                    Transform.scale(
                      scale: 0.88,
                      child: Switch.adaptive(
                        value: isSkeleton ? false : banner.isActive,
                        activeThumbColor: isSkeleton
                            ? SkeletonDesign.highlight
                            : AppColors.primary,
                        onChanged: busy
                            ? null
                            : AppHaptics.change(onToggleActive),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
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
        color: accent ? AppColors.primarySoft : AppColors.surfaceSubtle,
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
