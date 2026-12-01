import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/data/client_profile.dart';
import '../../core/data/public_api.dart';
import '../../core/payments/tuna_fingerprint.dart';
import '../../core/payments/tuna_threeds.dart';
import '../../core/payments/wallet_config.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/money.dart';
import '../../l10n/i18n.dart';
import '../checkout/presentation/card_sheet.dart';
import '../checkout/presentation/pay_helpers.dart';
import '../checkout/presentation/tuna_fingerprint_collector.dart';
import '../checkout/presentation/tuna_threeds_screen.dart';
import 'share_view.dart';

/// Tela de UMA parte da conta dividida (`/pagar/<code>`): valor, itens,
/// andamento e o pagamento — Pix, crédito/débito (Tuna, com 3DS) e Google Pay /
/// Apple Pay. O estado vem SEMPRE do servidor (atualiza a cada 5 s). Quem paga
/// não informa nada além do que o cartão já exige.
class SharePayScreen extends ConsumerStatefulWidget {
  const SharePayScreen({super.key, required this.code});
  final String code;

  @override
  ConsumerState<SharePayScreen> createState() => _SharePayScreenState();
}

class _SharePayScreenState extends ConsumerState<SharePayScreen> {
  ShareView? _view;
  bool _loading = true;
  bool _loadFailed = false;
  bool _busy = false;
  bool _processing = false; // cobrança pode ter ido: acompanha, nunca "recusado"
  bool _justPaid = false;
  ({String payload, String qrImage})? _pix;
  // Este aparelho gerou um Pix nesta parte (a parte fica reservada pra ele até
  // o QR vencer — trocar de forma só depois disso, pra nunca cobrar 2x).
  bool _ownPix = false;
  Timer? _timer;
  bool _fpStarted = false;
  String? _deviceSessionId;
  String? _fpTagUrl;

