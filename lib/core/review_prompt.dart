import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/models.dart';
import 'data/onboarding_controller.dart' show sharedPrefsProvider;

/// Pede a avaliação do app na loja (janelinha nativa da Play Store / App
/// Store, sem sair do app) UMA vez, depois que o cliente recebeu o primeiro
/// pedido — é quando ele está satisfeito. A própria loja ainda limita quantas
/// vezes a janelinha aparece; por isso não há botão nem tela nossa.
class ReviewPrompter {
  static const askedKey = 'review_asked_v1';

  /// Já tem uma verificação rodando (a tela pode redesenhar várias vezes).
  bool _busy = false;

  final SharedPreferences prefs;
  final Future<bool> Function() isAvailable;
  final Future<void> Function() request;

  ReviewPrompter({
    required this.prefs,
    required this.isAvailable,
    required this.request,
  });

  /// `true` se pediu a avaliação agora.
  Future<bool> maybeAsk(List<ClientOrder> orders) async {
    if (prefs.getBool(askedKey) ?? false) return false;
    if (!orders.any((o) => o.status == 'entregue')) return false;
    if (_busy) return false;
    _busy = true;
    try {
      // Sem a janelinha (ex.: app fora da loja) não marca: tenta de novo depois.
      if (!await isAvailable()) return false;
      await prefs.setBool(askedKey, true);
      await request();
      return true;
    } catch (_) {
      // Já marcado acima quando o erro veio da loja: não insiste em loop.
      return false;
    } finally {
      _busy = false;
    }
  }
}

final reviewPrompterProvider = Provider<ReviewPrompter>((ref) {
  final review = InAppReview.instance;
  return ReviewPrompter(
    prefs: ref.watch(sharedPrefsProvider),
    isAvailable: review.isAvailable,
    request: review.requestReview,
  );
});
