/// "Pista/Bar": o cliente não está numa mesa — retira no balcão mostrando o QR
/// de retirada do pedido, que o bar/garçom lê para confirmar a entrega.
/// Mesmo rótulo do servidor (lib/domain/pickup-spot.ts).
const kPickupSpot = 'Pista/Bar';

bool isPickupSpot(String? label) {
  if (label == null) return false;
  String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), '');
  return norm(label) == norm(kPickupSpot);
}

/// QR lido é de retirada do Jurandir? (evita chamar o servidor com o QR da mesa).
bool looksLikePickupQr(String raw) => raw.trim().startsWith('JURRET1.');

/// Pedido conferido pelo QR (resposta de POST /establishment|waiter/pickup).
class PickupOrder {
  final String orderId;
  final int number;
  final String name;
  final List<({String name, int qty})> items;
  final bool delivered;
  final DateTime? deliveredAt;

  const PickupOrder({
    required this.orderId,
    required this.number,
    required this.name,
    required this.items,
    required this.delivered,
    this.deliveredAt,
  });

  factory PickupOrder.fromJson(Map<String, dynamic> j) => PickupOrder(
        orderId: (j['orderId'] as String?) ?? '',
        number: (j['number'] as num?)?.toInt() ?? 0,
        name: (j['name'] as String?) ?? '',
        items: ((j['items'] as List?) ?? const [])
            .cast<Map<String, dynamic>>()
            .map((i) => (name: (i['name'] as String?) ?? '', qty: (i['qty'] as num?)?.toInt() ?? 0))
            .toList(),
        delivered: (j['delivered'] as bool?) ?? false,
        deliveredAt: DateTime.tryParse((j['deliveredAt'] as String?) ?? '')?.toLocal(),
      );
}

/// Resultado de uma leitura/confirmação. `error` = código do servidor
/// (invalid | notfound | notPickup | unpaid | alreadyDelivered | network).
class PickupResult {
  final PickupOrder? order;
  final bool confirmed;
  final String? error;
  final DateTime? deliveredAt;
  const PickupResult({this.order, this.confirmed = false, this.error, this.deliveredAt});
}
