import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/core/data/models.dart';
import 'package:jurandir/features/menu/menu_search.dart';

MenuItem _m(int id, String name, String category, [String desc = '']) =>
    MenuItem(id: id, name: name, desc: desc, price: 10, category: category);

final _menu = [
  _m(1, 'Tijuca 600ml', 'Cervejas', 'Cerveja artesanal paraense'),
  _m(2, 'Heineken Long Neck', 'Cervejas'),
  _m(3, 'Água Tônica', 'Bebidas'),
  _m(4, 'Isca de Peixe', 'Petiscos', 'Acompanha molho tártaro'),
];

List<int> _ids(String q) => searchMenu(_menu, q).map((m) => m.id).toList();

void main() {
  test('acha pelo nome, ignorando maiúsculas (o caso da Tijuca)', () {
    expect(_ids('tijuca'), [1]);
    expect(_ids('TIJUCA'), [1]);
  });

  test('ignora acentos nos dois sentidos', () {
    expect(_ids('agua tonica'), [3]);
    expect(_ids('tártaro'), [4]);
    expect(_ids('tartaro'), [4]);
  });

  test('busca em todas as categorias, inclusive pelo nome da categoria e descrição', () {
    expect(_ids('cerveja'), [1, 2]);
    expect(_ids('artesanal'), [1]);
  });

  test('várias palavras: todas precisam aparecer', () {
    expect(_ids('cerveja tijuca'), [1]);
    expect(_ids('tijuca heineken'), isEmpty);
  });

  test('busca vazia devolve o cardápio inteiro', () {
    expect(_ids('   '), [1, 2, 3, 4]);
  });

  test('foldSearch', () {
    expect(foldSearch('Água Tônica Ção'), 'agua tonica cao');
  });
}
