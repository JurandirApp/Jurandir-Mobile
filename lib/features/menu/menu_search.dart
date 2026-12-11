import '../../core/data/models.dart';
import '../../core/utils/text_fold.dart';

export '../../core/utils/text_fold.dart' show foldSearch;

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
