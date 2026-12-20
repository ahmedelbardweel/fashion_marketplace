import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/app_design.dart';
import '../../core/utils/snackbar_utils.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/receipt_image_viewer.dart';

typedef TransferData = Map<String, dynamic>;

final transferSummaryProvider = FutureProvider.autoDispose
    .family<TransferData, String>(
      (ref, id) async =>
          await Supabase.instance.client.rpc(
                'transfer_summary',
                params: {'p_order_id': id},
              )
              as TransferData,
    );

int transferCents(dynamic value) => ((value as num? ?? 0) * 100).round();

/// Accept Arabic and Latin digits without silently rounding a third decimal.
int? enteredCents(String input) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  var amount = input.trim().replaceAll('٫', '.').replaceAll(',', '.');
  for (var i = 0; i < 10; i++) {
    amount = amount.replaceAll(arabic[i], '$i').replaceAll(persian[i], '$i');
  }
  if (!RegExp(r'^\d{1,10}(?:\.\d{1,2})?$').hasMatch(amount)) return null;
  final parts = amount.split('.');
  final cents =
      int.parse(parts.first) * 100 +
      (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
  return cents > 0 ? cents : null;
}

String transferMoney(int cents) => AppFormat.price(cents / 100);

Future<void> viewDifferenceProof(BuildContext context, String path) async {
  try {
    final url = await Supabase.instance.client.storage
        .from('settlement-proofs')
        .createSignedUrl(path, 120);
    if (context.mounted) {
      await showReceiptImageViewer(
        context,
        imageUrl: url,
        title: 'إثبات رد الحوالة'.tr,
      );
    }
  } catch (_) {
    if (context.mounted)
      showAppSnackBar(context, 'تعذر عرض الإثبات'.tr, isError: true);
  }
}

class TransferSummaryCard extends ConsumerWidget {
  const TransferSummaryCard({
    super.key,
    required this.orderId,
    this.admin = false,
  });
  final String orderId;
  final bool admin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = transferSummaryProvider(orderId);
    return ref
        .watch(provider)
        .when(
          loading: () => const LinearProgressIndicator(),
          error: (_, _) => TextButton(
            onPressed: () => ref.invalidate(provider),
            child: Text('إعادة تحميل تفاصيل الحوالة'.tr),
          ),
          data: (data) {
            final due = transferCents(data['missing']);
            final extra = transferCents(data['excess']);
            final received = transferCents(data['received']);
            final returned = transferCents(data['returned']);
            final entries = (data['receipts'] as List).cast<TransferData>();
            if (received == 0 && !admin) return const SizedBox.shrink();
            final grouped = (data['ids'] as List).length > 1;
            final partial = due > 0 && received > 0;
            final headline = returned > 0
                ? (data['return_kind'] == 'partial_cancel'
                      ? 'أُعيدت دفعات الطلب الملغى'
                      : 'أُعيد فرق الحوالة')
                : extra > 0
                ? 'مبلغ زائد بانتظار الإرجاع'
                : partial
                ? (data['awaiting_customer'] == true
                      ? 'دفعة ناقصة'
                      : 'دفعة إضافية بانتظار المراجعة')
                : grouped
                ? 'حوالة مجمّعة'
                : 'تفاصيل الدفع';
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          AppIcons.wallet,
                          color: AppColors.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            headline.tr,
                            style: TextStyle(
                              fontWeight: AppFont.bold,
                              color: AppColors.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _line(
                      grouped ? 'إجمالي كل المحلات' : 'إجمالي الطلب',
                      transferCents(data['required_amount']),
                    ),
                    _line('المستلم فعليًا', received),
                    if (returned > 0) ...[
                      _line('المبلغ المُعاد', returned),
                      SelectableText('مرجع الرد  ${data["return_reference"]}'),
                      TextButton(
                        onPressed: () =>
                            viewDifferenceProof(context, data['return_proof']),
                        child: Text('عرض إثبات الرد'.tr),
                      ),
                    ] else if (extra > 0) ...[
                      _line('فرق لصالح العميل', extra),
                      Text(
                        (admin
                                ? 'وثّق رد الزيادة من المالية ← فروقات الحوالات.'
                                : 'طلبك مدفوع. ستُعيد الإدارة الزيادة وسيظهر الإثبات هنا.')
                            .tr,
                      ),
                    ] else if (due > 0 && data['open_batch'] == true) ...[
                      _line('المتبقي', due),
                      if (partial)
                        Text(
                          (data['awaiting_customer'] == true
                                  ? (admin
                                        ? 'بانتظار إثبات جديد. لم يُرسل الطلب إلى المحل.'
                                        : 'حوّل المتبقي فقط لنفس الحساب، ثم ارفع إثباتًا جديدًا.')
                                  : 'المتبقي محسوب قبل مراجعة الإثبات الجديد. لا تكرّر التحويل.')
                              .tr,
                        ),
                    ],
                    if (entries.isNotEmpty)
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: Text(
                          'الدفعات المؤكدة (${entries.length})',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        children: [
                          for (final e in entries)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                transferMoney(transferCents(e['amount'])),
                              ),
                              subtitle: Text(
                                '${e["created_at"].toString().split("T").first} • ${e["reference"]}',
                              ),
                              trailing: Icon(
                                AppIcons.payment,
                                color: AppColors.primary,
                              ),
                              onTap: () => showReceiptImageViewer(
                                context,
                                imageUrl: e['proof'],
                                title: 'إثبات الدفعة'.tr,
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            );
          },
        );
  }

  Widget _line(String label, int amount) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label.tr)),
        Text(
          transferMoney(amount),
          style: TextStyle(color: AppColors.text, fontWeight: AppFont.bold),
        ),
      ],
    ),
  );
}
