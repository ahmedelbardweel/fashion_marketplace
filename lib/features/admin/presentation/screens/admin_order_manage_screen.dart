import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_design.dart';
import '../../../../core/utils/app_haptics.dart';
import '../../../../core/utils/snackbar_utils.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_empty.dart';
import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/receipt_image_viewer.dart';
import '../../../operations/operations_screen.dart';
import '../../../operations/transfer_summary.dart';
import '../../domain/models/catalog_models.dart';
import '../providers/admin_providers.dart';
import '../widgets/admin_app_bar.dart';
import '../widgets/admin_components.dart';

/// Full-screen Admin Order Management screen in INSHOW's sharp editorial style.
class AdminOrderManageScreen extends ConsumerStatefulWidget {
  const AdminOrderManageScreen({super.key, required this.order});

  final AdminOrder order;

  @override
  ConsumerState<AdminOrderManageScreen> createState() =>
      _AdminOrderManageScreenState();
}

class _AdminOrderManageScreenState
    extends ConsumerState<AdminOrderManageScreen> {
  static const _statuses = <(String, String)>[
    ('pending', 'قيد الانتظار'),
    ('confirmed', 'مؤكد'),
    ('processing', 'قيد التجهيز'),
    ('shipped', 'تم الشحن'),
    ('delivered', 'تم التسليم'),
    ('cancelled', 'ملغي'),
  ];

  late String _selected;
  bool _saving = false;
  bool _showIssueForm = false;
  final _issueNoteCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _selected = widget.order.status;
  }

  @override
  void dispose() {
    _issueNoteCtrl.dispose();
    super.dispose();
  }

  BadgeTone _paymentTone(String paymentStatus) {
    switch (paymentStatus) {
      case 'verified':
        return BadgeTone.success;
      case 'issue_reported':
        return BadgeTone.error;
      case 'pending_verification':
        return BadgeTone.warning;
      default:
        return BadgeTone.neutral;
    }
  }

  String _statusLabelFor(String status) {
    for (final entry in _statuses) {
      if (entry.$1 == status) return entry.$2.tr;
    }
    return status.tr;
  }

  Future<void> _recordPayment() async {
    final order = widget.order;
    final input = await prompt(
      context,
      'أدخل المبلغ الذي وصل فعلًا في هذه الدفعة'.tr,
      {'المبلغ المستلم بالشيكل'.tr: '', 'رقم العملية'.tr: ''},
    );
    if (input == null || !mounted) return;
    final amount = enteredCents(input.first);
    if (amount == null) {
      showAppSnackBar(
        context,
        'أدخل مبلغًا موجبًا حتى منزلتين عشريتين'.tr,
        isError: true,
      );
      return;
    }
    final balance = ref.read(transferSummaryProvider(order.id)).valueOrNull;
    if (balance == null) {
      showAppSnackBar(context, 'انتظر تحميل تفاصيل الحوالة'.tr, isError: true);
      return;
    }
    final delta = amount - transferCents(balance['missing']);
    final resultText = delta < 0
        ? (AppLang.isEn
              ? 'Remaining balance: ${transferMoney(-delta)}. The order will not be released to the shop yet.'
              : 'سيتبقى ${transferMoney(-delta)} ولن يصل الطلب للمحل بعد.')
        : delta > 0
        ? (AppLang.isEn
              ? 'The order will be approved and ${transferMoney(delta)} must be refunded to the customer.'
              : 'سيُعتمد الطلب ويلزم إرجاع ${transferMoney(delta)} للعميل.')
        : (AppLang.isEn
              ? 'Full amount received; the order will be released to the shop.'
              : 'اكتمل المبلغ وسيصل الطلب للمحل.');
    final accepted = await prompt(
      context,
      '${'تسجيل'.tr} ${transferMoney(amount)} • ${input.last}\n$resultText',
      {},
    );
    if (accepted == null || !mounted) return;

    setState(() => _saving = true);
    final actions = ref.read(adminActionProvider.notifier);
    final review = await actions.verifyOrderPayment(
      orderId: order.id,
      proof: order.paymentReceiptUrl,
      receivedCents: amount,
      reference: input.last,
    );
    if (!mounted) return;
    if (review == null) {
      setState(() => _saving = false);
      final err = ref.read(adminActionProvider).error;
      showAppSnackBar(
        context,
        err == null ? 'تعذر تأكيد الحوالة'.tr : actions.errorMessage(err),
        isError: true,
      );
      return;
    }
    ref.invalidate(transferSummaryProvider(order.id));
    ref.invalidate(operationCountsProvider(true));
    showAppSnackBar(
      context,
      transferCents(review['missing']) > 0
          ? 'تم حفظ الدفعة وإشعار العميل بالمتبقي'.tr
          : transferCents(review['excess']) > 0
          ? 'اعتُمد الطلب وسُجّلت الزيادة في المالية'.tr
          : 'تم تأكيد استلام الحوالة بنجاح'.tr,
    );
    Navigator.of(context).pop();
  }

  Future<void> _correctDeposit() async {
    final order = widget.order;
    final balance = ref.read(transferSummaryProvider(order.id)).valueOrNull;
    final receipts = (balance?['receipts'] as List?) ?? const [];
    if (balance == null || receipts.isEmpty) {
      showAppSnackBar(
        context,
        'لا توجد دفعة مسجلة لتصحيحها'.tr,
        isError: true,
      );
      return;
    }
    final latest = receipts.last as Map<String, dynamic>;
    final latestCents = transferCents(latest['amount']);
    final requiredCents = transferCents(balance['required_amount']);
    final otherCents = transferCents(balance['received']) - latestCents;

    final input = await prompt(
      context,
      'أدخل المبلغ الصحيح لآخر دفعة مسجّلة (شامل رسوم التوصيل)'.tr,
      {'المبلغ الصحيح بالشيكل'.tr: (latestCents / 100).toStringAsFixed(2)},
    );
    if (input == null || !mounted) return;
    final newAmount = enteredCents(input.first);
    if (newAmount == null) {
      showAppSnackBar(
        context,
        'أدخل مبلغًا موجبًا حتى منزلتين عشريتين'.tr,
        isError: true,
      );
      return;
    }

    final newTotal = otherCents + newAmount;
    final delta = newTotal - requiredCents;
    final resultText = delta < 0
        ? (AppLang.isEn
              ? 'Remaining balance: ${transferMoney(-delta)}. The order will stay pending.'
              : 'سيتبقى ${transferMoney(-delta)} ولن يصل الطلب للمحل بعد.')
        : delta > 0
        ? (AppLang.isEn
              ? 'The order will be approved and ${transferMoney(delta)} must be refunded to the customer.'
              : 'سيُعتمد الطلب ويلزم إرجاع ${transferMoney(delta)} للعميل.')
        : (AppLang.isEn
              ? 'Full amount received; the order will be approved and sent to the shop.'
              : 'اكتمل المبلغ وسيُعتمد الطلب ويصل للمحل فوراً.');
    final accepted = await prompt(
      context,
      '${'تصحيح المبلغ إلى'.tr} ${transferMoney(newAmount)}\n$resultText',
      {},
    );
    if (accepted == null || !mounted) return;

    setState(() => _saving = true);
    final actions = ref.read(adminActionProvider.notifier);
    final review = await actions.correctOrderDeposit(
      orderId: order.id,
      newAmountCents: newAmount,
    );
    if (!mounted) return;
    if (review == null) {
      setState(() => _saving = false);
      final err = ref.read(adminActionProvider).error;
      showAppSnackBar(
        context,
        err == null ? 'تعذر تصحيح المبلغ'.tr : actions.errorMessage(err),
        isError: true,
      );
      return;
    }
    ref.invalidate(transferSummaryProvider(order.id));
    ref.invalidate(operationCountsProvider(true));
    showAppSnackBar(
      context,
      transferCents(review['missing']) > 0
          ? 'تم تصحيح المبلغ وتحديث المتبقي'.tr
          : transferCents(review['excess']) > 0
          ? 'اعتُمد الطلب وسُجّلت الزيادة في المالية'.tr
          : 'تم تصحيح المبلغ واعتماد الطلب بنجاح'.tr,
    );
    Navigator.of(context).pop();
  }

  Future<void> _submitPaymentIssue() async {
    final noteText = _issueNoteCtrl.text.trim();
    if (noteText.isEmpty) {
      showAppSnackBar(
        context,
        'يرجى كتابة سبب المشكلة في الحوالة'.tr,
        isError: true,
      );
      return;
    }

    setState(() => _saving = true);
    final actions = ref.read(adminActionProvider.notifier);
    final review = await actions.verifyOrderPayment(
      orderId: widget.order.id,
      proof: widget.order.paymentReceiptUrl,
      issueNote: noteText,
    );
    if (!mounted) return;
    if (review == null) {
      setState(() => _saving = false);
      final err = ref.read(adminActionProvider).error;
      showAppSnackBar(
        context,
        err == null ? 'تعذر إرسال الملاحظة'.tr : actions.errorMessage(err),
        isError: true,
      );
      return;
    }
    ref.invalidate(operationCountsProvider(true));
    showAppSnackBar(
      context,
      'تم إشعار العميل بالمشكلة لإعادة رفع الإشعار'.tr,
    );
    Navigator.of(context).pop();
  }

  Future<void> _saveStatus() async {
    if (_selected == widget.order.status || _saving) return;
    setState(() => _saving = true);
    final actions = ref.read(adminActionProvider.notifier);
    final ok = await actions.updateOrderStatus(
      orderId: widget.order.id,
      status: _selected,
    );
    if (!mounted) return;
    if (!ok) {
      setState(() => _saving = false);
      final err = ref.read(adminActionProvider).error;
      showAppSnackBar(
        context,
        err == null ? 'تعذر تحديث الطلب'.tr : actions.errorMessage(err),
        isError: true,
      );
      return;
    }
    showAppSnackBar(context, 'تم تحديث حالة الطلب'.tr);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final shortId = order.id.length >= 8
        ? order.id.substring(0, 8).toUpperCase()
        : order.id.toUpperCase();
    final hasPaymentSection =
        order.paymentStatus != 'not_required' ||
        order.hasReceipt ||
        (order.isPaymentPending && order.status != 'cancelled');
    final allowedStatuses = _statuses
        .where(
          (e) =>
              e.$1 == order.status ||
              (e.$1 == 'cancelled' &&
                  order.status != 'delivered' &&
                  order.status != 'shipped'),
        )
        .toList();
    final statusChanged = _selected != order.status;
    final transferData = order.hasPaymentIssue && order.status == 'pending'
        ? ref.watch(transferSummaryProvider(order.id)).valueOrNull
        : null;
    final canCorrectDeposit =
        order.hasPaymentIssue &&
        order.status == 'pending' &&
        transferData != null &&
        ((transferData['receipts'] as List?)?.isNotEmpty ?? false);

    return AdminScaffold(
      title: '${'إدارة الطلب'.tr} #$shortId',
      showBack: true,
      showBottomNav: false,
      body: AppRefreshIndicator(
        onRefresh: () async {
          ref.invalidate(transferSummaryProvider(order.id));
          ref.invalidate(adminOrdersProvider);
          await Future<void>.delayed(const Duration(milliseconds: 250));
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
            // =================================================================
            // 1) بيانات الطلب
            // =================================================================
            Row(
              children: [
                Expanded(
                  child: Text(
                    'بيانات الطلب'.tr,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: AppFont.bold,
                    ),
                  ),
                ),
                AppStatusBadge(
                  label: order.statusLabel.tr,
                  tone: adminOrderStatusTone(order.status),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            AppCard(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _OrderDetailRow(
                    label: 'المتجر'.tr,
                    value: order.shopName ?? '-',
                  ),
                  const SizedBox(height: 8),
                  _OrderDetailRow(
                    label: 'العميل'.tr,
                    value: (order.customerName?.trim().isNotEmpty ?? false)
                        ? order.customerName!.trim()
                        : (order.customerEmail ?? '-'),
                  ),
                  if (order.customerPhone?.trim().isNotEmpty ?? false) ...[
                    const SizedBox(height: 8),
                    _OrderDetailRow(
                      label: 'الهاتف'.tr,
                      value: order.customerPhone!.trim(),
                    ),
                  ],
                  if (order.shippingCity?.trim().isNotEmpty ?? false) ...[
                    const SizedBox(height: 8),
                    _OrderDetailRow(
                      label: 'المنطقة'.tr,
                      value: order.shippingCity!.trim(),
                    ),
                  ],
                  if (order.shippingAddress?.trim().isNotEmpty ?? false) ...[
                    const SizedBox(height: 8),
                    _OrderDetailRow(
                      label: 'العنوان'.tr,
                      value: order.shippingAddress!.trim(),
                    ),
                  ],
                  const SizedBox(height: 8),
                  _OrderDetailRow(
                    label: 'طريقة التوصيل'.tr,
                    value: order.deliveryModeLabel.tr,
                  ),
                  if (order.deliveryFee > 0) ...[
                    const SizedBox(height: 8),
                    _OrderDetailRow(
                      label: 'رسوم التوصيل'.tr,
                      value: AppFormat.price(order.deliveryFee),
                    ),
                  ],
                  if (order.paymentMethodName?.trim().isNotEmpty ?? false) ...[
                    const SizedBox(height: 8),
                    _OrderDetailRow(
                      label: 'وسيلة الدفع'.tr,
                      value: order.paymentMethodName!.trim(),
                    ),
                  ],
                  if (order.paymentStatus != 'not_required') ...[
                    const SizedBox(height: 8),
                    _OrderDetailRow(
                      label: 'حالة الحوالة'.tr,
                      value: order.paymentStatusLabel.tr,
                    ),
                  ],
                  Divider(height: AppSpacing.lg, color: AppColors.border),
                  _OrderDetailRow(
                    label: 'الإجمالي'.tr,
                    value: AppFormat.price(order.total),
                    bold: true,
                  ),
                  if (order.isGroupedPayment) ...[
                    const SizedBox(height: 8),
                    _OrderDetailRow(
                      label: AppLang.isEn
                          ? 'Combined Transfer (${order.groupShopsCount} shops)'
                          : 'إجمالي الحوالة المجمّعة (${order.groupShopsCount} متاجر)',
                      value: AppFormat.price(order.effectiveGroupTotal),
                      bold: true,
                    ),
                  ],
                ],
              ),
            ),
            if (order.isGroupedPayment) ...[
              const SizedBox(height: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  borderRadius: BorderRadius.zero,
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      AppIcons.info,
                      size: 16,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        AppLang.isEn
                            ? 'This order is part of a combined transfer for ${order.groupShopsCount} shops (${AppFormat.price(order.effectiveGroupTotal)} total). Orders are released only after full payment.'
                            : 'هذا الطلب جزء من حوالة واحدة مجمّعة لـ ${order.groupShopsCount} متاجر بإجمالي ${AppFormat.price(order.effectiveGroupTotal)} — تصل الطلبات للمحلات عند اكتمال المبلغ فقط.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // =================================================================
            // 2) تفاصيل الدفع والحوالة
            // =================================================================
            if (hasPaymentSection) ...[
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'تفاصيل الدفع والحوالة'.tr,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: AppFont.bold,
                      ),
                    ),
                  ),
                  if (order.paymentStatus != 'not_required')
                    AppStatusBadge(
                      label: order.paymentStatusLabel.tr,
                      tone: _paymentTone(order.paymentStatus),
                    ),
                ],
              ),
              if (order.paymentStatus != 'not_required')
                TransferSummaryCard(orderId: order.id, admin: true),
              if (order.hasReceipt) ...[
                const SizedBox(height: AppSpacing.sm),
                ReceiptThumbnailCard(
                  imageUrl: order.paymentReceiptUrl!,
                  subtitle: '${'آخر إثبات مرفق'.tr} • #$shortId',
                  height: 180,
                ),
              ],
            ],

            // =================================================================
            // 3) تحديث حالة الطلب
            // =================================================================
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'تحديث حالة الطلب'.tr,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: AppFont.bold,
                    ),
                  ),
                ),
                AppStatusBadge(
                  label: _statusLabelFor(_selected),
                  tone: adminOrderStatusTone(_selected),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            AppCard(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: allowedStatuses.map((entry) {
                  final active = _selected == entry.$1;
                  return InkWell(
                    onTap: _saving
                        ? null
                        : () {
                            AppHaptics.selection();
                            setState(() => _selected = entry.$1);
                          },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? AppColors.primary
                            : AppColors.surfaceAlt,
                        borderRadius: BorderRadius.zero,
                        border: Border.all(
                          color: active ? AppColors.primary : AppColors.border,
                        ),
                      ),
                      child: Text(
                        entry.$2.tr,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: active
                                  ? AppColors.onPrimary
                                  : AppColors.text,
                              fontWeight: active
                                  ? AppFont.bold
                                  : AppFont.medium,
                            ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (order.isPaymentPending &&
              order.status != 'cancelled' &&
              !statusChanged) ...[
            if (_showIssueForm) ...[
              Text(
                'الإبلاغ عن مشكلة في الحوالة'.tr,
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: AppFont.bold),
              ),
              const SizedBox(height: AppSpacing.xs),
              AppTextField(
                controller: _issueNoteCtrl,
                label: 'سبب المشكلة في الحوالة'.tr,
                hint: 'مثال: المبلغ المحوّل ناقص أو صورة الإشعار غير واضحة'.tr,
                prefixIcon: AppIcons.notes,
                maxLines: 2,
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: AppButton(
                      label: 'إرسال الملاحظة للعميل'.tr,
                      isLoading: _saving,
                      onPressed: _saving ? null : _submitPaymentIssue,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: AppButton(
                      label: 'إلغاء'.tr,
                      variant: AppButtonVariant.secondary,
                      onPressed: _saving
                          ? null
                          : () => setState(() => _showIssueForm = false),
                    ),
                  ),
                ],
              ),
            ] else if (canCorrectDeposit && !statusChanged) ...[
            Row(
              children: [
                Text(
                  'الإجمالي'.tr,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: AppColors.textMuted),
                ),
                const Spacer(),
                Text(
                  AppFormat.price(order.total),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: AppFont.extraBold,
                    color: AppColors.text,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              label: 'تصحيح المبلغ المستلم'.tr,
              isLoading: _saving,
              onPressed: _saving ? null : _correctDeposit,
            ),
          ] else ...[
              Row(
                children: [
                  Text(
                    'الإجمالي'.tr,
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(color: AppColors.textMuted),
                  ),
                  const Spacer(),
                  Text(
                    AppFormat.price(order.total),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: AppFont.extraBold,
                      color: AppColors.text,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              AppButton(
                label: 'تسجيل دفعة مستلمة'.tr,
                isLoading: _saving,
                onPressed: _saving ? null : _recordPayment,
              ),
              const SizedBox(height: AppSpacing.xs),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppColors.warningSoft,
                  foregroundColor: AppColors.warning,
                  side: BorderSide(
                    color: AppColors.warning.withValues(alpha: 0.35),
                  ),
                  minimumSize: const Size(
                    double.infinity,
                    ButtonDesign.height,
                  ),
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.zero,
                  ),
                ),
                onPressed: _saving
                    ? null
                    : () {
                        AppHaptics.selection();
                        setState(() => _showIssueForm = true);
                      },
                child: Text('الإبلاغ عن مشكلة في الإشعار'.tr),
              ),
            ],
          ] else if (canCorrectDeposit && !statusChanged) ...[
            Row(
              children: [
                Text(
                  'الإجمالي'.tr,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: AppColors.textMuted),
                ),
                const Spacer(),
                Text(
                  AppFormat.price(order.total),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: AppFont.extraBold,
                    color: AppColors.text,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              label: 'تصحيح المبلغ المستلم'.tr,
              isLoading: _saving,
              onPressed: _saving ? null : _correctDeposit,
            ),
          ] else ...[
            Row(
              children: [
                Text(
                  'الإجمالي'.tr,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: AppColors.textMuted),
                ),
                const Spacer(),
                Text(
                  AppFormat.price(order.total),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: AppFont.extraBold,
                    color: AppColors.text,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              label: 'حفظ حالة الطلب'.tr,
              isLoading: _saving,
              onPressed: statusChanged ? _saveStatus : null,
            ),
          ],
        ],
      ),
    );
  }
}

class _OrderDetailRow extends StatelessWidget {
  const _OrderDetailRow({
    required this.label,
    required this.value,
    this.bold = false,
  });

  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontWeight: bold ? AppFont.extraBold : AppFont.semiBold,
              color: AppColors.text,
            ),
          ),
        ),
      ],
    );
  }
}
