/// Gateway de cada método de pagamento do bar (GET/POST
/// /establishment/payments) — mesma regra do painel do site.
///
/// Métodos: pix, credit, debit, applePay, googlePay (crédito na carteira),
/// applePayDebit, googlePayDebit (débito na carteira; "" = só crédito).
class PaymentRouting {
  static const methods = ['pix', 'credit', 'debit', 'applePay', 'applePayDebit', 'googlePay', 'googlePayDebit'];

  /// Débito na carteira desligado (carteira só no crédito).
  static const walletDebitOff = '';

  final Map<String, String> routing;

  /// Opções de cada método, na ordem de exibição (gateway → pode escolher?).
  final Map<String, List<RoutingOption>> options;

  const PaymentRouting({required this.routing, required this.options});

  factory PaymentRouting.fromJson(Map<String, dynamic> j) {
    final r = (j['routing'] as Map?) ?? const {};
    final o = (j['options'] as Map?) ?? const {};
    return PaymentRouting(
      routing: {for (final m in methods) m: (r[m] ?? '').toString()},
      options: {
        for (final m in methods)
          m: [
            for (final x in (o[m] as List?) ?? const [])
              if (x is Map) RoutingOption((x['gateway'] ?? '').toString(), x['selectable'] == true),
          ],
      },
    );
  }

  PaymentRouting copyWith(String method, String gateway) =>
      PaymentRouting(routing: {...routing, method: gateway}, options: options);

  PaymentRouting withRouting(Map<String, String> next) =>
      PaymentRouting(routing: {...routing, ...next}, options: options);
}

class RoutingOption {
  final String gateway;
  final bool selectable;
  const RoutingOption(this.gateway, this.selectable);
}
