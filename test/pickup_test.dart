import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/core/data/models.dart';
import 'package:jurandir/core/pickup.dart';

void main() {
  test('isPickupSpot reconhece Pista/Bar (espaços/maiúsculas) e recusa mesas', () {
    expect(kPickupSpot, 'Pista/Bar');
    expect(isPickupSpot('Pista/Bar'), isTrue);
    expect(isPickupSpot(' pista / BAR '), isTrue);
    expect(isPickupSpot('Mesa 2'), isFalse);
    expect(isPickupSpot(null), isFalse);
  });

  test('looksLikePickupQr: só o QR de retirada, não o da mesa', () {
    expect(looksLikePickupQr(' JURRET1.ck1.abc '), isTrue);
    expect(looksLikePickupQr('https://jurandir.app.br/?est=bar&local=Mesa%201'), isFalse);
  });

  test('PickupOrder.fromJson lê pedido, itens e horário da entrega', () {
    final o = PickupOrder.fromJson({
      'orderId': 'o1',
      'number': 12,
      'name': 'Ana',
      'items': [
        {'name': 'Caipirinha', 'qty': 2},
      ],
      'delivered': true,
      'deliveredAt': '2026-12-04T23:10:00.000Z',
    });
    expect(o.number, 12);
    expect(o.items.single.name, 'Caipirinha');
    expect(o.items.single.qty, 2);
    expect(o.delivered, isTrue);
    expect(o.deliveredAt!.toUtc(), DateTime.utc(2026, 12, 4, 23, 10));
  });

  test('ClientOrder.fromJson traz o pickupQr (vazio → null)', () {
    Map<String, dynamic> base(String? qr) => {
          'code': 'PED-1',
          'ts': 0,
          'items': <Map<String, dynamic>>[],
          'status': 'producao',
          'pickupQr': ?qr,
        };
    expect(ClientOrder.fromJson(base('JURRET1.o1.sig')).pickupQr, 'JURRET1.o1.sig');
    expect(ClientOrder.fromJson(base('')).pickupQr, isNull);
    expect(ClientOrder.fromJson(base(null)).pickupQr, isNull);
  });
}
