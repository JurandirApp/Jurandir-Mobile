import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/admin/admin_month.dart';
import '../../features/estab/ia/ai_connections.dart';
import '../../features/auth/auth_controller.dart';
import '../../features/estab/data/tracking_models.dart';
import '../../features/split/share_view.dart';
import '../../features/waiter/data/waiter_models.dart';
import '../pickup.dart';
import '../api/api_client.dart';
import '../api/api_config.dart';
import 'coupon.dart';
import '../payments/threeds.dart';
import '../payments/tuna_fingerprint.dart';
import '../../features/estab/fiscal/invoice_report.dart';
import '../payments/tuna_threeds.dart';
import 'kitchen.dart';
import 'models.dart';
import 'payment_routing.dart';
import 'onboarding_controller.dart';
import 'open_status.dart';

/// Categorias do bar vindas na ÚLTIMA leitura do cardápio do estabelecimento
/// (fica fora da classe: [PublicApi] tem construtor const e não guarda estado).
List<MenuCategory> _lastEstablishmentCategories = const [];

/// Camada de API pública — dados reais do Neon via backend Next.js
/// (`/api/public/...`).
class PublicApi {
  final Dio _dio;
  PublicApi(this._dio);

  /// JSON cru dos estabelecimentos (pro cache stale-while-revalidate).
  Future<List<Map<String, dynamic>>> establishmentsRaw() async {
    final res = await _dio.get<Map<String, dynamic>>('/establishments');
    return (res.data!['establishments'] as List).cast<Map<String, dynamic>>();
  }

  Future<List<Establishment>> establishments() async =>
      (await establishmentsRaw()).map(Establishment.fromJson).toList();

  Future<List<MenuItem>> menu(String slug) async => (await menuData(slug)).items;

  /// Cardápio + situação da cozinha (`est.kitchenOpenNow`/`kitchenNextOpenLabel`)
  /// numa chamada só. Campos ausentes (servidor antigo) = cozinha aberta.
  Future<MenuData> menuData(String slug) async {
    final res = await _dio.get<Map<String, dynamic>>('/$slug');
    return MenuData.fromJson(res.data!);
  }

  /// Mesas/pontos de QR cadastrados do bar (só os labels), pela rota pública do
  /// slug. Pro cliente ESCOLHER a mesa numa lista em vez de digitar — evita a
  /// mesma mesa virar duas ("Mesa 02" vs "Mesa 2"). Lista vazia se indisponível.
  Future<List<String>> barSpots(String slug) async => (await barSpotInfo(slug)).spots;

