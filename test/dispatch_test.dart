import 'package:flutter_test/flutter_test.dart';
import 'package:fashion_marketplace/features/admin/domain/models/gaza_region.dart';
import 'package:fashion_marketplace/features/operations/operations_screen.dart';
import 'package:fashion_marketplace/features/shop/domain/models/shop_product.dart';
import 'package:fashion_marketplace/features/shop/presentation/widgets/shop_components.dart';

void main() {
  const order = <String, dynamic>{
    'status': 'delivered',
    'available': true,
    'held': false,
    'refund': false,
    'amount': 40,
    'fee': 10,
  };
  test('Carry corrections once and only for their shop', () {
    final orders = [
      {...order, 'shop': 'a'},
      {...order, 'shop': 'b'},
      {...order, 'shop': 'a', 'transfer': 'done'},
      {...order, 'shop': 'a', 'held': true},
    ];
    expect(netDue(orders, {'id': 'a', 'deduction': 5.25}), 3475);
    expect(netDue(orders, {'id': 'b', 'deduction': 0}), 4000);
  });
  test('Commission changes net earnings, never the customer refund', () {
    final s = ShopOrder.fromMap({
      'id': 'abc',
      'total': 50,
      'delivery_fee': 10,
      'platform_commission': 4,
      'payment_receipt_url': 'private:file',
      'payment_account_number': '123',
    });
    expect(s.netAmount, 36);
    expect(s.paymentReceiptUrl, isNull);
    expect(s.paymentAccountNumber, isNull);
    final r = {...order, 'gross': 40, 'amount': 36};
    expect(refundCents(r, 800, true), 3200);
    expect(refundCents(r, 800, false), 5000);
  });
  test('Only released deliveries enter payouts, without delivery charges', () {
    expect(payable(order), isTrue);
    expect(cents([order], 'amount'), 4000);
    expect(
      cents([
        order,
        {'amount': 0.1},
        {'amount': 0.2},
      ], 'amount'),
      4030,
    );
    for (final change in [
      {'held': true},
      {'available': false},
      {'transfer': 'paid'},
      {'refund': true},
      {'status': 'cancelled'},
      {'status': 'shipped'},
    ]) {
      expect(payable({...order, ...change}), isFalse);
    }
  });
  test('Shop waits for dispatch and cannot confirm customer delivery', () {
    ShopOrder current(String status, [String? stage]) => ShopOrder(
      id: '1',
      status: status,
      total: 50,
      deliveryFee: 10,
      dispatch: stage,
      createdAt: DateTime(2026),
      paymentStatus: 'verified',
    );
    expect(current('confirmed').effectiveSubtotal, 40);
    expect(shopNextStep(current('confirmed')), 'processing');
    expect(shopNextStep(current('processing')), 'ready');
    expect(shopNextStep(current('processing', 'ready')), isNull);
    expect(shopNextStep(current('processing', 'coordinated')), 'shipped');
    expect(shopNextStep(current('shipped', 'transit')), isNull);
  });
  test('Destination picks the area fee, including free delivery', () {
    const regions = [
      GazaRegion(id: 'g', name: 'غزة'),
      GazaRegion(id: 'a', parentId: 'g', name: 'الرمال', deliveryFee: 0),
    ];
    expect(deliveryRegion('غزة', regions)?.deliveryFee, 10);
    expect(deliveryRegion('غزة · الرمال', regions)?.deliveryFee, 0);
    expect(deliveryRegion('x', regions), isNull);
  });
}
