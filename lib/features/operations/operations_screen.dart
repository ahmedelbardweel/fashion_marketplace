import 'transfer_summary.dart';
import '../../core/widgets/receipt_image_viewer.dart';
import '../../core/widgets/app_bottom_sheet.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/utils/snackbar_utils.dart';
import 'package:go_router/go_router.dart';
import '../../router/routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/theme/app_design.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_button.dart';
import '../admin/presentation/widgets/admin_app_bar.dart';
import '../shop/presentation/widgets/shop_shell.dart';

typedef RowData = Map<String, dynamic>;
SupabaseClient get _db => Supabase.instance.client;
final operationCountsProvider = StreamProvider.autoDispose
    .family<RowData, bool>((ref, admin) async* {
      while (true) {
        try {
          yield await _db.rpc(
                'operation_counts_with_differences',
                params: {'is_admin': admin},
              )
              as RowData;
        } on Exception {
          yield {};
        }
        await Future<void>.delayed(const Duration(seconds: 40));
      }
    });
final _data = FutureProvider.autoDispose.family<RowData, bool>((
  ref,
  admin,
) async {
  final data =
      await _db.rpc('operations_data', params: {'is_admin': admin}) as RowData;
  if (!admin) return data;
  return {...data, 'differences': await _db.rpc('admin_transfer_differences')};
});
const stages = {
  'ready': 'بانتظار التنسيق',
  'coordinated': 'بانتظار المندوب',
  'transit': 'قيد التوصيل',
  'failed': 'تعذر التسليم',
  'delivered': 'تم التسليم',
};
String money(dynamic n) => AppFormat.price((n as num).toDouble());
String code(RowData r) => '#${r['id'].toString().substring(0, 8)}';
int cents(Iterable<RowData> rows, String key) =>
    rows.fold(0, (a, r) => a + ((r[key] as num? ?? 0) * 100).round());
int refundCents(RowData order, int returnCost, bool changedMind) =>
    cents([order], 'gross') +
    (changedMind ? -returnCost : cents([order], 'fee'));
int netDue(List<RowData> orders, RowData shop) =>
    cents(
      orders.where((r) => r['shop'] == shop['id'] && payable(r)),
      'amount',
    ) -
    cents([shop], 'deduction');
bool payable(RowData r) =>
    r['available'] == true &&
    r['status'] == 'delivered' &&
    r['held'] == false &&
    r['refund'] == false &&
    r['transfer'] == null;
void notice(BuildContext c, String s) => showAppSnackBar(c, s.tr);
Future<List<String>?> prompt(
  BuildContext c,
  String title,
  Map<String, String> fields,
) => AppBottomSheet.show<List<String>>(
  context: c,
  child: _ActionForm(title: title, fields: fields),
);

class _ActionForm extends StatefulWidget {
  const _ActionForm({required this.title, required this.fields});
  final String title;
  final Map<String, String> fields;
  @override
  State<_ActionForm> createState() => _ActionFormState();
}

class _ActionFormState extends State<_ActionForm> {
  final form = GlobalKey<FormState>();
  late final editors = widget.fields.values
      .map((v) => TextEditingController(text: v))
      .toList();
  @override
  void dispose() {
    for (final e in editors) {
      e.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppBottomSheetScaffold(
    child: SingleChildScrollView(
      child: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.title.tr,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: AppFont.bold),
              textAlign: TextAlign.center,
            ),
            for (final (i, label) in widget.fields.keys.indexed)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.md),
                child: AppTextField(
                  label: label.tr,
                  controller: editors[i],
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'أكمل البيانات'.tr : null,
                ),
              ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: 'تأكيد'.tr,
              onPressed: () {
                if (form.currentState!.validate()) {
                  Navigator.pop(
                    context,
                    editors.map((e) => e.text.trim()).toList(),
                  );
                }
              },
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('رجوع'.tr),
            ),
          ],
        ),
      ),
    ),
  );
}

class CustomerDeliveryAction extends StatefulWidget {
  const CustomerDeliveryAction({
    super.key,
    required this.id,
    required this.delivered,
    required this.refresh,
  });
  final String id;
  final bool delivered;
  final VoidCallback refresh;
  @override
  State<CustomerDeliveryAction> createState() => _CustomerDeliveryActionState();
}

