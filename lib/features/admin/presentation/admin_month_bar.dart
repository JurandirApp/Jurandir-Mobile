import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/data/public_api.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../l10n/i18n.dart';
import '../admin_month.dart';

/// Seletor de mês do admin: ‹ [Dezembro de 2026 ▾] ›.
/// Toque no meio abre a lista (do mês atual até o 1º mês com pedido).
class AdminMonthBar extends ConsumerWidget {
  const AdminMonthBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(adminMonthProvider);
    final first = ref.watch(adminMonthOverviewProvider).value?.firstMonth;
    final months = monthList(ymOf(DateTime.now()), first);
    final lang = context.dependOnInheritedWidgetOfExactType<I18nScope>()?.code ?? I18n.code;
    final canNext = month.compareTo(months.first) < 0;
    final canPrev = month.compareTo(months.last) > 0;
    void set(String ym) => ref.read(adminMonthProvider.notifier).set(ym);

    Widget arrow(IconData icon, String label, bool enabled, VoidCallback onTap) => Semantics(
          button: true,
          label: label,
          child: GestureDetector(
            onTap: enabled ? onTap : null,
            child: Opacity(
              opacity: enabled ? 1 : 0.3,
              child: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.inkA(0.15), width: 2),
                ),
                child: Icon(icon, size: 22, color: AppColors.ink),
              ),
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Row(
        children: [
          arrow(Symbols.chevron_left, tr('admin.prevMonth'), canPrev, () => set(shiftMonth(month, -1))),
          const SizedBox(width: 8),
          Expanded(
            child: GestureDetector(
              onTap: () => _pick(context, months, month, lang, set),
              child: Container(
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.ink, width: 2),
                ),
                child: Row(
                  children: [
                    const Icon(Symbols.calendar_month, size: 18, color: AppColors.coral),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(monthLabel(month, lang),
                          overflow: TextOverflow.ellipsis,
                          style: AppText.body(size: 14, weight: FontWeight.w800, color: AppColors.ink)),
                    ),
                    Icon(Symbols.expand_more, size: 20, color: AppColors.inkA(0.45)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          arrow(Symbols.chevron_right, tr('admin.nextMonth'), canNext, () => set(shiftMonth(month, 1))),
        ],
      ),
    );
  }

  void _pick(BuildContext context, List<String> months, String current, String lang, void Function(String) set) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.6),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 10),
            children: [
              for (final m in months)
                ListTile(
                  title: Text(monthLabel(m, lang),
                      style: AppText.body(
                          size: 15,
                          weight: m == current ? FontWeight.w800 : FontWeight.w600,
                          color: AppColors.ink)),
                  trailing: m == current ? const Icon(Symbols.check, color: AppColors.coral) : null,
                  onTap: () {
                    set(m);
                    Navigator.of(ctx).pop();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
