import 'package:dio/dio.dart';

/// Consumo mínimo por pedido, configurado pelo bar no painel (vem da API em
/// `minOrder`; null = desligado). Mesma regra do servidor
/// (lib/domain/min-order.ts no backend):
/// - `warn`: só avisa — o pedido segue;
/// - `block`: o pedido abaixo do mínimo não pode ser pago.
/// Base = soma dos itens (sem taxa de serviço nem comissão), por pedido.
class MinOrder {
  final double amount;
  final String mode; // 'warn' | 'block'
  final String message; // "{valor}" vira o valor formatado

  const MinOrder({required this.amount, required this.mode, required this.message});

  bool get isBlocking => mode == 'block';

  static MinOrder? fromJson(Object? j) {
    if (j is! Map) return null;
    final amount = (j['amount'] as num?)?.toDouble();
    if (amount == null || amount <= 0) return null;
    return MinOrder(
      amount: amount,
      mode: j['mode'] == 'block' ? 'block' : 'warn',
      message: (j['message'] as String?)?.trim().isNotEmpty == true
          ? (j['message'] as String).trim()
          : 'Para utilização das mesas, há consumo mínimo de {valor}.',
    );
  }

  int get _cents => (amount * 100).round();

  /// Os itens somam menos que o mínimo? (em centavos)
  bool below(double subtotal) => (subtotal * 100).round() < _cents;

  /// O pedido deve ser barrado? Só no modo `block` e abaixo do mínimo.
  bool blocks(double subtotal) => isBlocking && below(subtotal);

  /// Quanto falta pra atingir o mínimo (0 se já atingiu).
  double missing(double subtotal) => below(subtotal) ? (_cents - (subtotal * 100).round()) / 100 : 0;

  /// Texto do aviso com o valor formatado no lugar de `{valor}`.
  String text(String Function(double) formatMoney) =>
      message.replaceAll('{valor}', formatMoney(amount));
}

/// O erro (do Dio ou o corpo já decodificado) é o `minOrder` do servidor?
bool isMinOrderError(Object? e) {
  Object? data = e;
  if (e is DioException) data = e.response?.data;
  return data is Map && data['error'] == 'minOrder';
}
