import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/core/data/coupon.dart';
import 'package:jurandir/features/split/split_plan.dart';

void main() {
  test('fromJson: só aceita resposta ok com código e %', () {
    expect(AppliedCoupon.fromJson('e1', {'ok': false}), isNull);
    expect(AppliedCoupon.fromJson('e1', null), isNull);
    expect(AppliedCoupon.fromJson('e1', {'ok': true, 'code': 'X', 'pct': 0}), isNull);
    final c = AppliedCoupon.fromJson('e1', {'ok': true, 'code': 'GAVEABCDEF', 'pct': 10, 'partner': 'Gave'})!;
    expect(c.code, 'GAVEABCDEF');
    expect(c.pct, 10);
    expect(c.partner, 'Gave');
    expect(c.establishmentId, 'e1');
  });

  test('desconto só no consumo; taxas sobre o valor com desconto (igual ao servidor)', () {
    expect(couponDiscount(250, 10), 25);
    expect(couponDiscount(33.33, 10), 3.33);
    expect(couponDiscount(100, 0), 0);
    final t = orderTotals(250 - couponDiscount(250, 10), 2, 10);
    expect(t.serviceFee, 22.5);
    expect(t.platformFee, 4.95);
    expect(t.total, 252.45);
  });

  test('isCouponError reconhece o erro do servidor', () {
    expect(isCouponError({'error': 'coupon'}), isTrue);
    expect(isCouponError({'error': 'minOrder'}), isFalse);
    expect(isCouponError(null), isFalse);
  });
}
