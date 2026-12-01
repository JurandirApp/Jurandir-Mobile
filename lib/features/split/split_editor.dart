import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/money.dart';
import '../../l10n/i18n.dart';
import 'split_plan.dart';

/// Chave do texto de uma regra da divisão (`sum` → `split.errSum`).
String splitErrorKey(String rule) =>
    'split.err${rule.isEmpty ? '' : rule[0].toUpperCase()}${rule.length > 1 ? rule.substring(1) : ''}';

/// Converte o texto digitado ("15", "15,5", "15.50") em reais; inválido → 0.
double parseMoneyInput(String text) {
  final v = double.tryParse(text.replaceAll(RegExp(r'[^\d,.]'), '').replaceAll(',', '.'));
  return v == null ? 0 : (v * 100).round() / 100;
}

/// Editor da conta dividida: valores livres (com "Dividir igual") ou por item
/// (cada unidade escolhe a sua pessoa). A validação final é a do servidor
/// ([buildSplitPayment]); aqui só a ajuda ao vivo.
class SplitEditor extends StatefulWidget {
  const SplitEditor({
    super.key,
    required this.units,
    required this.total,
    required this.subtotal,
    required this.draft,
    required this.onChanged,
  });

  final List<EditorUnit> units;
  final double total;
  final double subtotal;
  final SplitDraft draft;
  final ValueChanged<SplitDraft> onChanged;

  @override
  State<SplitEditor> createState() => _SplitEditorState();
}

class _SplitEditorState extends State<SplitEditor> {
  final _amountCtrls = <TextEditingController>[];
  final _labelCtrls = <TextEditingController>[];

  @override
  void initState() {
    super.initState();
    _syncControllers(force: true);
  }

  @override
  void didUpdateWidget(covariant SplitEditor old) {
    super.didUpdateWidget(old);
    _syncControllers();
  }

  @override
  void dispose() {
    for (final c in [..._amountCtrls, ..._labelCtrls]) {
      c.dispose();
    }
    super.dispose();
  }

  String _fmt(double v) => v == 0 ? '' : v.toStringAsFixed(2).replaceAll('.', ',');

  /// Recria os campos quando muda o nº de pessoas/modo ou quando o valor do
  /// rascunho não bate mais com o texto (ex.: "Dividir igual").
  void _syncControllers({bool force = false}) {
    final d = widget.draft;
    final n = d.count;
    final labels = d.labels;
    if (force || _labelCtrls.length != n) {
      for (final c in _labelCtrls) {
        c.dispose();
      }
      _labelCtrls
        ..clear()
        ..addAll([for (final l in labels) TextEditingController(text: l)]);
    }
    if (d is AmountsDraft) {
      final resize = force || _amountCtrls.length != n;
      if (resize) {
        for (final c in _amountCtrls) {
          c.dispose();
        }
        _amountCtrls
          ..clear()
          ..addAll([for (final p in d.parts) TextEditingController(text: _fmt(p.amount))]);
      } else {
        for (var i = 0; i < n; i++) {
          if (parseMoneyInput(_amountCtrls[i].text) != d.parts[i].amount) _amountCtrls[i].text = _fmt(d.parts[i].amount);
        }
      }
    }
  }

  void _setMode(bool byItems) {
    final d = widget.draft;
    if (byItems == (d is ItemsDraft)) return;
    final labels = d.labels;
    if (byItems) {
      widget.onChanged(ItemsDraft(labels, List<int?>.filled(widget.units.length, null)));
    } else {
      final eq = equalAmounts(widget.total, d.count);
      widget.onChanged(AmountsDraft([for (var i = 0; i < d.count; i++) (label: labels[i], amount: eq[i])]));
    }
  }

