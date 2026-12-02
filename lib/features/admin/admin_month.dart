/// Helpers do filtro de mês do admin. Mês = "YYYY-MM" no horário de Brasília
/// (UTC-3 fixo), igual ao servidor (`?month=` em /admin/overview).
library;

String _ym(int y, int m) => '$y-${m.toString().padLeft(2, '0')}';

/// Mês (BRT) de um instante.
String ymOf(DateTime t) {
  final b = t.toUtc().subtract(const Duration(hours: 3));
  return _ym(b.year, b.month);
}

String shiftMonth(String ym, int delta) {
  final p = ym.split('-');
  final idx = int.parse(p[0]) * 12 + int.parse(p[1]) - 1 + delta;
  return _ym(idx ~/ 12, idx % 12 + 1);
}

/// Do mês atual pra trás: no mínimo 12; vai até `firstMonth` se for mais antigo.
List<String> monthList(String current, String? firstMonth) {
  final out = <String>[];
  var m = current;
  while (out.length < 12 || (firstMonth != null && m.compareTo(firstMonth) >= 0)) {
    out.add(m);
    m = shiftMonth(m, -1);
    if (out.length > 240) break; // trava de segurança
  }
  return out;
}

const _names = {
  'pt': ['Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho', 'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro'],
  'en': ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'],
  'es': ['Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'],
};

/// "Dezembro de 2026" / "December 2026" / "Diciembre de 2026".
String monthLabel(String ym, String lang) {
  final p = ym.split('-');
  final names = _names[lang] ?? _names['pt']!;
  final name = names[int.parse(p[1]) - 1];
  return lang == 'en' ? '$name ${p[0]}' : '$name de ${p[0]}';
}