class _CustomerDeliveryActionState extends State<CustomerDeliveryAction> {
  bool busy = false;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: AppButton(
      label: widget.delivered
          ? 'اعتراض خلال 48 ساعة'.tr
          : 'تأكيد استلام الطلب'.tr,
      onPressed: busy
          ? null
          : () async {
              final v = await prompt(
                context,
                widget.delivered ? 'فتح اعتراض' : 'هل استلمت الطلب؟',
                widget.delivered ? {'سبب الاعتراض': ''} : {},
              );
              if (v == null || !mounted) return;
              setState(() => busy = true);
              try {
                await _db.rpc(
                  'operations_act',
                  params: {
                    'op': widget.delivered ? 'dispute' : 'receive',
                    'target': widget.id,
                    'detail': v.firstOrNull ?? '',
                  },
                );
                if (mounted) {
                  notice(this.context, 'تم تسجيل الإجراء');
                  widget.refresh();
                }
              } catch (_) {
                if (mounted) {
                  notice(
                    this.context,
                    'تعذر التسجيل، تحقق من حالة الطلب والمهلة',
                  );
                }
              } finally {
                if (mounted) setState(() => busy = false);
              }
            },
    ),
  );
}

class OperationsScreen extends ConsumerStatefulWidget {
  const OperationsScreen({super.key, required this.mode});
  final int mode;
  @override
  ConsumerState<OperationsScreen> createState() => _OperationsScreenState();
}

class _OperationsScreenState extends ConsumerState<OperationsScreen> {
  bool get admin => widget.mode != 2;
  bool get delivery => widget.mode == 0;
  bool busy = false;
  int tab = 0;
  String query = '';
  Future<void> refresh() async {
    ref.invalidate(operationCountsProvider(admin));
    ref.invalidate(_data(admin));
  }

