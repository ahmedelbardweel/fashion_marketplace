import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_design.dart';
import '../../../../core/utils/media_picker.dart';
import '../../../../core/utils/snackbar_utils.dart';
import '../../../../core/widgets/app_bar_circle_button.dart';
import '../../../../core/widgets/app_bottom_sheet.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../admin/domain/models/payment_method.dart';
import '../../../admin/domain/models/subscription_models.dart';
import '../../domain/models/shop.dart';
import '../providers/shop_providers.dart';
import '../widgets/shop_components.dart';
import '../widgets/shop_shell.dart';
import '../widgets/subscription_payment_section.dart';

/// Full-screen Shop Subscription Renewal & Upgrade flow matching the exact
/// section layout, status badges, and pinned bottom summary bar of Customer Checkout.
class ShopSubscriptionRenewScreen extends ConsumerStatefulWidget {
  const ShopSubscriptionRenewScreen({super.key});

  @override
  ConsumerState<ShopSubscriptionRenewScreen> createState() =>
      _ShopSubscriptionRenewScreenState();
}

class _ShopSubscriptionRenewScreenState
    extends ConsumerState<ShopSubscriptionRenewScreen> {
  SubscriptionPlan? _selectedPlan;
  String? _selectedPlanId;
  PaymentMethod? _selectedPaymentMethod;
  String? _selectedPaymentMethodId;
  PickedBytes? _pickedReceipt;
  final _notesCtrl = TextEditingController();
  var _submitting = false;

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitRenewal() async {
    if (_submitting) return;
    FocusScope.of(context).unfocus();

    if (_selectedPlanId == null || _selectedPlanId!.isEmpty) {
      showAppSnackBar(
        context,
        'يرجى اختيار باقة الاشتراك أولاً'.tr,
        isError: true,
      );
      return;
    }
    if (_selectedPaymentMethodId == null ||
        _selectedPaymentMethodId!.isEmpty) {
      showAppSnackBar(
        context,
        'يرجى اختيار حساب التحويل أولاً'.tr,
        isError: true,
      );
      return;
    }
    if (_pickedReceipt == null) {
      showAppSnackBar(
        context,
        'يرجى إرفاق صورة إشعار تحويل الاشتراك'.tr,
        isError: true,
      );
      return;
    }

    setState(() => _submitting = true);
    final actions = ref.read(shopActionProvider.notifier);
    try {
      final receiptUrl = await ref
          .read(shopRepositoryProvider)
          .uploadSubscriptionReceipt(
            bytes: _pickedReceipt!.bytes,
            fileName: _pickedReceipt!.fileName,
            contentType: _pickedReceipt!.contentType,
          );

      final ok = await actions.submitSubscriptionRenewal(
        planId: _selectedPlanId!,
        paymentMethodId: _selectedPaymentMethodId!,
        receiptUrl: receiptUrl,
        notes: _notesCtrl.text,
      );
      if (!mounted) return;
      if (!ok) {
        setState(() => _submitting = false);
        final err = ref.read(shopActionProvider).error;
        showAppSnackBar(
          context,
          err == null ? 'تعذر إرسال طلب التجديد'.tr : actions.errorMessage(err),
          isError: true,
        );
        return;
      }

      ref.invalidate(myShopFinancialStatementProvider);
      ref.invalidate(myShopProvider);
      AppHaptics.play(HapticCue.order);

      if (mounted) {
        setState(() {
          _submitting = false;
          _pickedReceipt = null;
          _notesCtrl.clear();
        });
      }

      await AppBottomSheet.show<void>(
        context: context,
        isDismissible: false,
        enableDrag: false,
        child: AppBottomSheetScaffold(
          title: 'تجديد اشتراك المتجر'.tr,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: CheckoutDesign.successIconBackground,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    AppIcons.checkCircleFilled,
                    color: CheckoutDesign.successIcon,
                    size: CheckoutDesign.successIconSize,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'تم إرسال إشعار تجديد الاشتراك بنجاح'.tr,
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: AppFont.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'تم إرسال إشعار تجديد الاشتراك وستقوم الإدارة بمراجعته'.tr,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: AppColors.textMuted),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.lg),
              AppButton(
                label: 'حسناً'.tr,
                onPressed: () {
                  Navigator.of(context).pop();
                  if (mounted && Navigator.of(context).canPop()) {
                    context.pop();
                  }
                },
              ),
            ],
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() => _submitting = false);
        showAppSnackBar(
          context,
          actions.errorMessage(error),
          isError: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final shop = ref.watch(myShopProvider).asData?.value;
    final statement = ref.watch(myShopFinancialStatementProvider).asData?.value;
    final isLocked =
        shop != null &&
        shop.visibleStatus == ShopStatus.approved &&
        !shop.isSubscriptionActive;
    final hasPendingRenewal =
        (shop?.isSubscriptionPending ?? false) ||
        (statement?.hasPendingRenewal ?? false);
    final isExpired = shop?.isSubscriptionExpired ?? false;

    final hasPlan = _selectedPlanId != null && _selectedPlanId!.isNotEmpty;
    final hasReceipt = _pickedReceipt != null;
    final planName = _selectedPlan?.displayName ?? '';
    final planPrice = _selectedPlan?.price ?? 0;

    return PopScope(
      canPop: !isLocked,
      child: ShopScaffold(
        title: isLocked ? 'تفعيل اشتراك المتجر'.tr : 'تجديد اشتراك المتجر'.tr,
        showBack: !isLocked,
        showBottomNav: false,
        showNotifications: !isLocked,
        actions: isLocked
            ? [
                AppBarCircleButton(
                  tooltip: 'تحديث الحالة'.tr,
                  icon: AppIcons.refresh,
                  onTap: () {
                    ref.invalidate(myShopProvider);
                    ref.invalidate(myShopFinancialStatementProvider);
                  },
                ),
                AppBarCircleButton(
                  tooltip: 'تسجيل الخروج'.tr,
                  icon: AppIcons.logout,
                  onTap: () => confirmShopLogout(context, ref),
                ),
              ]
            : null,
        body: AppRefreshIndicator(
          onRefresh: () async {
            await Future.wait([
              ref.refresh(myShopProvider.future),
              ref.refresh(myShopFinancialStatementProvider.future),
            ]);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.xl,
            ),
            children: [
              if (isLocked) ...[
                if (hasPendingRenewal)
                  ShopNoticeBanner(
                    title: 'طلب الاشتراك قيد مراجعة الإدارة'.tr,
                    message:
                        'تم استلام إشعار التحويل بنجاح. سيُفتح حساب متجرك تلقائياً فور موافقة الإدارة.'
                            .tr,
                    tone: BadgeTone.warning,
                    actionLabel: 'تحديث الحالة'.tr,
                    onAction: () {
                      ref.invalidate(myShopProvider);
                      ref.invalidate(myShopFinancialStatementProvider);
                    },
                  )
                else
                  ShopNoticeBanner(
                    title: isExpired
                        ? 'انتهت مدة اشتراك متجرك'.tr
                        : 'اشتراك المتجر غير مفعّل'.tr,
                    message:
                        'لا يمكن استخدام لوحة المتجر قبل اختيار باقة الاشتراك وإرفاق إشعار التحويل واعتماده من الإدارة.'
                            .tr,
                    tone: BadgeTone.error,
                  ),
                const SizedBox(height: AppSpacing.md),
              ],
          // ===================================================================
          // 1) اختيار باقة الاشتراك
          // ===================================================================
          Row(
            children: [
              Expanded(
                child: Text(
                  'اختر باقة الاشتراك'.tr,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: AppFont.bold),
                ),
              ),
              AppStatusBadge(
                label: hasPlan ? 'تم الاختيار'.tr : 'مطلوب'.tr,
                tone: hasPlan ? BadgeTone.success : BadgeTone.warning,
              ),
            ],
          ),
          const SizedBox(height: 6),
          SubscriptionPlanPicker(
            selectedPlanId: _selectedPlanId,
            enabled: !_submitting,
            onPlanSelected: (plan) => setState(() {
              _selectedPlan = plan;
              _selectedPlanId = plan.id;
            }),
          ),

          const SizedBox(height: AppSpacing.md),

          // ===================================================================
          // 2) الدفع وإشعار الحوالة (مطابق 1:1 لواجهة إتمام الطلب عند العميل)
          // ===================================================================
          Row(
            children: [
              Expanded(
                child: Text(
                  'الدفع وإشعار الحوالة'.tr,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: AppFont.bold),
                ),
              ),
              AppStatusBadge(
                label: hasReceipt ? 'تم الرفع'.tr : 'مطلوب'.tr,
                tone: hasReceipt ? BadgeTone.success : BadgeTone.warning,
              ),
            ],
          ),
          const SizedBox(height: 6),
          AppCard(
            padding: const EdgeInsets.all(AppSpacing.sm),
            borderColor: hasReceipt
                ? AppColors.success.withValues(alpha: 0.45)
                : AppColors.border,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (planName.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: CheckoutDesign.optionSelectedBackground,
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${'المبلغ المطلوب تحويله'.tr} ($planName)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: AppFont.bold,
                              color: AppColors.text,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Text(
                          AppFormat.price(planPrice),
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: AppFont.extraBold,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                AdminPaymentAccountsPicker(
                  selectedPaymentMethodId: _selectedPaymentMethodId,
                  enabled: !_submitting,
                  onPaymentMethodSelected: (pm) => setState(() {
                    _selectedPaymentMethod = pm;
                    _selectedPaymentMethodId = pm.id;
                  }),
                ),
                const Divider(height: AppSpacing.md),
                TransferReceiptUploader(
                  pickedReceiptBytes: _pickedReceipt?.bytes,
                  pickedReceiptName: _pickedReceipt?.fileName,
                  existingReceiptUrl: null,
                  onReceiptPicked: (picked) =>
                      setState(() => _pickedReceipt = picked),
                  onReceiptCleared: () => setState(() => _pickedReceipt = null),
                  notesController: _notesCtrl,
                  enabled: !_submitting,
                ),
              ],
            ),
          ),

          if (_selectedPaymentMethod != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(AppIcons.info, size: 14, color: AppColors.textMuted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'بعد التحويل، سيتم تفعيل أو تمديد اشتراكك فور مراجعة الإدارة.'
                        .tr,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textMuted,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
        ),
        ),
        bottom: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasPlan) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    planName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: AppFont.semiBold,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                Text(
                  AppFormat.price(planPrice),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: AppFont.extraBold,
                    color: AppColors.text,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          AppButton(
            label: hasPendingRenewal
                ? 'تحديث الحالة'.tr
                : 'إرسال طلب تجديد الاشتراك'.tr,
            isLoading: _submitting,
            onPressed: _submitting
                ? null
                : hasPendingRenewal
                ? () {
                    ref.invalidate(myShopProvider);
                    ref.invalidate(myShopFinancialStatementProvider);
                  }
                : _submitRenewal,
          ),
        ],
      ),
      ),
    );
  }
}
