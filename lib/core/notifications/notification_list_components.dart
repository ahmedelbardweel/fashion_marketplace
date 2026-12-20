import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/admin/domain/models/catalog_models.dart';
import '../../features/auth/domain/models/user_role.dart';
import '../../router/routes.dart';
import '../theme/app_design.dart';
import '../utils/app_haptics.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/app_card.dart';
import '../widgets/app_skeleton.dart';
import 'notification_models.dart';
import 'read_notifications_provider.dart';

/// Navigates safely to a notification's deep-link route if valid for [role],
/// marking it as read immediately.
bool navigateToNotificationTarget({
  required BuildContext context,
  required WidgetRef ref,
  required AdminNotification notification,
  required UserRole role,
}) {
  ref.read(readNotificationIdsProvider.notifier).markRead(notification.id);

  final rawRoute = notification.route?.trim() ?? '';
  if (rawRoute.isEmpty) return false;

  final rolePrefix = switch (role) {
    UserRole.admin => AppRoutes.adminRoot,
    UserRole.shop => AppRoutes.shopRoot,
    UserRole.customer => AppRoutes.customerRoot,
  };
  if (!rawRoute.startsWith(rolePrefix)) return false;

  final router = GoRouter.maybeOf(context);
  if (router == null) return false;
  router.push(rawRoute);
  return true;
}

/// Groups a sorted list of notifications by date section (Today, Yesterday,
/// This Week, Earlier) preserving their existing sort order.
List<({String? header, AdminNotification? item})> buildNotificationSections(
  List<AdminNotification> items, {
  DateTime? now,
}) {
  final out = <({String? header, AdminNotification? item})>[];
  String? lastHeader;
  for (final item in items) {
    final section = notificationDateSectionTitle(item.createdAt, now: now);
    if (section != lastHeader) {
      lastHeader = section;
      out.add((header: section, item: null));
    }
    out.add((header: null, item: item));
  }
  return out;
}

class NotificationSectionHeader extends StatelessWidget {
  const NotificationSectionHeader({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs, bottom: 2),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: AppFont.bold,
              color: AppColors.textMuted,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Divider(
              height: 1,
              color: AppColors.divider.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}

/// Professional, interactive notification card with category icon/color,
/// optional rich image thumbnail, unread accent, relative time, badges,
/// and tap-to-open deep linking.
class NotificationItemCard extends StatelessWidget {
  const NotificationItemCard({
    super.key,
    required this.notification,
    required this.isUnread,
    this.onTap,
    this.onDismiss,
    this.extraBadges = const [],
  });

  final AdminNotification notification;
  final bool isUnread;
  final VoidCallback? onTap;
  final VoidCallback? onDismiss;
  final List<Widget> extraBadges;

  @override
  Widget build(BuildContext context) {
    final category = notification.category;
    final relativeTime = formatNotificationRelativeTime(notification.createdAt);
    final hasLink = notification.hasDeepLink && onTap != null;

    final card = AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: onTap == null ? null : AppHaptics.action(onTap!),
      backgroundColor: isUnread
          ? AppColors.primarySoft.withValues(
              alpha: AppColors.isDark ? 0.42 : 0.55,
            )
          : null,
      borderColor: isUnread ? AppColors.primaryBorder : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _NotificationLeading(
            category: category,
            imageUrl: notification.imageUrl,
            isUnread: isUnread,
          ),
          const SizedBox(width: AppSpacing.sm + 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1) Clean Header: Title + Unread Dot + Relative Time
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isUnread) ...[
                      Container(
                        margin: const EdgeInsets.only(top: 6),
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        notification.localizedTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: isUnread
                              ? AppFont.bold
                              : AppFont.semiBold,
                          color: AppColors.text,
                          height: 1.32,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      relativeTime,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: AppFont.medium,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),

                // 2) Message Body
                if (notification.body.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    notification.localizedBody,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                      height: 1.45,
                    ),
                  ),
                ],

                // 3) Quiet Footer: Neutral Category Tag + Subtle Actions
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceAlt,
                              borderRadius: BorderRadius.circular(
                                AppRadii.pill,
                              ),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Text(
                              category.shortLabel.tr,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: AppFont.semiBold,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                          ...extraBadges,
                        ],
                      ),
                    ),
                    if (hasLink)
                      Icon(
                        AppIcons.forward,
                        size: 14,
                        color: AppColors.iconMuted,
                      ),
                    if (onDismiss != null) ...[
                      const SizedBox(width: 6),
                      InkWell(
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        onTap: AppHaptics.action(onDismiss!),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            AppIcons.delete,
                            size: 15,
                            color: AppColors.iconMuted,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (onDismiss == null) return card;

    return Dismissible(
      key: ValueKey('notif_dismiss_${notification.id}'),
      direction: DismissDirection.endToStart,
      onUpdate: (details) {
        if (details.reached && !details.previousReached) AppHaptics.medium();
      },
      onDismissed: (_) => onDismiss!(),
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        decoration: BoxDecoration(
          color: AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(CardDesign.radius),
          border: Border.all(color: AppColors.borderStrong),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(AppIcons.delete, color: AppColors.icon, size: 17),
            const SizedBox(width: 6),
            Text(
              'حذف'.tr,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: AppFont.semiBold,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
      child: card,
    );
  }
}

class _NotificationLeading extends StatelessWidget {
  const _NotificationLeading({
    required this.category,
    required this.isUnread,
    this.imageUrl,
  });

  final NotificationCategory category;
  final bool isUnread;
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl;
    if (url != null && url.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(AppRadii.sm),
        child: AppNetworkImage(
          url,
          width: NotificationsDesign.iconBoxSize,
          height: NotificationsDesign.iconBoxSize,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _iconBox(),
        ),
      );
    }
    return _iconBox();
  }

  Widget _iconBox() {
    return Container(
      width: NotificationsDesign.iconBoxSize,
      height: NotificationsDesign.iconBoxSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isUnread ? AppColors.primarySoft : AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(AppRadii.sm),
        border: Border.all(
          color: isUnread ? AppColors.primaryBorder : AppColors.border,
        ),
      ),
      child: Icon(
        category.icon,
        color: isUnread ? AppColors.primaryDark : AppColors.iconMuted,
        size: NotificationsDesign.iconSize,
      ),
    );
  }
}

