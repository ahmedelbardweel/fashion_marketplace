import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_design.dart';
import '../../../../core/utils/app_haptics.dart';
import '../../../../core/utils/contact_launcher.dart';
import '../../../../core/utils/snackbar_utils.dart';
import '../../../../core/widgets/app_bottom_sheet.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../../core/widgets/loading_fixtures.dart';
import '../../domain/models/shop_product.dart';
import '../providers/shop_catalog_providers.dart';
import '../widgets/shop_components.dart';
import '../widgets/shop_shell.dart';

class ShopOrderDetailsScreen extends ConsumerStatefulWidget {
  const ShopOrderDetailsScreen({super.key, required this.orderId});

  final String orderId;

  @override
  ConsumerState<ShopOrderDetailsScreen> createState() =>
      _ShopOrderDetailsScreenState();
}

class _ShopOrderDetailsScreenState
    extends ConsumerState<ShopOrderDetailsScreen> {
  Future<void> _updateStatus(ShopOrder order, String nextStatus) async {
    if (nextStatus == 'cancelled') {
      AppHaptics.warning();
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogCtx) => AlertDialog(
          title: Text('إلغاء الطلب'.tr),
          content: Text(
            'هل أنت متأكد من إلغاء الطلب ${shortOrderCode(order.id)}؟ سيتم إشعار العميل بذلك.'
                .tr,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: Text('تراجع'.tr),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: Text(
                'تأكيد الإلغاء'.tr,
                style: TextStyle(color: AppColors.error),
              ),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    final actions = ref.read(shopCatalogActionProvider.notifier);
    final ok = await actions.updateOrderStatus(
      orderId: order.id,
      status: nextStatus,
    );
    if (!mounted) return;
    if (!ok) {
      final err = ref.read(shopCatalogActionProvider).error;
      showAppSnackBar(
        context,
        err == null ? 'تعذر تحديث حالة الطلب'.tr : actions.errorMessage(err),
        isError: true,
      );
      return;
    }
    AppHaptics.success();
    showAppSnackBar(context, 'تم تحديث حالة الطلب بنجاح'.tr);
  }

  Future<void> _openOtherStatusSheet(ShopOrder order) async {
    final chosen = await AppBottomSheet.show<String>(
      context: context,
      useSafeArea: true,
      child: AppBottomSheetScaffold(
        title: 'تغيير حالة الطلب'.tr,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (order.isActive) ...[
              const Divider(height: 16),
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                title: Text(
                  'إلغاء الطلب'.tr,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: AppFont.bold,
                    color: AppColors.error,
                  ),
                ),
                onTap: () => Navigator.of(context).pop('cancelled'),
              ),
            ],
          ],
        ),
      ),
    );

    if (chosen != null && mounted) {
      await _updateStatus(order, chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final orderAsync = ref.watch(shopOrderDetailsProvider(widget.orderId));
    final busy = ref.watch(shopCatalogActionProvider).isLoading;

    return orderAsync.skeletonWhen(
      placeholder: LoadingFixtures.shopOrders.first,
      error: (err, _) => ShopScaffold(
        title: 'إدارة الطلب'.tr,
        showBottomNav: false,
        showNotifications: false,
        body: ListView(
          padding: AppSpacing.page,
          children: [
            ShopNoticeBanner(
              title: 'تعذر تحميل تفاصيل الطلب',
              message: ref.read(shopCatalogRepositoryProvider).mapError(err),
              tone: BadgeTone.error,
              actionLabel: 'إعادة المحاولة',
              onAction: () =>
                  ref.invalidate(shopOrderDetailsProvider(widget.orderId)),
            ),
          ],
        ),
      ),
      data: (order) {
        if (order == null) {
          return ShopScaffold(
            title: 'إدارة الطلب'.tr,
            showBottomNav: false,
            showNotifications: false,
            body: AppEmpty(
              icon: AppIcons.orders,
              message: 'الطلب غير موجود'.tr,
            ),
          );
        }

        final shortId = order.id.length > 8
            ? order.id.substring(0, 8).toUpperCase()
            : order.id.toUpperCase();
        final customerName = (order.customerName?.trim().isNotEmpty ?? false)
            ? order.customerName!.trim()
            : (order.customerEmail?.trim().isNotEmpty ?? false)
            ? order.customerEmail!.trim()
            : 'عميل'.tr;
        final customerPhone = order.phone?.trim() ?? '';
        final customerAddress = order.deliveryAddress?.trim() ?? '';
        final nextStep = shopNextStep(order);

        return ShopScaffold(
          title: 'طلب #$shortId'.tr,
          showBottomNav: false,
          showNotifications: false,
          bottom: order.isActive && order.status != "shipped"
              ? _ShopOrderStickyBar(
                  order: order,
                  busy: busy,
                  needsPaymentCheck: false,
                  primaryLabel: nextStep == null
                      ? null
                      : nextStep == 'shipped'
                      ? 'سلّمت الطرد للمندوب'.tr
                      : orderActionLabel(nextStep).tr,
                  onPrimaryPressed: nextStep == null
                      ? null
                      : () => _updateStatus(order, nextStep),
                  onMorePressed: () => _openOtherStatusSheet(order),
                )
              : null,
          body: AppRefreshIndicator(
            onRefresh: () =>
                ref.refresh(shopOrderDetailsProvider(widget.orderId).future),
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
                AppSpacing.lg,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ── 1) حالة الطلب والمراحل ─────────────────────────────────
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'مراحل الطلب'.tr,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: AppFont.bold,
                            color: AppColors.text,
                          ),
                        ),
                      ),
                      AppStatusBadge(
                        label: order.statusLabel,
                        tone: orderStatusTone(order.status),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  AppCard(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _ShopOrderProgressBar(
                          currentStep: order.statusStep,
                          isCancelled: order.isCancelled,
                          isPickup: order.isCustomerPickup,
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              formatShopDateTime(order.createdAt),
                              style: TextStyle(
                                fontSize: 11.5,
                                color: AppColors.textMuted,
                              ),
                            ),
                            Text(
                              order.deliveryModeLabel.tr,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: AppFont.semiBold,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: AppSpacing.md),

                  // ── 3) بيانات العميل والتواصل ──────────────────────────────
                  Text(
                    'العميل والتواصل'.tr,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: AppFont.bold,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 6),
                  AppCard(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          customerName,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: AppFont.bold,
                            color: AppColors.text,
                          ),
                        ),
                        if (customerAddress.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            customerAddress,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                        if (customerPhone.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            customerPhone,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                        if (order.notes != null &&
                            order.notes!.trim().isNotEmpty) ...[
                          const Divider(height: 16),
                          Text(
                            '${'ملاحظة العميل'.tr}: ${order.notes!.trim()}',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppColors.text,
                            ),
                          ),
                        ],
                        if (customerPhone.isNotEmpty ||
                            customerAddress.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              if (customerPhone.isNotEmpty) ...[
                                Expanded(
                                  child: _ShopContactBtn(
                                    label: 'واتساب'.tr,
                                    icon: Icons.chat_bubble_outline_rounded,
                                    accent: const Color(0xFF16A34A),
                                    onTap: () => launchWhatsAppChat(
                                      context,
                                      phone: customerPhone,
                                      message:
                                          'مرحباً $customerName، نتواصل معك بخصوص طلبك رقم #$shortId',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: _ShopContactBtn(
                                    label: 'اتصال'.tr,
                                    icon: AppIcons.phone,
                                    onTap: () =>
                                        launchPhoneCall(context, customerPhone),
                                  ),
                                ),
                              ],
                              if (customerAddress.isNotEmpty) ...[
                                if (customerPhone.isNotEmpty)
                                  const SizedBox(width: 6),
                                Expanded(
                                  child: _ShopContactBtn(
                                    label: 'نسخ العنوان'.tr,
                                    icon: Icons.copy_rounded,
                                    onTap: () => copyTextWithFeedback(
                                      context,
                                      text: customerAddress,
                                      label: 'العنوان'.tr,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),

                  // ── 5) القطع المطلوبة والملخص المالي ───────────────────────
                  Text(
                    '${'القطع المطلوبة'.tr} (${order.items.length})',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: AppFont.bold,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 6),
                  AppCard(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    child: Column(
                      children: [
                        if (order.items.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              'تفاصيل القطع غير متوفرة حالياً'.tr,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textMuted,
                              ),
                            ),
                          )
                        else
                          for (var i = 0; i < order.items.length; i++) ...[
                            if (i > 0) const Divider(height: 14),
                            _ShopOrderItemRow(item: order.items[i]),
                          ],
                        const Divider(height: 18),
                        _ShopSummaryRow(
                          label: 'قيمة المنتجات'.tr,
                          value: AppFormat.price(order.effectiveSubtotal),
                        ),
                        _ShopSummaryRow(
                          label: 'عمولة المنصة'.tr,
                          value: AppFormat.price(order.commission),
                        ),

                        const Divider(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'مستحقاتك'.tr,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: AppFont.bold,
                                color: AppColors.text,
                              ),
                            ),
                            Text(
                              AppFormat.price(order.netAmount),
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: AppFont.extraBold,
                                color: AppColors.text,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ShopOrderProgressBar extends StatelessWidget {
  const _ShopOrderProgressBar({
    required this.currentStep,
    required this.isCancelled,
    required this.isPickup,
  });

  final int currentStep;
  final bool isCancelled;
  final bool isPickup;

  @override
  Widget build(BuildContext context) {
    if (isCancelled) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.errorSoft,
          borderRadius: BorderRadius.circular(AppRadii.sm),
        ),
        child: Text(
          'هذا الطلب ملغي'.tr,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: AppFont.bold,
            color: AppColors.error,
          ),
        ),
      );
    }

    final labels = [
      'انتظار'.tr,
      'مؤكد'.tr,
      'تجهيز'.tr,
      isPickup ? 'استلام'.tr : 'شحن'.tr,
      'تسليم'.tr,
    ];

    return Row(
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          Expanded(
            child: Column(
              children: [
                Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: (i + 1) <= currentStep
                        ? AppColors.primary
                        : AppColors.border,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  labels[i],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: (i + 1) == currentStep
                        ? AppFont.bold
                        : AppFont.medium,
                    color: (i + 1) <= currentStep
                        ? AppColors.text
                        : AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          if (i < labels.length - 1) const SizedBox(width: 4),
        ],
      ],
    );
  }
}

class _ShopOrderStickyBar extends StatelessWidget {
  const _ShopOrderStickyBar({
    required this.order,
    required this.busy,
    required this.needsPaymentCheck,
    required this.primaryLabel,
    required this.onPrimaryPressed,
    required this.onMorePressed,
  });

  final ShopOrder order;
  final bool busy;
  final bool needsPaymentCheck;
  final String? primaryLabel;
  final VoidCallback? onPrimaryPressed;
  final VoidCallback onMorePressed;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (primaryLabel != null && onPrimaryPressed != null)
          Expanded(
            child: AppButton(
              label: primaryLabel!,
              isLoading: busy,
              onPressed: onPrimaryPressed,
            ),
          ),
        const SizedBox(width: 8),
        SizedBox(
          height: 48,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.text,
              side: BorderSide(color: AppColors.border),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.button),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            onPressed: busy ? null : AppHaptics.action(onMorePressed),
            child: Text(
              'المزيد'.tr,
              style: const TextStyle(fontSize: 13, fontWeight: AppFont.bold),
            ),
          ),
        ),
      ],
    );
  }
}

class _ShopContactBtn extends StatelessWidget {
  const _ShopContactBtn({
    required this.label,
    required this.icon,
    required this.onTap,
    this.accent,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final fg = accent ?? AppColors.text;
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadii.sm),
      onTap: AppHaptics.action(onTap),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        decoration: BoxDecoration(
          color: AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(AppRadii.sm),
          border: Border.all(
            color: accent != null
                ? accent!.withValues(alpha: 0.32)
                : AppColors.border,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: fg),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: AppFont.bold,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShopOrderItemRow extends StatelessWidget {
  const _ShopOrderItemRow({required this.item});

  final ShopOrderItem item;

  @override
  Widget build(BuildContext context) {
    final hasImage =
        item.imagePath != null && item.imagePath!.trim().isNotEmpty;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (hasImage) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(0),
            child: AppNetworkImage(
              item.imagePath!.trim(),
              width: 44,
              height: 44,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.productName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: AppFont.bold,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  if (item.variantInfo != null &&
                      item.variantInfo!.trim().isNotEmpty)
                    item.variantInfo!.trim(),
                  '${'الكمية'.tr}: ${item.quantity}',
                ].join(' · '),
                style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          AppFormat.price(item.totalPrice),
          style: TextStyle(
            fontSize: 13,
            fontWeight: AppFont.bold,
            color: AppColors.text,
          ),
        ),
      ],
    );
  }
}

class _ShopSummaryRow extends StatelessWidget {
  const _ShopSummaryRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: AppFont.semiBold,
            color: AppColors.text,
          ),
        ),
      ],
    );
  }
}
