import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../l10n/i18n.dart';

/// QR de retirada do pedido "Pista/Bar": o cliente mostra no balcão e o bar ou
/// o garçom lê pelo app para confirmar a entrega. Gerado no próprio aparelho.
class PickupQrCard extends StatelessWidget {
  final String qr;
  const PickupQrCard({super.key, required this.qr});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF5F2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.coral, width: 2),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Symbols.qr_code_2, size: 18, color: AppColors.ink),
              const SizedBox(width: 6),
              Text(context.tr('pickup.qrTitle').toUpperCase(), style: AppText.display(size: 14, letterSpacing: 0.2)),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
            child: QrImageView(
              data: qr,
              size: 200,
              backgroundColor: Colors.white,
              errorCorrectionLevel: QrErrorCorrectLevel.M,
            ),
          ),
          const SizedBox(height: 10),
          Text(context.tr('pickup.qrHint'),
              textAlign: TextAlign.center,
              style: AppText.body(size: 12, weight: FontWeight.w600, color: AppColors.inkA(0.6))),
        ],
      ),
    );
  }
}
