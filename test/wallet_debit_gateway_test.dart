import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/core/data/models.dart';
import 'package:jurandir/core/data/payment_routing.dart';

Establishment est(Map<String, String> gateways) =>
    Establishment.fromJson({'id': 'e', 'name': 'Bar', 'gateways': gateways});

void main() {
  test('carteira: crédito num gateway, débito em outro', () {
    final e = est({'applePay': 'PAGBANK', 'googlePay': 'PAGBANK', 'applePayDebit': 'TUNA', 'googlePayDebit': 'TUNA'});
    expect(e.walletGateway('apple_pay', debit: false), 'PAGBANK');
    expect(e.walletGateway('apple_pay', debit: true), 'TUNA');
    expect(e.walletGateway('google_pay', debit: true), 'TUNA');
    expect(e.walletAllowsDebit('apple_pay'), isTrue);
  });

  test('sem débito da carteira no servidor → só crédito', () {
    final e = est({'applePay': 'PAGBANK', 'googlePay': 'TUNA'});
    expect(e.walletAllowsDebit('apple_pay'), isFalse);
    expect(e.walletAllowsDebit('google_pay'), isFalse);
    expect(e.walletGateway('google_pay', debit: false), 'TUNA');
  });

  test('tela de gateways lê o que o servidor salvou (inclui "só crédito")', () {
    final r = PaymentRouting.fromJson({
      'routing': {'pix': 'TUNA', 'credit': 'PAGBANK', 'applePayDebit': ''},
      'options': {
        'applePayDebit': [
          {'gateway': '', 'selectable': true},
          {'gateway': 'TUNA', 'selectable': false},
        ],
      },
    });
    expect(r.routing['pix'], 'TUNA');
    expect(r.routing['applePayDebit'], PaymentRouting.walletDebitOff);
    expect(r.routing['googlePay'], ''); // ausente → vazio (sem quebrar)
    expect(r.options['applePayDebit']!.map((o) => '${o.gateway}:${o.selectable}'), [':true', 'TUNA:false']);
    expect(r.options['credit'], isEmpty);
  });
}
