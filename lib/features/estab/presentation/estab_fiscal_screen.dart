import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/data/models.dart';
import '../../../core/data/public_api.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/brutal_card.dart';
import '../../../l10n/i18n.dart';
import '../../auth/auth_controller.dart';
import '../fiscal/invoice_report.dart';
import 'estab_sub_header.dart';

/// Estab · Conta → Nota fiscal. Duas partes:
/// - Relatório (fase sem custo): vendas pagas do período, planilha/PDF e
///   "nota emitida" por pedido;
/// - Emissão automática (NFC-e): estado e notas; a CONFIG (certificado/CSC/
///   provedor) fica no painel web.
class EstabFiscalScreen extends ConsumerStatefulWidget {
  const EstabFiscalScreen({super.key});

  @override
  ConsumerState<EstabFiscalScreen> createState() => _EstabFiscalScreenState();
}

class _EstabFiscalScreenState extends ConsumerState<EstabFiscalScreen> {
  bool _auto = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: Column(
        children: [
          EstabSubHeader(title: tr('fiscal.title')),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Row(children: [
              Expanded(child: _tab(tr('fiscal.tabReport'), !_auto, () => setState(() => _auto = false))),
              const SizedBox(width: 8),
              Expanded(child: _tab(tr('fiscal.tabAuto'), _auto, () => setState(() => _auto = true))),
            ]),
          ),
          Expanded(child: _auto ? const _AutoView() : const _ReportView()),
        ],
      ),
    );
  }

  Widget _tab(String label, bool on, VoidCallback tap) => GestureDetector(
        onTap: tap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? AppColors.ink : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.ink, width: 2),
          ),
          child: Text(label,
              style: AppText.body(size: 12.5, weight: FontWeight.w800, color: on ? AppColors.dune : AppColors.ink)),
        ),
      );
}

void _toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.ink,
      content: Text(msg, style: AppText.body(size: 13, weight: FontWeight.w600, color: AppColors.dune)),
    ));
}

Widget _errorState(String msg, VoidCallback retry) => Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.cloud_off, size: 40, color: AppColors.inkA(0.4)),
            const SizedBox(height: 12),
            Text(msg,
                textAlign: TextAlign.center,
                style: AppText.body(size: 13, weight: FontWeight.w600, color: AppColors.inkA(0.6))),
            const SizedBox(height: 12),
            AppButton.ghost(label: tr('fiscal.retry'), onPressed: retry, expand: false),
          ],
        ),
      ),
    );

// ---------------------------------------------------------------- Relatório

class _ReportView extends ConsumerStatefulWidget {
  const _ReportView();

  @override
  ConsumerState<_ReportView> createState() => _ReportViewState();
}

class _ReportViewState extends ConsumerState<_ReportView> {
  InvoicePreset _preset = InvoicePreset.hoje;
  late ({String from, String to}) _range = presetRange(InvoicePreset.hoje, DateTime.now());
  InvoiceReportData? _data;
  bool _loading = true;
  bool _failed = false;
  bool _onlyPending = false;
  bool _busy = false;
  int _req = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final token = ref.read(authProvider).token;
    if (token == null) return;
    final my = ++_req;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final d = await ref
          .read(publicApiProvider)
          .invoiceReport(token, from: _range.from, to: _range.to, lang: I18n.code);
      if (!mounted || my != _req) return;
      setState(() {
        _data = d;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || my != _req) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _choose(InvoicePreset p) async {
    if (p == InvoicePreset.custom) {
      final now = DateTime.now();
      final picked = await showDateRangePicker(
        context: context,
        firstDate: now.subtract(const Duration(days: 730)),
        lastDate: now,
        initialDateRange: DateTimeRange(start: DateTime.parse(_range.from), end: DateTime.parse(_range.to)),
      );
      if (picked == null || !mounted) return;
      // O servidor aceita no máximo 93 dias.
      final start = picked.end.difference(picked.start).inDays > 92
          ? picked.end.subtract(const Duration(days: 92))
          : picked.start;
      setState(() {
        _preset = p;
        _range = (from: ymd(start), to: ymd(picked.end));
      });
    } else {
      setState(() {
        _preset = p;
        _range = presetRange(p, DateTime.now());
      });
    }
    await _load();
  }

  Future<void> _open(String url) async {
    final ok = url.isNotEmpty && await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok && mounted) _toast(context, tr('fiscal.openError'));
  }