  PublicApi get _api => ref.read(publicApiProvider);
  bool get _iOS => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      final s = sharePageState(_view);
      if (!_loading && !_busy && s != 'orderPaid' && s != 'closed' && !(s == 'invalid' && !_loadFailed)) {
        unawaited(_load());
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final v = await _api.shareView(widget.code);
      if (!mounted) return;
      setState(() {
        _view = v;
        _loading = false;
        _loadFailed = false;
        if (v != null && (v.paid || !v.inPayment)) _processing = _processing && !v.paid;
      });
      if (v != null) unawaited(_maybeStartFingerprint(v));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = _view == null;
      });
    }
  }

  /// Fingerprint da Tuna (antifraude) quando cartão ou Google Pay vão pela Tuna.
  Future<void> _maybeStartFingerprint(ShareView v) async {
    if (_fpStarted || kIsWeb) return;
    _fpStarted = true;
    final usesTuna = ['credit', 'debit', 'googlePay'].any((m) => v.gatewayFor(m) == 'TUNA');
    if (!usesTuna) return;
    final cfg = await _api.tunaFingerprint();
    if (!mounted || !cfg.usable) return;
    final id = generateDeviceSessionId();
    setState(() {
      _deviceSessionId = id;
      _fpTagUrl = tunaFingerprintTagUrl(orgId: cfg.orgId!, merchantId: cfg.merchantId!, deviceSessionId: id);
    });
  }

  void _toast(String msg, {Color bg = AppColors.ink}) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: bg,
        duration: const Duration(seconds: 4),
        content: Text(msg, style: AppText.body(size: 13, weight: FontWeight.w700, color: Colors.white)),
      ));
  }

  void _paid() {
    setState(() {
      _justPaid = true;
      _processing = false;
      _busy = false;
    });
    unawaited(_load());
  }

  /// Resposta com erro de estado (outra pessoa pagando, já paga, encerrada).
  bool _handleStateError(SharePayResult r) {
    switch (r.error) {
      case 'alreadyPaid':
        _paid();
        return true;
      case 'inPayment':
        _toast(context.tr('split.inPayment'));
      case null:
        return false;
      default:
        break;
    }
    setState(() => _busy = false);
    unawaited(_load());
    return true;
  }

  // ---- Pix -------------------------------------------------------------------

  Future<void> _payPix() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await _api.payShare(widget.code, {'method': 'pix'});
      if (!mounted) return;
      if (r.pix != null) {
        setState(() {
          _pix = r.pix;
          _ownPix = true;
          _busy = false;
        });
        return;
      }
      if (_handleStateError(r)) return;
      setState(() => _busy = false);
      _toast(context.tr('split.error'));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(context.tr('split.error'));
    }
  }

  // ---- Cartão (Tuna) ---------------------------------------------------------

  Future<void> _payCard({required bool debit}) async {
    final v = _view;
    if (v == null || _busy) return;
    if (!await ensureCpf(context, ref) || !mounted) return;
    final cardKey = ref.read(clientProfileProvider).cardKey;
    final card = await showCardSheet(context,
        amount: v.amount, debit: debit, tuna: true, tunaCardsSession: () => _api.tunaCardsSession(cardKey));
    if (card == null || !mounted) return;
    setState(() => _busy = true);

    final authCode = debit ? newTunaThreeDsCode() : null;
    final t = await _tokenize(card, debit: debit, authCode: authCode);
    if (t == null || !mounted) return; // já avisou e liberou
    Map<String, dynamic>? threeDsInfo;
    final auth = t.auth;
    if (authCode != null && auth != null) {
      await runTunaDdc(context, auth);
      if (!mounted) return;
      threeDsInfo = tunaThreeDsBlock(authCode, auth);
    }
    final size = MediaQuery.sizeOf(context);
    final tuna = {
      'sessionId': t.sessionId,
      'brand': ?t.brand,
      'deviceSessionId': ?_deviceSessionId,
      'deviceKey': ?t.deviceKey,
      'threeDs': ?threeDsInfo,
      if (threeDsInfo != null)
        'browser': tunaBrowserBlock(
          screenWidth: size.width,
          screenHeight: size.height,
          timeZoneOffset: DateTime.now().timeZoneOffset,
          languageTag: WidgetsBinding.instance.platformDispatcher.locale.toLanguageTag(),
        ),
    };
    final doc = ref.read(clientProfileProvider).documentDigits;
    try {
      final r = await _api.payShare(widget.code, {
        'method': debit ? 'debit' : 'credit',
        'cardToken': t.token,
        'installments': 1,
        if (doc.isNotEmpty) 'customerDocument': doc,
        'tuna': tuna,
      });
      if (!mounted) return;
      if (_handleStateError(r)) return;
      final challenge = r.challenge;
      if (r.status == 'paid') {
        _paid();
      } else if (r.status == 'pending' && challenge != null) {
        await _challenge(challenge, debit: debit);
      } else if (r.status == 'pending') {
        setState(() {
          _processing = true;
          _busy = false;
        });
      } else {
        setState(() => _busy = false);
        _toast(context.tr(debit ? 'checkout.declineDebitOnline' : 'checkout.declineCheckCard'), bg: AppColors.danger);
      }
    } catch (_) {
      // Timeout/rede: pode ter cobrado → acompanha (nunca "recusado").
      if (!mounted) return;
      setState(() {
        _processing = true;
        _busy = false;
      });
    }
  }

  /// Sessão da parte (ou do aparelho, cartão salvo) + token direto na Tuna.
  /// null = já avisou, liberou o botão e nada foi cobrado.
  Future<({String token, String? brand, String sessionId, String? deviceKey, TunaAuthInfo? auth})?> _tokenize(
      CardSheetResult card,
      {required bool debit,
      String? authCode}) async {
    final tokenize = card.tunaTokenize;
    void fail(String key) {
      setState(() => _busy = false);
      _toast(context.tr(key));
    }

    if (tokenize != null && (card.tunaSavedCard || card.tunaSaveNew)) {
      final key = ref.read(clientProfileProvider).cardKey;
      final ds = await _api.tunaCardsSession(key);
      if (!mounted) return null;
      if (ds != null) {
        final t = await tokenize(ds.tokenUrl, ds.sessionId, true, authCode);
        if (!mounted) return null;
        if (t == null) {
          fail(card.tunaSavedCard ? 'checkout.savedCardValidateFailed' : 'checkout.cardValidateRetry');
          return null;
        }
        return (token: t.token, brand: t.brand, sessionId: ds.sessionId, deviceKey: key, auth: t.auth);
      }
      if (card.tunaSavedCard) {
        fail('checkout.cardUnavailable');
        return null;
      }
    }
    final s = await _api.shareSession(widget.code, debit ? 'debit' : 'credit');
    if (!mounted) return null;
    final session = s.session;
    if (session == null || tokenize == null) {
      fail(s.error == 'inPayment' ? 'split.inPayment' : 'checkout.cardUnavailable');
      if (s.error == 'alreadyPaid' || s.error == 'closed' || s.error == 'inPayment') unawaited(_load());
      return null;
    }
    final t = await tokenize(session.tokenUrl, session.sessionId, false, authCode);
    if (!mounted) return null;
    if (t == null) {
      fail('checkout.cardValidateRetry');
      return null;
    }
    return (token: t.token, brand: t.brand, sessionId: session.sessionId, deviceKey: null, auth: t.auth);
  }

  Future<void> _challenge(TunaChallenge challenge, {required bool debit}) async {
    final outcome = await runTunaChallenge(
      context,
      challenge: challenge,
      fetchOrder: () async {
        final v = await _api.shareView(widget.code);
        return v == null ? null : challengeOrder(v);
      },
      fetchChargeStatus: () => _api.shareStatus(widget.code),
    );
    if (!mounted) return;
    switch (outcome) {
      case TunaChallengePaid():
        _paid();
      case TunaChallengeTimeout():
        setState(() {
          _processing = true;
          _busy = false;
        });
      case TunaChallengeDeclined():
        setState(() => _busy = false);
        _toast(context.tr(debit ? 'checkout.declineDebitOnline' : 'checkout.declineCheckCard'), bg: AppColors.danger);
      case TunaChallengeCancelled():
        setState(() => _busy = false);
        _toast(context.tr('checkout.declineNotConfirmed'));
    }
    unawaited(_load());
  }

  // ---- Carteira --------------------------------------------------------------

  bool _walletAvailable(ShareView v) => _iOS
      ? v.applePay && WalletConfig.applePayAvailableFor(v.gatewayFor('applePay') ?? 'PAGARME')
      : v.googlePay;

  Future<void> _payWallet() async {
    final v = _view;
    if (v == null || _busy) return;
    final result = await pickWalletResult(
      context,
      ref,
      amount: v.amount,
      googlePayGateway: v.gatewayFor('googlePay') ?? 'PAGARME',
      applePayGateway: v.gatewayFor('applePay') ?? 'PAGARME',
      debit: false,
      toast: _toast,
    );
    if (result == null || !mounted) return;
    final token = walletTokenFrom(result);
    if (token == null) {
      _toast(context.tr('checkout.walletReadFailed'));
      return;
    }
    setState(() => _busy = true);
    final walletType = _iOS ? 'apple_pay' : 'google_pay';
    try {
      final r = await _api.payShare(widget.code, {
        'method': walletType,
        'token': token,
        'funding': 'credit',
        if (!_iOS && v.gatewayFor('googlePay') == 'TUNA') 'deviceSessionId': ?_deviceSessionId,
      });
      if (!mounted) return;
      if (_handleStateError(r)) return;
      if (r.status == 'paid') {
        _paid();
      } else if (r.status == 'pending') {
        setState(() {
          _processing = true;
          _busy = false;
        });
      } else {
        setState(() => _busy = false);
        _toast(context.tr('checkout.declineTryOther'), bg: AppColors.danger);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _processing = true;
        _busy = false;
      });
    }
  }

  // ---- Tela ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final v = _view;
    final state = sharePageState(v);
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
        title: Text(context.tr('split.payTitle'), style: AppText.display(size: 18)),
        centerTitle: false,
      ),
      body: Stack(
        children: [
          if (_fpTagUrl != null) TunaFingerprintCollector(tagUrl: _fpTagUrl!),
          SafeArea(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: AppColors.coral))
                : _loadFailed
                    ? _retry()
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                        children: [
                          if (v != null) ..._header(v),
                          const SizedBox(height: 16),
                          ..._body(v, state),
                        ],
                      ),
          ),
          if (_busy)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black26,
                child: const Center(child: CircularProgressIndicator(color: Colors.white)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _retry() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(context.tr('split.error'), style: AppText.body(size: 14, weight: FontWeight.w600)),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () {
              setState(() => _loading = true);
              unawaited(_load());
            },
            style: FilledButton.styleFrom(backgroundColor: AppColors.coral, shape: const StadiumBorder()),
            child: Text(context.tr('split.retry')),
          ),
        ]),
      );

  BoxDecoration get _card => BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.ink, width: 2),
        boxShadow: const [BoxShadow(color: AppColors.ink, offset: Offset(4, 4))],
      );

  List<Widget> _header(ShareView v) => [
        Row(children: [
          ClipOval(
            child: v.est.logo != null
                ? Image.network(v.est.logo!, width: 44, height: 44, fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => _logoFallback())
                : _logoFallback(),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(v.est.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.display(size: 17)),
              Text(context.tr('split.ofOrder', {'code': v.order.code}),
                  style: AppText.body(size: 12, weight: FontWeight.w600, color: AppColors.inkA(0.55))),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: _card,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${context.tr('split.yourPart')}${v.label != null ? ' · ${v.label}' : ''}'.toUpperCase(),
                style: AppText.body(size: 11, weight: FontWeight.w800, color: AppColors.inkA(0.5))),
            const SizedBox(height: 2),
            Text(money(v.amount), style: AppText.display(size: 30, color: AppColors.coralDeep)),
            if (v.items.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(context.tr('split.items'), style: AppText.body(size: 12, weight: FontWeight.w700, color: AppColors.inkA(0.6))),
              for (final it in v.items)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Row(children: [
                    Expanded(
                      child: Text('${it.units}× ${it.name}',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body(size: 13, weight: FontWeight.w500)),
                    ),
                    Text(money(it.unitPrice * it.units), style: AppText.body(size: 13, weight: FontWeight.w600)),
                  ]),
                ),
            ],
            ..._feeLine(v),
            const SizedBox(height: 10),
            Text(
              context.tr('split.payProgress', {
                'paid': '${v.order.paidCount}',
                'total': '${v.order.shareCount}',
                'amount': money(v.order.remaining),
              }),
              style: AppText.body(size: 12, weight: FontWeight.w800, color: AppColors.warningText),
            ),
          ]),
        ),
      ];

  /// Taxa do Jurandir/serviço já embutida na parte: por item mostra a linha
  /// (parte − itens); por valores, só avisa que já está incluída.
  List<Widget> _feeLine(ShareView v) {
    if (v.items.isEmpty) {
      return [
        const SizedBox(height: 6),
        Text(context.tr('split.feeIncluded'),
            style: AppText.body(size: 12, weight: FontWeight.w600, color: AppColors.inkA(0.5))),
      ];
    }
    final itemsC = v.items.fold<int>(0, (a, it) => a + (it.unitPrice * 100).round() * it.units);
    final feeC = (v.amount * 100).round() - itemsC;
    if (feeC <= 0) return const [];
    return [
      Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(children: [
          Expanded(
            child: Text(context.tr('checkout.serviceFee'),
                style: AppText.body(size: 13, weight: FontWeight.w500, color: AppColors.inkA(0.6))),
          ),
          Text(money(feeC / 100), style: AppText.body(size: 13, weight: FontWeight.w600, color: AppColors.inkA(0.6))),
        ]),
      ),
    ];
  }

  Widget _logoFallback() => Container(
        width: 44,
        height: 44,
        color: AppColors.ink,
        child: const Icon(Symbols.storefront, color: AppColors.dune, size: 22),
      );

  List<Widget> _body(ShareView? v, String state) {
    if (state == 'invalid') return [_notice(Symbols.link_off, context.tr('split.invalid'))];
    if (state == 'orderPaid') return [_notice(Symbols.celebration, context.tr('split.orderPaid'), ok: true)];
    if (state == 'closed') return [_notice(Symbols.block, context.tr('split.closed'))];
    if (state == 'sharePaid') {
      return [_notice(Symbols.check_circle, context.tr(_justPaid || _pix != null ? 'split.thanks' : 'split.sharePaid'), ok: true)];
    }
    final pix = _pix;
    if (pix != null) return [_pixCard(pix)];
    if (_processing) return [_notice(Symbols.hourglass_top, context.tr('split.processing'))];
    if (state == 'paying') {
      return [
        _notice(Symbols.hourglass_top, context.tr(_ownPix ? 'split.pixPendingSwitch' : 'split.paying')),
        const SizedBox(height: 10),
        _method(
          lead: _iconTile(AppColors.pix, child: Image.asset('assets/images/pix-logo.png', width: 30, height: 30)),
          label: context.tr('split.pixShow'),
          sub: null,
          onTap: _payPix,
        ),
      ];
    }
    final view = v!;
    return [
      Text(context.tr('split.choose').toUpperCase(), style: AppText.display(size: 13, color: AppColors.inkA(0.6))),
      const SizedBox(height: 10),
      _method(
        lead: _iconTile(AppColors.pix, child: Image.asset('assets/images/pix-logo.png', width: 30, height: 30)),
        label: context.tr('split.pix'),
        sub: null,
        onTap: _payPix,
      ),
      if (_walletAvailable(view)) ...[
        const SizedBox(height: 8),
        _iOS
            ? _method(
                lead: _iconTile(AppColors.ink, icon: Symbols.contactless, solid: true),
                label: context.tr('split.applePay'),
                sub: null,
                onTap: _payWallet,
              )
            // Google Pay: marca OFICIAL (exigência de marca do Google).
            : _method(
                lead: Image.asset('assets/images/google-pay-mark.png', height: 34),
                label: null,
                sub: null,
                onTap: _payWallet,
              ),
      ],
      if (view.gatewayFor('credit') == 'TUNA') ...[
        const SizedBox(height: 8),
        _method(
          lead: _iconTile(AppColors.credit, icon: Symbols.credit_card),
          label: context.tr('split.credit'),
          sub: null,
          onTap: () => _payCard(debit: false),
        ),
      ],
      if (view.gatewayFor('debit') == 'TUNA') ...[
        const SizedBox(height: 8),
        _method(
          lead: _iconTile(AppColors.debit, icon: Symbols.account_balance_wallet),
          label: context.tr('split.debit'),
          sub: null,
          onTap: () => _payCard(debit: true),
        ),
      ],
    ];
  }

  Widget _notice(IconData icon, String text, {bool ok = false}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: ok ? AppColors.successBg : AppColors.warningBg,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 20, color: ok ? AppColors.successText : AppColors.warningText),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: AppText.body(size: 13, weight: FontWeight.w700, color: ok ? AppColors.successText : AppColors.warningText)),
          ),
        ]),
      );

  /// Quadradinho do ícone do método: fundo suave na cor do método e o ícone
  /// (ou a marca) por cima. `solid` = fundo cheio (Apple Pay).
  Widget _iconTile(Color color, {IconData? icon, Widget? child, bool solid = false}) => Container(
        width: 46,
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: solid ? color : color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
        ),
        child: child ?? Icon(icon, size: 24, fill: 1, color: solid ? Colors.white : color),
      );

  Widget _method({required Widget lead, required String? label, required String? sub, required VoidCallback onTap}) =>
      Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: _busy ? null : onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.inkA(0.12), width: 2),
            ),
            child: Row(children: [
              if (label == null)
                Expanded(child: Align(alignment: Alignment.centerLeft, child: lead))
              else ...[
                lead,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(label, style: AppText.body(size: 15, weight: FontWeight.w800)),
                    if (sub != null)
                      Text(sub, style: AppText.body(size: 12, weight: FontWeight.w600, color: AppColors.inkA(0.5))),
                  ]),
                ),
              ],
              Icon(Symbols.chevron_right, color: AppColors.inkA(0.4)),
            ]),
          ),
        ),
      );

  Widget _pixCard(({String payload, String qrImage}) pix) => Container(
        padding: const EdgeInsets.all(16),
        decoration: _card,
        child: Column(children: [
          Text(context.tr('split.pixTitle'), style: AppText.body(size: 15, weight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(context.tr('split.pixHint'),
              textAlign: TextAlign.center,
              style: AppText.body(size: 12, weight: FontWeight.w600, color: AppColors.inkA(0.55))),
          if (pix.qrImage.isNotEmpty) ...[
            const SizedBox(height: 12),
            Image.memory(base64Decode(pix.qrImage), width: 190, height: 190, gaplessPlayback: true,
                errorBuilder: (_, _, _) => const SizedBox.shrink()),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: pix.payload));
                _toast(context.tr('split.pixCopied'), bg: AppColors.pix);
              },
              icon: const Icon(Symbols.content_copy, size: 16),
              label: Text(context.tr('split.pixCopy')),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.ink,
                foregroundColor: AppColors.dune,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(context.tr('split.pixWaiting'), style: AppText.body(size: 13, weight: FontWeight.w700, color: AppColors.warningText)),
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: () => setState(() => _pix = null),
            icon: const Icon(Symbols.arrow_back, size: 16, color: AppColors.ink),
            label: Text(context.tr('split.otherMethod'),
                style: AppText.body(size: 13, weight: FontWeight.w700, color: AppColors.ink)),
          ),
        ]),
      );
}