  Future<void> act(
    String op,
    String title, {
    String? id,
    Map<String, String> fields = const {},
    String detail = '',
    List<RowData>? orders,
    num? fixedAmount,
  }) async {
    if (busy) return;
    final v = await prompt(context, title, fields);
    if (v == null || !mounted) return;
    setState(() => busy = true);
    try {
      String? proof;
      num? amount = fixedAmount;
      if (op == 'rate' || op == 'settings' || op == 'cost') {
        amount = num.tryParse(v.last);
        if (amount == null || !amount.isFinite || amount < 0) {
          notice(context, 'أدخل مبلغاً صحيحاً');
          return;
        }
      }
      if ([
        'pay',
        'carrier',
        'refund',
        'return_customer',
        'excess',
        'partial_cancel',
      ].contains(op)) {
        final file = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1800,
          imageQuality: 85,
        );
        if (file == null) return;
        final suffix = file.name.split('.').last.toLowerCase();
        proof =
            '${_db.auth.currentUser!.id}/${DateTime.now().microsecondsSinceEpoch}.$suffix';
        await _db.storage
            .from('settlement-proofs')
            .uploadBinary(
              proof,
              await file.readAsBytes(),
              fileOptions: FileOptions(
                contentType: suffix == 'png'
                    ? 'image/png'
                    : suffix == 'webp'
                    ? 'image/webp'
                    : 'image/jpeg',
              ),
            );
        if (orders != null) amount ??= cents(orders, 'amount') / 100;
      }
      if (op == 'excess' || op == 'partial_cancel') {
        await _db.rpc(
          'refund_transfer_difference',
          params: {
            'p_batch': id,
            'p_kind': op,
            'p_amount': amount,
            'p_reference': v.first,
            'p_proof': proof,
          },
        );
      } else {
        await _db.rpc(
          'operations_act',
          params: {
            'op': op,
            'target': id,
            'detail': op == 'account' ? v.join(' • ') : v.firstOrNull ?? detail,
            'value_num': amount,
            'ids': orders?.map((r) => r['id']).toList(),
            'proof_path': proof,
            'expected_account': op == 'pay' ? detail : null,
          },
        );
      }
      if (mounted) {
        notice(context, 'تم الحفظ');
        ref.invalidate(_data(admin));
        ref.invalidate(operationCountsProvider(admin));
      }
    } catch (e) {
      if (mounted) {
        notice(
          context,
          e is PostgrestException && e.code == '23505'
              ? 'تم تسجيل هذا المرجع أو الإثبات من قبل'
              : e is PostgrestException && e.code == 'P0001'
              ? e.message
              : 'تعذر التحقق من الحفظ، حدّث الصفحة قبل المحاولة مجدداً',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget button(String label, VoidCallback fn) =>
      TextButton(onPressed: busy ? null : fn, child: Text(label.tr));
  Widget card(
    String title,
    String body,
    List<Widget> actions, {
    IconData icon = AppIcons.wallet,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontWeight: AppFont.bold,
                    color: AppColors.text,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            body,
            style: TextStyle(color: AppColors.textSecondary, height: 1.6),
          ),
          if (actions.isNotEmpty) Wrap(spacing: 6, children: actions),
        ],
      ),
    ),
  );
  Future<void> open(Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) notice(context, 'تعذر فتح الرابط');
  }

  Widget shipment(RowData r, String phone) {
    final id = r['id'] as String;
    final stage = r['dispatch'];
    final msg =
        'طلب ${code(r)}\nمن • ${r['pickup']}\nإلى • ${r['destination']}\nمدفوع بالكامل • التحصيل من العميل 0 ₪';
    return card(
      '${r['name']}  ${code(r)} • ${stages[stage]}',
      '$msg\nرسوم التوصيل ${money(r['fee'])}',
      [
        if (phone.isNotEmpty) ...[
          button(
            'واتساب',
            () => open(
              Uri.https(
                'wa.me',
                '/${phone.replaceAll(RegExp(r"[^0-9]"), "")}',
                {'text': msg},
              ),
            ),
          ),
          button('اتصال', () => open(Uri(scheme: 'tel', path: phone))),
        ],
        button('نسخ', () => Clipboard.setData(ClipboardData(text: msg))),
        for (final entry
            in (const <String, Map<String, String>>{
                      'ready': {'coordinate': 'تم التنسيق'},
                      'transit': {
                        'delivered': 'تم التسليم',
                        'failed': 'تعذر التسليم',
                      },
                      'failed': {'retry': 'إعادة التوصيل'},
                    }[stage] ??
                    <String, String>{})
                .entries)
          button(entry.value, () => act(entry.key, entry.value, id: id)),
        if (['transit', 'delivered', 'failed'].contains(stage) &&
            r['cost'] == null)
          button(
            'تكلفة الشركة',
            () => act(
              'cost',
              'تسجيل تكلفة التوصيل',
              id: id,
              fields: {'التكلفة الفعلية': ''},
            ),
          ),
      ],
      icon: AppIcons.truck,
    );
  }

  Widget account(RowData shop, List<RowData> orders) {
    final id = shop['id'];
    final due = orders.where(payable).toList();
    final balance = netDue(orders, shop);
    final waiting = orders.where(
      (r) =>
          !payable(r) &&
          r['transfer'] == null &&
          !r['refund'] &&
          r['status'] != 'cancelled',
    );
    final recipient = shop['recipient'];
    final approved = shop['approved'] == true;
    return card(
      shop['name'],
      '${(shop['deduction'] ?? 0) > 0 ? "خصم مرتجعات سابقة ${money(shop['deduction'])}\n" : ""}متاح ${money(balance.clamp(0, double.infinity) / 100)} • معلّق ${money(cents(waiting, 'amount') / 100)}\n${recipient ?? "لم تُضف بيانات التحويل"} ${approved ? "✓" : "• بانتظار الاعتماد"}\n${due.length} طلب مستحق • الخميس',
      [
        if (!admin)
          button(
            'بيانات التحويل',
            () => act(
              'account',
              'حساب استلام المستحقات',
              fields: {
                'اسم المستلم': '',
                'وسيلة التحويل': '',
                'رقم التحويل': '',
              },
            ),
          ),
        if (admin && recipient != null && !approved)
          button(
            'اعتماد الحساب',
            () =>
                act('approve', 'اعتماد $recipient؟', id: id, detail: recipient),
          ),
        if (due.isNotEmpty)
          button(
            'كشف الطلبات',
            () => showModalBottomSheet<void>(
              context: context,
              showDragHandle: true,
              builder: (_) => ListView(
                shrinkWrap: true,
                children: [
                  for (final r in due)
                    ListTile(
                      title: Text(code(r)),
                      subtitle: Text(
                        'المنتجات ${money(r["gross"])} • العمولة ${money(r["commission"])}',
                      ),
                      trailing: Text(money(r['amount'])),
                    ),
                ],
              ),
            ),
          ),
        if (admin && approved && balance > 0)
          button(
            'توثيق التحويل',
            () => act(
              'pay',
              'بعد تحويل ${money(balance / 100)} إلى $recipient، أرفق الإثبات',
              id: id,
              orders: due,
              fixedAmount: balance / 100,
              detail: recipient,
              fields: {'رقم العملية': ''},
            ),
          ),
      ],
      icon: AppIcons.shop,
    );
  }

  Widget transfer(RowData t, List<RowData> orders) {
    final id = t['id'];
    final state = t['state'];
    return card(
      '${money(t['amount'])} • ${{'sent': 'بانتظار التأكيد', 'ack': 'تم الاستلام', 'problem': 'مشكلة بالحوالة'}[state]}',
      '${t['recipient']}\n${t['created_at'].toString().substring(0, 10)} • ${t['reference']}\n${orders.where((r) => r['transfer'] == id).map(code).join("، ")}${orders.any((r) => r["deducted_from"] == id) ? "\nخصم مرتجعات ${orders.where((r) => r["deducted_from"] == id).map(code).join("، ")}" : ""}',
      [
        button('الإثبات', () async {
          try {
            await open(
              Uri.parse(
                await _db.storage
                    .from('settlement-proofs')
                    .createSignedUrl(t['proof'], 90),
              ),
            );
          } catch (_) {
            if (mounted) notice(context, 'تعذر فتح الإثبات');
          }
        }),
        if (!admin && state == 'sent') ...[
          button(
            'تأكيد الاستلام',
            () => act('ack', 'وصل المبلغ بالكامل؟', id: id),
          ),
          button(
            'إبلاغ عن مشكلة',
            () => act('problem', 'إبلاغ الإدارة؟', id: id),
          ),
        ],
        if (admin && state == 'problem')
          button(
            'إعادة طلب التأكيد',
            () => act('resolve', 'تمت مراجعة الحوالة؟', id: id),
          ),
      ],
    );
  }

  Future<void> refund(RowData r, bool change) async {
    final shipped = ['failed', 'delivered'].contains(r['dispatch']);
    if (shipped && r['cost'] == null) {
      notice(context, 'سجّل تكلفة الذهاب من التوصيل أولاً');
      return;
    }
    int back = 0;
    if (shipped) {
      final answer = await prompt(
        context,
        change ? 'تغيير رأي العميل بعد الشحن' : 'إرجاع على حساب المنصة',
        {'تكلفة الإرجاع الفعلية': '0'},
      );
      if (answer == null || !mounted) return;
      final v = double.tryParse(answer.single);
      if (v == null || !v.isFinite || v < 0) {
        notice(context, 'تكلفة غير صالحة');
        return;
      }
      back = (v * 100).round();
    }
    final amount = refundCents(r, back, change);
    if (amount < 0) {
      notice(context, 'تكلفة الإرجاع تتجاوز قيمة المنتجات');
      return;
    }
    final withheld = change ? cents([r], 'fee') + back : 0;
    await act(
      change ? 'return_customer' : 'refund',
      '${r["transfer"] != null ? "سيُخصم ${money(r["amount"])} من تسوية المحل القادمة. " : ""}خصم التوصيل والإرجاع ${money(withheld / 100)}\nالمبلغ للعميل ${money(amount / 100)}\nأرفق الإثبات بعد إتمام الاسترداد',
      id: r['id'],
      fixedAmount: back / 100,
      fields: {'مرجع الاسترداد': ''},
    );
  }

  void settleCarrier(List<RowData> charges) {
    act(
      'carrier',
      'بعد دفع ${money(cents(charges, "amount") / 100)} لشركة التوصيل أرفق الإثبات',
      orders: charges,
      fields: {'رقم العملية': ''},
    );
  }

  Widget carrierCard(RowData row) {
    final paid = row['payment_id'] != null;
    return card(
      'طلب #${row["order_id"].toString().substring(0, 8)} • ${row["leg"] == "return" ? "إرجاع" : "ذهاب"}',
      '${money(row["amount"])} • ${paid ? "مدفوع" : "مستحق للشركة"}',
      [
        if (!paid) button('توثيق دفع فوري', () => settleCarrier([row])),
      ],
      icon: AppIcons.truck,
    );
  }

  Widget differenceCard(RowData d) {
    final ids = (d['ids'] as List).cast<String>();
    final excess = transferCents(d['excess']);
    final missing = transferCents(d['missing']);
    final returned = transferCents(d['returned']);
    final isExtra = excess > 0;
    final amount = isExtra ? excess : transferCents(d['received']);
    final canRefund =
        returned == 0 &&
        (isExtra ? d['released'] == true : d['awaiting_customer'] == true);
    final label = returned > 0
        ? 'تم الرد'
        : isExtra
        ? 'زيادة للرد'
        : canRefund
        ? 'بانتظار الاستكمال'
        : 'دفعة قيد المراجعة';
    return card(
      '${d['customer'] ?? "عميل"} • $label',
      '${ids.map((i) => "#${i.substring(0, 8)}").join("، ")} • ${d["phone"] ?? ""}\n'
          'المطلوب ${money(d["required_amount"])} • المستلم ${money(d["received"])}\n'
          '${returned > 0
              ? "أُعيد ${transferMoney(returned)} • ${d["return_reference"]}"
              : isExtra
              ? "المبلغ الزائد ${transferMoney(excess)}"
              : "المتبقي للعميل دفعه ${transferMoney(missing)}"}',
      [
        button(
          'تفاصيل الدفعات',
          () => AppBottomSheet.show<void>(
            context: context,
            child: AppBottomSheetScaffold(
              title: 'كشف الحوالة'.tr,
              child: SingleChildScrollView(
                child: TransferSummaryCard(orderId: ids.first, admin: true),
              ),
            ),
          ),
        ),
        if (canRefund)
          button(
            isExtra ? 'توثيق رد الزيادة' : 'رد الدفعات وإلغاء الطلب',
            () => act(
              isExtra ? 'excess' : 'partial_cancel',
              isExtra
                  ? 'أعد ${transferMoney(amount)} إلى مصدر الحوالة، ثم أرفق الإثبات. سيبقى الطلب معتمدًا.'
                  : 'بعد إرجاع ${transferMoney(amount)} للعميل أرفق الإثبات. سيُلغى كل الطلبات المرتبطة (${ids.length}) وتعود الكميات للمخزون.',
              id: d['batch'],
              fixedAmount: amount / 100,
              fields: {'رقم عملية الرد': ''},
            ),
          ),
        if (returned > 0)
          button(
            'إثبات الرد',
            () => viewDifferenceProof(context, d['return_proof']),
          ),
      ],
    );
  }

  Widget paymentCard(RowData p) {
    final kind = const {
      'income': 'حوالة عميل',
      'excess': 'رد زيادة حوالة',
      'partial_cancel': 'رد دفعات طلب ملغى',
      'carrier': 'شركة التوصيل',
      'refund': 'استرداد للعميل',
      'shop': 'حوالة محل',
    }[p['kind']];
    final codes = (p['order_ids'] as List)
        .map((v) => '#${v.toString().substring(0, 8)}')
        .join('، ');
    return card(
      '$kind • ${money(p["amount"])}',
      '${p["created_at"].toString().substring(0, 10)} • ${p["reference"]}\n$codes',
      [
        button('عرض الإثبات', () async {
          if (p['kind'] == 'income') {
            await showReceiptImageViewer(context, imageUrl: p['proof']);
            return;
          }
          try {
            await open(
              Uri.parse(
                await _db.storage
                    .from('settlement-proofs')
                    .createSignedUrl(p['proof'], 90),
              ),
            );
          } catch (_) {
            if (mounted) {
              notice(context, 'تعذر فتح الإثبات');
            }
          }
        }),
      ],
    );
  }

  Widget content(RowData data) {
    List<RowData> list(String k) => (data[k] as List).cast<RowData>();
    final orders = list('orders'),
        shops = list('shops'),
        transfers = list('transfers');
    final differences = admin ? list('differences') : <RowData>[];
    final excessDue = cents(
      differences.where((d) => d['returned'] == null),
      'excess',
    );
    final short = differences
        .where((d) => d['returned'] == null && d['missing'] > 0)
        .length;
    final charges = list('charges');
    final unpaid = charges.where((c) => c['payment_id'] == null).toList();
    final settings = data['settings'];
    final phone = settings?['carrier'] ?? '';
    final tabs = delivery
        ? ['الكل', ...stages.values]
        : [
            'المستحقات',
            'الحوالات',
            'الطلبات',
            'الاعتراضات والإرجاع',
            if (admin) ...['شركة التوصيل', 'سجل المدفوعات', 'فروقات الحوالات'],
          ];
    bool matches(RowData r) =>
        query.isEmpty ||
        r.values.join(' ').toLowerCase().contains(query.toLowerCase());
    final cards = <Widget>[];
    if (delivery) {
      for (final r in orders.where(matches)) {
        if (stages.containsKey(r['dispatch']) &&
            (tab == 0 || tabs[tab] == stages[r['dispatch']])) {
          cards.add(shipment(r, phone));
        }
      }
    } else if (tab == 0) {
      for (final s in shops.where(matches)) {
        final rows = orders.where((r) => r['shop'] == s['id']).toList();
        if (!admin || rows.isNotEmpty || s['recipient'] != null) {
          cards.add(account(s, rows));
        }
      }
    } else if (tab == 1) {
      for (final t in transfers.where(matches)) {
        cards.add(transfer(t, orders));
      }
    } else if (admin && tab == 4) {
      cards.add(
        card(
          'مستحقات شركة التوصيل',
          '${money(cents(unpaid, "amount") / 100)} • ${unpaid.length} رحلة غير مسدّدة',
          [
            if (unpaid.isNotEmpty)
              button('تسوية أسبوعية لكل الرحلات', () => settleCarrier(unpaid)),
          ],
          icon: AppIcons.truck,
        ),
      );
      cards.addAll(charges.where(matches).map(carrierCard));
    } else if (admin && tab == 5) {
      final movements = [...list('payments'), ...list('incomes')]
        ..sort(
          (a, b) =>
              b['created_at'].toString().compareTo(a['created_at'].toString()),
        );
      cards.add(
        card(
          'حركة الحساب',
          'الحوالات المؤكدة ${money(cents(list("incomes"), "amount") / 100)} • المدفوعات ${money(cents(list("payments"), "amount") / 100)}\nصافي حركة الطلبات ${money((cents(list("incomes"), "amount") - cents(list("payments"), "amount")) / 100)}',
          [],
        ),
      );
      cards.addAll(movements.where(matches).map(paymentCard));
    } else if (admin && tab == 6) {
      cards.add(
        card(
          'فروقات الحوالات',
          'الزيادات المطلوب ردّها ${transferMoney(excessDue)} • حوالات ناقصة $short',
          [],
        ),
      );
      cards.addAll(differences.where(matches).map(differenceCard));
    } else {
      for (final r in orders.where(matches)) {
        final issue =
            r['held'] ||
            r['status'] == 'cancelled' ||
            r['dispatch'] == 'failed';
        if (tab == 3 && !issue && !r['refund']) continue;
        final label = r['refund']
            ? 'مسترد'
            : r['held']
            ? 'مجمّد'
            : issue
            ? 'بانتظار المعالجة'
            : r['transfer'] != null
            ? 'محوّل'
            : payable(r)
            ? 'متاح'
            : 'معلّق';
        cards.add(
          card(
            '${r['name']} ${code(r)} • $label',
            'المنتجات ${money(r['gross'])} • العمولة ${money(r['commission'])} (${r['rate']}%)\nصافي المحل ${money(r['refund'] || r['status'] == 'cancelled' ? 0 : r['amount'])}${r['refund'] ? ' • المسترد ${money(r['returned'])}' : ''}${admin ? ' • التوصيل ${money(r['fee'])}' : ''}${r['reason'] == null ? '' : '\n${r["reason"]}'}',
            [
              if (admin && r['transfer'] != null && !r['held'] && !r['refund'])
                button(
                  'مراجعة مرتجع بعد التسوية',
                  () => act(
                    'late_dispute',
                    'سبب مراجعة طلب محوّل',
                    id: r['id'],
                    fields: {'سبب الاعتراض': ''},
                  ),
                ),
              if (admin && r['held'])
                button(
                  'رفع التجميد',
                  () => act('release', 'إغلاق الاعتراض؟', id: r['id']),
                ),
              if (admin && issue && !r['refund']) ...[
                button('استرداد كامل', () => refund(r, false)),
                if (['failed', 'delivered'].contains(r['dispatch']))
                  button('غيّر العميل رأيه', () => refund(r, true)),
              ],
            ],
          ),
        );
      }
    }
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 130),
        children: [
          if (delivery)
            button(
              'أسعار مناطق التوصيل',
              () => context.push(AppRoutes.adminRegions),
            ),
          if (delivery)
            card(
              'شركة التوصيل',
              '${phone == "" ? "أضف رقم الشركة" : phone} • ${money(settings["fee"])} افتراضي لكل محل',
              [
                button(
                  'إعدادات التوصيل',
                  () => act(
                    'settings',
                    'إعدادات التوصيل',
                    fields: {
                      'رقم واتساب مع رمز الدولة': phone,
                      'السعر الافتراضي': '${settings["fee"]}',
                    },
                  ),
                ),
              ],
              icon: AppIcons.truck,
            )
          else if (tab == 0)
            card(
              'التسوية الأسبوعية • الخميس',
              'المتاح ${money(shops.fold<num>(0, (sum, s) => sum + netDue(orders, s).clamp(0, double.infinity)) / 100)} • المحوّل ${money(cents(transfers, "amount") / 100)}\nتتاح قيمة المنتجات بعد 48 ساعة من التسليم.${admin ? '\nالاشتراكات ${money(data["subscriptions"])} • عمولات مسلّمة ${money(cents(orders.where((r) => r["status"] == "delivered" && !r["refund"] && !r["held"]), "commission") / 100)}\nرسوم التوصيل ${money(cents(orders.where((r) => !r["refund"] || r["changed"]), "fee") / 100)} • التكاليف المسجلة ${money(cents(charges, "amount") / 100)}' : ''}',
              [
                if (admin) ...[
                  button(
                    'فروقات الحوالات • للرد ${transferMoney(excessDue)}',
                    () => setState(() => tab = 6),
                  ),
                  button(
                    'نسبة العمولة ${settings["rate"]}%',
                    () => act(
                      'rate',
                      'نسبة من المنتجات للطلبات الجديدة فقط',
                      fields: {'النسبة من 0 إلى 100': '${settings["rate"]}'},
                    ),
                  ),
                  button(
                    'الاشتراكات',
                    () => context.push(AppRoutes.adminRevenue),
                  ),
                ],
              ],
            ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (i, t) in tabs.indexed)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: ChoiceChip(
                      label: Text(t.tr),
                      selected: i == tab,
                      onSelected: (_) => setState(() => tab = i),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          AppTextField(
            hint: 'بحث'.tr,
            prefixIcon: AppIcons.search,
            onChanged: (s) => setState(() => query = s.trim()),
          ),
          const SizedBox(height: 12),
          if (busy) const LinearProgressIndicator(),
          if (cards.isEmpty)
            Padding(
              padding: const EdgeInsets.all(30),
              child: Center(child: Text('لا توجد نتائج'.tr)),
            )
          else
            ...cards,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = ref
        .watch(_data(admin))
        .when(
          data: content,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) =>
              Center(child: button('تعذر التحميل • إعادة المحاولة', refresh)),
        );
    return admin
        ? AdminScaffold(
            title: delivery ? 'التوصيل'.tr : 'المالية'.tr,
            showBack: false,
            body: body,
          )
        : ShopScaffold(title: 'مستحقاتي'.tr, showBack: false, body: body);
  }
}

class OperationsSummary extends ConsumerWidget {
  const OperationsSummary({super.key, required this.admin});
  final bool admin;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final counts = ref.watch(operationCountsProvider(admin)).valueOrNull;
    if (counts == null || counts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppCard(
        child: Row(
          children: [
            for (final (i, label, icon, route)
                in (admin
                    ? [
                        (1, 'الحوالات', AppIcons.orders, AppRoutes.adminOrders),
                        (2, 'التوصيل', AppIcons.truck, AppRoutes.adminDelivery),
                        (3, 'المالية', AppIcons.wallet, AppRoutes.adminFinance),
                      ]
                    : [
                        (2, 'الطلبات', AppIcons.orders, AppRoutes.shopOrders),
                        (3, 'مستحقاتي', AppIcons.wallet, AppRoutes.shopFinance),
                      ]))
              Expanded(
                child: InkWell(
                  onTap: () => context.go(route),
                  child: Column(
                    children: [
                      Badge.count(
                        count: counts['$i'] ?? 0,
                        isLabelVisible: (counts['$i'] ?? 0) > 0,
                        child: Icon(icon, color: AppColors.primary),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        label.tr,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