  void _setCount(int next) {
    final d = widget.draft;
    final k = next.clamp(kMinShares, kMaxShares);
    if (k == d.count) return;
    final labels = [for (var i = 0; i < k; i++) i < d.labels.length ? d.labels[i] : ''];
    switch (d) {
      case AmountsDraft():
        final eq = equalAmounts(widget.total, k);
        widget.onChanged(AmountsDraft([for (var i = 0; i < k; i++) (label: labels[i], amount: eq[i])]));
      case ItemsDraft(:final owner):
        widget.onChanged(ItemsDraft(labels, [for (final o in owner) o != null && o < k ? o : null]));
    }
  }

  void _setLabel(int i, String v) {
    final d = widget.draft;
    switch (d) {
      case AmountsDraft(:final parts):
        widget.onChanged(AmountsDraft([
          for (var j = 0; j < parts.length; j++) j == i ? (label: v, amount: parts[j].amount) : parts[j],
        ]));
      case ItemsDraft(:final labels, :final owner):
        widget.onChanged(ItemsDraft([for (var j = 0; j < labels.length; j++) j == i ? v : labels[j]], owner));
    }
  }

  void _setAmount(int i, String text) {
    final d = widget.draft;
    if (d is! AmountsDraft) return;
    widget.onChanged(AmountsDraft([
      for (var j = 0; j < d.parts.length; j++)
        j == i ? (label: d.parts[j].label, amount: parseMoneyInput(text)) : d.parts[j],
    ]));
  }