  Future<void> _mark(List<String> ids, bool issued) async {
    final token = ref.read(authProvider).token;
    if (token == null || ids.isEmpty) return;
    setState(() => _busy = true);
    final n = await ref.read(publicApiProvider).markInvoiceIssued(token, ids, issued);
    if (!mounted) return;
    setState(() => _busy = false);
    if (n < 0) {
      _toast(context, tr('fiscal.markError'));
      return;
    }
    _toast(context, issued ? tr('fiscal.marked', {'n': n}) : tr('fiscal.unmarked'));
    await _load();
  }

  String _methods(InvoiceRow r) {
    final names = r.methods.map((m) => tr('fiscal.m$m')).join(' + ');
    return r.split ? tr('fiscal.split', {'methods': names}) : names;
  }

  String _brDate(String ymd) => ymd.split('-').reversed.join('/');

  @override
  Widget build(BuildContext context) {
    final d = _data;
    return RefreshIndicator(
      color: AppColors.coral,
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        children: [
          Text(tr('fiscal.reportHint'),
              style: AppText.body(size: 12, weight: FontWeight.w600, color: AppColors.inkA(0.6))),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in InvoicePreset.values) _chip(p),
          ]),
          const SizedBox(height: 6),
          Text(
            _range.from == _range.to ? _brDate(_range.from) : '${_brDate(_range.from)} – ${_brDate(_range.to)}',
            style: AppText.body(size: 11.5, weight: FontWeight.w700, color: AppColors.inkA(0.5)),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: AppButton.dark(
                label: tr('fiscal.sheet'),
                icon: Symbols.table_view,
                onPressed: d == null ? null : () => _open(d.sheetUrl),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AppButton.ghost(
                label: tr('fiscal.pdf'),
                icon: Symbols.picture_as_pdf,
                onPressed: d == null ? null : () => _open(d.pdfUrl),
              ),
            ),
          ]),
          const SizedBox(height: 16),
          if (_loading && d == null)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: Center(child: CircularProgressIndicator(color: AppColors.coral, strokeWidth: 3)),
            )
          else if (_failed && d == null)
            _errorState(tr('fiscal.loadError'), _load)
          else if (d == null || d.summary.orders == 0)
            Padding(
              padding: const EdgeInsets.only(top: 40),
              child: Center(
                child: Text(tr('fiscal.empty'),
                    style: AppText.body(size: 13, weight: FontWeight.w600, color: AppColors.inkA(0.5))),
              ),
            )
          else
            ..._content(d),
        ],
      ),
    );
  }

  Widget _chip(InvoicePreset p) {
    final on = _preset == p;
    final label = switch (p) {
      InvoicePreset.hoje => tr('fiscal.presetHoje'),
      InvoicePreset.ontem => tr('fiscal.presetOntem'),
      InvoicePreset.d7 => tr('fiscal.presetD7'),
      InvoicePreset.custom => tr('fiscal.presetCustom'),
    };
    return GestureDetector(
      onTap: _busy ? null : () => _choose(p),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: on ? AppColors.ink : Colors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: on ? AppColors.ink : AppColors.inkA(0.15), width: 2),
        ),
        child: Text(label,
            style: AppText.body(size: 12, weight: FontWeight.w800, color: on ? AppColors.dune : AppColors.inkA(0.7))),
      ),
    );
  }

  List<Widget> _content(InvoiceReportData d) {
    final s = d.summary;
    final rows = visibleRows(d.rows, onlyPending: _onlyPending);
    final markable = rows.where((r) => !r.issued).map((r) => r.id).toList();
    return [
      Row(children: [
        Expanded(child: _stat(tr('fiscal.statOrders'), '${s.orders}')),
        const SizedBox(width: 10),
        Expanded(child: _stat(tr('fiscal.statTotal'), money(s.total))),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: _stat(tr('fiscal.statItems'), money(s.subtotal))),
        const SizedBox(width: 10),
        Expanded(child: _stat(tr('fiscal.statPending'), '${s.pending}', accent: s.pending > 0)),
      ]),
      const SizedBox(height: 14),
      _listCard(tr('fiscal.byMethod'), [
        for (final m in const ['PIX', 'CREDIT', 'DEBIT', 'OTHER'])
          if ((s.byMethod[m] ?? 0) > 0) (tr('fiscal.m$m'), money(s.byMethod[m]!)),
      ], foot: tr('fiscal.walletNote')),
      const SizedBox(height: 14),
      _listCard(tr('fiscal.byProduct'), [
        for (final p in s.byProduct)
          ('${p.qty}× ${p.name}${p.ncm != null && p.ncm!.isNotEmpty ? ' · NCM ${p.ncm}' : ''}', money(p.amount)),
      ]),
      const SizedBox(height: 16),
      Row(children: [
        Switch(
          value: _onlyPending,
          activeThumbColor: AppColors.coral,
          onChanged: (v) => setState(() => _onlyPending = v),
        ),
        Expanded(
          child: Text(tr('fiscal.onlyPending'), style: AppText.body(size: 12.5, weight: FontWeight.w700)),
        ),
      ]),
      if (markable.isNotEmpty) ...[
        const SizedBox(height: 6),
        AppButton.dark(
          label: tr('fiscal.markAll', {'n': markable.length}),
          icon: Symbols.done_all,
          onPressed: _busy ? null : () => _mark(markable, true),
        ),
      ],
      const SizedBox(height: 12),
      for (final r in rows) ...[_rowTile(r), const SizedBox(height: 10)],
      const SizedBox(height: 6),
      Text(tr('fiscal.disclaimer'),
          style: AppText.body(size: 11, weight: FontWeight.w600, color: AppColors.inkA(0.5))),
    ];
  }

  Widget _stat(String label, String value, {bool accent = false}) => BrutalCard(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label.toUpperCase(),
              style: AppText.body(size: 10, weight: FontWeight.w800, color: AppColors.inkA(0.55))),
          const SizedBox(height: 4),
          Text(value, style: AppText.display(size: 17, color: accent ? AppColors.coralDeep : AppColors.ink)),
        ]),
      );

  Widget _listCard(String title, List<(String, String)> lines, {String? foot}) => BrutalCard(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title.toUpperCase(), style: AppText.display(size: 12)),
          const SizedBox(height: 8),
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Text(l.$1, style: AppText.body(size: 12.5, weight: FontWeight.w600, color: AppColors.inkA(0.8))),
                ),
                const SizedBox(width: 10),
                Text(l.$2, style: AppText.body(size: 12.5, weight: FontWeight.w800)),
              ]),
            ),
          if (foot != null) ...[
            const SizedBox(height: 6),
            Text(foot, style: AppText.body(size: 10.5, weight: FontWeight.w600, color: AppColors.inkA(0.45))),
          ],
        ]),
      );

  Widget _rowTile(InvoiceRow r) {
    final hh = r.at.hour.toString().padLeft(2, '0');
    final mm = r.at.minute.toString().padLeft(2, '0');
    final date = '${r.at.day.toString().padLeft(2, '0')}/${r.at.month.toString().padLeft(2, '0')}';
    final (bg, fg, label) = r.auto
        ? (const Color(0xFFD1FAE5), const Color(0xFF065F46), tr('fiscal.issuedAuto'))
        : r.issued
            ? (const Color(0xFFD1FAE5), const Color(0xFF065F46), tr('fiscal.issued'))
            : (const Color(0xFFFEF3C7), AppColors.ink, tr('fiscal.pending'));
    return BrutalCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('#${r.number} · ${r.table}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.body(size: 13, weight: FontWeight.w800)),
          ),
          Text(money(r.total), style: AppText.body(size: 13, weight: FontWeight.w800)),
        ]),
        const SizedBox(height: 3),
        Text('$date $hh:$mm · ${_methods(r)}',
            style: AppText.body(size: 11, weight: FontWeight.w600, color: AppColors.inkA(0.55))),
        const SizedBox(height: 6),
        for (final i in r.items)
          Text('${i.qty}× ${i.name}',
              style: AppText.body(size: 11.5, weight: FontWeight.w600, color: AppColors.inkA(0.75))),
        const SizedBox(height: 10),
        GestureDetector(
          onTap: r.auto || _busy ? null : () => _mark([r.id], !r.issued),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
            child: Text(label, style: AppText.body(size: 11, weight: FontWeight.w800, color: fg)),
          ),
        ),
      ]),
    );
  }
}

