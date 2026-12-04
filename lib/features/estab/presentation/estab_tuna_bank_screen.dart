import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/data/public_api.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_toggle.dart';
import '../../../core/widgets/brutal_card.dart';
import '../../../core/widgets/labeled_input.dart';
import '../../../core/widgets/segmented_control.dart';
import '../../../l10n/i18n.dart';
import '../../auth/auth_controller.dart';
import '../tuna/tuna_bank.dart';
import 'estab_sub_header.dart';

/// Estab · Configurações → Conta de recebimento: conta atual na Tuna (mascarada)
/// e troca da conta bancária no MESMO cadastro (pede a senha do dono). Mesmo
/// fluxo do painel web.
class EstabTunaBankScreen extends ConsumerStatefulWidget {
  const EstabTunaBankScreen({super.key});

  @override
  ConsumerState<EstabTunaBankScreen> createState() => _EstabTunaBankScreenState();
}

const _pixTypes = ['1', '2', '3', '4', '5', '6'];

class _EstabTunaBankScreenState extends ConsumerState<EstabTunaBankScreen> {
  TunaBank? _bank;
  bool _loading = true;
  bool _failed = false;

  final _bankCode = TextEditingController();
  final _agency = TextEditingController();
  final _account = TextEditingController();
  final _digit = TextEditingController();
  final _pixKey = TextEditingController();
  final _password = TextEditingController();
  bool _savings = false;
  bool _changePix = false;
  String _pixType = '2';
  bool _sending = false;
  // Resposta perdida: a troca pode ter chegado na Tuna — não reenviar daqui.
  bool _uncertain = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_bankCode, _agency, _account, _digit, _pixKey, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final token = ref.read(authProvider).token;
    if (token == null) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final b = await ref.read(publicApiProvider).tunaBank(token);
      if (!mounted) return;
      setState(() {
        _bank = b;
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

  String _digits(TextEditingController c) => c.text.replaceAll(RegExp(r'\D'), '');

  Future<void> _submit() async {
    final bankCode = _digits(_bankCode);
    final agency = _digits(_agency);
    final account = _digits(_account);
    final digit = _digit.text.trim().replaceAll(RegExp(r'[^0-9xX]'), '');
    if (bankCode.length != 3 || agency.isEmpty || account.isEmpty || digit.length != 1 ||
        (_changePix && _pixKey.text.trim().isEmpty)) {
      _toast(tr('tunaBank.invalid'));
      return;
    }
    if (_password.text.isEmpty) {
      _toast(tr('tunaBank.wrongPassword'));
      return;
    }
    final token = ref.read(authProvider).token;
    if (token == null) return;
    setState(() => _sending = true);
    try {
      final err = await ref.read(publicApiProvider).changeTunaBank(
            token,
            tunaBankChangeBody(
              bankCode: bankCode,
              agency: agency,
              account: account,
              digit: digit,
              savings: _savings,
              password: _password.text,
              pixKeyType: _changePix ? _pixType : null,
              pixKey: _changePix ? _pixKey.text : null,
            ),
          );
      if (!mounted) return;
      if (err == null) {
        _toast(tr('tunaBank.sent'));
        for (final c in [_bankCode, _agency, _account, _digit, _pixKey, _password]) {
          c.clear();
        }
        setState(() => _changePix = false);
        await _load();
        return;
      }
      if (err == 'tryLater') setState(() => _uncertain = true);
      const known = {'wrongPassword', 'invalid', 'notRegistered', 'tryLater'};
      _toast(known.contains(err)
          ? tr('tunaBank.$err')
          : (err == 'error' || err == 'tunaRejected')
              ? tr('tunaBank.error')
              : err);
    } catch (_) {
      if (mounted) _toast(tr('tunaBank.error'));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: Column(
        children: [
          EstabSubHeader(title: context.tr('tunaBank.title')),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading && _bank == null && !_failed) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        children: [
          _currentCard(),
          if (_bank != null) ...[
            const SizedBox(height: 14),
            _changeCard(),
          ],
        ],
      ),
    );
  }

  Widget _h2(String text) => Text(text.toUpperCase(), style: AppText.display(size: 13));

  Widget _muted(String text, {double size = 12.5}) =>
      Text(text, style: AppText.body(size: size, weight: FontWeight.w600, color: AppColors.inkA(0.6)));

  Widget _currentCard() {
    final b = _bank;
    return BrutalCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Symbols.account_balance, size: 18, color: AppColors.inkA(0.65)),
            const SizedBox(width: 8),
            Expanded(child: _h2(tr('tunaBank.current'))),
          ]),
          const SizedBox(height: 8),
          if (_failed)
            _muted(tr('tunaBank.loadError'))
          else if (b == null)
            _muted(tr('tunaBank.unavailable'))
          else ...[
            Text(
              '${tr('tunaBank.bank')} ${b.bankCode} · ${tr('tunaBank.agency')} ${b.agency}',
              style: AppText.body(size: 14, weight: FontWeight.w800),
            ),
            const SizedBox(height: 2),
            _muted('${tr('tunaBank.account')} ${b.account} (${tr(b.savings ? 'tunaBank.savings' : 'tunaBank.checking')})'),
            if (b.pixKey.isNotEmpty)
              _muted('${tr('tunaBank.pix')}: ${_pixTypes.contains(b.pixKeyType) ? tr('tunaBank.pix${b.pixKeyType}') : ''} ${b.pixKey}'),
          ],
        ],
      ),
    );
  }

  Widget _changeCard() {
    return BrutalCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _h2(tr('tunaBank.changeTitle')),
          const SizedBox(height: 8),
          Text(tr('tunaBank.hint'),
              style: AppText.body(size: 12, weight: FontWeight.w600, color: AppColors.inkA(0.5))),
          const SizedBox(height: 12),
          LabeledInput(hint: tr('tunaBank.bankCode'), controller: _bankCode, keyboardType: TextInputType.number),
          const SizedBox(height: 10),
          SegmentedControl(
            segments: [tr('tunaBank.checking'), tr('tunaBank.savings')],
            selected: _savings ? 1 : 0,
            onChanged: (i) => setState(() => _savings = i == 1),
          ),
          const SizedBox(height: 10),
          LabeledInput(hint: tr('tunaBank.agencyField'), controller: _agency, keyboardType: TextInputType.number),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              flex: 3,
              child: LabeledInput(
                  hint: tr('tunaBank.accountField'), controller: _account, keyboardType: TextInputType.number),
            ),
            const SizedBox(width: 10),
            Expanded(child: LabeledInput(hint: tr('tunaBank.digit'), controller: _digit)),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: Text(tr('tunaBank.alsoPix'), style: AppText.body(size: 13, weight: FontWeight.w700)),
            ),
            AppToggle(value: _changePix, onChanged: (v) => setState(() => _changePix = v)),
          ]),
          if (_changePix) ...[
            const SizedBox(height: 10),
            _muted(tr('tunaBank.pixType'), size: 12),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in _pixTypes)
                  ChoiceChip(
                    label: Text(tr('tunaBank.pix$p')),
                    selected: _pixType == p,
                    onSelected: (_) => setState(() => _pixType = p),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            LabeledInput(hint: tr('tunaBank.pixKey'), controller: _pixKey),
          ],
          const SizedBox(height: 12),
          LabeledInput(hint: tr('tunaBank.password'), controller: _password, obscure: true),
          const SizedBox(height: 12),
          AppButton.dark(
            label: _sending ? tr('tunaBank.sending') : tr('tunaBank.submit'),
            onPressed: _sending || _uncertain ? null : _submit,
          ),
        ],
      ),
    );
  }
}
