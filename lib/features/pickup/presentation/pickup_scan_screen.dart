import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/data/public_api.dart';
import '../../../core/pickup.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_button.dart';
import '../../../l10n/i18n.dart';
import '../../auth/auth_controller.dart';

/// Abre o leitor de retirada em tela cheia (por cima das abas).
Future<void> openPickupScanner(BuildContext context, {required bool waiter}) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(builder: (_) => PickupScanScreen(waiter: waiter)),
    );

/// Leitor do QR de retirada ("Pista/Bar"): lê o QR no celular do cliente,
/// mostra o pedido para conferir e confirma a entrega. Usado pelo app do
/// estabelecimento e pelo app do garçom ([waiter]).
class PickupScanScreen extends ConsumerStatefulWidget {
  final bool waiter;
  const PickupScanScreen({super.key, required this.waiter});

  @override
  ConsumerState<PickupScanScreen> createState() => _PickupScanScreenState();
}

class _PickupScanScreenState extends ConsumerState<PickupScanScreen> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    facing: CameraFacing.back,
  );

  String? _qr; // QR lido (enquanto há um resultado na tela, a câmera para)
  bool _busy = false;
  PickupOrder? _order;
  String? _error;
  DateTime? _deliveredAt;
  bool _confirmed = false;
  bool _cameraError = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String? get _token => ref.read(authProvider).token;

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_qr != null || _busy) return;
    final raw = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
    if (raw == null) return;
    await _controller.stop();
    setState(() {
      _qr = raw;
      _order = null;
      _error = null;
      _confirmed = false;
      _deliveredAt = null;
    });
    if (!looksLikePickupQr(raw)) {
      setState(() => _error = 'invalid');
      return;
    }
    final token = _token;
    if (token == null) return;
    setState(() => _busy = true);
    final r = await ref.read(publicApiProvider).pickup(token, raw, waiter: widget.waiter);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _order = r.order;
      _error = r.error;
      _deliveredAt = r.order?.deliveredAt;
    });
  }

  Future<void> _confirm() async {
    final token = _token;
    final qr = _qr;
    if (token == null || qr == null) return;
    setState(() => _busy = true);
    final r = await ref.read(publicApiProvider).pickup(token, qr, waiter: widget.waiter, confirm: true);
    if (!mounted) return;
    if (r.confirmed) HapticFeedback.mediumImpact();
    setState(() {
      _busy = false;
      _confirmed = r.confirmed;
      _error = r.error;
      if (r.error == 'alreadyDelivered') _deliveredAt = r.deliveredAt;
    });
  }

  Future<void> _scanAgain() async {
    setState(() {
      _qr = null;
      _order = null;
      _error = null;
      _confirmed = false;
      _deliveredAt = null;
    });
    await _controller.start();
  }

  String _time(DateTime? t) {
    if (t == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.ink,
        body: Stack(
          fit: StackFit.expand,
          children: [
            MobileScanner(
              controller: _controller,
              onDetect: _onDetect,
              errorBuilder: (context, error, child) {
                if (!_cameraError) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) setState(() => _cameraError = true);
                  });
                }
                return const ColoredBox(color: AppColors.ink);
              },
            ),
            SafeArea(
              child: Column(
                children: [
                  _header(),
                  Expanded(child: _qr == null ? _aim() : const SizedBox.shrink()),
                  if (_qr != null) _resultPanel(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() => Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              child: Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppColors.duneA(0.15), shape: BoxShape.circle),
                child: const Icon(Symbols.arrow_back, color: Colors.white, size: 20),
              ),
            ),
            Expanded(
              child: Center(
                child: Text(context.tr('pickup.scanTitle').toUpperCase(),
                    style: AppText.display(size: 16, letterSpacing: 0, color: Colors.white)),
              ),
            ),
            const SizedBox(width: 40),
          ],
        ),
      );

  Widget _aim() {
    if (_cameraError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Symbols.no_photography, size: 40, color: AppColors.dune),
              const SizedBox(height: 14),
              Text(context.tr('pickup.cameraError'),
                  textAlign: TextAlign.center,
                  style: AppText.body(size: 14, weight: FontWeight.w600, color: Colors.white)),
              const SizedBox(height: 16),
              AppButton.primary(label: context.tr('pickup.openSettings'), onPressed: openAppSettings),
            ],
          ),
        ),
      );
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 230,
            height: 230,
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.coral, width: 3),
              borderRadius: BorderRadius.circular(20),
            ),
          ),
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: Text(context.tr('pickup.pointAt'),
                textAlign: TextAlign.center,
                style: AppText.body(size: 13, weight: FontWeight.w600, color: AppColors.duneA(0.8))),
          ),
        ],
      ),
    );
  }

  Widget _resultPanel() {
    final o = _order;
    final children = <Widget>[];

    if (_busy && o == null) {
      children.add(const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator(color: AppColors.coral, strokeWidth: 3)),
      ));
    } else {
      if (o != null) {
        children.addAll([
          Text(context.tr('pickup.orderNum', {'n': o.number.toString()}),
              style: AppText.display(size: 22, letterSpacing: -0.3)),
          if (o.name.isNotEmpty)
            Text(o.name, style: AppText.body(size: 14, weight: FontWeight.w700, color: AppColors.inkA(0.6))),
          const SizedBox(height: 10),
          for (final i in o.items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text('${i.qty}× ${i.name}', style: AppText.body(size: 15, weight: FontWeight.w700)),
            ),
          const SizedBox(height: 14),
        ]);
      }
      final delivered = o?.delivered == true || _error == 'alreadyDelivered';
      if (_confirmed) {
        children.add(_banner(context.tr('pickup.done'), const Color(0xFF059669), Symbols.check_circle));
      } else if (delivered) {
        children.add(_banner(context.tr('pickup.alreadyDelivered', {'time': _time(_deliveredAt)}),
            const Color(0xFFB45309), Symbols.history));
      } else if (_error != null) {
        children.add(_banner(context.tr('pickup.${_errorKey(_error!)}'), const Color(0xFFBE123C), Symbols.error));
      }
      if (o != null && !o.delivered && !_confirmed && _error == null) {
        children.add(AppButton.dark(
          label: _busy ? context.tr('pickup.confirming') : context.tr('pickup.confirm'),
          onPressed: _busy ? null : _confirm,
        ));
      } else {
        children.addAll([
          const SizedBox(height: 12),
          AppButton.dark(label: context.tr('pickup.scanAgain'), onPressed: _scanAgain),
        ]);
      }
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      decoration: const BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: children),
    );
  }

  static const _knownErrors = {'invalid', 'notfound', 'notPickup', 'unpaid', 'network'};
  String _errorKey(String e) => _knownErrors.contains(e) ? e : 'invalid';

  Widget _banner(String text, Color color, IconData icon) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color, width: 1.5),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: AppText.body(size: 14, weight: FontWeight.w800, color: color))),
          ],
        ),
      );
}