/// Confirmation bottom sheet before clearing all notifications.
Future<bool> confirmClearAllNotificationsSheet(BuildContext context) async {
  AppHaptics.warning();
  final confirmed = await AppBottomSheet.show<bool>(
    context: context,
    useSafeArea: true,
    child: AppBottomSheetScaffold(
      title: 'تفريغ الإشعارات'.tr,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppColors.errorSoft,
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.error.withValues(alpha: 0.28),
                ),
              ),
              child: Icon(AppIcons.delete, size: 26, color: AppColors.error),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'هل أنت متأكد من تفريغ وحذف جميع الإشعارات الحالية من القائمة؟'.tr,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              color: AppColors.textSecondary,
              height: 1.5,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'إلغاء',
                  variant: AppButtonVariant.secondary,
                  onPressed: () => Navigator.of(context).pop(false),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: SizedBox(
                  height: ButtonDesign.height,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.error,
                      foregroundColor: AppPalette.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          ButtonDesign.radius,
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    onPressed: () {
                      AppHaptics.error();
                      Navigator.of(context).pop(true);
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          AppIcons.delete,
                          size: 18,
                          color: AppPalette.white,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Flexible(
                          child: Text(
                            'تفريغ الكل'.tr,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: AppFont.bold,
                              color: AppPalette.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
  return confirmed == true;
}

/// Compact "Mark all as read" bar shown whenever there are unread notifications.
class MarkAllReadActionChip extends StatelessWidget {
  const MarkAllReadActionChip({
    super.key,
    required this.unreadCount,
    required this.onMarkAllRead,
  });

  final int unreadCount;
  final VoidCallback onMarkAllRead;

  @override
  Widget build(BuildContext context) {
    if (unreadCount <= 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        0,
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(AppRadii.pill),
            ),
            child: Text(
              '$unreadCount ${'غير مقروء'.tr}',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: AppFont.bold,
                color: AppColors.primaryDark,
              ),
            ),
          ),
          const Spacer(),
          TextButton.icon(
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            ),
            onPressed: AppHaptics.action(onMarkAllRead),
            icon: const Icon(Icons.done_all_rounded, size: 16),
            label: Text(
              'تحديد الكل كمقروء'.tr,
              style: const TextStyle(fontSize: 12, fontWeight: AppFont.bold),
            ),
          ),
        ],
      ),
    );
  }
}