  /// Mesas cadastradas + se o bar oferece a retirada "Pista/Bar" (bar comum
  /// sim, praia não). Nunca lança: falha de rede → lista vazia, sem Pista/Bar.
  Future<({List<String> spots, bool pickup})> barSpotInfo(String slug) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>('/$slug');
      return (
        spots: ((res.data?['spots'] as List?) ?? const []).cast<String>(),
        pickup: (res.data?['pickupSpot'] as bool?) ?? false,
      );
    } on DioException {
      return (spots: const <String>[], pickup: false);
    }
  }

  /// Lê o QR de retirada ("Pista/Bar"): sem [confirm] só confere o pedido;
  /// com [confirm] entrega. [waiter] escolhe a rota do garçom ou do bar.
  Future<PickupResult> pickup(String token, String qr, {required bool waiter, bool confirm = false}) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        waiter ? '/waiter/pickup' : '/establishment/pickup',
        data: {'qr': qr, if (confirm) 'confirm': true},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final d = res.data ?? const {};
      if (confirm) return const PickupResult(confirmed: true);
      return PickupResult(order: PickupOrder.fromJson((d['order'] as Map?)?.cast<String, dynamic>() ?? const {}));
    } on DioException catch (e) {
      final data = e.response?.data;
      if (data is Map) {
        return PickupResult(
          error: (data['error'] as String?) ?? 'invalid',
          deliveredAt: DateTime.tryParse((data['deliveredAt'] as String?) ?? '')?.toLocal(),
        );
      }
      return const PickupResult(error: 'network');
    }
  }

  /// Status "aberto agora" do bar, fresco (o `est` do GET /{slug}). Usado no
  /// cardápio e no checkout — a lista da home pode estar em cache (stale).
  /// Falha de rede → null (a tela cai no valor da lista).
  /// Mesmo parse do [menuData] (`MenuData.open`); as telas usam o
  /// [barOpenStatusProvider], que deriva do [menuDataProvider] (1 requisição).
  Future<BarOpenStatus?> barOpenStatus(String slug) async {
    try {
      return (await menuData(slug)).open;
    } on DioException {
      return null;
    }
  }

  /// "Bairro, Cidade" a partir das coordenadas do GPS (pro header "Você está
  /// em…"). Null se o backend não conseguir resolver.
  Future<String?> reverseGeocode(double lat, double lng) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/geocode/reverse',
      queryParameters: {'lat': lat, 'lng': lng},
    );
    return res.data?['label'] as String?;
  }

  /// Ofertas do dia — itens com desconto real de vários bares (cada um traz
  /// slug/nome do bar). Alimenta o carrossel da Home.
  /// JSON cru das ofertas (pro cache stale-while-revalidate).
  Future<List<Map<String, dynamic>>> offersRaw() async {
    final res = await _dio.get<Map<String, dynamic>>('/offers');
    return ((res.data!['offers'] as List?) ?? const []).cast<Map<String, dynamic>>();
  }

  Future<List<Offer>> offers() async =>
      (await offersRaw()).map(Offer.fromJson).toList();

  /// Confere o cupom de parceiro (POST /coupon). Null = inválido/vencido.
  Future<AppliedCoupon?> checkCoupon(String establishmentId, String code) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/coupon',
      data: {'establishmentId': establishmentId, 'code': code},
      options: Options(validateStatus: (s) => s != null && s < 500),
    );
    return AppliedCoupon.fromJson(establishmentId, res.data);
  }

  /// Cria um pedido real (POST /orders). Devolve o pedido já no formato do app.
  /// Bar fechado (erro `closed` do servidor) → lança [BarClosedException].
  Future<ClientOrder> createOrder(Map<String, dynamic> payload) async {
    final res = await _closedGuard(() => _dio.post<Map<String, dynamic>>('/orders', data: payload));
    return ClientOrder.fromJson(res.data!['order'] as Map<String, dynamic>);
  }

  // ---- Conta dividida com link (/pagar/<code>) -----------------------------

  static final _shareCode = RegExp(r'^[A-Z2-9]{6}$');
  static String _cleanCode(String code) => code.trim().toUpperCase();

  /// Cria o pedido da conta dividida (formato novo, `payment.mode`). Devolve o
  /// pedido + o token de quem abriu (edição). Divisão recusada pelo servidor
  /// (`split_<regra>`, 422) → [SplitRuleException]; bar fechado → [BarClosedException].
  Future<({ClientOrder order, String? ownerToken})> createSplitOrder(Map<String, dynamic> payload) async {
    final Response<Map<String, dynamic>> res;
    try {
      res = await _closedGuard(() => _dio.post<Map<String, dynamic>>('/orders', data: payload));
    } on DioException catch (e) {
      final body = e.response?.data;
      final err = body is Map ? body['error'] : null;
      if (err is String && err.startsWith('split_')) throw SplitRuleException(err.substring(6));
      rethrow;
    }
    final d = res.data!;
    final split = d['split'];
    final token = split is Map ? split['ownerToken'] : null;
    return (
      order: ClientOrder.fromJson(d['order'] as Map<String, dynamic>),
      ownerToken: token is String && token.isNotEmpty ? token : null,
    );
  }

  /// Dados públicos de uma parte (GET /split/<code>); null se não existe/erro de formato.
  Future<ShareView?> shareView(String code) async {
    final c = _cleanCode(code);
    if (!_shareCode.hasMatch(c)) return null;
    final res = await _dio.get<Map<String, dynamic>>(
      '/split/$c',
      options: Options(validateStatus: (s) => s != null && s < 500),
    );
    final share = res.data?['share'];
    if (res.statusCode != 200 || share is! Map) return null;
    return ShareView.fromJson(share.cast<String, dynamic>());
  }

  /// Sessão de tokenização da Tuna pra pagar UMA parte com cartão. Nunca lança:
  /// erro = notFound | closed | alreadyPaid | inPayment | notTuna | cardsDisabled | unavailable.
  Future<({({String sessionId, String tokenUrl})? session, String? error})> shareSession(
      String code, String method) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/split/${_cleanCode(code)}/session',
        data: {'method': method},
        options: Options(validateStatus: (_) => true),
      );
      final d = res.data;
      final sessionId = d?['sessionId'];
      final tokenUrl = d?['tokenUrl'];
      if (res.statusCode == 200 && sessionId is String && sessionId.isNotEmpty && tokenUrl is String) {
        return (session: (sessionId: sessionId, tokenUrl: tokenUrl), error: null);
      }
      final err = d?['error'];
      final known = {'notFound', 'closed', 'alreadyPaid', 'inPayment', 'notTuna', 'cardsDisabled'};
      return (session: null, error: err is String && known.contains(err) && res.statusCode! < 500 ? err : 'unavailable');
    } catch (_) {
      return (session: null, error: 'unavailable');
    }
  }

  /// Paga UMA parte (POST /split/<code>/pay). Respostas 4xx viram `error`;
  /// timeout/rede PROPAGA (pode ter cobrado — quem chama trata como incerto).
  Future<SharePayResult> payShare(String code, Map<String, dynamic> body) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/split/${_cleanCode(code)}/pay',
      data: body,
      options: Options(
        receiveTimeout: const Duration(seconds: 60),
        validateStatus: (s) => s != null && s < 500,
      ),
    );
    final d = res.data ?? const <String, dynamic>{};
    final pix = d['pix'];
    return SharePayResult(
      status: (d['status'] as String?) ?? 'failed',
      error: d['error'] as String?,
      detail: d['detail'] as String?,
      pix: pix is Map && pix['payload'] is String
          ? (payload: pix['payload'] as String, qrImage: (pix['qrImage'] as String?) ?? '')
          : null,
      challenge: parseTunaChallenge(d['challenge']),
    );
  }

  /// Desfecho da cobrança da parte (paid | pending | failed); null em erro.
  Future<String?> shareStatus(String code) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/split/${_cleanCode(code)}/status',
        options: Options(
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
          validateStatus: (_) => true,
        ),
      );
      if (res.statusCode != 200) return null;
      final s = res.data?['status'];
      return s is String ? s : null;
    } catch (_) {
      return null;
    }
  }

  /// Quem abriu muda os valores/itens (`PATCH /split/order/<id>`). Erro:
  /// `forbidden` | `started` | a regra (`sum`, `min`…) | `unavailable`. Nunca lança.
  Future<({bool ok, String? error})> editSplit(
      String orderId, String ownerToken, List<Map<String, dynamic>> shares) async {
    try {
      final res = await _dio.patch<Map<String, dynamic>>(
        '/split/order/$orderId',
        data: {'ownerToken': ownerToken, 'shares': shares},
        options: Options(validateStatus: (_) => true),
      );
      if (res.statusCode == 200 && res.data?['ok'] == true) return (ok: true, error: null);
      final err = res.data?['error'];
      if (err is String) return (ok: false, error: err.startsWith('split_') ? err.substring(6) : err);
      return (ok: false, error: 'unavailable');
    } catch (_) {
      return (ok: false, error: 'unavailable');
    }
  }

  /// Converte a recusa "bar fechado" (`{error: "closed"}`) em
  /// [BarClosedException]; demais erros propagam como estão.
  Future<Response<Map<String, dynamic>>> _closedGuard(
      Future<Response<Map<String, dynamic>>> Function() call) async {
    try {
      return await call();
    } on DioException catch (e) {
      final body = e.response?.data;
      if (isClosedError(body)) {
        throw BarClosedException(body is Map ? body['nextOpenLabel'] as String? : null);
      }
      rethrow;
    }
  }

  /// Cancela um pedido ainda não pago (DELETE /orders?id=). Best-effort: usado
  /// ao editar (descarta o pedido antigo antes de recriar). Nunca lança.
  Future<bool> cancelOrder(String id) async {
    try {
      final res = await _dio.delete<Map<String, dynamic>>(
        '/orders',
        queryParameters: {'id': id},
      );
      return (res.data?['ok'] as bool?) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Chave pública (RSA) de cartão do PagBank — o app criptografa o cartão com
  /// ela antes de enviar. Null se indisponível.
  Future<String?> pagbankPublicKey() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>('/pagbank/public-key');
      return res.data?['publicKey'] as String?;
    } on DioException {
      return null;
    }
  }

  /// Abre sessão 3DS do PagBank pro pedido (débito). Nunca lança: 403 →
  /// 'debitDisabled'; qualquer outra falha → 'unavailable'.
  Future<({ThreeDsSession? session, String? error})> pagbankThreeDsSession(String orderId) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/pagbank/3ds-session',
        data: {'orderId': orderId},
        options: Options(validateStatus: (_) => true),
      );
      if (res.statusCode == 200 && res.data != null) {
        return (session: ThreeDsSession.fromJson(res.data!), error: null);
      }
      if (res.statusCode == 403) return (session: null, error: 'debitDisabled');
      return (session: null, error: 'unavailable');
    } catch (_) {
      return (session: null, error: 'unavailable');
    }
  }

  /// Abre a sessão de tokenização da Tuna pro pedido de cartão JÁ criado (a
  /// sessão é presa ao código do pedido). Nunca lança: 404 → 'orderNotFound',
  /// 409 → 'notChargeable', 403 → 'cardsDisabled'; qualquer outra falha →
  /// 'unavailable'. O `sessionId` nunca é logado.
  Future<({({String sessionId, String tokenUrl})? session, String? error})> tunaSession(String orderId) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/tuna/session',
        data: {'orderId': orderId},
        options: Options(validateStatus: (_) => true),
      );
      final d = res.data;
      final sessionId = d?['sessionId'];
      final tokenUrl = d?['tokenUrl'];
      if (res.statusCode == 200 && sessionId is String && sessionId.isNotEmpty && tokenUrl is String) {
        return (session: (sessionId: sessionId, tokenUrl: tokenUrl), error: null);
      }
      final error = switch (res.statusCode) {
        404 => 'orderNotFound',
        409 => 'notChargeable',
        403 => 'cardsDisabled',
        _ => 'unavailable',
      };
      return (session: null, error: error);
    } catch (_) {
      return (session: null, error: 'unavailable');
    }
  }

  /// Sessão da Tuna do APARELHO (cartões salvos): `/tuna/cards/session` com a
  /// chave secreta do aparelho. Com ela o app lista/apaga/vincula CVV/salva
  /// cartão direto na Tuna. Null em qualquer falha (nunca lança) — os cartões
  /// salvos somem e o cartão novo segue normal. Nunca logar a chave nem a sessão.
  Future<({String sessionId, String tokenUrl})?> tunaCardsSession(String deviceKey) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/tuna/cards/session',
        data: {'deviceKey': deviceKey},
        options: Options(
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
          validateStatus: (_) => true,
        ),
      );
      final d = res.data;
      final sessionId = d?['sessionId'];
      final tokenUrl = d?['tokenUrl'];
      if (res.statusCode == 200 && sessionId is String && sessionId.isNotEmpty && tokenUrl is String) {
        return (sessionId: sessionId, tokenUrl: tokenUrl);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Config do device fingerprint da Tuna (antifraude CyberSource). Timeout
  /// curto e nunca lança: qualquer falha → desligado (o pagamento segue sem).
  Future<TunaFingerprintConfig> tunaFingerprint() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/tuna/fingerprint',
        options: Options(
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
          validateStatus: (_) => true,
        ),
      ).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const TunaFingerprintConfig.disabled();
      return TunaFingerprintConfig.fromJson(res.data);
    } catch (_) {
      return const TunaFingerprintConfig.disabled();
    }
  }

  /// `gatewayMerchantId` do Google Pay da Tuna no modo atual
  /// (GET /tuna/wallet-config). Null em qualquer erro/timeout ou se o servidor
  /// não tiver a config — aí o Google Pay da Tuna não é oferecido.
  Future<String?> tunaGooglePayGatewayMerchantId() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/tuna/wallet-config',
        options: Options(
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
          validateStatus: (_) => true,
        ),
      ).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final gp = res.data?['googlePay'];
      if (gp is! Map) return null;
      final id = gp['gatewayMerchantId'];
      return id is String && id.trim().isNotEmpty ? id.trim() : null;
    } catch (_) {
      return null;
    }
  }

  /// URL da página HTML do 3DS (mesma base do Dio, segue o ambiente).
  String pagbankThreeDsPageUrl() {
    final base = _dio.options.baseUrl.isEmpty ? ApiConfig.baseUrl : _dio.options.baseUrl;
    return '${base.replaceFirst(RegExp(r'/+$'), '')}/pagbank/3ds';
  }

  /// Cria o pedido + cobra na carteira nativa (Google/Apple Pay) via Pagar.me.
  /// `walletType` = 'google_pay' | 'apple_pay'; `token` = tokenizationData.token.
  /// `orderId` = pedido JÁ criado pelo app (fluxo resiliente): aqui só cobramos.
  Future<({bool ok, String status, ClientOrder? order, String? detail})> createWalletOrder(
    String orderId,
    String walletType,
    String token, {
    String? deviceSessionId, // fingerprint da Tuna (só quando a carteira é Tuna)
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/orders/wallet',
      data: {
        'orderId': orderId,
        'walletType': walletType,
        'token': token,
        'deviceSessionId': ?deviceSessionId,
      },
      // Pagamento é lento (antifraude do Pagar.me + cold start do Neon). Timeout
      // curto (15s global) fazia o app desistir e mostrar falha com o pagamento
      // JÁ FEITO no backend. 60s dá folga pra pegar o "paid".
      options: Options(receiveTimeout: const Duration(seconds: 60)),
    );
    final d = res.data!;
    return (
      ok: (d['ok'] as bool?) ?? false,
      status: (d['status'] as String?) ?? 'failed',
      order: d['order'] == null ? null : ClientOrder.fromJson(d['order'] as Map<String, dynamic>),
      detail: d['detail'] as String?,
    );
  }

  /// Cria o pedido de cartão (crédito/débito) e devolve a URL do checkout
  /// hospedado da Pagar.me. O app abre a URL; a confirmação vem pelo polling.
  Future<({bool ok, String? checkoutUrl, ClientOrder? order})> createCardCheckout(
    Map<String, dynamic> order,
  ) async {
    final res = await _closedGuard(() => _dio.post<Map<String, dynamic>>('/orders/checkout', data: order));
    final d = res.data!;
    return (
      ok: (d['ok'] as bool?) ?? false,
      checkoutUrl: d['checkoutUrl'] as String?,
      order: d['order'] == null ? null : ClientOrder.fromJson(d['order'] as Map<String, dynamic>),
    );
  }

  /// Cobra o cartão via `card_token` (POST /orders/card) de um pedido JÁ criado
  /// (`orderId`). O app já tokenizou com a chave pública; aqui vai só o token.
  /// Retorna status (paid|pending|failed) para o backend ter respondido.
  ///
  /// Importante: em TIMEOUT/rede (sem resposta) a exceção **propaga** de
  /// propósito — a cobrança pode ter ido; quem chama manda pra tela de
  /// processamento (nunca "não aprovado"). Só uma resposta 200 com ok:false é
  /// recusa de fato.
  /// Tuna débito (3DS): `tuna.threeDs` = `{ code, referenceId, transactionId }`
  /// e `tuna.browser` (tela/idioma/fuso). Se o banco pedir desafio, a resposta
  /// vem `pending` com `challenge` (ver [TunaChallenge]).
  Future<({bool ok, String status, String? detail, ClientOrder? order, TunaChallenge? challenge})> createCardOrder(
    String orderId,
    String cardToken, {
    int installments = 1,
    required String method, // 'credit' | 'debit'
    Map<String, dynamic>? billing, // endereço de cobrança (antifraude Pagar.me)
    String? customerDocument, // CPF do pagador (o pedido não guarda o doc)
    String? authenticationId, // id do 3DS do PagBank (débito)
    Map<String, dynamic>? tuna, // Tuna: { sessionId, brand, deviceSessionId?, deviceKey?, threeDs?, browser? }
  }) async {
    final res = await _dio.post<Map<String, dynamic>>('/orders/card', data: {
      'orderId': orderId,
      'cardToken': cardToken,
      'installments': installments,
      'method': method,
      'billing': ?billing,
      'authenticationId': ?authenticationId,
      'tuna': ?tuna,
      if (customerDocument != null && customerDocument.isNotEmpty)
        'customerDocument': customerDocument,
      // Antifraude do Pagar.me + cold start do Neon deixam a cobrança lenta —
      // 60s pro app não desistir aos 15s e mostrar falha com o pgto já feito.
    }, options: Options(receiveTimeout: const Duration(seconds: 60)));
    final d = res.data!;
    return (
      ok: (d['ok'] as bool?) ?? false,
      status: (d['status'] as String?) ?? 'failed',
      detail: d['detail'] as String?,
      order: d['order'] == null ? null : ClientOrder.fromJson(d['order'] as Map<String, dynamic>),
      challenge: parseTunaChallenge(d['challenge']),
    );
  }

  /// Login real (POST /login). Lança `DioException` (401) se as credenciais
  /// forem inválidas. Só existem usuários ESTABLISHMENT e ADMIN.
  Future<({String token, String role, String name, String email, String? establishmentId, bool waiterModule})> login(
    String email,
    String password,
  ) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/login',
      data: {'email': email, 'password': password},
    );
    final d = res.data!;
    final u = d['user'] as Map<String, dynamic>;
    return (
      token: d['token'] as String,
      role: u['role'] as String, // ADMIN | ESTABLISHMENT
      name: u['name'] as String,
      email: u['email'] as String,
      establishmentId: u['establishmentId'] as String?,
      waiterModule: (u['waiterModule'] as bool?) ?? false,
    );
  }

  /// Situação da cobrança de cartão Tuna do pedido (GET /tuna/card-status):
  /// 'paid' | 'failed' | 'pending'. Null em erro/timeout (o polling tenta de novo).
  Future<String?> tunaCardStatus(String orderId) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/tuna/card-status',
        queryParameters: {'orderId': orderId},
        options: Options(
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
          validateStatus: (_) => true,
        ),
      );
      if (res.statusCode != 200) return null;
      final data = res.data;
      final s = data == null ? null : data['status'];
      return s is String ? s : null;
    } catch (_) {
      return null;
    }
  }

  /// Status dos pedidos guardados localmente (GET /orders?ids=...).
  Future<List<ClientOrder>> myOrders(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final res = await _dio.get<Map<String, dynamic>>(
      '/orders',
      queryParameters: {'ids': ids.join(',')},
    );
    return ((res.data!['orders'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .map(ClientOrder.fromJson)
        .toList();
  }

  /// Pedidos reais do estabelecimento logado (GET autenticado por token).
  Future<List<PanelOrder>> establishmentOrders(String token) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/establishment/orders',
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    return ((res.data!['orders'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .map(PanelOrder.fromJson)
        .toList();
  }

  /// Marca um pedido do estabelecimento como entregue.
  Future<void> deliverEstablishmentOrder(String token, String orderId) async {
    await _dio.post<Map<String, dynamic>>(
      '/establishment/orders',
      data: {'orderId': orderId},
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
  }

  /// Marca `qty` unidades de um item do pedido como prontas (bar → cozinha
  /// concluiu). `false` em 409 (já marcado/qty inválida) ou erro de rede.
  Future<bool> markItemReady(String token, String orderItemId, int qty) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/panel/order-items/$orderItemId/ready',
        data: {'qty': qty},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      return (res.data?['ok'] as bool?) ?? false;
    } on DioException {
      return false;
    }
  }

  /// Categorias do bar vindas na ÚLTIMA leitura do cardápio do estabelecimento
  /// (mesma resposta de [establishmentMenu] — evita uma segunda requisição).
  List<MenuCategory> get lastEstablishmentCategories => _lastEstablishmentCategories;

  /// Cardápio real do estabelecimento logado (e guarda as categorias do bar).
  Future<List<PanelMenuItem>> establishmentMenu(String token) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/establishment/menu',
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    _lastEstablishmentCategories = MenuCategory.listFromJson(res.data!['categories']);
    return ((res.data!['items'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .map(PanelMenuItem.fromJson)
        .toList();
  }

  /// Cria ou edita um item (id no payload = edição; sem id = novo).
  Future<PanelMenuItem> saveMenuItem(String token, Map<String, dynamic> payload) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/establishment/menu',
      data: payload,
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    return PanelMenuItem.fromJson(res.data!['item'] as Map<String, dynamic>);
  }

  /// Exclui um item do cardápio.
  Future<void> deleteMenuItem(String token, String id) async {
    await _dio.delete<Map<String, dynamic>>(
      '/establishment/menu',
      queryParameters: {'id': id},
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
  }

  /// Estado fiscal (modo/ambiente + notas dos pedidos pagos). A CONFIG fica só
  /// no painel web; aqui o app só vê/emite.
  /// Relatório para nota fiscal do período ("AAAA-MM-DD", inclusive) + links
  /// temporários (30 min) da planilha e do PDF.
  Future<InvoiceReportData> invoiceReport(
    String token, {
    required String from,
    required String to,
    String lang = 'pt',
  }) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/establishment/invoice-report',
      queryParameters: {'de': from, 'ate': to, 'lang': lang},
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    return InvoiceReportData.fromJson(res.data ?? const {});
  }

  /// Marca/desmarca "nota emitida" nos pedidos. Devolve quantos mudaram, ou -1
  /// se o servidor recusou.
  Future<int> markInvoiceIssued(String token, List<String> orderIds, bool issued) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/establishment/invoice-report',
        data: {'orderIds': orderIds, 'issued': issued},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      return ((res.data ?? const {})['count'] as num?)?.toInt() ?? 0;
    } on DioException {
      return -1;
    }
  }

  /// Conexões com IA do bar: endereço do conector, assistentes e histórico.
  Future<AiConnectionsData> aiConnections(String token) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/establishment/ai-connections',
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    return AiConnectionsData.fromJson(res.data ?? const {});
  }

  /// Desconecta um assistente. `false` se não achou (ou já desconectado).
  Future<bool> revokeAiConnection(String token, String connectionId) async {
    try {
      await _dio.post<Map<String, dynamic>>(
        '/establishment/ai-connections',
        data: {'connectionId': connectionId},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      return true;
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return false;
      rethrow;
    }
  }

  Future<FiscalData> fiscalData(String token) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/establishment/fiscal',
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    return FiscalData.fromJson(res.data ?? const {});
  }

  /// Emite/reemite a nota de um pedido manualmente. Erros de negócio (fiscal off,
  /// campos faltando) voltam no corpo com `ok:false`.
  Future<({bool ok, String? status, String? error})> emitFiscal(
      String token, String orderId) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/establishment/fiscal',
        data: {'orderId': orderId},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final d = res.data ?? const {};
      return (ok: d['ok'] == true, status: d['status'] as String?, error: d['error'] as String?);
    } on DioException catch (e) {
      final d = e.response?.data;
      final err = d is Map<String, dynamic> ? d['error'] as String? : null;
      return (ok: false, status: null, error: err);
    }
  }

  /// Ajuste de preço em massa. `dryRun:true` = preview (não grava). Devolve o
  /// mapa cru `{ changes: [...], applied: bool }`.
  Future<Map<String, dynamic>> bulkAdjustPrices(
      String token, Map<String, dynamic> payload) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/establishment/menu/bulk-adjust',
      data: payload,
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    return res.data ?? const {};
  }

  /// Envia a foto de um item pro Cloudinary e devolve a URL https.
  /// Fluxo seguro: pede a assinatura pro backend (o api_secret nunca vem pro
  /// app) e faz o upload do arquivo direto pra Cloudinary.
  Future<String> uploadMenuPhoto(String token, File file) async {
    final sig = await _dio.get<Map<String, dynamic>>(
      '/establishment/menu/photo-sign',
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    final s = sig.data!;
    final cloudName = s['cloudName'] as String;
    final form = FormData.fromMap({
      'file': await MultipartFile.fromFile(file.path, filename: file.uri.pathSegments.last),
      'api_key': s['apiKey'],
      'timestamp': '${s['timestamp']}',
      'folder': s['folder'],
      'signature': s['signature'],
    });
    // Dio separado: URL absoluta da Cloudinary, fora do baseUrl do backend.
    final res = await Dio().post<Map<String, dynamic>>(
      'https://api.cloudinary.com/v1_1/$cloudName/image/upload',
      data: form,
    );
    final url = res.data?['secure_url'] as String?;
    if (url == null) throw Exception('no-url');
    return url;
  }

  /// Slug do estabelecimento (p/ a URL do QR) + pontos de QR (mesas/guarda-sóis).
  Future<({String slug, List<QrSpot> spots})> establishmentQr(String token) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/establishment/qr',
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    final d = res.data!;
    final spots = ((d['spots'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .map(QrSpot.fromJson)
        .toList();
    return (slug: (d['slug'] as String?) ?? '', spots: spots);
  }

  Future<QrSpot> addQrSpot(String token, String label) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/establishment/qr',
      data: {'label': label},
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    return QrSpot.fromJson(res.data!['spot'] as Map<String, dynamic>);
  }

  Future<void> deleteQrSpot(String token, String id) async {
    await _dio.delete<Map<String, dynamic>>(
      '/establishment/qr',
      queryParameters: {'id': id},
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
  }

  /// Link temporário (30 min) da folha de displays de mesa (QR) — o mesmo
  /// layout do painel web, aberto no navegador do celular (imprimir / PDF).
  /// [CONTRACT] GET /establishment/qr-print-link?mesa=&lang= → `{url}`.
  /// `mesa` null = todas as mesas.
  Future<String> qrPrintLink(String token, {String? mesa, String lang = 'pt'}) async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/establishment/qr-print-link',
      queryParameters: {'lang': lang, 'mesa': ?mesa},
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    final url = r.data?['url'];
    if (url is! String || url.isEmpty) throw StateError('qr-print-link sem url');
    return url;
  }

  /// Cadastro de mesas/pontos EM LOTE ("Adicionar várias").
  /// [CONTRACT] POST /establishment/spots/batch `{labels}` →
  /// `{ok, created, skipped, spots}` — `skipped` = nomes que já existiam.
  Future<({int created, int skipped, List<String> spots})> addSpotsBatch(
      String token, List<String> labels) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/establishment/spots/batch',
      data: {'labels': labels},
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    final d = res.data ?? const <String, dynamic>{};
    if (d['ok'] != true) throw Exception('spots-batch-failed');
    return (
      created: (d['created'] as num?)?.toInt() ?? 0,
      skipped: (d['skipped'] as num?)?.toInt() ?? 0,
      spots: ((d['spots'] as List?) ?? const []).map((e) => '$e').toList(),
    );
  }

  /// Visão geral da plataforma (Admin) — alimenta Dashboard/Cadastros/Backlog.
  /// `month` ("YYYY-MM") filtra os totais pelo mês; sem ele, todo o período.
  Future<AdminOverview> adminOverview(String token, {String? month}) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/admin/overview',
      queryParameters: month == null ? null : {'month': month},
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    return AdminOverview.fromJson(res.data!);
  }

  /// Atualiza o fee (%) de um estabelecimento (Admin · Taxas).
  Future<void> saveFee(String token, String id, int pct) async {
    await _dio.post<Map<String, dynamic>>(
      '/admin/fee',
      data: {'id': id, 'pct': pct},
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
  }

  /// Troca a senha do estabelecimento logado. `ok=false` + `error` em falha
  /// ('currentWrong' = senha atual errada; 'invalid' = nova < 6).
  Future<({bool ok, String? error})> changePassword(
    String token,
    String current,
    String next,
  ) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/establishment/password',
        data: {'current': current, 'next': next},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      return (ok: (res.data?['ok'] as bool?) ?? false, error: res.data?['error'] as String?);
    } on DioException catch (e) {
      final data = e.response?.data;
      final err = data is Map ? data['error'] as String? : null;
      return (ok: false, error: err ?? 'network');
    }
  }

  /// Perfil atual do estabelecimento logado (Estab · Perfil). Inclui campos de
  /// texto E o `weeklyHours` estruturado (List de 7 dias × janelas {o,c}), por
  /// isso o retorno é dinâmico.
  Future<Map<String, dynamic>> establishmentProfile(String token) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/establishment/profile',
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    return res.data ?? const {};
  }

  /// Salva o perfil do estabelecimento.
  Future<void> saveEstablishmentProfile(String token, Map<String, dynamic> payload) async {
    await _dio.post<Map<String, dynamic>>(
      '/establishment/profile',
      data: payload,
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
  }

  /// Liga/desliga o botão de entrega (módulo do garçom) do estabelecimento
  /// logado (POST /establishment/waiter-module `{enabled}` → `{ok, enabled}`).
  /// Devolve o valor confirmado pelo servidor; lança em erro (a tela reverte).
  Future<bool> setWaiterModule(String token, bool enabled) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/establishment/waiter-module',
      data: {'enabled': enabled},
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    final d = res.data;
    if (d == null || d['ok'] != true) {
      throw StateError((d?['error'] as String?) ?? 'waiter-module falhou');
    }
    return (d['enabled'] as bool?) ?? enabled;
  }

  /// Gateway de cada método do bar logado + opções (GET /establishment/payments).
  Future<PaymentRouting> paymentRouting(String token) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/establishment/payments',
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    final d = res.data;
    if (d == null || d['ok'] != true) throw StateError((d?['error'] as String?) ?? 'payments falhou');
    return PaymentRouting.fromJson(d);
  }

  /// Salva o gateway de cada método (POST /establishment/payments). Devolve os
  /// valores EFETIVOS (o servidor troca escolhas que não podem cobrar). Lança em erro.
  Future<Map<String, String>> savePaymentRouting(String token, Map<String, String> routing) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/establishment/payments',
      data: {'routing': routing},
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    final d = res.data;
    if (d == null || d['ok'] != true) throw StateError((d?['error'] as String?) ?? 'payments falhou');
    return {for (final e in ((d['routing'] as Map?) ?? const {}).entries) e.key.toString(): (e.value ?? '').toString()};
  }

  /// Configuração da cozinha do bar logado (GET /establishment/kitchen):
  /// horário + categorias que são comida.
  Future<KitchenConfig> establishmentKitchen(String token) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/establishment/kitchen',
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    return KitchenConfig.fromJson(res.data ?? const {});
  }

  /// Salva a configuração da cozinha (POST /establishment/kitchen). Lança em
  /// falha (quem chama desfaz a mudança na tela).
  Future<void> saveEstablishmentKitchen(String token, KitchenConfig cfg) async {
    await _dio.post<Map<String, dynamic>>(
      '/establishment/kitchen',
      data: cfg.toJson(),
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
  }

  /// Rastreio por mesa de um dia (GET /establishment/tracking?day=YYYY-MM-DD).
  Future<List<TrackedTable>> establishmentTracking(String token, String day) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/establishment/tracking',
      queryParameters: {'day': day},
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    return ((res.data!['tables'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .map(TrackedTable.fromJson)
        .toList();
  }

  /// Detalhe de UMA mesa de um dia — pedidos pagos agrupados por cliente
  /// (GET /establishment/tracking/table?day=YYYY-MM-DD&label=...).
  Future<TableDetail> establishmentTableDetail(String token, String day, String label) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/establishment/tracking/table',
      queryParameters: {'day': day, 'label': label},
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    return TableDetail.fromJson(res.data ?? const {});
  }

  /// Cria (sem id) ou edita (com id) um estabelecimento (Admin · Cadastros).
  Future<void> saveEstablishment(String token, Map<String, dynamic> payload) async {
    await _dio.post<Map<String, dynamic>>(
      '/admin/establishments',
      data: payload,
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
  }

  /// Buscas dos visitantes por dimensão (Admin · Buscas).
  Future<AdminSearches> adminSearches(String token) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/admin/searches',
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    return AdminSearches.fromJson(res.data!);
  }

  /// Repasse de débito (Pix) por bar, por período (Admin · Repasse Débito).
  /// `period` = 'hoje' | '7d' | '30d' | 'tudo'.
  Future<List<DebitPayoutRow>> adminDebitPayout(String token, String period) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/admin/debit-payout',
      queryParameters: {'period': period},
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    return ((res.data!['rows'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .map(DebitPayoutRow.fromJson)
        .toList();
  }

  /// Ambiente (TEST/PRODUCTION) de cada gateway (Admin · Pagamentos).
  Future<({String pagbank, String pagarme})> adminPaymentModes(String token) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/admin/payment-mode',
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    final d = res.data!;
    return (
      pagbank: (d['pagbankMode'] as String?) ?? 'TEST',
      pagarme: (d['pagarmeMode'] as String?) ?? 'PRODUCTION',
    );
  }

  /// Troca o ambiente de um gateway. `gateway` = 'pagbank' | 'pagarme';
  /// `mode` = 'TEST' | 'PRODUCTION'. Devolve o modo efetivo salvo no servidor.
  Future<String> setPaymentMode(String token, String gateway, String mode) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/admin/payment-mode',
      data: {'gateway': gateway, 'mode': mode},
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    return (res.data?['mode'] as String?) ?? mode;
  }

  /// Fila do garçom agrupada por pedido (GET /waiter/orders).
  Future<List<WaiterOrder>> waiterOrders(String token) async {
    final res = await _dio.get<Map<String, dynamic>>('/waiter/orders',
        options: Options(headers: {'Authorization': 'Bearer $token'}));
    return ((res.data!['orders'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .map(WaiterOrder.fromJson)
        .toList();
  }

  /// Entrega em LOTE de um pedido (POST /waiter/orders/:orderId/deliver): vários
  /// itens de uma vez, com um código só (os 4 últimos do telefone do cliente).
  /// Retorna sucesso, erro específico (code/qty/notfound) e se o pedido fechou.
  Future<({bool ok, String? error, bool orderDone})> waiterDeliverOrder(
      String token, String orderId, List<({String orderItemId, int qty})> items, String code) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/waiter/orders/$orderId/deliver',
        data: {
          'code': code,
          'items': items.map((i) => {'orderItemId': i.orderItemId, 'qty': i.qty}).toList(),
        },
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final d = res.data!;
      return (ok: (d['ok'] as bool?) ?? false, error: null, orderDone: (d['orderDone'] as bool?) ?? false);
    } on DioException catch (e) {
      final err = (e.response?.data is Map) ? (e.response!.data['error'] as String?) : null;
      return (ok: false, error: err ?? 'erro', orderDone: false);
    }
  }

  /// Cliente chama o garçom até a mesa. Retorna true se o backend aceitou.
  Future<bool> callWaiter({
    required String establishmentId,
    required String locationLabel,
    String? clientId,
    String? orderId,
    String reason = 'PAYMENT',
  }) async {
    final res = await _dio.post<Map<String, dynamic>>('/waiter/call', data: {
      'establishmentId': establishmentId,
      'locationLabel': locationLabel,
      'clientId': ?clientId,
      'orderId': ?orderId,
      'reason': reason,
    });
    return res.data?['ok'] == true;
  }

  /// Chamados PENDING do bar do garçom.
  Future<List<HelpCall>> waiterCalls(String token) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/waiter/calls',
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    final list = (res.data?['calls'] as List?) ?? const [];
    return list.map((e) => HelpCall.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// Garçom marca o chamado como atendido.
  Future<void> handleWaiterCall(String token, String id) async {
    await _dio.post<Map<String, dynamic>>(
      '/waiter/calls/$id/handle',
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
  }

  /// Registra o token FCM do garçom (bearer) pra receber push.
  Future<void> registerDeviceWaiter(String token, String fcmToken) async {
    await _dio.post<Map<String, dynamic>>(
      '/devices',
      data: {'token': fcmToken},
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
  }

  /// Garçons do estabelecimento (com stats de entrega). GET /panel/waiters.
  Future<List<PanelWaiter>> panelWaiters(String token) async {
    final res = await _dio.get<Map<String, dynamic>>('/panel/waiters',
        options: Options(headers: {'Authorization': 'Bearer $token'}));
    return ((res.data!['waiters'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .map(PanelWaiter.fromJson)
        .toList();
  }

  /// Cria/edita um garçom (POST /panel/waiters; com `id` = editar).
  Future<void> panelUpsertWaiter(String token, Map<String, dynamic> payload) async {
    await _dio.post<Map<String, dynamic>>('/panel/waiters',
        data: payload, options: Options(headers: {'Authorization': 'Bearer $token'}));
  }

  /// Remove um garçom (DELETE /panel/waiters?id=...).
  Future<void> panelDeleteWaiter(String token, String id) async {
    await _dio.delete<Map<String, dynamic>>('/panel/waiters',
        queryParameters: {'id': id}, options: Options(headers: {'Authorization': 'Bearer $token'}));
  }
}

/// Chamado de garçom (cliente pediu ajuda/pagamento na mesa).
class HelpCall {
  final String id;
  final String locationLabel;
  final String reason;
  final String? orderId;
  const HelpCall({required this.id, required this.locationLabel, required this.reason, this.orderId});
  factory HelpCall.fromJson(Map<String, dynamic> j) => HelpCall(
        id: j['id'] as String,
        locationLabel: (j['locationLabel'] as String?) ?? '',
        reason: (j['reason'] as String?) ?? 'PAYMENT',
        orderId: j['orderId'] as String?,
      );
}

final publicApiProvider = Provider((ref) => PublicApi(ref.watch(apiClientProvider)));

/// Garçom do estabelecimento (painel): identidade + total de entregas/produtos.
class PanelWaiter {
  final String id, name, user;
  final int deliveries, products;
  const PanelWaiter({
    required this.id,
    required this.name,
    required this.user,
    this.deliveries = 0,
    this.products = 0,
  });
  factory PanelWaiter.fromJson(Map<String, dynamic> j) => PanelWaiter(
        id: (j['id'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        user: (j['user'] as String?) ?? '',
        deliveries: (j['deliveries'] as num?)?.toInt() ?? 0,
        products: (j['products'] as num?)?.toInt() ?? 0,
      );
}

/// Garçons do estabelecimento logado (com stats). autoDispose: refaz o fetch ao
/// reentrar; invalide após criar/editar/excluir.
final estabWaitersProvider = FutureProvider.autoDispose<List<PanelWaiter>>((ref) async {
  final token = ref.watch(authProvider).token;
  if (token == null) return const [];
  return ref.watch(publicApiProvider).panelWaiters(token);
});

/// Mesa/guarda-sol que veio do QR (`?local=...`). Null quando o cliente entrou
/// sem QR (home/busca) — nesse caso o checkout pergunta a mesa antes de fechar.
class SelectedLocal extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? local) => state = local;
}

final selectedLocalProvider = NotifierProvider<SelectedLocal, String?>(SelectedLocal.new);

/// Slug do estabelecimento que o cliente abriu (setado ao tocar num card).
/// O cardápio e o checkout usam este slug para carregar/atribuir ao bar certo.
class SelectedSlug extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? slug) {
    // Trocou de bar → some a mesa antiga (evita usar a mesa de outro bar).
    if (slug != state) ref.read(selectedLocalProvider.notifier).set(null);
    state = slug;
  }
}

final selectedSlugProvider = NotifierProvider<SelectedSlug, String?>(SelectedSlug.new);

/// Estabelecimentos — cache stale-while-revalidate: ao reabrir, mostra o último
/// resultado NA HORA (sem esqueleto) e revalida em segundo plano. 1ª vez (sem
/// cache) mostra carregamento; erro na revalidação mantém o cache (stale).
class _EstablishmentsCache extends AsyncNotifier<List<Establishment>> {
  static const _key = 'cache_establishments_v1';

  @override
  Future<List<Establishment>> build() async {
    final prefs = ref.read(sharedPrefsProvider);
    final cached = prefs.getString(_key);
    if (cached != null) {
      Future.microtask(_revalidate); // atualiza em segundo plano
      try {
        return _parse(cached);
      } catch (_) {/* cache corrompido → cai no fetch normal */}
    }
    return _fetch();
  }

  List<Establishment> _parse(String json) => (jsonDecode(json) as List)
      .cast<Map<String, dynamic>>()
      .map(Establishment.fromJson)
      .toList();

  Future<List<Establishment>> _fetch() async {
    final raw = await ref.read(publicApiProvider).establishmentsRaw();
    ref.read(sharedPrefsProvider).setString(_key, jsonEncode(raw));
    return raw.map(Establishment.fromJson).toList();
  }

  Future<void> _revalidate() async {
    try {
      state = AsyncData(await _fetch());
    } catch (_) {/* mantém o cache mostrado (stale) */}
  }
}

final establishmentsProvider =
    AsyncNotifierProvider<_EstablishmentsCache, List<Establishment>>(_EstablishmentsCache.new);

/// Status "aberto agora" de um bar (null = indisponível → usar a lista).
/// Deriva do [menuDataProvider]: o MESMO GET /{slug} traz cardápio, cozinha e
/// horário do bar. O cardápio recarrega esse dado ao abrir e o checkout antes
/// de cobrar, então o status não fica velho.
final barOpenStatusProvider =
    FutureProvider.autoDispose.family<BarOpenStatus?, String>((ref, slug) async {
  try {
    return (await ref.watch(menuDataProvider(slug).future)).open;
  } catch (_) {
    return null;
  }
});

/// Cardápio de um estabelecimento — dados reais da API. Erros propagam.
final menuDataProvider = FutureProvider.family<MenuData, String>((ref, slug) async {
  return ref.watch(publicApiProvider).menuData(slug);
});

/// Gateways do bar logado (tela Config do estabelecimento).
final paymentRoutingProvider = FutureProvider.autoDispose<PaymentRouting>((ref) async {
  final token = ref.watch(authProvider).token;
  if (token == null) throw StateError('sem sessão');
  return ref.watch(publicApiProvider).paymentRouting(token);
});

/// Só os itens do cardápio (derivado de [menuDataProvider] — mesma requisição).
final menuProvider = FutureProvider.family<List<MenuItem>, String>((ref, slug) async {
  return (await ref.watch(menuDataProvider(slug).future)).items;
});

/// Categorias do bar (ordem do painel) — da mesma resposta do cardápio. Mantém
/// as anteriores durante a recarga (`.value`).
final menuCategoriesProvider = Provider.family<List<MenuCategory>, String>((ref, slug) {
  return ref.watch(menuDataProvider(slug)).value?.categories ?? const [];
});

/// Situação da cozinha do bar. Enquanto carrega/erro: aberta (o servidor é
/// quem barra de verdade).
final kitchenStatusProvider = Provider.family<KitchenStatus, String>((ref, slug) {
  return ref.watch(menuDataProvider(slug)).asData?.value.kitchen ?? KitchenStatus.open;
});

/// Configuração da cozinha do bar logado (Estab · Perfil).
final establishmentKitchenProvider = FutureProvider.autoDispose<KitchenConfig>((ref) async {
  final token = ref.watch(authProvider).token;
  if (token == null) throw StateError('sem sessão');
  return ref.watch(publicApiProvider).establishmentKitchen(token);
});

/// Ofertas do dia — cache stale-while-revalidate (mesmo padrão dos estabelecimentos).
class _OffersCache extends AsyncNotifier<List<Offer>> {
  static const _key = 'cache_offers_v1';

  @override
  Future<List<Offer>> build() async {
    final prefs = ref.read(sharedPrefsProvider);
    final cached = prefs.getString(_key);
    if (cached != null) {
      Future.microtask(_revalidate);
      try {
        return _parse(cached);
      } catch (_) {/* cache corrompido → fetch normal */}
    }
    return _fetch();
  }

  List<Offer> _parse(String json) =>
      (jsonDecode(json) as List).cast<Map<String, dynamic>>().map(Offer.fromJson).toList();

  Future<List<Offer>> _fetch() async {
    final raw = await ref.read(publicApiProvider).offersRaw();
    ref.read(sharedPrefsProvider).setString(_key, jsonEncode(raw));
    return raw.map(Offer.fromJson).toList();
  }

  Future<void> _revalidate() async {
    try {
      state = AsyncData(await _fetch());
    } catch (_) {/* mantém stale */}
  }
}

final offersProvider = AsyncNotifierProvider<_OffersCache, List<Offer>>(_OffersCache.new);

/// Pedidos reais do estabelecimento logado (usa o token do login). Sem token,
/// lista vazia. Erros propagam para a tela mostrar estado de erro/retry.
final establishmentOrdersProvider = FutureProvider<List<PanelOrder>>((ref) async {
  final token = ref.watch(authProvider).token;
  if (token == null) return const <PanelOrder>[];
  return ref.watch(publicApiProvider).establishmentOrders(token);
});

/// Cardápio real do estabelecimento logado.
final establishmentMenuProvider = FutureProvider<List<PanelMenuItem>>((ref) async {
  final token = ref.watch(authProvider).token;
  if (token == null) return const <PanelMenuItem>[];
  return ref.watch(publicApiProvider).establishmentMenu(token);
});

/// Categorias/subcategorias do bar (ordem do painel), da mesma leitura do
/// cardápio: recalcula sempre que [establishmentMenuProvider] recarrega.
final establishmentCategoriesProvider = Provider<List<MenuCategory>>((ref) {
  ref.watch(establishmentMenuProvider);
  return ref.read(publicApiProvider).lastEstablishmentCategories;
});

/// Estado fiscal do estabelecimento logado (modo/ambiente + notas). Vazio sem token.
final fiscalDataProvider = FutureProvider<FiscalData>((ref) async {
  final token = ref.watch(authProvider).token;
  if (token == null) return const FiscalData(mode: 'OFF', env: 'HOMOLOGACAO', rows: []);
  return ref.watch(publicApiProvider).fiscalData(token);
});

/// Pontos de QR (+ slug) do estabelecimento logado.
final establishmentQrProvider =
    FutureProvider<({String slug, List<QrSpot> spots})>((ref) async {
  final token = ref.watch(authProvider).token;
  if (token == null) return (slug: '', spots: const <QrSpot>[]);
  return ref.watch(publicApiProvider).establishmentQr(token);
});

/// Visão geral da plataforma (Admin). Null sem token.
final adminOverviewProvider = FutureProvider<AdminOverview?>((ref) async {
  final token = ref.watch(authProvider).token;
  if (token == null) return null;
  return ref.watch(publicApiProvider).adminOverview(token);
});

/// Mês selecionado no Dashboard/Faturamento do admin ("YYYY-MM", BRT).
class AdminMonth extends Notifier<String> {
  @override
  String build() => ymOf(DateTime.now());
  void set(String ym) => state = ym;
}

final adminMonthProvider = NotifierProvider<AdminMonth, String>(AdminMonth.new);

/// Visão geral filtrada pelo mês selecionado (Dashboard/Faturamento).
final adminMonthOverviewProvider = FutureProvider<AdminOverview?>((ref) async {
  final token = ref.watch(authProvider).token;
  if (token == null) return null;
  final month = ref.watch(adminMonthProvider);
  return ref.watch(publicApiProvider).adminOverview(token, month: month);
});

/// Buscas dos visitantes por dimensão (Admin). Null sem token.
final adminSearchesProvider = FutureProvider<AdminSearches?>((ref) async {
  final token = ref.watch(authProvider).token;
  if (token == null) return null;
  return ref.watch(publicApiProvider).adminSearches(token);
});

/// Repasse de débito por período (Admin). family: 'hoje' | '7d' | '30d' | 'tudo'.
final adminDebitPayoutProvider =
    FutureProvider.family<List<DebitPayoutRow>, String>((ref, period) async {
  final token = ref.watch(authProvider).token;
  if (token == null) return const <DebitPayoutRow>[];
  return ref.watch(publicApiProvider).adminDebitPayout(token, period);
});

/// Ambiente (TEST/PRODUCTION) de cada gateway (Admin · Pagamentos).
final adminPaymentModesProvider =
    FutureProvider<({String pagbank, String pagarme})>((ref) async {
  final token = ref.watch(authProvider).token;
  if (token == null) return (pagbank: 'TEST', pagarme: 'PRODUCTION');
  return ref.watch(publicApiProvider).adminPaymentModes(token);
});

/// Perfil do estabelecimento logado (Estab · Perfil).
final establishmentProfileProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  final token = ref.watch(authProvider).token;
  if (token == null) return const {};
  return ref.watch(publicApiProvider).establishmentProfile(token);
});
