// Cupom diário de parceiro (ex.: Gave) — regras IGUAIS às do servidor
// (lib/domain/coupon.ts): desconto só no consumo; a taxa de serviço e a do
// Jurandir são calculadas sobre o consumo já com desconto. Um cupom por pedido.
import 'package:dio/dio.dart';

/// Cupom conferido no servidor e aplicado no checkout.
class AppliedCoupon {
  final String establishmentId;
  final String code;
  final double pct;
  final String partner;

  const AppliedCoupon({
    required this.establishmentId,
    required this.code,
    required this.pct,
    required this.partner,
  });

  /// Resposta de POST /coupon → cupom (null = inválido).
  static AppliedCoupon? fromJson(String establishmentId, Object? j) {
    if (j is! Map || j['ok'] != true) return null;
    final code = j['code'];
    final pct = j['pct'];
    if (code is! String || pct is! num || pct <= 0) return null;
    return AppliedCoupon(
      establishmentId: establishmentId,
      code: code,
      pct: pct.toDouble(),
      partner: (j['partner'] as String?) ?? '',
    );
  }
}

/// Desconto em R$ do consumo (centavos exatos, como o servidor).
double couponDiscount(double subtotal, double pct) {
  if (!(pct > 0) || !(subtotal > 0)) return 0;
  return ((subtotal * 100).round() * pct / 100).round() / 100;
}

/// Servidor recusou o cupom ao criar o pedido (vencido/desativado/errado).
bool isCouponError(Object? e) {
  Object? data = e;
  if (e is DioException) data = e.response?.data;
  return data is Map && data['error'] == 'coupon';
}
