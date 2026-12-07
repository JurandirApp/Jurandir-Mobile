import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/core/data/models.dart';
import 'package:jurandir/features/buscar/establishment_filter.dart';

Establishment est(String id, {List<String> kinds = const [], String cuisine = 'Bar'}) =>
    Establishment.fromJson({'id': id, 'name': id, 'cuisine': cuisine, 'kinds': kinds});

void main() {
  final a = est('Nido', kinds: ['beers', 'portions']);
  final b = est('Jurandir', kinds: ['caipirinhas']);
  final c = est('Velho'); // servidor antigo: sem `kinds`

  test('lê kinds do servidor; sem o campo vira lista vazia', () {
    expect(a.kinds, ['beers', 'portions']);
    expect(c.kinds, isEmpty);
  });

  test('categoria da Home mostra só bares que têm aquilo no cardápio', () {
    expect(filterEstablishments([a, b, c], kind: 'beers').map((e) => e.id), ['Nido']);
    expect(filterEstablishments([a, b, c], kind: 'caipirinhas').map((e) => e.id), ['Jurandir']);
    expect(filterEstablishments([a, b, c], kind: 'desserts'), isEmpty);
  });

  test('sem categoria = todos; combina com texto e culinária', () {
    expect(filterEstablishments([a, b, c]).length, 3);
    expect(filterEstablishments([a, b, c], kind: 'beers', query: 'jura'), isEmpty);
    expect(filterEstablishments([a, b, c], query: 'jura').map((e) => e.id), ['Jurandir']);
    expect(filterEstablishments([a, est('Pizza', cuisine: 'Pizzaria')], cuisine: 'Pizzaria').map((e) => e.id),
        ['Pizza']);
  });
}
