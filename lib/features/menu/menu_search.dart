import '../../core/data/models.dart';

const _from = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
const _to = 'aaaaaeeeeiiiiooooouuuucn';

/// Minúsculas e sem acento: "Água Tônica" → "agua tonica".
String foldSearch(String s) {
  final lower = s.toLowerCase();
  final b = StringBuffer();
  for (final ch in lower.split('')) {
    final i = _from.indexOf(ch);
    b.write(i >= 0 ? _to[i] : ch);
  }
  return b.toString();
}

/// Itens do cardápio que batem com a busca, em TODAS as categorias. Cada
/// palavra digitada precisa aparecer no nome, na descrição ou na categoria
/// ("cerveja tijuca" acha a "Tijuca 600ml" da categoria Cervejas). Ignora
/// maiúsculas e acentos. Busca vazia devolve o cardápio inteiro.
List<MenuItem> searchMenu(List<MenuItem> menu, String query) {
  final words = foldSearch(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return menu;
  return menu.where((m) {
    final text = foldSearch('${m.name} ${m.desc} ${m.category}');
    return words.every(text.contains);
  }).toList();
}
