import '../../core/data/models.dart';

/// Filtro da tela Buscar.
/// - [kind]: categoria da Home ("beers", "caipirinhas"…) — só bares que têm
///   aquilo no cardápio (o servidor manda em `Establishment.kinds`).
/// - [cuisine]: culinária escolhida nas pílulas da própria Buscar.
/// - [query]: texto digitado (nome, local ou culinária).
List<Establishment> filterEstablishments(
  List<Establishment> ests, {
  String? kind,
  String? cuisine,
  String query = '',
}) {
  final q = query.trim().toLowerCase();
  return ests.where((e) {
    if (kind != null && !e.kinds.contains(kind)) return false;
    if (cuisine != null && e.cuisine != cuisine) return false;
    if (q.isNotEmpty && !'${e.name} ${e.location} ${e.cuisine}'.toLowerCase().contains(q)) return false;
    return true;
  }).toList();
}
