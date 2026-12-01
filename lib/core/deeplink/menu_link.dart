// Links do QR de mesa abrindo direto no app (Android App Links / iOS
// Universal Links — o site publica /.well-known/assetlinks.json e
// /.well-known/apple-app-site-association).
//
// O QR impresso aponta pra `https://jurandir.app.br/<slug>?local=<mesa>` (o
// app antigo gerava `https://jurandir.app.br/?est=<slug>&local=<mesa>`). Com o
// app instalado, a câmera abre o app nesse link: aqui viramos isso no cardápio
// do bar já com a mesa. Link do mesmo domínio que NÃO é cardápio (painel,
// login, landing…) abre no navegador interno.

import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/public_api.dart';

/// Cardápio + mesa vindos de um link.
typedef MenuLink = ({String slug, String? local});

const _hosts = {'jurandir.app.br', 'www.jurandir.app.br'};
const _locales = {'pt', 'en', 'es'};
// Primeiro trecho do caminho que é página do site, não um bar.
const _reserved = {'painel', 'login', 'admin', 'api', 'sobre', 'termos', 'privacidade', 'garcom', 'pagar'};

/// `https://jurandir.app.br/<slug>?local=Mesa 1` (com ou sem `/en` `/es`) ou
/// `https://jurandir.app.br/?est=<slug>&local=…` → cardápio. Outro link → null.
MenuLink? parseMenuLink(Uri uri) {
  if (!_hosts.contains(uri.host.toLowerCase())) return null;
  final localRaw = uri.queryParameters['local']?.trim();
  final local = (localRaw == null || localRaw.isEmpty) ? null : localRaw;
  final est = uri.queryParameters['est']?.trim();
  if (est != null && est.isNotEmpty) return (slug: est, local: local);
  final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segs.isNotEmpty && _locales.contains(segs.first)) segs.removeAt(0);
  if (segs.length != 1) return null;
  final slug = segs.single;
  if (_reserved.contains(slug.toLowerCase())) return null;
  if (!RegExp(r'^[a-zA-Z0-9-]{2,}$').hasMatch(slug)) return null;
  return (slug: slug, local: local);
}

/// `https://jurandir.app.br/pagar/<código>` (com ou sem `/en` `/es`) → código da
/// parte da conta dividida (maiúsculo). Outro link → null.
String? parseShareLink(Uri uri) {
  if (!_hosts.contains(uri.host.toLowerCase())) return null;
  final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segs.isNotEmpty && _locales.contains(segs.first)) segs.removeAt(0);
  if (segs.length != 2 || segs.first.toLowerCase() != 'pagar') return null;
  final code = segs[1].toUpperCase();
  return RegExp(r'^[A-Z2-9]{6}$').hasMatch(code) ? code : null;
}

/// Parte da conta dividida vinda de link esperando a 1ª tela (splash/onboarding).
class PendingShareCode extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? v) => state = v;
}

final pendingShareCodeProvider = NotifierProvider<PendingShareCode, String?>(PendingShareCode.new);

/// Rota pendente vinda de link (parte da conta dividida ou cardápio), já
/// consumida; null = nenhuma.
String? takePendingRoute(WidgetRef ref) {
  final code = ref.read(pendingShareCodeProvider);
  if (code != null) {
    ref.read(pendingShareCodeProvider.notifier).set(null);
    return '/pagar/$code';
  }
  return takePendingMenuLink(ref) ? '/menu' : null;
}

/// Há um cardápio vindo de link esperando a 1ª tela (splash/onboarding)?
class PendingMenuLink extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool v) => state = v;
}

final pendingMenuLinkProvider = NotifierProvider<PendingMenuLink, bool>(PendingMenuLink.new);

/// Consome o link pendente: true = a próxima tela deve ser o cardápio.
bool takePendingMenuLink(WidgetRef ref) {
  if (!ref.read(pendingMenuLinkProvider)) return false;
  ref.read(pendingMenuLinkProvider.notifier).set(false);
  return true;
}

/// Escuta os links (abertura a frio + com o app aberto). Ligar uma vez na raiz.
class DeepLinkListener {
  DeepLinkListener(this._ref, this._router);
  final WidgetRef _ref;
  final GoRouter _router;
  StreamSubscription<Uri>? _sub;

  void start() {
    final links = AppLinks();
    // `uriLinkStream` já entrega o link inicial (abertura a frio) e os
    // seguintes (app em segundo plano).
    _sub = links.uriLinkStream.listen(_handle, onError: (_) {});
  }

  void dispose() => _sub?.cancel();

  void _handle(Uri uri) {
    // Conta dividida: o link da parte abre a tela de pagar a parte.
    final share = parseShareLink(uri);
    if (share != null) {
      final here = _router.routerDelegate.currentConfiguration.uri.path;
      const firstRun = {'/', '/language', '/profile-onboarding', '/onboarding'};
      if (firstRun.contains(here)) {
        _ref.read(pendingShareCodeProvider.notifier).set(share);
      } else {
        _router.push('/pagar/$share');
      }
      return;
    }
    final link = parseMenuLink(uri);
    if (link == null) {
      // Página do site (painel, login…): abre no navegador interno — não
      // volta pro app (o navegador interno não reabre o link no app).
      if (_hosts.contains(uri.host.toLowerCase())) {
        unawaited(launchUrl(uri, mode: LaunchMode.inAppBrowserView));
      }
      return;
    }
    _ref.read(selectedSlugProvider.notifier).set(link.slug); // limpa mesa antiga
    if (link.local != null) _ref.read(selectedLocalProvider.notifier).set(link.local!);
    final here = _router.routerDelegate.currentConfiguration.uri.path;
    // Ainda no splash/idioma/perfil/tour: essas telas levam ao cardápio no fim.
    const firstRun = {'/', '/language', '/profile-onboarding', '/onboarding'};
    if (firstRun.contains(here)) {
      _ref.read(pendingMenuLinkProvider.notifier).set(true);
    } else {
      _router.go('/menu');
    }
    if (kDebugMode) debugPrint('[deeplink] ${link.slug} · ${link.local}');
  }
}
