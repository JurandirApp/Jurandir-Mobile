import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/core/data/models.dart';
import 'package:jurandir/features/menu/menu_sections.dart';

MenuItem _m(int id, String name, String cat, String sub) =>
    MenuItem(id: id, name: name, desc: '', price: 10, category: cat, subcategory: sub);

List<String> _labels(List<Object> entries) =>
    [for (final e in entries) e is MenuSectionHeader ? '# ${e.label}' : (e as MenuItem).name];

void main() {
  final items = [
    _m(1, 'Água', 'Bebidas', 'Águas'),
    _m(2, 'Amstel', 'Bebidas', 'Cervejas 600 ml'),
    _m(3, 'Tijuca', 'Bebidas', 'Cervejas 600 ml'),
    _m(4, 'Peixe', 'Comidas', 'Peixes'),
  ];

  test('títulos de subcategoria entre os itens (aba de uma categoria)', () {
    expect(_labels(menuEntries(items.take(3).toList(), withCategory: false)),
        ['# Águas', 'Água', '# Cervejas 600 ml', 'Amstel', 'Tijuca']);
  });

  test('aba "Todos": título leva a categoria', () {
    expect(_labels(menuEntries(items, withCategory: true)), [
      '# Bebidas · Águas',
      'Água',
      '# Bebidas · Cervejas 600 ml',
      'Amstel',
      'Tijuca',
      '# Comidas · Peixes',
      'Peixe',
    ]);
  });

  test('servidor antigo (sem subcategoria) agrupa pela categoria', () {
    final old = [_m(1, 'A', 'Bebidas', ''), _m(2, 'B', 'Bebidas', '')];
    expect(_labels(menuEntries(old, withCategory: false)), ['# Bebidas', 'A', 'B']);
  });

  test('categorias do topo seguem a ordem do bar, só as com item', () {
    final cats = [
      const MenuCategory(name: 'Comidas', subs: ['Peixes']),
      const MenuCategory(name: 'Sobremesas', subs: ['Doces']),
      const MenuCategory(name: 'Bebidas', subs: ['Águas']),
    ];
    expect(menuCategoryNames(cats, items), ['Comidas', 'Bebidas']);
    expect(menuCategoryNames(const [], items), ['Bebidas', 'Comidas']);
  });
}
