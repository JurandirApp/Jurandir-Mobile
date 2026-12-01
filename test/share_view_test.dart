import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/features/split/share_view.dart';

ShareView _view({bool paid = false, bool inPayment = false, String status = 'AWAITING_PAYMENT', int paidCount = 0}) =>
    ShareView.fromJson({
      'code': 'BBBBBB',
      'personIndex': 1,
      'amount': 25,
      'paid': paid,
      'inPayment': inPayment,
      'items': [],
      'order': {'code': 'PED-AAAA', 'status': status, 'total': 100, 'paidCount': paidCount, 'shareCount': 4, 'remaining': 100},
      'est': {'name': 'Bar', 'slug': 'bar'},
      'methods': {},
      'gateways': {},
    });

void main() {
  test('sem parte → invalid', () => expect(sharePageState(null), 'invalid'));
  test('pedido saiu de aguardando com todas pagas → orderPaid',
      () => expect(sharePageState(_view(status: 'IN_PRODUCTION', paid: true, paidCount: 4)), 'orderPaid'));
  test('pedido cancelado → closed', () => expect(sharePageState(_view(status: 'CANCELLED')), 'closed'));
  test('parte paga com o pedido ainda aguardando → sharePaid',
      () => expect(sharePageState(_view(paid: true, paidCount: 2)), 'sharePaid'));
  test('alguém pagando agora → paying', () => expect(sharePageState(_view(inPayment: true)), 'paying'));
  test('parte aberta → open', () => expect(sharePageState(_view()), 'open'));

  test('challengeOrder: parte paga = "producao"; aberta = "aguardando"; código do pedido', () {
    expect(challengeOrder(_view(paid: true)).status, 'producao');
    expect(challengeOrder(_view()).status, 'aguardando');
    expect(challengeOrder(_view()).code, 'PED-AAAA');
  });
}
