import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_design.dart';
import '../../../../core/utils/snackbar_utils.dart';
import '../../../../core/utils/validators.dart';
import '../../../../core/widgets/app_bar_circle_button.dart';
import '../../../../core/widgets/app_bottom_sheet.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/app_skeleton.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/receipt_image_viewer.dart';
import '../../../../router/routes.dart';
import '../../domain/models/subscription_models.dart';
import '../providers/admin_providers.dart';
import '../widgets/admin_app_bar.dart';
import '../widgets/admin_components.dart';

const _placeholderOverview = AdminSubscriptionPayoutOverview(
  totalSubscriptionRevenue: 360,
  activeSubscriptionsCount: 8,
  expiredSubscriptionsCount: 1,
  pendingSubscriptionsCount: 2,
  totalShopsSales: 4820,
  totalPaidToShops: 3200,
  totalOwedToShops: 1620,
  shops: [
    ShopFinancialSummary(
      shopId: 'sk_shop_1',
      shopName: 'متجر أناقة غزة',
      shopCity: 'غزة',
      subscriptionStatus: 'active',
      subscriptionPlanName: 'الباقة الشهرية',
      subscriptionPrice: 30,
      totalOrders: 16,
      deliveredOrders: 12,
      inProgressOrders: 3,
      cancelledOrders: 1,
      verifiedSales: 1850,
      totalPaidOut: 1200,
      remainingOwed: 650,
    ),
    ShopFinancialSummary(
      shopId: 'sk_shop_2',
      shopName: 'بوتيك الرمال',
      shopCity: 'غزة',
      subscriptionStatus: 'active',
      subscriptionPlanName: 'باقة 3 شهور',
      subscriptionPrice: 80,
      totalOrders: 9,
      deliveredOrders: 8,
      inProgressOrders: 1,
      verifiedSales: 970,
      totalPaidOut: 500,
      remainingOwed: 470,
    ),
  ],
);

class AdminRevenueScreen extends ConsumerStatefulWidget {
  const AdminRevenueScreen({super.key});

  @override
  ConsumerState<AdminRevenueScreen> createState() => _AdminRevenueScreenState();
}

class _AdminRevenueScreenState extends ConsumerState<AdminRevenueScreen> {
  int _selectedTab = 0; // 0: Subscription Requests, 1: Shop Subscriptions
  String _shopSearch = '';
  String _subFilter = 'all'; // 'all' | 'pending' | 'approved' | 'rejected'