  void _equal() {
    final d = widget.draft;
    final eq = equalAmounts(widget.total, d.count);
    widget.onChanged(AmountsDraft([for (var i = 0; i < d.count; i++) (label: d.labels[i], amount: eq[i])]));
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final byItems = d is ItemsDraft;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.tr('split.intro'),
            style: AppText.body(size: 12, weight: FontWeight.w600, height: 1.4, color: AppColors.inkA(0.6))),
        const SizedBox(height: 12),
        _modeToggle(byItems),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: Text(context.tr('split.people'), style: AppText.body(size: 13, weight: FontWeight.w700))),
            _stepBtn(Symbols.remove, AppColors.inkA(0.08), AppColors.ink, d.count > kMinShares ? () => _setCount(d.count - 1) : null),
            SizedBox(
              width: 28,
              child: Text('${d.count}', textAlign: TextAlign.center, style: AppText.body(size: 15, weight: FontWeight.w800)),
            ),
            _stepBtn(Symbols.add, AppColors.coral, Colors.white, d.count < kMaxShares ? () => _setCount(d.count + 1) : null),
          ],
        ),
        const SizedBox(height: 12),
        if (d is AmountsDraft) ..._amounts(d) else ..._items(d as ItemsDraft),
      ],
    );
  }

  Widget _modeToggle(bool byItems) {
    Widget tab(String label, bool active, VoidCallback onTap) => Expanded(
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? Colors.white : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                boxShadow: active ? [BoxShadow(color: AppColors.inkA(0.12), blurRadius: 3)] : null,
              ),
              child: Text(label,
                  style: AppText.body(size: 13, weight: FontWeight.w700, color: active ? AppColors.ink : AppColors.inkA(0.55))),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: AppColors.inkA(0.06), borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        tab(context.tr('split.byAmounts'), !byItems, () => _setMode(false)),
        tab(context.tr('split.byItems'), byItems, () => _setMode(true)),
      ]),
    );
  }

  Widget _numBadge(int i) => Container(
        width: 26,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: AppColors.inkA(0.07), shape: BoxShape.circle),
        child: Text('${i + 1}', style: AppText.body(size: 12, weight: FontWeight.w800)),
      );

  InputDecoration _input(String hint) => InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: AppText.body(size: 13, weight: FontWeight.w500, color: AppColors.inkA(0.35)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: AppColors.inkA(0.15))),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.ink, width: 1.5)),
      );

  List<Widget> _amounts(AmountsDraft d) {
    final left = amountLeft(widget.total, d);
    final (text, color) = left == 0
        ? (context.tr('split.ok'), AppColors.successText)
        : left > 0
            ? (context.tr('split.left', {'amount': money(left)}), AppColors.warningText)
            : (context.tr('split.over', {'amount': money(-left)}), AppColors.dangerText);
    return [
      for (var i = 0; i < d.count; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            _numBadge(i),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _labelCtrls[i],
                maxLength: 30,
                buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                onChanged: (v) => _setLabel(i, v),
                scrollPadding: const EdgeInsets.only(bottom: 220),
                style: AppText.body(size: 14, weight: FontWeight.w600),
                decoration: _input(context.tr('split.nickPh')),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 108,
              child: TextField(
                controller: _amountCtrls[i],
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d,.]'))],
                textAlign: TextAlign.right,
                onChanged: (v) => _setAmount(i, v),
                // O botão fixo de pagar fica por cima do fim da tela: o campo
                // sobe o suficiente pra não ficar escondido atrás dele.
                scrollPadding: const EdgeInsets.only(bottom: 220),
                style: AppText.body(size: 14, weight: FontWeight.w800),
                decoration: _input('0,00').copyWith(prefixText: 'R\$ '),
              ),
            ),
          ]),
        ),
      const SizedBox(height: 4),
      Row(children: [
        Expanded(child: Text(text, style: AppText.body(size: 12, weight: FontWeight.w800, color: color))),
        OutlinedButton(
          onPressed: _equal,
          style: OutlinedButton.styleFrom(
            shape: const StadiumBorder(),
            side: BorderSide(color: AppColors.inkA(0.2)),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          ),
          child: Text(context.tr('split.equal'),
              style: AppText.body(size: 12, weight: FontWeight.w700, color: AppColors.inkA(0.75))),
        ),
      ]),
    ];
  }

  List<Widget> _items(ItemsDraft d) {
    final amounts = draftAmounts(d, widget.units, widget.total, widget.subtotal);
    final unassigned = d.owner.where((o) => o == null).length;
    return [
      Text(context.tr('split.itemsHint'), style: AppText.body(size: 12, weight: FontWeight.w600, color: AppColors.inkA(0.5))),
      const SizedBox(height: 8),
      for (var k = 0; k < widget.units.length; k++)
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(border: Border.all(color: AppColors.inkA(0.12)), borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Expanded(
              child: Text(widget.units[k].name,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body(size: 13, weight: FontWeight.w600)),
            ),
            Wrap(spacing: 4, children: [
              for (var part = 0; part < d.count; part++)
                GestureDetector(
                  onTap: () {
                    final sel = d.owner[k] == part;
                    widget.onChanged(ItemsDraft(d.labels, [for (var j = 0; j < d.owner.length; j++) j == k ? (sel ? null : part) : d.owner[j]]));
                  },
                  child: Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: d.owner[k] == part ? AppColors.coral : AppColors.inkA(0.07),
                      shape: BoxShape.circle,
                    ),
                    child: Text('${part + 1}',
                        style: AppText.body(
                            size: 12, weight: FontWeight.w800, color: d.owner[k] == part ? Colors.white : AppColors.inkA(0.7))),
                  ),
                ),
            ]),
          ]),
        ),
      const SizedBox(height: 8),
      for (var i = 0; i < d.count; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            _numBadge(i),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _labelCtrls[i],
                maxLength: 30,
                buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                onChanged: (v) => _setLabel(i, v),
                scrollPadding: const EdgeInsets.only(bottom: 220),
                style: AppText.body(size: 14, weight: FontWeight.w600),
                decoration: _input(context.tr('split.nickPh')),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 96,
              child: Text(money(i < amounts.length ? amounts[i] : 0),
                  textAlign: TextAlign.right, style: AppText.body(size: 14, weight: FontWeight.w800)),
            ),
          ]),
        ),
      if (unassigned > 0)
        Text(context.tr('split.unassigned', {'n': '$unassigned'}),
            style: AppText.body(size: 12, weight: FontWeight.w800, color: AppColors.warningText)),
    ];
  }

  Widget _stepBtn(IconData icon, Color bg, Color fg, VoidCallback? onTap) => GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? 0.4 : 1,
          child: Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
            child: Icon(icon, size: 15, color: fg),
          ),
        ),
      );
}
