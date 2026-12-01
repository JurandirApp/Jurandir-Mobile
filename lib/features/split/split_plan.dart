// Conta dividida — regras puras, IGUAIS às do servidor
// (jurandir-perf lib/domain/split-plan.ts + lib/domain/pricing.ts). Contas em
// centavos (int), como lá: a soma das partes tem que bater centavo a centavo.

const double kMinShare = 5.0;
const int kMaxShares = 8;
const int kMinShares = 2;

int _c(double v) => (v * 100).round();
double _r(int cents) => cents / 100;
double _round2(double v) => _r(_c(v));

/// Totais do pedido — a MESMA fórmula do servidor (`computeTotals`): a taxa da
/// plataforma incide sobre itens + taxa de serviço do bar.
({double serviceFee, double platformFee, double total}) orderTotals(
  double subtotal,
  double platformFeePct,
  double serviceFeePct,
) {
  final serviceFee = _round2(subtotal * serviceFeePct / 100);
  final base = _round2(subtotal + serviceFee);
  final platformFee = _round2(base * platformFeePct / 100);
  return (serviceFee: serviceFee, platformFee: platformFee, total: _round2(base + platformFee));
}

/// Divide `total` em `n` partes iguais; a última absorve o centavo (como o servidor).
List<double> equalAmounts(double total, int n) {
  final totalC = _c(total);
  final base = totalC ~/ n;
  return [for (var i = 0; i < n; i++) _r(i == n - 1 ? totalC - base * (n - 1) : base)];
}

/// Uma unidade de item do pedido (2 chopes = 2 unidades).
class EditorUnit {
  const EditorUnit({required this.itemIndex, required this.name, required this.unitPrice});
  final int itemIndex;
  final String name;
  final double unitPrice;
}

/// Uma entrada por unidade, na ordem dos itens do pedido.
List<EditorUnit> expandUnits(List<({String name, int qty, double unitPrice})> items) => [
      for (var i = 0; i < items.length; i++)
        for (var k = 0; k < items[i].qty; k++)
          EditorUnit(itemIndex: i, name: items[i].name, unitPrice: items[i].unitPrice),
    ];

/// Rascunho do editor: valores livres ou por item.
sealed class SplitDraft {
  const SplitDraft();
  int get count;
  List<String> get labels;
}

class AmountsDraft extends SplitDraft {
  const AmountsDraft(this.parts);
  final List<({String label, double amount})> parts;
  @override
  int get count => parts.length;
  @override
  List<String> get labels => [for (final p in parts) p.label];
}

class ItemsDraft extends SplitDraft {
  const ItemsDraft(this.labels, this.owner);
  @override
  final List<String> labels;

  /// `owner[k]` = parte da unidade `k` de [expandUnits] (null = sem dono).
  final List<int?> owner;
  @override
  int get count => labels.length;
}

/// Quanto falta distribuir (negativo = passou do total).
double amountLeft(double total, AmountsDraft d) =>
    _r(_c(total) - d.parts.fold<int>(0, (acc, p) => acc + (p.amount.isFinite ? _c(p.amount) : 0)));

sealed class SplitBuild {
  const SplitBuild();
}

class SplitOk extends SplitBuild {
  const SplitOk(this.payment, this.amounts);
  final Map<String, dynamic> payment;
  final List<double> amounts;
}

/// `error` ∈ count | sum | min | itemsUnassigned | itemsOver | itemsMissing.
class SplitErr extends SplitBuild {
  const SplitErr(this.error);
  final String error;
}

List<List<({int itemIndex, int units})>> _itemsByPart(ItemsDraft d, List<EditorUnit> units) => [
      for (var part = 0; part < d.count; part++)
        () {
          final map = <int, int>{};
          for (var k = 0; k < units.length && k < d.owner.length; k++) {
            if (d.owner[k] == part) map[units[k].itemIndex] = (map[units[k].itemIndex] ?? 0) + 1;
          }
          final keys = map.keys.toList()..sort();
          return [for (final i in keys) (itemIndex: i, units: map[i]!)];
        }(),
    ];

