import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/models.dart';
import '../../core/data/public_api.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/money.dart';
import '../../l10n/i18n.dart';
import '../done/presentation/done_screen.dart';
import 'split_editor.dart';
import 'split_owner.dart';
import 'split_plan.dart';

const kShareBaseUrl = 'https://jurandir.app.br/pagar/';

/// Acompanhamento da conta dividida com link: cada parte com status, QR e link
/// (copiar / WhatsApp); quem abriu edita os valores enquanto ninguém começou a
/// pagar. Atualiza sozinha (a cada 5 s); pedido pago → tela final.
class SplitTrackerScreen extends ConsumerStatefulWidget {
  const SplitTrackerScreen({super.key, required this.initial});
  final ClientOrder initial;

  @override
  ConsumerState<SplitTrackerScreen> createState() => _SplitTrackerScreenState();
}

class _SplitTrackerScreenState extends ConsumerState<SplitTrackerScreen> {
  late ClientOrder _order = widget.initial;
  Timer? _timer;
  bool _done = false;
  int? _qrOpen;
  bool _forbidden = false;
  SplitDraft? _editing;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final id = _order.dbId;
    if (_done || id == null || _editing != null) return;
    ClientOrder? o;
    try {
      final list = await ref.read(publicApiProvider).myOrders([id]);
      o = list.isNotEmpty ? list.first : null;
    } catch (_) {}
    if (!mounted || o == null) return;
    setState(() => _order = o!);
    if (o.status == 'producao' || o.status == 'entregue') {
      _done = true;
      _timer?.cancel();
      context.go('/done', extra: DoneArgs(incomplete: false, code: o.code));
    }
  }

  String get _barName {
    final slug = _order.estSlug;
    final ests = ref.read(establishmentsProvider).asData?.value ?? const <Establishment>[];
    for (final e in ests) {
      if (e.slug == slug) return e.name;
    }
    return 'Jurandir';
  }

  List<EditorUnit> get _units =>
      expandUnits([for (final i in _order.items) (name: i.name, qty: i.qty, unitPrice: i.price)]);

  void _snack(String msg, Color bg) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: bg,
        content: Text(msg, style: AppText.body(size: 13, weight: FontWeight.w700, color: Colors.white)),
      ));
  }

  Future<void> _whats(ClientShare s) async {
    final msg = context.tr('split.shareMsg', {'bar': _barName, 'amount': money(s.amount), 'link': '$kShareBaseUrl${s.code}'});
    final ok = await launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(msg)}'),
        mode: LaunchMode.externalApplication);
    if (!ok && mounted) _snack(context.tr('checkout.cantOpenWhatsapp'), AppColors.ink);
  }

  Future<void> _save() async {
    final draft = _editing;
    final id = _order.dbId;
    final token = id == null ? null : ref.read(splitOwnerProvider).tokenFor(id);
    if (draft == null || id == null || token == null || _saving) return;
    final built = buildSplitPayment(draft, _units, _order.grand, _order.total);
    if (built is! SplitOk) return;
    setState(() => _saving = true);
    final r = await ref
        .read(publicApiProvider)
        .editSplit(id, token, (built.payment['shares'] as List).cast<Map<String, dynamic>>());
    if (!mounted) return;
    setState(() => _saving = false);
    if (r.ok) {
      setState(() => _editing = null);
      _snack(context.tr('split.editSaved'), AppColors.success);
      unawaited(_refresh());
    } else if (r.error == 'started') {
      setState(() => _editing = null);
      _snack(context.tr('split.editStarted'), AppColors.ink);
    } else if (r.error == 'forbidden') {
      setState(() {
        _editing = null;
        _forbidden = true;
      });
    } else {
      _snack(
          context.tr(r.error != null && r.error != 'unavailable' && r.error != 'invalid'
              ? splitErrorKey(r.error!)
              : 'split.editError'),
          AppColors.danger);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shares = _order.splits ?? const <ClientShare>[];
    final paidN = shares.where((s) => s.paid).length;
    final remaining = shares.where((s) => !s.paid).fold<int>(0, (a, s) => a + (s.amount * 100).round()) / 100;
    final id = _order.dbId;
    final token = id == null ? null : ref.read(splitOwnerProvider).tokenFor(id);
    final started = shares.any((s) => s.paid || s.inPayment);
    final canEdit = token != null && !started && !_forbidden && _order.status == 'aguardando';

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.canvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Symbols.arrow_back, color: AppColors.ink),
          onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
        ),
        title: Text(context.tr('split.trackTitle'), style: AppText.display(size: 18)),
        centerTitle: false,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          children: _editing != null
              ? _editor()
              : [
                  Text(money(_order.grand), textAlign: TextAlign.center, style: AppText.display(size: 28, letterSpacing: -0.5)),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: shares.isEmpty ? 0 : paidN / shares.length,
                      minHeight: 8,
                      backgroundColor: AppColors.inkA(0.08),
                      valueColor: const AlwaysStoppedAnimation(AppColors.success),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${context.tr('split.progress', {'paid': '$paidN', 'total': '${shares.length}'})}'
                    '${remaining > 0 ? ' · ${context.tr('split.remaining', {'amount': money(remaining)})}' : ''}',
                    textAlign: TextAlign.center,
                    style: AppText.body(size: 12, weight: FontWeight.w700, color: AppColors.inkA(0.6)),
                  ),
                  const SizedBox(height: 6),
                  Text(context.tr('split.trackHint'),
                      textAlign: TextAlign.center,
                      style: AppText.body(size: 12, weight: FontWeight.w600, color: AppColors.inkA(0.5))),
                  const SizedBox(height: 16),
                  for (var i = 0; i < shares.length; i++) ...[
                    _shareCard(i, shares[i]),
                    const SizedBox(height: 12),
                  ],
                  if (canEdit)
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _editing = draftFromShares(
                            [for (final s in shares) (label: s.label, amount: s.amount, items: s.items)],
                            _units,
                            byItems: shares.any((s) => s.items != null),
                          )),
                      icon: const Icon(Symbols.edit, size: 16, color: AppColors.coralDeep),
                      label: Text(context.tr('split.edit'),
                          style: AppText.body(size: 14, weight: FontWeight.w700, color: AppColors.coralDeep)),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: AppColors.coral, width: 2),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                ],
        ),
      ),
    );
  }

  List<Widget> _editor() {
    final draft = _editing!;
    final built = buildSplitPayment(draft, _units, _order.grand, _order.total);
    final err = built is SplitErr && built.error != 'sum' && built.error != 'itemsUnassigned' ? built.error : null;
    return [
      SplitEditor(
        units: _units,
        total: _order.grand,
        subtotal: _order.total,
        draft: draft,
        onChanged: (d) => setState(() => _editing = d),
      ),
      if (err != null) ...[
        const SizedBox(height: 8),
        Text(context.tr(splitErrorKey(err)), style: AppText.body(size: 12, weight: FontWeight.w800, color: AppColors.dangerText)),
      ],
      const SizedBox(height: 16),
      Row(children: [
        Expanded(
          child: OutlinedButton(
            onPressed: _saving ? null : () => setState(() => _editing = null),
            style: OutlinedButton.styleFrom(shape: const StadiumBorder(), padding: const EdgeInsets.symmetric(vertical: 12)),
            child: Text(context.tr('split.editCancel'), style: AppText.body(size: 14, weight: FontWeight.w700)),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton(
            onPressed: built is SplitOk && !_saving ? _save : null,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.coral,
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            child: Text(context.tr('split.editSave'),
                style: AppText.body(size: 14, weight: FontWeight.w800, color: Colors.white)),
          ),
        ),
      ]),
    ];
  }

  Widget _shareCard(int i, ClientShare s) {
    final (statusText, statusColor, statusIcon) = s.paid
        ? (context.tr('split.statusPaid'), AppColors.successText, Symbols.check_circle)
        : s.inPayment
            ? (context.tr('split.statusPaying'), AppColors.oceanDeep, Symbols.hourglass_top)
            : (context.tr('split.statusOpen'), AppColors.warningText, Symbols.schedule);
    final link = '$kShareBaseUrl${s.code}';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.ink, width: 2),
        boxShadow: const [BoxShadow(color: AppColors.ink, offset: Offset(4, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Text(s.label ?? context.tr('split.part', {'n': '${i + 1}'}),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body(size: 14, weight: FontWeight.w800)),
            ),
            Text(money(s.amount), style: AppText.body(size: 14, weight: FontWeight.w800, color: AppColors.coralDeep)),
          ]),
          const SizedBox(height: 4),
          Row(children: [
            Icon(statusIcon, size: 15, color: statusColor),
            const SizedBox(width: 4),
            Text(statusText, style: AppText.body(size: 12, weight: FontWeight.w700, color: statusColor)),
          ]),
          if (!s.paid) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _chip(Symbols.link, context.tr('split.copyLink'), AppColors.ink, () {
                Clipboard.setData(ClipboardData(text: link));
                _snack(context.tr('split.linkCopied'), AppColors.ink);
              }),
              _chip(Symbols.share, context.tr('split.whats'), const Color(0xFF25D366), () => _whats(s)),
              _chip(Symbols.qr_code_2, _qrOpen == i ? context.tr('split.hideQr') : context.tr('split.showQr'), AppColors.ocean,
                  () => setState(() => _qrOpen = _qrOpen == i ? null : i)),
            ]),
            if (_qrOpen == i) ...[
              const SizedBox(height: 12),
              Center(child: QrImageView(data: link, size: 180, backgroundColor: Colors.white)),
              const SizedBox(height: 4),
              Text(s.code ?? '',
                  textAlign: TextAlign.center,
                  style: AppText.body(size: 13, weight: FontWeight.w800, letterSpacing: 3, color: AppColors.inkA(0.6))),
            ],
          ],
        ],
      ),
    );
  }

  Widget _chip(IconData icon, String label, Color bg, VoidCallback onTap) => Material(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 15, color: Colors.white),
              const SizedBox(width: 5),
              Text(label, style: AppText.body(size: 12, weight: FontWeight.w700, color: Colors.white)),
            ]),
          ),
        ),
      );
}
