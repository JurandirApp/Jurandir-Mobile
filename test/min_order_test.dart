import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/core/data/min_order.dart';

void main() {
  test('fromJson: null/sem valor → desligado; modo desconhecido → warn', () {
    expect(MinOrder.fromJson(null), isNull);
    expect(MinOrder.fromJson({'amount': 0}), isNull);
    final m = MinOrder.fromJson({'amount': 250, 'mode': 'x', 'message': ''})!;
    expect(m.mode, 'warn');
    expect(m.message, contains('{valor}'));
  });

  test('block: barra abaixo do mínimo, libera no valor exato (centavos)', () {
    final m = MinOrder.fromJson({'amount': 250, 'mode': 'block', 'message': 'Mín {valor}'})!;
    expect(m.blocks(249.99), isTrue);
    expect(m.blocks(250), isFalse);
    expect(m.blocks(0.1 + 249.9), isFalse);
    expect(m.missing(200), 50);
    expect(m.missing(300), 0);
  });

  test('warn: avisa mas nunca bloqueia', () {
    final m = MinOrder.fromJson({'amount': 250, 'mode': 'warn', 'message': 'x'})!;
    expect(m.below(10), isTrue);
    expect(m.blocks(10), isFalse);
  });

  test('text troca {valor} pelo valor formatado', () {
    final m = MinOrder.fromJson({'amount': 250, 'mode': 'warn', 'message': 'Mínimo de {valor}.'})!;
    expect(m.text((v) => 'R\$ ${v.toStringAsFixed(2)}'), r'Mínimo de R$ 250.00.');
  });
}