// -------------------------------------------------------- Emissão automática

class _AutoView extends ConsumerStatefulWidget {
  const _AutoView();

  @override
  ConsumerState<_AutoView> createState() => _AutoViewState();
}

class _AutoViewState extends ConsumerState<_AutoView> {
  String? _emitting;

  Future<void> _openPanel() async {
    final ok = await launchUrl(Uri.parse('https://jurandir.app.br/${I18n.code == 'pt' ? '' : '${I18n.code}/'}painel'),
        mode: LaunchMode.externalApplication);
    if (!ok && mounted) _toast(context, tr('fiscal.panelOpenError'));
  }

  Future<void> _emit(FiscalNota n) async {
    final token = ref.read(authProvider).token;
    if (token == null) return;
    setState(() => _emitting = n.orderId);
    final r = await ref.read(publicApiProvider).emitFiscal(token, n.orderId);
    if (!mounted) return;
    setState(() => _emitting = null);
    _toast(context, r.ok ? tr('fiscal.emitQueued') : (r.error ?? tr('fiscal.emitError')));
    ref.invalidate(fiscalDataProvider);
  }

  Future<void> _openDanfe(String url) async {
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok && mounted) _toast(context, tr('fiscal.danfeError'));
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(fiscalDataProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator(color: AppColors.coral, strokeWidth: 3)),
      error: (_, _) => _errorState(tr('fiscal.notesLoadError'), () => ref.invalidate(fiscalDataProvider)),
      data: _body,
    );
  }

  Widget _body(FiscalData data) {
    final off = data.mode == 'OFF';
    return RefreshIndicator(
      color: AppColors.coral,
      onRefresh: () async => ref.invalidate(fiscalDataProvider),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        children: [
          if (off) _offCard() else _modeCard(data),
          // Desligada: a lista de pedidos sem nota só confundiria (o relatório
          // é a outra aba).
          if (!off) ...[
            const SizedBox(height: 14),
            if (data.rows.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 40),
                child: Center(
                  child: Text(tr('fiscal.noOrders'),
                      style: AppText.body(size: 13, weight: FontWeight.w600, color: AppColors.inkA(0.5))),
                ),
              )
            else
              for (final n in data.rows) ...[
                _notaTile(n),
                const SizedBox(height: 10),
              ],
          ],
        ],
      ),
    );
  }

  Widget _offCard() => BrutalCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Symbols.receipt_long, size: 18, color: AppColors.inkA(0.65)),
              const SizedBox(width: 8),
              Text(tr('fiscal.offTitle').toUpperCase(), style: AppText.display(size: 13)),
            ]),
            const SizedBox(height: 8),
            Text(
              tr('fiscal.offHint'),
              style: AppText.body(size: 12.5, weight: FontWeight.w600, color: AppColors.inkA(0.6)),
            ),
            const SizedBox(height: 12),
            AppButton.ghost(label: tr('fiscal.configureWeb'), onPressed: _openPanel),
          ],
        ),
      );

  Widget _modeCard(FiscalData data) {
    final auto = data.mode == 'AUTO_ON_PRINT';
    final homolog = data.env == 'HOMOLOGACAO';
    return BrutalCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Icon(auto ? Symbols.bolt : Symbols.touch_app, size: 18, color: AppColors.coralDeep),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              auto ? tr('fiscal.modeAuto') : tr('fiscal.modeManual'),
              style: AppText.body(size: 13, weight: FontWeight.w800),
            ),
          ),
          if (homolog)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF9C3),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(tr('fiscal.homolog').toUpperCase(),
                  style: AppText.body(size: 9, weight: FontWeight.w800, color: const Color(0xFF854D0E))),
            ),
        ],
      ),
    );
  }

  ({Color bg, Color fg, String label}) _statusStyle(String? s) {
    switch (s) {
      case 'AUTHORIZED':
        return (bg: const Color(0xFFDCFCE7), fg: const Color(0xFF166534), label: tr('fiscal.stAUTHORIZED'));
      case 'PROCESSING':
        return (bg: const Color(0xFFFEF9C3), fg: const Color(0xFF854D0E), label: tr('fiscal.stPROCESSING'));
      case 'QUEUED':
        return (bg: const Color(0xFFFEF9C3), fg: const Color(0xFF854D0E), label: tr('fiscal.stQUEUED'));
      case 'REJECTED':
        return (bg: const Color(0xFFFEE2E2), fg: const Color(0xFF991B1B), label: tr('fiscal.stREJECTED'));
      case 'ERROR':
        return (bg: const Color(0xFFFEE2E2), fg: const Color(0xFF991B1B), label: tr('fiscal.stERROR'));
      default:
        return (bg: const Color(0xFFF1F5F9), fg: const Color(0xFF64748B), label: tr('fiscal.stNONE'));
    }
  }

  Widget _notaTile(FiscalNota n) {
    final st = _statusStyle(n.status);
    final canEmit = n.status == null || n.status == 'ERROR' || n.status == 'REJECTED';
    return BrutalCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(n.orderCode,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body(size: 13, weight: FontWeight.w800)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: st.bg, borderRadius: BorderRadius.circular(999)),
                child: Text(st.label.toUpperCase(),
                    style: AppText.body(size: 9, weight: FontWeight.w800, color: st.fg)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              money(n.total),
              if (n.numero != null) tr('fiscal.nfceNumber', {'n': n.numero}),
            ].join('  ·  '),
            style: AppText.body(size: 11, weight: FontWeight.w600, color: AppColors.inkA(0.5)),
          ),
          if (n.rejeicao != null && n.rejeicao!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(n.rejeicao!,
                style: AppText.body(size: 11, weight: FontWeight.w600, color: const Color(0xFF991B1B))),
          ],
          if (n.danfeUrl != null || canEmit) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (n.danfeUrl != null && n.danfeUrl!.isNotEmpty)
                  Expanded(
                      child: AppButton.ghost(label: tr('fiscal.danfe'), onPressed: () => _openDanfe(n.danfeUrl!))),
                if (n.danfeUrl != null && n.danfeUrl!.isNotEmpty && canEmit) const SizedBox(width: 10),
                if (canEmit)
                  Expanded(
                    child: AppButton.dark(
                      label: _emitting == n.orderId
                          ? tr('fiscal.emitting')
                          : (n.status == null ? tr('fiscal.emit') : tr('fiscal.reemit')),
                      onPressed: _emitting == n.orderId ? null : () => _emit(n),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
