// Página da parte (`/pagar/<code>`): o que o servidor devolve em
// GET /api/public/split/<code> e o estado que a tela mostra.

import '../../core/data/models.dart';
import '../../core/payments/tuna_threeds.dart';

class ShareItem {
  const ShareItem({required this.name, required this.units, required this.unitPrice});
  final String name;
  final int units;
  final double unitPrice;
}

class ShareOrderInfo {
  const ShareOrderInfo({
    required this.code,
    required this.status,
    required this.total,
    required this.paidCount,
    required this.shareCount,
    required this.remaining,
  });
  final String code;
  final String status; // AWAITING_PAYMENT | IN_PRODUCTION | ... (enum do servidor)
  final double total;
  final int paidCount;
  final int shareCount;
  final double remaining;
}

class ShareEst {
  const ShareEst({required this.name, required this.slug, this.logo});
  final String name;
  final String slug;
  final String? logo;
}

/// Visão pública de uma parte da conta dividida. Sem dados de quem abriu.
class ShareView {
  const ShareView({
    required this.code,
    required this.label,
    required this.personIndex,
    required this.amount,
    required this.paid,
    required this.inPayment,
    required this.items,
    required this.order,
    required this.est,
    required this.googlePay,
    required this.applePay,
    required this.gateways,
  });

  final String code;
  final String? label;
  final int personIndex;
  final double amount;
  final bool paid;
  final bool inPayment;
  final List<ShareItem> items;
  final ShareOrderInfo order;
  final ShareEst est;
  final bool googlePay;
  final bool applePay;
  final Map<String, String> gateways;

  /// Gateway do método (`pix` | `credit` | `debit` | `googlePay` | `applePay`).
  String? gatewayFor(String method) => gateways[method];

  factory ShareView.fromJson(Map<String, dynamic> j) {
    final o = (j['order'] as Map?)?.cast<String, dynamic>() ?? const {};
    final e = (j['est'] as Map?)?.cast<String, dynamic>() ?? const {};
    final m = (j['methods'] as Map?)?.cast<String, dynamic>() ?? const {};
    final g = (j['gateways'] as Map?)?.cast<String, dynamic>() ?? const {};
    double n(Object? v) => (v as num?)?.toDouble() ?? 0;
    return ShareView(
      code: (j['code'] as String?) ?? '',
      label: (j['label'] as String?)?.trim().isNotEmpty == true ? j['label'] as String : null,
      personIndex: (j['personIndex'] as num?)?.toInt() ?? 0,
      amount: n(j['amount']),
      paid: j['paid'] == true,
      inPayment: j['inPayment'] == true,
      items: [
        for (final it in (j['items'] as List?) ?? const [])
          if (it is Map)
            ShareItem(
              name: (it['name'] as String?) ?? '',
              units: (it['units'] as num?)?.toInt() ?? 0,
              unitPrice: n(it['unitPrice']),
            ),
      ],
      order: ShareOrderInfo(
        code: (o['code'] as String?) ?? '',
        status: (o['status'] as String?) ?? '',
        total: n(o['total']),
        paidCount: (o['paidCount'] as num?)?.toInt() ?? 0,
        shareCount: (o['shareCount'] as num?)?.toInt() ?? 0,
        remaining: n(o['remaining']),
      ),
      est: ShareEst(
        name: (e['name'] as String?) ?? '',
        slug: (e['slug'] as String?) ?? '',
        logo: (e['logo'] as String?)?.isNotEmpty == true ? e['logo'] as String : null,
      ),
      googlePay: m['googlePay'] == true,
      applePay: m['applePay'] == true,
      gateways: {
        for (final entry in g.entries)
          if (entry.value is String) entry.key: entry.value as String,
      },
    );
  }
}

/// invalid | orderPaid | closed | sharePaid | paying | open (mesma regra do site).
String sharePageState(ShareView? v) {
  if (v == null) return 'invalid';
  if (v.order.status != 'AWAITING_PAYMENT') {
    return v.order.paidCount >= v.order.shareCount ? 'orderPaid' : 'closed';
  }
  if (v.paid) return 'sharePaid';
  if (v.inPayment) return 'paying';
  return 'open';
}

/// Pedido "sintético" da parte pra tela do desafio 3DS (`runTunaChallenge`),
/// que considera pago o pedido em produção: parte paga → 'producao'.
ClientOrder challengeOrder(ShareView v) => ClientOrder(
      code: v.order.code,
      ts: 0,
      items: const [],
      total: v.amount,
      grand: v.amount,
      status: v.paid ? 'producao' : 'aguardando',
      name: '',
      note: '',
    );

/// Resultado de POST /split/<code>/pay.
class SharePayResult {
  const SharePayResult({required this.status, this.error, this.detail, this.pix, this.challenge});
  final String status; // paid | pending | failed
  final String? error; // notFound | inPayment | alreadyPaid | closed | invalid
  final String? detail;
  final ({String payload, String qrImage})? pix;
  final TunaChallenge? challenge;
}

/// O servidor recusou a divisão (`split_<regra>`).
class SplitRuleException implements Exception {
  const SplitRuleException(this.rule);
  final String rule; // count | sum | min | itemsUnassigned | itemsOver | itemsMissing
  @override
  String toString() => 'SplitRuleException($rule)';
}
