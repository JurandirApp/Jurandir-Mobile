import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/data/public_api.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_button.dart';
import '../../auth/auth_controller.dart';
import '../../../core/widgets/app_toggle.dart';
import '../../../core/widgets/brutal_card.dart';
import '../../../core/widgets/labeled_input.dart';
import '../../../core/data/payment_routing.dart';
import 'estab_sub_header.dart';
import '../../../l10n/i18n.dart';

// Nome de cada gateway (enum do servidor). "" = débito da carteira desligado.
const _gwNames = {
  'MERCADO_PAGO': 'Mercado Pago',
  'PAGARME': 'Pagar.me',
  'ASAAS': 'Asaas',
  'PAGBANK': 'PagBank',
  'INFINITEPAY': 'InfinitePay',
  'TUNA': 'Tuna',
};

// Método → (chave do rótulo, ícone). Ordem = PaymentRouting.methods.
const _gwMethods = {
  'pix': ('estabCfg.mPix', Symbols.qr_code_2),
  'credit': ('estabCfg.mCredit', Symbols.credit_card),
  'debit': ('estabCfg.mDebit', Symbols.account_balance_wallet),
  'applePay': ('estabCfg.mApplePay', Symbols.phone_iphone),
  'applePayDebit': ('estabCfg.mApplePayDebit', Symbols.phone_iphone),
  'googlePay': ('estabCfg.mGooglePay', Symbols.contactless),
  'googlePayDebit': ('estabCfg.mGooglePayDebit', Symbols.contactless),
};

/// Estab · Config: impressora + gateways por método + alterar senha.
class EstabConfigScreen extends ConsumerStatefulWidget {
  const EstabConfigScreen({super.key});

  @override
  ConsumerState<EstabConfigScreen> createState() => _EstabConfigScreenState();
}

class _EstabConfigScreenState extends ConsumerState<EstabConfigScreen> {
  bool _auto = true;
  bool _changingPw = false;
  final _ip = TextEditingController(text: '192.168.0.50');
  final _model = TextEditingController(text: 'Epson TM-T20');
  final _pwCur = TextEditingController();
  final _pwNova = TextEditingController();
  /// Gateways vindos do servidor (null = carregando). Muda na hora ao tocar e
  /// volta se o servidor recusar.
  PaymentRouting? _routing;
  bool _savingGw = false;