/// Valida pela regra do servidor e monta o corpo `payment` do pedido dividido.
SplitBuild buildSplitPayment(SplitDraft d, List<EditorUnit> units, double total, double subtotal) {
  final n = d.count;
  if (n < kMinShares || n > kMaxShares) return const SplitErr('count');
  final totalC = _c(total);
  Map<String, dynamic> label(String l) => l.trim().isEmpty ? {} : {'label': l.trim().length > 30 ? l.trim().substring(0, 30) : l.trim()};

  late final List<int> amountsC;
  late final List<Map<String, dynamic>> shares;
  switch (d) {
    case AmountsDraft(:final parts):
      if (parts.any((p) => !p.amount.isFinite || p.amount <= 0)) return const SplitErr('sum');
      amountsC = [for (final p in parts) _c(p.amount)];
      if (amountsC.fold<int>(0, (a, b) => a + b) != totalC) return const SplitErr('sum');
      shares = [for (final p in parts) {...label(p.label), 'amount': p.amount}];
    case ItemsDraft():
      if (d.owner.length != units.length || d.owner.any((o) => o == null)) return const SplitErr('itemsUnassigned');
      final byPart = _itemsByPart(d, units);
      if (byPart.any((l) => l.isEmpty)) return const SplitErr('itemsMissing');
      final subtotalC = _c(subtotal);
      final itemC = [
        for (final l in byPart)
          l.fold<int>(0, (acc, u) => acc + _c(units.firstWhere((x) => x.itemIndex == u.itemIndex).unitPrice) * u.units),
      ];
      final list = <int>[];
      var used = 0;
      for (var i = 0; i < n - 1; i++) {
        final c = subtotalC > 0 ? (itemC[i] * totalC / subtotalC).round() : 0;
        list.add(c);
        used += c;
      }
      list.add(totalC - used);
      amountsC = list;
      shares = [
        for (var i = 0; i < n; i++)
          {
            ...label(d.labels[i]),
            'items': [for (final u in byPart[i]) {'itemIndex': u.itemIndex, 'units': u.units}],
          },
      ];
  }
  if (amountsC.any((c) => c < _c(kMinShare))) return const SplitErr('min');
  return SplitOk(
    {'kind': 'split', 'mode': d is AmountsDraft ? 'AMOUNTS' : 'ITEMS', 'shares': shares},
    [for (final c in amountsC) _r(c)],
  );
}

/// Valor de cada parte ao vivo. Por item: itens × (total / subtotal); com o
/// rascunho completo e válido, o valor exato do servidor (centavo na última).
List<double> draftAmounts(SplitDraft d, List<EditorUnit> units, double total, double subtotal) {
  if (d is AmountsDraft) return [for (final p in d.parts) p.amount];
  final built = buildSplitPayment(d, units, total, subtotal);
  if (built is SplitOk) return built.amounts;
  final items = d as ItemsDraft;
  final totalC = _c(total);
  final subtotalC = _c(subtotal);
  return [
    for (var part = 0; part < items.count; part++)
      () {
        var itemC = 0;
        for (var k = 0; k < units.length && k < items.owner.length; k++) {
          if (items.owner[k] == part) itemC += _c(units[k].unitPrice);
        }
        return subtotalC > 0 ? _r((itemC * totalC / subtotalC).round()) : 0.0;
      }(),
  ];
}

/// Uma parte já criada (do pedido), o bastante pra reabrir o editor.
typedef ShareLike = ({String? label, double amount, List<({int itemIndex, int units})>? items});

/// Rascunho a partir das partes já criadas (edição por quem abriu).
SplitDraft draftFromShares(List<ShareLike> shares, List<EditorUnit> units, {required bool byItems}) {
  if (!byItems) return AmountsDraft([for (final s in shares) (label: s.label ?? '', amount: s.amount)]);
  final owner = List<int?>.filled(units.length, null);
  for (var part = 0; part < shares.length; part++) {
    for (final u in shares[part].items ?? const <({int itemIndex, int units})>[]) {
      var left = u.units;
      for (var k = 0; k < units.length && left > 0; k++) {
        if (units[k].itemIndex == u.itemIndex && owner[k] == null) {
          owner[k] = part;
          left--;
        }
      }
    }
  }
  return ItemsDraft([for (final s in shares) s.label ?? ''], owner);
}
