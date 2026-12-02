import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/features/admin/admin_month.dart';

void main() {
  test('ymOf usa o horário de Brasília (UTC-3)', () {
    // 01/12 02:00 UTC = 30/11 23:00 BRT
    expect(ymOf(DateTime.utc(2026, 12, 1, 2)), '2026-11');
    expect(ymOf(DateTime.utc(2026, 12, 1, 4)), '2026-12');
  });

  test('shiftMonth atravessa o ano', () {
    expect(shiftMonth('2026-01', -1), '2025-12');
    expect(shiftMonth('2026-12', 1), '2027-01');
  });

  test('monthList: no mínimo 12 meses, do atual pra trás', () {
    final l = monthList('2026-12', null);
    expect(l.length, 12);
    expect(l.first, '2026-12');
    expect(l.last, '2026-01');
  });

  test('monthList vai até o primeiro mês com pedido', () {
    final l = monthList('2026-12', '2025-03');
    expect(l.first, '2026-12');
    expect(l.last, '2025-03');
    expect(l.length, 22);
  });

  test('monthLabel por idioma', () {
    expect(monthLabel('2026-12', 'pt'), 'Dezembro de 2026');
    expect(monthLabel('2026-12', 'en'), 'December 2026');
    expect(monthLabel('2026-03', 'es'), 'Marzo de 2026');
  });
}