  @override
  void dispose() {
    for (final c in [_ip, _model, _pwCur, _pwNova]) {
      c.dispose();
    }
    super.dispose();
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

  Future<void> _changePassword() async {
    if (_changingPw) return;
    final cur = _pwCur.text;
    final nova = _pwNova.text;
    if (cur.isEmpty || nova.length < 6) {
      _toast(tr('estabCfg.pwFill'));
      return;
    }
    final token = ref.read(authProvider).token;
    if (token == null) {
      _toast(tr('estabCfg.sessionExpired'));
      return;
    }
    setState(() => _changingPw = true);
    final r = await ref.read(publicApiProvider).changePassword(token, cur, nova);
    if (!mounted) return;
    setState(() => _changingPw = false);
    if (r.ok) {
      _pwCur.clear();
      _pwNova.clear();
      _toast(tr('estabCfg.pwChanged'));
    } else {
      _toast(r.error == 'currentWrong'
          ? tr('estabCfg.pwWrong')
          : r.error == 'invalid'
              ? tr('estabCfg.pwShort')
              : tr('estabCfg.pwError'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: Column(
        children: [
          EstabSubHeader(title: context.tr('estabCfg.settings')),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              children: [
                _printerCard(),
                const SizedBox(height: 14),
                _gatewaysCard(),
                const SizedBox(height: 14),
                _advancedPaymentsCard(),
                const SizedBox(height: 14),
                _fiscalCard(),
                const SizedBox(height: 14),
                _passwordCard(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _h2(String text) => Text(text.toUpperCase(), style: AppText.display(size: 13));

  /// Abre o painel web (onde o dono cadastra recebedor Pagar.me e conecta o MP —
  /// setup único, mais confortável no navegador).
  Future<void> _openPanel() async {
    final ok = await launchUrl(Uri.parse('https://jurandir.app.br/pt/painel'),
        mode: LaunchMode.externalApplication);
    if (!ok && mounted) _toast(tr('estabCfg.panelOpenError'));
  }

  /// Config avançada de recebimentos (recebedor Pagar.me + conexão MP) fica no
  /// painel web — aqui só um atalho, pra não sumir e não confundir.
  Widget _advancedPaymentsCard() {
    return BrutalCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Symbols.account_balance, size: 18, color: AppColors.inkA(0.65)),
            const SizedBox(width: 8),
            _h2(context.tr('estabCfg.payouts')),
          ]),
          const SizedBox(height: 8),
          Text(
            context.tr('estabCfg.payoutsHint'),
            style: AppText.body(size: 12.5, weight: FontWeight.w600, color: AppColors.inkA(0.6)),
          ),
          const SizedBox(height: 12),
          AppButton.ghost(label: context.tr('estabCfg.openWebPanel'), onPressed: _openPanel),
        ],
      ),
    );
  }

  /// Nota fiscal (NFC-e): as notas ficam no app (ver/emitir); a configuração
  /// (certificado/CSC/provedor) fica no painel web — setup único.
  Widget _fiscalCard() {
    return BrutalCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Symbols.receipt_long, size: 18, color: AppColors.inkA(0.65)),
            const SizedBox(width: 8),
            _h2(context.tr('fiscal.title')),
          ]),
          const SizedBox(height: 8),
          Text(
            context.tr('fiscal.cardHint'),
            style: AppText.body(size: 12.5, weight: FontWeight.w600, color: AppColors.inkA(0.6)),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: AppButton.dark(
                  label: context.tr('fiscal.cardOpen'),
                  onPressed: () => context.push('/estab/conta/fiscal'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: AppButton.ghost(label: context.tr('fiscal.cardConfigure'), onPressed: _openPanel)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _printerCard() {
    return BrutalCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _h2(context.tr('estabCfg.printer')),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.tr('estabCfg.autoPrint'), style: AppText.body(size: 13, weight: FontWeight.w700)),
                    Text(context.tr('estabCfg.autoPrintHint'),
                        style: AppText.body(size: 11, weight: FontWeight.w600, color: AppColors.inkA(0.5))),
                  ],
                ),
              ),
              AppToggle(value: _auto, onChanged: (v) => setState(() => _auto = v)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: LabeledInput(label: 'IP', controller: _ip)),
              const SizedBox(width: 10),
              Expanded(child: LabeledInput(label: context.tr('estabCfg.model'), controller: _model)),
            ],
          ),
          const SizedBox(height: 12),
          AppButton.ghost(label: context.tr('estabCfg.printTest'), onPressed: () => _toast(tr('estabCfg.testSent'))),
        ],
      ),
    );
  }

  Future<void> _setGateway(String method, String gateway) async {
    final cur = _routing;
    final token = ref.read(authProvider).token;
    if (cur == null || _savingGw || cur.routing[method] == gateway) return;
    if (token == null) {
      _toast(tr('estabCfg.sessionExpired'));
      return;
    }
    setState(() {
      _routing = cur.copyWith(method, gateway);
      _savingGw = true;
    });
    try {
      final eff = await ref.read(publicApiProvider).savePaymentRouting(token, {..._routing!.routing});
      if (!mounted) return;
      setState(() => _routing = _routing!.withRouting(eff));
      if (eff[method] != gateway) _toast(tr('estabCfg.gwFallback'));
    } catch (_) {
      if (!mounted) return;
      setState(() => _routing = cur);
      _toast(tr('estabCfg.saveError'));
    } finally {
      if (mounted) setState(() => _savingGw = false);
    }
  }

  Widget _gatewaysCard() {
    final async = ref.watch(paymentRoutingProvider);
    // Primeira carga (ou recarga) do servidor vira o estado local da tela.
    final loaded = async.asData?.value;
    if (loaded != null && _routing == null) _routing = loaded;
    final r = _routing;
    return BrutalCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _h2(context.tr('estabCfg.gateways')),
          const SizedBox(height: 6),
          Text(context.tr('estabCfg.gatewaysHint'),
              style: AppText.body(size: 11, weight: FontWeight.w600, height: 1.5, color: AppColors.inkA(0.5))),
          const SizedBox(height: 12),
          if (r == null && async.hasError)
            Row(children: [
              Expanded(
                child: Text(context.tr('estabCfg.gwLoadError'),
                    style: AppText.body(size: 12, weight: FontWeight.w600, color: AppColors.inkA(0.6))),
              ),
              GestureDetector(
                onTap: () => ref.invalidate(paymentRoutingProvider),
                child: Text(context.tr('estabCfg.retry'),
                    style: AppText.body(size: 12, weight: FontWeight.w800, color: AppColors.coralDeep)),
              ),
            ])
          else if (r == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
            )
          else
            for (final (i, m) in PaymentRouting.methods.indexed) ...[
              if (i > 0) const SizedBox(height: 12),
              _methodBlock(r, m),
            ],
        ],
      ),
    );
  }

  Widget _methodBlock(PaymentRouting r, String method) {
    final (labelKey, icon) = _gwMethods[method]!;
    final walletDebit = method.endsWith('Debit');
    final opts = r.options[method] ?? const <RoutingOption>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 13, color: AppColors.coralDeep),
            const SizedBox(width: 5),
            Text(tr(labelKey).toUpperCase(),
                style: AppText.body(size: 11, weight: FontWeight.w800, letterSpacing: 0.5, color: AppColors.inkA(0.6))),
          ],
        ),
        if (walletDebit) ...[
          const SizedBox(height: 3),
          Text(tr('estabCfg.walletDebitHint'),
              style: AppText.body(size: 10, weight: FontWeight.w600, color: AppColors.inkA(0.45))),
        ],
        const SizedBox(height: 6),
        LayoutBuilder(builder: (context, c) {
          final w = (c.maxWidth - 6) / 2;
          return Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final o in opts)
                SizedBox(width: w, child: _gwOpt(method, o, selected: r.routing[method] == o.gateway)),
            ],
          );
        }),
      ],
    );
  }

  Widget _gwOpt(String method, RoutingOption o, {required bool selected}) {
    final off = o.gateway == PaymentRouting.walletDebitOff;
    final name = off ? tr('estabCfg.walletCreditOnly') : (_gwNames[o.gateway] ?? o.gateway);
    final sub = off
        ? tr('estabCfg.walletCreditOnlyNote')
        : o.selectable
            ? tr('estabCfg.gwAvailable')
            : tr('estabCfg.gwUnavailable');
    final enabled = o.selectable && !_savingGw;
    return GestureDetector(
      onTap: enabled ? () => _setGateway(method, o.gateway) : null,
      child: Opacity(
        opacity: o.selectable || selected ? 1 : 0.45,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? AppColors.coral : AppColors.inkA(0.12), width: 2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (selected) ...[
                    const Icon(Symbols.check_circle, size: 13, color: AppColors.coral),
                    const SizedBox(width: 3),
                  ],
                  Flexible(
                    child: Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body(
                            size: 12, weight: FontWeight.w800, color: selected ? AppColors.coral : AppColors.ink)),
                  ),
                ],
              ),
              const SizedBox(height: 1),
              Text(sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body(size: 10, weight: FontWeight.w600, color: AppColors.inkA(0.5))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _passwordCard() {
    return BrutalCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _h2(context.tr('estabCfg.changePw')),
          const SizedBox(height: 10),
          LabeledInput(hint: context.tr('estabCfg.currentPw'), controller: _pwCur, obscure: true),
          const SizedBox(height: 10),
          LabeledInput(hint: context.tr('estabCfg.newPw'), controller: _pwNova, obscure: true),
          const SizedBox(height: 10),
          AppButton.dark(
            label: _changingPw ? context.tr('estabCfg.changingPw') : context.tr('estabCfg.changePw'),
            onPressed: _changingPw ? null : _changePassword,
          ),
        ],
      ),
    );
  }
}