  String _formatDate(DateTime? dt) {
    if (dt == null) return '—';
    final l = dt.toLocal();
    return '${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')}/${l.year}';
  }

  String _formatDateTime(DateTime? dt) {
    if (dt == null) return '—';
    final l = dt.toLocal();
    return '${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')}/${l.year} • ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _reviewSubscription(
    ShopSubscriptionRecord record, {
    required bool approve,
  }) async {
    String? rejectionReason;

    if (!approve) {
      final reasonCtrl = TextEditingController();
      final formKey = GlobalKey<FormState>();
      final confirmed = await AppBottomSheet.show<bool>(
        context: context,
        isScrollControlled: true,
        child: Builder(
          builder: (sheetCtx) => AppBottomSheetScaffold(
            title: 'رفض إشعار الاشتراك'.tr,
            child: Form(
              key: formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'اكتب سبب رفض إشعار اشتراك "${record.shopName}" ليصل للتاجر.'
                        .tr,
                    style: Theme.of(sheetCtx).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppTextField(
                    controller: reasonCtrl,
                    label: 'سبب الرفض *'.tr,
                    maxLines: 3,
                    validator: (v) =>
                        Validators.required(v, field: 'سبب الرفض'.tr),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppButton(
                    label: 'تأكيد الرفض'.tr,
                    onPressed: () {
                      if (formKey.currentState?.validate() != true) return;
                      Navigator.of(sheetCtx).pop(true);
                    },
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  AppButton(
                    label: 'إلغاء'.tr,
                    variant: AppButtonVariant.secondary,
                    onPressed: () => Navigator.of(sheetCtx).pop(false),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      rejectionReason = reasonCtrl.text.trim();
      reasonCtrl.dispose();
      if (confirmed != true) return;
    }

    final actions = ref.read(adminActionProvider.notifier);
    final ok = await actions.reviewSubscription(
      subscriptionId: record.id,
      approve: approve,
      rejectionReason: rejectionReason,
      shopId: record.shopId,
    );
    if (!mounted) return;
    if (!ok) {
      final err = ref.read(adminActionProvider).error;
      showAppSnackBar(
        context,
        err == null ? 'تعذر تحديث حالة الاشتراك'.tr : actions.errorMessage(err),
        isError: true,
      );
      return;
    }
    showAppSnackBar(
      context,
      approve
          ? 'تم اعتماد وتفعيل اشتراك المتجر بنجاح'.tr
          : 'تم رفض إشعار الاشتراك وإشعار التاجر'.tr,
    );
  }

  @override
  Widget build(BuildContext context) {
    final overviewAsync = ref.watch(adminSubscriptionPayoutOverviewProvider);
    final busy = ref.watch(adminActionProvider).isLoading;

    return AdminScaffold(
      title: 'اشتراكات المحلات'.tr,
      actions: [
        AppBarCircleButton(
          tooltip: 'إدارة باقات الاشتراك'.tr,
          icon: AppIcons.payment,
          onTap: () => context.push(AppRoutes.adminSubscriptionPlans),
        ),
        AppBarCircleButton(
          tooltip: 'حسابات التحويل'.tr,
          icon: IconsaxPlusLinear.bank,
          onTap: () => context.push(AppRoutes.adminPaymentMethods),
        ),
      ],
      body: overviewAsync.skeletonWhen(
        onRetry: () => ref.invalidate(adminSubscriptionPayoutOverviewProvider),
        placeholder: _placeholderOverview,
        skipLoadingOnReload: true,
        error: (err, _) => ListView(
          padding: AppSpacing.page,
          children: [
            AdminNoticeBanner(
              title: 'تعذر تحميل بيانات الاشتراكات',
              message: ref.read(adminRepositoryProvider).mapError(err),
              tone: BadgeTone.error,
              actionLabel: 'إعادة المحاولة',
              onAction: () =>
                  ref.invalidate(adminSubscriptionPayoutOverviewProvider),
            ),
          ],
        ),
        data: (overview) {
          final filteredShops = overview.shops.where((s) {
            final q = _shopSearch.trim().toLowerCase();
            if (q.isEmpty) return true;
            return s.shopName.toLowerCase().contains(q) ||
                (s.shopCity?.toLowerCase().contains(q) ?? false) ||
                (s.ownerName?.toLowerCase().contains(q) ?? false);
          }).toList();

          final filteredSubs = overview.subscriptions.where((sub) {
            if (_subFilter == 'all') return true;
            return sub.status == _subFilter;
          }).toList();

          return AppRefreshIndicator(
            onRefresh: () =>
                ref.refresh(adminSubscriptionPayoutOverviewProvider.future),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: AppSpacing.withBottomClearance(context, AppSpacing.page),
              children: [
                if (overview.pendingSubscriptionsCount > 0) ...[
                  AdminNoticeBanner(
                    title:
                        '${'إشعارات اشتراك بانتظار المراجعة'.tr} (${overview.pendingSubscriptionsCount})',
                    message:
                        'هناك طلبات اشتراك أو تجديد جديدة مرفق معها إشعار الحوالة بانتظار التحقق والاعتماد.'
                            .tr,
                    tone: BadgeTone.warning,
                    actionLabel: 'مراجعة الإشعارات'.tr,
                    onAction: () => setState(() {
                      _selectedTab = 0;
                      _subFilter = 'pending';
                    }),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],

                // Top KPIs Row (Subscriptions only)
                Row(
                  children: [
                    Expanded(
                      child: AdminKpiCard(
                        label: 'إيرادات الاشتراكات',
                        value: AppFormat.price(
                          overview.totalSubscriptionRevenue,
                        ),
                        subtitle:
                            '${'نشط'.tr}: ${overview.activeSubscriptionsCount} · ${'منتهي'.tr}: ${overview.expiredSubscriptionsCount}',
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: AdminKpiCard(
                        label: 'بانتظار المراجعة',
                        value: '${overview.pendingSubscriptionsCount}',
                        subtitle:
                            '${'إجمالي الطلبات'.tr}: ${overview.subscriptions.length}',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),

                // Segment Switcher
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.zero,
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _AdminSegmentBtn(
                          label:
                              '${'إشعارات الاشتراكات'.tr} (${overview.subscriptions.length})',
                          selected: _selectedTab == 0,
                          onTap: () {
                            if (_selectedTab == 0) {
                              AppHaptics.silenceTap();
                              return;
                            }
                            AppHaptics.selection();
                            setState(() => _selectedTab = 0);
                          },
                        ),
                      ),
                      Expanded(
                        child: _AdminSegmentBtn(
                          label:
                              '${'حالة المحلات'.tr} (${overview.shops.length})',
                          selected: _selectedTab == 1,
                          onTap: () {
                            if (_selectedTab == 1) {
                              AppHaptics.silenceTap();
                              return;
                            }
                            AppHaptics.selection();
                            setState(() => _selectedTab = 1);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                if (_selectedTab == 0) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final entry in <(String, String)>[
                          ('all', 'الكل'.tr),
                          (
                            'pending',
                            '${'بانتظار المراجعة'.tr} (${overview.pendingSubscriptionsCount})',
                          ),
                          ('approved', 'معتمدة'.tr),
                          ('rejected', 'مرفوضة'.tr),
                        ]) ...[
                          InkWell(
                            onTap: () {
                              AppHaptics.selection();
                              setState(() => _subFilter = entry.$1);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.md,
                                vertical: 8,
                              ),
                              margin: const EdgeInsetsDirectional.only(
                                end: AppSpacing.xs,
                              ),
                              decoration: BoxDecoration(
                                color: _subFilter == entry.$1
                                    ? AppColors.primary
                                    : AppColors.surfaceAlt,
                                borderRadius: BorderRadius.zero,
                                border: Border.all(
                                  color: _subFilter == entry.$1
                                      ? AppColors.primary
                                      : AppColors.border,
                                ),
                              ),
                              child: Text(
                                entry.$2,
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(
                                      color: _subFilter == entry.$1
                                          ? AppColors.onPrimary
                                          : AppColors.text,
                                      fontWeight: _subFilter == entry.$1
                                          ? AppFont.bold
                                          : AppFont.medium,
                                    ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (filteredSubs.isEmpty)
                    AppEmpty(
                      icon: AppIcons.wallet,
                      title: 'لا توجد طلبات اشتراك هنا'.tr,
                      message:
                          'ستظهر هنا جميع طلبات اشتراك وتجديد المحلات مع صور إشعارات التحويل.'
                              .tr,
                    )
                  else
                    for (final sub in filteredSubs) ...[
                      _AdminSubscriptionRequestCard(
                        record: sub,
                        busy: busy,
                        formatDate: _formatDate,
                        formatDateTime: _formatDateTime,
                        onApprove: () =>
                            _reviewSubscription(sub, approve: true),
                        onReject: () =>
                            _reviewSubscription(sub, approve: false),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                ] else ...[
                  AppTextField(
                    label: 'بحث باسم المحل أو المدينة...'.tr,
                    prefixIcon: AppIcons.search,
                    onChanged: (v) => setState(() => _shopSearch = v),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (filteredShops.isEmpty)
                    AppEmpty(
                      icon: AppIcons.shop,
                      title: 'لا توجد محلات مطابقة'.tr,
                      message: 'ستظهر هنا حالة اشتراك كل محل وباقته الحالية.'.tr,
                    )
                  else
                    for (final shop in filteredShops) ...[
                      _AdminShopSubscriptionCard(
                        shop: shop,
                        formatDate: _formatDate,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _AdminShopSubscriptionCard extends StatelessWidget {
  const _AdminShopSubscriptionCard({
    required this.shop,
    required this.formatDate,
  });

  final ShopFinancialSummary shop;
  final String Function(DateTime?) formatDate;

  @override
  Widget build(BuildContext context) {
    final subTone = shop.isSubscriptionActive
        ? BadgeTone.success
        : (shop.isSubscriptionExpired ? BadgeTone.error : BadgeTone.warning);
    final subLabel = shop.isSubscriptionActive
        ? 'اشتراك نشط'.tr
        : (shop.isSubscriptionExpired
              ? 'اشتراك منتهي'.tr
              : (shop.subscriptionStatus == 'pending'
                    ? 'اشتراك قيد المراجعة'.tr
                    : 'غير مشترك'.tr));

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shop.shopName,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: AppFont.bold,
                      ),
                    ),
                    if ([
                      if (shop.shopCity?.isNotEmpty ?? false) shop.shopCity!,
                      if (shop.ownerName?.isNotEmpty ?? false) shop.ownerName!,
                    ].isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (shop.shopCity?.isNotEmpty ?? false)
                            shop.shopCity!,
                          if (shop.ownerName?.isNotEmpty ?? false)
                            shop.ownerName!,
                        ].join(' · '),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              AppStatusBadge(label: subLabel, tone: subTone),
            ],
          ),
          if ((shop.subscriptionPlanName?.isNotEmpty ?? false) ||
              shop.subscriptionEndsAt != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                borderRadius: BorderRadius.zero,
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      shop.subscriptionPlanName?.isNotEmpty ?? false
                          ? '${shop.subscriptionPlanName!}${shop.subscriptionPrice != null ? ' · ${AppFormat.price(shop.subscriptionPrice!)}' : ''}'
                          : 'بدون باقة'.tr,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: AppFont.semiBold,
                        color: AppColors.text,
                      ),
                    ),
                  ),
                  if (shop.subscriptionEndsAt != null)
                    Text(
                      '${'ينتهي'.tr}: ${formatDate(shop.subscriptionEndsAt)}',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AdminSubscriptionRequestCard extends StatelessWidget {
  const _AdminSubscriptionRequestCard({
    required this.record,
    required this.busy,
    required this.formatDate,
    required this.formatDateTime,
    required this.onApprove,
    required this.onReject,
  });

  final ShopSubscriptionRecord record;
  final bool busy;
  final String Function(DateTime?) formatDate;
  final String Function(DateTime?) formatDateTime;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final tone = switch (record.status) {
      'approved' => BadgeTone.success,
      'rejected' => BadgeTone.error,
      _ => BadgeTone.warning,
    };

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      record.shopName,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: AppFont.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${record.planName} · ${AppFormat.price(record.amount)} · ${record.isRenewal ? 'تجديد'.tr : 'تسجيل جديد'.tr}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: AppFont.semiBold,
                      ),
                    ),
                  ],
                ),
              ),
              AppStatusBadge(label: record.statusLabel, tone: tone),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              formatDateTime(record.createdAt),
              if (record.paymentMethodName?.isNotEmpty ?? false)
                record.paymentMethodName!,
              if (record.ownerPhone?.isNotEmpty ?? false) record.ownerPhone!,
            ].join(' · '),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
          ),
          if (record.startsAt != null && record.endsAt != null) ...[
            const SizedBox(height: 4),
            Text(
              '${'الصلاحية'.tr}: ${formatDate(record.startsAt)} → ${formatDate(record.endsAt)}',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.success),
            ),
          ],
          if (record.notes?.trim().isNotEmpty ?? false) ...[
            const SizedBox(height: 4),
            Text(
              '${'ملاحظة التاجر'.tr}: ${record.notes!.trim()}',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
          if (record.rejectionReason?.trim().isNotEmpty ?? false) ...[
            const SizedBox(height: 4),
            Text(
              '${'سبب الرفض'.tr}: ${record.rejectionReason!.trim()}',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.error),
            ),
          ],
          if (record.receiptUrl.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            ReceiptThumbnailCard(
              imageUrl: record.receiptUrl.trim(),
              subtitle:
                  '${record.shopName} — ${record.planName} (${AppFormat.price(record.amount)})',
              height: 170,
            ),
          ],
          if (record.isPending) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: busy ? null : onReject,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.error,
                      side: BorderSide(
                        color: AppColors.error.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text('رفض'.tr),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: busy ? null : onApprove,
                    child: Text('اعتماد وتفعيل الاشتراك'.tr),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _AdminSegmentBtn extends StatelessWidget {
  const _AdminSegmentBtn({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isSkeleton = AppSkeleton.isActive(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadii.sm),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
        decoration: BoxDecoration(
          color: selected
              ? (isSkeleton ? SkeletonDesign.base : AppColors.primary)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadii.sm),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            fontWeight: AppFont.bold,
            color: selected ? AppColors.onPrimary : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
