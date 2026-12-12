import '../../core/data/models.dart';

/// Título de uma seção do cardápio (subcategoria, ou "Categoria · Sub").
class MenuSectionHeader {
  final String label;
  const MenuSectionHeader(this.label);
}

/// Categorias do topo, na ordem do bar (`categories` da API). Servidor antigo
/// (sem `categories`) → na ordem em que aparecem nos itens.
List<String> menuCategoryNames(List<MenuCategory> categories, List<MenuItem> items) {
  if (categories.isNotEmpty) {
    final withItems = {for (final m in items) m.category};
    return [for (final c in categories) if (withItems.contains(c.name)) c.name];
  }
  return [...{for (final m in items) m.category}];
}

/// Intercala títulos de seção com os itens (que já vêm na ordem do cardápio:
/// categoria e subcategoria na ordem do bar, A-Z dentro de cada uma).
/// [withCategory] (aba "Todos"): o título leva a categoria — "Bebidas · Cervejas".
/// Item sem subcategoria (servidor antigo) agrupa só pela categoria.
List<Object> menuEntries(List<MenuItem> items, {required bool withCategory}) {
  final out = <Object>[];
  String? last;
  for (final m in items) {
    final sub = m.subcategory.trim();
    final label = sub.isEmpty
        ? m.category
        : withCategory
            ? '${m.category} · $sub'
            : sub;
    if (label != last && label.isNotEmpty) {
      out.add(MenuSectionHeader(label));
      last = label;
    }
    out.add(m);
  }
  return out;
}
