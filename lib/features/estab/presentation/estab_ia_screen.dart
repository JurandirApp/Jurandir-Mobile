import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/data/public_api.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/brutal_card.dart';
import '../../../l10n/i18n.dart';
import '../../auth/auth_controller.dart';
import '../ia/ai_connections.dart';
import 'estab_sub_header.dart';

/// Estab · Conta → Conexões com IA: endereço do conector (copiar), passo a passo
/// do Claude/ChatGPT/Gemini, assistentes conectados (desconectar) e histórico.
/// Mesmo conteúdo da aba do painel web.
class EstabIaScreen extends ConsumerStatefulWidget {
  const EstabIaScreen({super.key});

  @override
  ConsumerState<EstabIaScreen> createState() => _EstabIaScreenState();
}

String _two(int n) => n.toString().padLeft(2, '0');
String _when(DateTime d) => '${_two(d.day)}/${_two(d.month)}/${d.year} ${_two(d.hour)}:${_two(d.minute)}';

class _EstabIaScreenState extends ConsumerState<EstabIaScreen> {
  AiConnectionsData? _data;
  bool _loading = true;
  bool _failed = false;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final token = ref.read(authProvider).token;
    if (token == null) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final d = await ref.read(publicApiProvider).aiConnections(token);
      if (!mounted) return;
      setState(() {
        _data = d;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.ink,
        content: Text(msg, style: AppText.body(size: 13, weight: FontWeight.w600, color: AppColors.dune)),
      ));
  }

  Future<void> _copy(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) _toast(tr('ia.copied'));
  }

  Future<void> _disconnect(AiConnection c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(tr('ia.confirmTitle'), style: AppText.display(size: 17, letterSpacing: -0.2)),
        content: Text(tr('ia.confirmBody', {'client': c.clientName}),
            style: AppText.body(size: 13, weight: FontWeight.w500, color: AppColors.inkA(0.6))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('ia.cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('ia.disconnect'),
                style: AppText.body(size: 14, weight: FontWeight.w800, color: AppColors.danger)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final token = ref.read(authProvider).token;
    if (token == null) return;
    setState(() => _busyId = c.id);
    try {
      await ref.read(publicApiProvider).revokeAiConnection(token, c.id);
      if (!mounted) return;
      _toast(tr('ia.disconnected'));
      await _load();
    } catch (_) {
      if (mounted) _toast(tr('ia.disconnectError'));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: Column(
        children: [
          EstabSubHeader(title: context.tr('ia.title')),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading && _data == null) return const Center(child: CircularProgressIndicator());
    if (_failed && _data == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Symbols.cloud_off, size: 40, color: AppColors.inkA(0.4)),
            const SizedBox(height: 12),
            Text(tr('ia.loadError'),
                textAlign: TextAlign.center,
                style: AppText.body(size: 13, weight: FontWeight.w600, color: AppColors.inkA(0.6))),
            const SizedBox(height: 12),
            AppButton.ghost(label: tr('ia.retry'), onPressed: _load, expand: false),
          ]),
        ),
      );
    }
    final d = _data!;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        children: [
          _howCard(d.connectorUrl),
          const SizedBox(height: 14),
          _connectionsCard(d),
          const SizedBox(height: 14),
          _historyCard(d),
        ],
      ),
    );
  }

  Widget _h2(String text) => Text(text.toUpperCase(), style: AppText.display(size: 13));

  Widget _muted(String text, {double size = 12.5}) =>
      Text(text, style: AppText.body(size: size, weight: FontWeight.w600, color: AppColors.inkA(0.6)));

  Widget _howCard(String url) {
    final groups = [
      (tr('ia.claude'), [tr('ia.claude1'), tr('ia.claude2'), tr('ia.claude3')], null),
      (tr('ia.chatgpt'), [tr('ia.gpt1'), tr('ia.gpt2'), tr('ia.gpt3')], tr('ia.gptNote')),
      (tr('ia.gemini'), [tr('ia.gem1'), tr('ia.gem2'), tr('ia.gem3')], tr('ia.gemNote')),
    ];
    return BrutalCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Symbols.smart_toy, size: 18, color: AppColors.coral),
            const SizedBox(width: 8),
            Expanded(child: _h2(tr('ia.title'))),
          ]),
          const SizedBox(height: 8),
          _muted(tr('ia.intro')),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.canvas,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.inkA(0.15), width: 2),
            ),
            child: SelectableText(url, style: AppText.body(size: 13, weight: FontWeight.w700)),
          ),
          const SizedBox(height: 8),
          AppButton.dark(label: tr('ia.copy'), onPressed: url.isEmpty ? null : () => _copy(url)),
          for (final g in groups) ...[
            const SizedBox(height: 14),
            Text(g.$1, style: AppText.body(size: 14, weight: FontWeight.w800)),
            const SizedBox(height: 4),
            for (var i = 0; i < g.$2.length; i++)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 18, child: _muted('${i + 1}.', size: 13)),
                  Expanded(child: _muted(g.$2[i], size: 13)),
                ]),
              ),
            if (g.$3 != null) ...[
              const SizedBox(height: 4),
              Text(g.$3!, style: AppText.body(size: 12, weight: FontWeight.w600, color: AppColors.inkA(0.45))),
            ],
          ],
          const SizedBox(height: 14),
          Text(tr('ia.done'), style: AppText.body(size: 13, weight: FontWeight.w700, color: AppColors.inkA(0.75))),
          const SizedBox(height: 10),
          Text(tr('ia.safety'), style: AppText.body(size: 12, weight: FontWeight.w600, color: AppColors.inkA(0.45))),
        ],
      ),
    );
  }

  Widget _connectionsCard(AiConnectionsData d) {
    final active = d.active;
    final revoked = d.revoked;
    return BrutalCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _h2(tr('ia.connected')),
          const SizedBox(height: 8),
          if (active.isEmpty) _muted(tr('ia.none')),
          for (final c in active)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [
                const Icon(Symbols.link, size: 18, color: AppColors.success),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(c.clientName, style: AppText.body(size: 14, weight: FontWeight.w800)),
                    _muted(
                      [
                        tr('ia.connectedAt', {'when': _when(c.createdAt)}),
                        if (c.lastUsedAt != null) tr('ia.lastUsed', {'when': _when(c.lastUsedAt!)}),
                      ].join(' · '),
                      size: 12,
                    ),
                  ]),
                ),
                const SizedBox(width: 8),
                _busyId == c.id
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : TextButton(
                        onPressed: _busyId == null ? () => _disconnect(c) : null,
                        child: Text(tr('ia.disconnect'),
                            style: AppText.body(size: 12.5, weight: FontWeight.w800, color: AppColors.danger)),
                      ),
              ]),
            ),
          for (final c in revoked)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [
                Icon(Symbols.link_off, size: 18, color: AppColors.inkA(0.35)),
                const SizedBox(width: 10),
                Expanded(
                  child: _muted('${c.clientName} · ${tr('ia.disconnectedAt', {'when': _when(c.revokedAt!)})}',
                      size: 12),
                ),
              ]),
            ),
        ],
      ),
    );
  }

  Widget _historyCard(AiConnectionsData d) {
    return BrutalCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _h2(tr('ia.history')),
          const SizedBox(height: 8),
          if (d.audit.isEmpty) _muted(tr('ia.historyEmpty')),
          for (final a in d.audit)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(a.summary, style: AppText.body(size: 13, weight: FontWeight.w700)),
                _muted('${_when(a.createdAt)} · ${a.clientName}', size: 11.5),
              ]),
            ),
        ],
      ),
    );
  }
}
