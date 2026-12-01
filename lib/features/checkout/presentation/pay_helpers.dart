// Ajudas de pagamento compartilhadas entre o checkout e a tela da parte da
// conta dividida: CPF do pagador e a folha nativa da carteira.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform, debugPrint;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pay/pay.dart';

import '../../../core/data/client_profile.dart';
import '../../../core/data/public_api.dart';
import '../../../core/payments/wallet_config.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../l10n/i18n.dart';

/// EventChannel por onde o `pay_android` (3.2.0) devolve o resultado do Google
/// Pay. Precisa estar ESCUTANDO antes de `showPaymentSelector`, senão o plugin
/// lança `illegalEventChannelState` e a folha nem abre. É o mesmo canal que o
/// widget `GooglePayButton` assina internamente.
const EventChannel _gpayResultChannel = EventChannel('plugins.flutter.io/pay/payment_result');

/// Garante o CPF do pagador (pede uma vez num sheet e guarda no perfil).
/// false = cancelou.
Future<bool> ensureCpf(BuildContext context, WidgetRef ref) async {
  if (isValidCpf(ref.read(clientProfileProvider).documentDigits)) return true;
  final cpf = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.canvas,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => const _CpfSheet(),
  );
  if (cpf == null || !context.mounted) return false;
  await ref.read(clientProfileProvider.notifier).saveDocument(cpf);
  return true;
}

/// Abre a folha nativa (Apple Pay no iPhone / Google Pay no Android) e devolve
/// o resultado cru (ver [walletTokenFrom]); null = cancelou ou indisponível (já
/// avisou por [toast], exceto no cancelamento).
Future<Map<String, dynamic>?> pickWalletResult(
  BuildContext context,
  WidgetRef ref, {
  required double amount,
  required String googlePayGateway,
  required String applePayGateway,
  required bool debit,
  required void Function(String msg) toast,
}) async {
  final iOS = defaultTargetPlatform == TargetPlatform.iOS;
  if (iOS && !WalletConfig.applePayAvailableFor(applePayGateway)) {
    // Defensivo (a opção nem aparece): nunca abre Apple Pay de bar na Tuna.
    toast(context.tr('checkout.applePayUnavailableHere'));
    return null;
  }
  final provider = iOS ? PayProvider.apple_pay : PayProvider.google_pay;
  // Google Pay na Tuna: o gatewayMerchantId vem do servidor (troca sem versão
  // nova). Sem ele, não abre (um id errado só daria recusa na Tuna).
  String? tunaMid;
  if (!iOS && googlePayGateway == 'TUNA') {
    tunaMid = await ref.read(publicApiProvider).tunaGooglePayGatewayMerchantId();
    if (!context.mounted) return null;
    if (tunaMid == null) {
      toast(context.tr('checkout.googlePayUnavailableRetry'));
      return null;
    }
  }
  final config = iOS
      ? WalletConfig.applePayFor(applePayGateway, debit: debit)
      : WalletConfig.googlePayFor(googlePayGateway, tunaGatewayMerchantId: tunaMid, debit: debit);
  final client = Pay({provider: PaymentConfiguration.fromJsonString(config)});
  final items = [
    PaymentItem(
      label: context.tr('checkout.total'),
      amount: amount.toStringAsFixed(2),
      status: PaymentItemStatus.final_price,
    ),
  ];
  try {
    // Android (Google Pay): o resultado volta pelo EventChannel, não pelo
    // retorno do método (que devolve "{}"). iOS (Apple Pay) volta direto.
    final result = iOS
        ? await client.showPaymentSelector(provider, items)
        : await googlePaySelect(client, provider, items);
    if (!context.mounted) return null;
    return result;
  } catch (e) {
    debugPrint('WALLET_ERR >>> $e');
    if (!context.mounted) return null;
    // Cancelamento pelo usuário (fechou a folha): sem aviso.
    if (e.toString().toLowerCase().contains('cancel')) return null;
    toast(iOS ? context.tr('checkout.applePayUnavailable') : context.tr('checkout.googlePayUnavailable'));
    return null;
  }
}

