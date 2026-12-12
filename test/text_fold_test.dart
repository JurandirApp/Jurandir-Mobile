import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/core/utils/text_fold.dart';

List<String> _az(List<String> names) => sortedByName(names, (n) => n);

void main() {
  test('A-Z ignora acento e maiúscula ("Água" fica no A, não depois do Z)', () {
    expect(_az(['Zé Burger', 'água tônica', 'Batata', 'Água de coco']),
        ['Água de coco', 'água tônica', 'Batata', 'Zé Burger']);
  });

  test('números pelo valor: "Combo 2" antes de "Combo 10"', () {
    expect(_az(['Combo 10', 'Combo 2', 'Combo 1']), ['Combo 1', 'Combo 2', 'Combo 10']);
  });

  test('não altera a lista original', () {
    final original = ['b', 'a'];
    _az(original);
    expect(original, ['b', 'a']);
  });

  test('compareNatural', () {
    expect(compareNatural('Cerveja', 'cerveja'), 0);
    expect(compareNatural('Açaí', 'Abacaxi'), greaterThan(0));
  });
}
