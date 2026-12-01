import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/features/split/split_plan.dart';

void main() {
  final units = expandUnits([
    (name: 'Chopp', qty: 2, unitPrice: 12.0),
    (name: 'Porção', qty: 1, unitPrice: 40.0),
  ]);

  test('expandUnits: uma entrada por unidade', () {
    expect(units.map((u) => u.itemIndex).toList(), [0, 0, 1]);
    expect(units[2].name, 'Porção');
    expect(units[2].unitPrice, 40.0);
  });

  test('valores: soma exata → payment com label só quando preenchido', () {
    final d = AmountsDraft([
      (label: 'Ana', amount: 15.0),
      (label: '', amount: 25.0),
      (label: '', amount: 20.0),
      (label: ' ', amount: 40.0),
    ]);
    expect(amountLeft(100, d), 0);
    final b = buildSplitPayment(d, units, 100, 100);
    expect(b, isA<SplitOk>());
    expect((b as SplitOk).payment, {
      'kind': 'split',
      'mode': 'AMOUNTS',
      'shares': [
        {'label': 'Ana', 'amount': 15.0},
        {'amount': 25.0},
        {'amount': 20.0},
        {'amount': 40.0},
      ],
    });
  });

  test('valores: falta e passou', () {
    expect(amountLeft(100, AmountsDraft([(label: '', amount: 60.0), (label: '', amount: 30.0)])), 10);
    expect(amountLeft(100, AmountsDraft([(label: '', amount: 60.01), (label: '', amount: 40.0)])), -0.01);
  });

  test('valores: soma errada → sum; parte abaixo de R\$ 5 → min', () {
    final sum = buildSplitPayment(AmountsDraft([(label: '', amount: 60.0), (label: '', amount: 30.0)]), units, 100, 100);
    expect((sum as SplitErr).error, 'sum');
    final min = buildSplitPayment(AmountsDraft([(label: '', amount: 97.0), (label: '', amount: 3.0)]), units, 100, 100);
    expect((min as SplitErr).error, 'min');
  });

  test('equalAmounts(100, 3) = 33,33 + 33,33 + 33,34 e é válido', () {
    expect(equalAmounts(100, 3), [33.33, 33.33, 33.34]);
    final d = AmountsDraft([for (final a in equalAmounts(100, 3)) (label: '', amount: a)]);
    expect(buildSplitPayment(d, units, 100, 100), isA<SplitOk>());
  });

  test('9 partes → count', () {
    final d = AmountsDraft([for (var i = 0; i < 9; i++) (label: '', amount: 10.0)]);
    expect((buildSplitPayment(d, units, 90, 90) as SplitErr).error, 'count');
  });

  test('itens: chopp repartido por unidade; agrupa por itemIndex', () {
    final b = buildSplitPayment(ItemsDraft(['', ''], [0, 1, 1]), units, 64, 64);
    expect((b as SplitOk).payment, {
      'kind': 'split',
      'mode': 'ITEMS',
      'shares': [
        {
          'items': [
            {'itemIndex': 0, 'units': 1},
          ],
        },
        {
          'items': [
            {'itemIndex': 0, 'units': 1},
            {'itemIndex': 1, 'units': 1},
          ],
        },
      ],
    });
  });

  test('itens: unidade sem dono → itemsUnassigned', () {
    final b = buildSplitPayment(ItemsDraft(['', ''], [0, null, 1]), units, 64, 64);
    expect((b as SplitErr).error, 'itemsUnassigned');
  });

  test('draftAmounts: valores ao vivo por item (com taxas) e parte vazia = 0', () {
    expect(draftAmounts(ItemsDraft(['', ''], [0, 1, 1]), units, 70.4, 64), [13.2, 57.2]);
    expect(draftAmounts(ItemsDraft(['', '', ''], [0, 0, null]), units, 70.4, 64), [26.4, 0, 0]);
  });

  test('draftFromShares: reconstrói donos das unidades e apelidos', () {
    final back = draftFromShares([
      (label: 'Ana', amount: 13.2, items: [(itemIndex: 0, units: 1)]),
      (label: null, amount: 57.2, items: [(itemIndex: 0, units: 1), (itemIndex: 1, units: 1)]),
    ], units, byItems: true) as ItemsDraft;
    expect(back.labels, ['Ana', '']);
    expect(back.owner, [0, 1, 1]);
    final amounts = draftFromShares([
      (label: 'Ana', amount: 60.0, items: null),
      (label: null, amount: 40.0, items: null),
    ], units, byItems: false) as AmountsDraft;
    expect(amounts.parts.map((p) => p.amount).toList(), [60.0, 40.0]);
    expect(amounts.parts.map((p) => p.label).toList(), ['Ana', '']);
  });

  test('orderTotals = conta do servidor (taxa da plataforma sobre itens + taxa do bar)', () {
    final t = orderTotals(64, 8, 10);
    expect(t.serviceFee, 6.4);
    expect(t.platformFee, 5.63);
    expect(t.total, 76.03);
  });
}