/// Google Pay (pay_android 3.2.0): assina o EventChannel do resultado ANTES de
/// abrir a folha (o `onListen` é o que ativa o canal no nativo) e aguarda o
/// primeiro resultado/erro por ele. `showPaymentSelector` retorna "{}" — o
/// pagamento de verdade chega pelo stream. Sem isso: `illegalEventChannelState`.
Future<Map<String, dynamic>> googlePaySelect(Pay client, PayProvider provider, List<PaymentItem> items) async {
  final completer = Completer<Map<String, dynamic>>();
  final sub = _gpayResultChannel.receiveBroadcastStream().listen(
    (event) {
      if (completer.isCompleted) return;
      try {
        completer.complete(jsonDecode(event as String) as Map<String, dynamic>);
      } catch (e) {
        completer.completeError(e);
      }
    },
    onError: (Object e) {
      if (!completer.isCompleted) completer.completeError(e);
    },
  );
  try {
    // Dispara a folha (retorno "{}" descartado; o resultado vem pelo stream).
    await client.showPaymentSelector(provider, items);
    return await completer.future.timeout(const Duration(seconds: 120));
  } finally {
    await sub.cancel();
  }
}

/// Token da carteira no resultado da folha (Google Pay / Apple Pay).
String? walletTokenFrom(Map<String, dynamic> result) {
  try {
    // Google Pay: paymentMethodData.tokenizationData.token (string JSON).
    final pmd = result['paymentMethodData'];
    if (pmd is Map) {
      final td = pmd['tokenizationData'];
      if (td is Map && td['token'] is String) return td['token'] as String;
    }
    // Apple Pay: chave 'token' (finalizar quando o iOS estiver de pé).
    final t = result['token'];
    if (t is String) return t;
  } catch (_) {}
  return null;
}

/// Sheet pra coletar o CPF do pagador (1ª cobrança). StatefulWidget próprio pra
/// descartar o controller no dispose() (evita o crash de controller disposto na
/// animação de saída). Devolve o CPF (só dígitos) no pop, ou null se cancelar.
class _CpfSheet extends StatefulWidget {
  const _CpfSheet();

  @override
  State<_CpfSheet> createState() => _CpfSheetState();
}

class _CpfSheetState extends State<_CpfSheet> {
  final _ctrl = TextEditingController();
  String? _err;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _confirm() {
    if (!isValidCpf(_ctrl.text)) {
      setState(() => _err = context.tr('checkout.cpfInvalid'));
      return;
    }
    Navigator.pop(context, _ctrl.text.replaceAll(RegExp(r'\D'), ''));
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: AppColors.inkA(0.2), borderRadius: BorderRadius.circular(999)),
            ),
          ),
          const SizedBox(height: 16),
          Text(context.tr('checkout.cpfTitle'), style: AppText.display(size: 20, letterSpacing: -0.3)),
          const SizedBox(height: 6),
          Text(
            context.tr('checkout.cpfBody'),
            style: AppText.body(size: 13, weight: FontWeight.w500, color: AppColors.inkA(0.55)),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _ctrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 11,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: AppText.body(size: 18, weight: FontWeight.w700, letterSpacing: 1),
            onChanged: (_) {
              if (_err != null) setState(() => _err = null);
            },
            decoration: InputDecoration(
              counterText: '',
              hintText: context.tr('checkout.digitsOnly'),
              hintStyle: AppText.body(size: 15, weight: FontWeight.w500, color: AppColors.inkA(0.35)),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: _err != null ? AppColors.danger : AppColors.inkA(0.15), width: 1.5),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: _err != null ? AppColors.danger : AppColors.ink, width: 2),
              ),
            ),
          ),
          if (_err != null) ...[
            const SizedBox(height: 6),
            Text(
              _err!,
              style: AppText.body(size: 13, weight: FontWeight.w700, color: AppColors.danger),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: Material(
              color: AppColors.coral,
              borderRadius: BorderRadius.circular(999),
              child: InkWell(
                onTap: _confirm,
                borderRadius: BorderRadius.circular(999),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 15),
                  child: Center(child: PayContinueLabel()),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PayContinueLabel extends StatelessWidget {
  const PayContinueLabel({super.key});
  @override
  Widget build(BuildContext context) => Text(
    context.tr('checkout.continue'),
    style: AppText.body(size: 15, weight: FontWeight.w800, color: Colors.white),
  );
}
