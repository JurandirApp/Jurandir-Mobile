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

final _chunk = RegExp(r'\d+|\D+');

/// Ordem alfabética "humana" em pt-BR: ignora maiúsculas e acentos ("Água"
/// fica no A, não depois do Z) e compara números pelo valor ("Combo 2" antes
/// de "Combo 10").
int compareNatural(String a, String b) {
  final ca = _chunk.allMatches(foldSearch(a)).map((m) => m[0]!).toList();
  final cb = _chunk.allMatches(foldSearch(b)).map((m) => m[0]!).toList();
  for (var i = 0; i < ca.length && i < cb.length; i++) {
    final na = int.tryParse(ca[i]);
    final nb = int.tryParse(cb[i]);
    final c = (na != null && nb != null) ? na.compareTo(nb) : ca[i].compareTo(cb[i]);
    if (c != 0) return c;
  }
  return ca.length.compareTo(cb.length);
}

/// Cópia da lista em ordem A-Z pelo nome ([compareNatural]); a original não muda.
List<T> sortedByName<T>(List<T> items, String Function(T) nameOf) =>
    [...items]..sort((a, b) => compareNatural(nameOf(a), nameOf(b)));
