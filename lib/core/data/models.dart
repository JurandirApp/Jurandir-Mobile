import 'min_order.dart';
import 'open_status.dart';
import '../../l10n/i18n.dart';

// Modelos de domínio do app (lado do cliente).
//
// Por ora populados pelo seed de demonstração do design (seed_data.dart);
// depois virão da API pública (/api/public/...).

class Establishment {
  final String id;
  final String? slug;
  final String name;
  final String location;
  final String cuisine;
  final int orders;
  final double rating;
  final bool open;
  final double platformFeePct; // comissão da plataforma (%)
  final double serviceFeePct; // taxa de serviço do bar (%)
  final double? lat; // coordenadas geocodificadas (null = sem geocode)
  final double? lng;
  final String? logo; // imagem quadrada do bar
  final String? cover; // capa (paisagem)
  final bool walletPay; // aceita Apple/Google Pay (crédito via Pagar.me)
  /// Gateway por método (pix/credit/debit/applePay/googlePay → "PAGARME", "PAGBANK"…).
  final Map<String, String> gateways;
  /// Consumo mínimo por pedido (null = desligado) — aviso/bloqueio no cardápio.
  final MinOrder? minOrder;
  /// Bar aceita cupom diário de parceiro (mostra "Tenho um cupom" no checkout).
  final bool coupon;
  /// Aberto AGORA pelo horário de funcionamento (servidor calcula). Servidor
  /// antigo não manda → assume aberto (comportamento anterior).
  final bool openNow;
  /// Texto pronto do próximo horário (ex.: "Abre hoje às 18:00"). Opcional.
  final String? nextOpenLabel;
  /// Categorias da Home que o bar tem no cardápio ("beers", "portions"…).
  /// Servidor antigo não manda → vazio.
  final List<String> kinds;

  const Establishment({
    required this.id,
    this.slug,
    required this.name,
    required this.location,
    required this.cuisine,
    required this.orders,
    required this.rating,
    required this.open,
    this.platformFeePct = 8,
    this.serviceFeePct = 10,
    this.lat,
    this.lng,
    this.logo,
    this.cover,
    this.walletPay = false,
    this.gateways = const {},
    this.minOrder,
    this.coupon = false,
    this.openNow = true,
    this.nextOpenLabel,
    this.kinds = const [],
  });

  /// Aceita pedido agora: ativo (`open`) E dentro do horário (`openNow`).
  bool get isOpenNow => open && openNow;

  /// Status pronto pro banner/checkout (a partir dos dados da lista).
  BarOpenStatus get openStatus => BarOpenStatus(openNow: isOpenNow, nextOpenLabel: nextOpenLabel);

  /// Texto do aviso de fechado: "Fechado agora · Abre hoje às 18:00" (ou só
  /// "Fechado agora" sem previsão). Null quando está aberto.
  String? get closedLabel => closedLabelFor(openNow: isOpenNow, nextOpenLabel: nextOpenLabel);

  /// Gateway configurado pro método. Sem info do backend assume Pagar.me (o
  /// comportamento antigo do app).
  String gatewayFor(String method) => gateways[method] ?? 'PAGARME';

  /// Gateway da carteira ([wallet] = 'apple_pay' | 'google_pay'). O cliente
  /// escolhe Crédito|Débito ANTES de abrir a carteira, então o débito pode ir
  /// pra outro gateway (`applePayDebit`/`googlePayDebit` do servidor).
  String walletGateway(String wallet, {required bool debit}) {
    final key = wallet == 'apple_pay' ? 'applePay' : 'googlePay';
    if (debit) {
      final d = gateways['${key}Debit'];
      if (d != null && d.isNotEmpty) return d;
    }
    return gatewayFor(key);
  }

  /// A carteira aceita débito? Só quando o servidor manda o gateway do débito
  /// dela (ele só manda se der pra cobrar — hoje só Tuna faz débito de carteira).
  bool walletAllowsDebit(String wallet) =>
      gateways[wallet == 'apple_pay' ? 'applePayDebit' : 'googlePayDebit'] == 'TUNA';

  /// Melhor imagem pro thumb do card: logo (quadrada) → capa → nada.
  String? get imageUrl {
    if (logo != null && logo!.isNotEmpty) return logo;
    if (cover != null && cover!.isNotEmpty) return cover;
    return null;
  }

  factory Establishment.fromJson(Map<String, dynamic> j) => Establishment(
    id: j['id'] as String,
    slug: j['slug'] as String?,
    name: j['name'] as String,
    location: (j['location'] as String?) ?? '',
    cuisine: (j['cuisine'] as String?) ?? '',
    orders: (j['orders'] as int?) ?? 0,
    rating: (j['rating'] as num?)?.toDouble() ?? 0,
    open: (j['open'] as bool?) ?? true,
    platformFeePct: (j['platformFeePct'] as num?)?.toDouble() ?? 8,
    serviceFeePct: (j['serviceFeePct'] as num?)?.toDouble() ?? 10,
    lat: (j['lat'] as num?)?.toDouble(),
    lng: (j['lng'] as num?)?.toDouble(),
    logo: j['logo'] as String?,
    cover: j['cover'] as String?,
    walletPay: (j['walletPay'] as bool?) ?? false,
    gateways: ((j['gateways'] as Map?) ?? const {})
        .map((k, v) => MapEntry(k.toString(), v.toString())),
    minOrder: MinOrder.fromJson(j['minOrder']),
    coupon: (j['coupon'] as bool?) ?? false,
    openNow: (j['openNow'] as bool?) ?? true,
    nextOpenLabel: j['nextOpenLabel'] as String?,
    kinds: [for (final k in (j['kinds'] as List?) ?? const []) k.toString()],
  );
}

/// Opção de um grupo de adicionais (ex.: "Bacon +R$3").
class MenuOption {
  final String id;
  final String name;
  final double priceDelta;

  const MenuOption({required this.id, required this.name, required this.priceDelta});

  factory MenuOption.fromJson(Map<String, dynamic> j) => MenuOption(
        id: (j['id'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        priceDelta: (j['priceDelta'] as num?)?.toDouble() ?? 0,
      );
}

/// Grupo de adicionais/opções de um item (ex.: "Tamanho", "Ponto da carne").
class MenuOptionGroup {
  final String id;
  final String name;
  final bool required;
  final int minSelect;
  final int maxSelect;
  final List<MenuOption> options;

  const MenuOptionGroup({
    required this.id,
    required this.name,
    required this.required,
    required this.minSelect,
    required this.maxSelect,
    required this.options,
  });

  /// Escolha única (radio) quando só cabe 1; senão é múltipla (checkbox).
  bool get single => maxSelect <= 1;

  /// Mínimo efetivo de escolhas: obrigatório exige ao menos 1.
  int get minRequired => required ? (minSelect > 0 ? minSelect : 1) : minSelect;

  factory MenuOptionGroup.fromJson(Map<String, dynamic> j) => MenuOptionGroup(
        id: (j['id'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        required: (j['required'] as bool?) ?? false,
        minSelect: (j['minSelect'] as num?)?.toInt() ?? 0,
        maxSelect: (j['maxSelect'] as num?)?.toInt() ?? 1,
        options: ((j['options'] as List?) ?? const [])
            .cast<Map<String, dynamic>>()
            .map(MenuOption.fromJson)
            .toList(),
      );
}

class MenuItem {
  final int id;
  final String? dbId; // API (cuid do item no Neon) — usado ao criar pedido
  final String name;
  final String desc;
  final double price;
  final double? oldPrice;
  final String category;
  final String subcategory; // vazio em servidor/seed antigo
  final String? photoId; // seed (Unsplash)
  final String? photo; // API (URL direta)
  final List<MenuOptionGroup> groups; // adicionais/opções (vazio = sem)
  /// Item de cozinha (comida): indisponível com a cozinha fechada. Servidor
  /// antigo não manda → false (nunca bloqueia).
  final bool kitchen;

  const MenuItem({
    required this.id,
    this.dbId,
    required this.name,
    required this.desc,
    required this.price,
    this.oldPrice,
    this.photoId,
    this.photo,
    required this.category,
    this.subcategory = '',
    this.groups = const [],
    this.kitchen = false,
  });

  String get photoUrl =>
      photo ??
      (photoId == null
          ? ''
          : 'https://images.unsplash.com/$photoId?auto=format&fit=crop&w=400&q=70');

  bool get hasOffer => oldPrice != null && oldPrice! > price;
  bool get hasGroups => groups.isNotEmpty;

  factory MenuItem.fromJson(Map<String, dynamic> j) => MenuItem(
    id: j['id'] as int,
    dbId: j['dbId'] as String?,
    name: j['name'] as String,
    desc: (j['desc'] as String?) ?? '',
    price: (j['price'] as num).toDouble(),
    oldPrice: j['old'] == null ? null : (j['old'] as num).toDouble(),
    category: (j['cat'] as String?) ?? '',
    subcategory: (j['sub'] as String?) ?? '',
    photo: j['photo'] as String?,
    groups: ((j['groups'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .map(MenuOptionGroup.fromJson)
        .toList(),
    kitchen: j['kitchen'] == true,
  );
}

/// Uma categoria do cardápio do bar com suas subcategorias, na ordem definida no
/// painel (vem em `categories` da API). Só as que têm item.
class MenuCategory {
  final String name;
  final List<String> subs;

  const MenuCategory({required this.name, this.subs = const []});

  static List<MenuCategory> listFromJson(Object? j) => [
        for (final c in (j is List ? j : const []))
          if (c is Map && c['name'] is String)
            MenuCategory(
              name: c['name'] as String,
              subs: [for (final s in (c['subs'] as List?) ?? const []) s.toString()],
            ),
      ];
}

/// Uma oferta da Home ("Ofertas do dia"): o item em promoção + o bar dele
/// (slug/nome), pra abrir o cardápio certo ao tocar.
class Offer {
  final MenuItem item;
  final String estSlug;
  final String estName;

  const Offer({required this.item, required this.estSlug, required this.estName});

  factory Offer.fromJson(Map<String, dynamic> j) => Offer(
        item: MenuItem.fromJson(j),
        estSlug: (j['estSlug'] as String?) ?? '',
        estName: (j['estName'] as String?) ?? '',
      );
}

/// Pedido do cliente (retorno de `/api/public/orders`). `dbId` = id do pedido no
/// Neon, guardado localmente para acompanhar o status.
class ClientOrderItem {
  final String name;
  final int qty;
  final double price;
  final List<String> options; // adicionais escolhidos (nomes)
  final int ready; // qtd já marcada pronta pelo bar
  final int outForDelivery; // qtd já saiu pra entrega (com o garçom)
  final int delivered; // qtd já entregue ao cliente

  const ClientOrderItem({
    required this.name,
    required this.qty,
    required this.price,
    this.options = const [],
    this.ready = 0,
    this.outForDelivery = 0,
    this.delivered = 0,
  });

  /// Resumo textual da distribuição de status desta linha, ex. "3 entregues ·
  /// 2 a caminho · 1 preparando". Se tudo está no mesmo balde, mostra só esse.
  String get statusLabel {
    final preparing = qty - (ready + outForDelivery + delivered);
    final parts = <String>[
      if (delivered > 0) trn('data.stDelivered', delivered),
      if (outForDelivery > 0) tr('data.stOnTheWay', {'n': outForDelivery}),
      if (ready > 0) trn('data.stReady', ready),
      if (preparing > 0) tr('data.stPreparing', {'n': preparing}),
    ];
    return parts.join(' · ');
  }

  factory ClientOrderItem.fromJson(Map<String, dynamic> j) => ClientOrderItem(
    name: j['name'] as String,
    qty: (j['qty'] as num).toInt(),
    price: (j['price'] as num).toDouble(),
    options: ((j['options'] as List?) ?? const []).map((e) => e.toString()).toList(),
    ready: (j['ready'] as num?)?.toInt() ?? 0,
    outForDelivery: (j['outForDelivery'] as num?)?.toInt() ?? 0,
    delivered: (j['delivered'] as num?)?.toInt() ?? 0,
  );
}

/// Uma parte da conta dividida: valor, se já foi paga, e o Pix daquela pessoa.
class ClientShare {
  final double amount;
  final bool paid;
  final String? pixPayload;
  final String? pixQrImage;

  /// Conta dividida com link (`/pagar/<code>`); null na divisão antiga por Pix.
  final String? code;
  final String? label;

  /// Alguém está pagando esta parte agora (trava ativa no servidor).
  final bool inPayment;

  /// Modo por item: unidades de cada item do pedido nesta parte.
  final List<({int itemIndex, int units})>? items;

  const ClientShare({
    required this.amount,
    required this.paid,
    this.pixPayload,
    this.pixQrImage,
    this.code,
    this.label,
    this.inPayment = false,
    this.items,
  });

  factory ClientShare.fromJson(Map<String, dynamic> j) => ClientShare(
    amount: (j['amount'] as num?)?.toDouble() ?? 0,
    paid: (j['paid'] as bool?) ?? false,
    pixPayload: (j['pixPayload'] as String?)?.isNotEmpty == true ? j['pixPayload'] as String : null,
    pixQrImage: (j['pixQrImage'] as String?)?.isNotEmpty == true ? j['pixQrImage'] as String : null,
    code: (j['code'] as String?)?.isNotEmpty == true ? j['code'] as String : null,
    label: (j['label'] as String?)?.trim().isNotEmpty == true ? j['label'] as String : null,
    inPayment: j['inPayment'] == true,
    items: _shareItems(j['items']),
  );
}

List<({int itemIndex, int units})>? _shareItems(Object? raw) {
  if (raw is! List) return null;
  final list = [
    for (final u in raw)
      if (u is Map && u['itemIndex'] is int && u['units'] is int)
        (itemIndex: u['itemIndex'] as int, units: u['units'] as int),
  ];
  return list.isEmpty ? null : list;
}

class ClientOrder {
  final String? dbId;
  final String code;
  final int ts;
  final List<ClientOrderItem> items;
  final double total; // subtotal
  final double grand; // total com taxas
  final String status; // aguardando | producao | entregue
  final String name;
  final String note;
  final String? pixPayload; // copia-e-cola (só em pedido Pix aguardando)
  final String? pixQrImage; // PNG base64 (sem prefixo data:)
  final List<ClientShare>? splits; // partes da divisão (split real por Pix)
  final String? code4; // código de 4 dígitos pro garçom confirmar a entrega
  final String? pickupQr; // "Pista/Bar" pago: conteúdo do QR de retirada
  final String? estSlug; // bar do pedido (retomar o pagamento pela aba Pedidos)
  final String? payMethod; // pix | credito | debito | ... (método escolhido)
  final bool expired; // Pix vencido (QR não serve mais)

  const ClientOrder({
    this.dbId,
    required this.code,
    required this.ts,
    required this.items,
    required this.total,
    required this.grand,
    required this.status,
    required this.name,
    required this.note,
    this.pixPayload,
    this.pixQrImage,
    this.splits,
    this.code4,
    this.pickupQr,
    this.estSlug,
    this.payMethod,
    this.expired = false,
  });

  factory ClientOrder.fromJson(Map<String, dynamic> j) => ClientOrder(
    dbId: j['dbId'] as String?,
    code: (j['code'] as String?) ?? '',
    code4: (j['code4'] as String?)?.isNotEmpty == true ? j['code4'] as String : null,
    pickupQr: (j['pickupQr'] as String?)?.isNotEmpty == true ? j['pickupQr'] as String : null,
    ts: (j['ts'] as num?)?.toInt() ?? 0,
    items: ((j['items'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .map(ClientOrderItem.fromJson)
        .toList(),
    total: (j['total'] as num?)?.toDouble() ?? 0,
    grand: (j['grand'] as num?)?.toDouble() ?? 0,
    status: (j['status'] as String?) ?? 'aguardando',
    name: (j['name'] as String?) ?? '',
    note: (j['note'] as String?) ?? '',
    pixPayload: (j['pixPayload'] as String?)?.isNotEmpty == true ? j['pixPayload'] as String : null,
    pixQrImage: (j['pixQrImage'] as String?)?.isNotEmpty == true ? j['pixQrImage'] as String : null,
    splits: (j['splits'] as List?)
        ?.cast<Map<String, dynamic>>()
        .map(ClientShare.fromJson)
        .toList(),
    estSlug: (j['estSlug'] as String?)?.isNotEmpty == true ? j['estSlug'] as String : null,
    payMethod: j['pay'] is Map ? (j['pay'] as Map)['id'] as String? : null,
    expired: j['expired'] == true,
  );
}

/// Estado de progresso de um item (contadores prontos/saída/entregues), de
/// `itemStates` em `/establishment/orders` (alinhado por índice com `items`).
/// `id` é o id do `OrderItem` no banco — usado em `markItemReady`.
class PanelItemState {
  final String id;
  final int qty;
  final int ready;
  final int out;
  final int delivered;

  const PanelItemState({
    required this.id,
    required this.qty,
    this.ready = 0,
    this.out = 0,
    this.delivered = 0,
  });

  /// Ainda em preparo: total menos o que já foi marcado pronto/saída/entregue.
  int get preparing => qty - (ready + out + delivered);

  factory PanelItemState.fromJson(Map<String, dynamic> j) => PanelItemState(
        id: (j['id'] as String?) ?? '',
        qty: (j['qty'] as num?)?.toInt() ?? 0,
        ready: (j['ready'] as num?)?.toInt() ?? 0,
        out: (j['out'] as num?)?.toInt() ?? 0,
        delivered: (j['delivered'] as num?)?.toInt() ?? 0,
      );
}

/// Pedido REAL no painel do estabelecimento (de `/establishment/orders`,
/// formato do `toPanelOrder` do web).
class PanelOrderLine {
  final int qty;
  final String name;
  final double price;
  final List<String> options; // adicionais escolhidos (nomes)
  final PanelItemState? state; // contadores prontos/saída/entregues (null = sem dado)
  const PanelOrderLine({
    required this.qty,
    required this.name,
    required this.price,
    this.options = const [],
    this.state,
  });
}

class PanelSplit {
  final int people;
  final int paid;
  const PanelSplit({required this.people, required this.paid});
}

class PanelOrder {
  final int id;
  final String dbId;
  final String code;
  final String status; // aguardando | producao | entregue
  final String loc;
  final String? cust;
  final int ts; // epoch ms
  final String? note;
  final String pay; // pix | credito | debito | usdc
  final List<PanelOrderLine> items;
  final PanelSplit? split;
  /// Garçom que atendeu/entregou (opcional — servidor antigo não manda).
  final String? waiterName;

  const PanelOrder({
    required this.id,
    required this.dbId,
    required this.code,
    required this.status,
    required this.loc,
    this.cust,
    required this.ts,
    this.note,
    this.pay = 'pix',
    required this.items,
    this.split,
    this.waiterName,
  });

  double get total => items.fold(0.0, (s, i) => s + i.qty * i.price);
  int get minutesAgo =>
      DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ts)).inMinutes;

  factory PanelOrder.fromJson(Map<String, dynamic> j) {
    final splits = j['splits'] as Map<String, dynamic>?;
    // Adicionais por item vêm em `itemOpts`, alinhados por índice com `items`.
    final itemOpts = (j['itemOpts'] as List?) ?? const [];
    // Contadores prontos/saída/entregues por item, também alinhados por índice.
    final itemStates = (j['itemStates'] as List?) ?? const [];
    final rawItems = (j['items'] as List?) ?? const [];
    return PanelOrder(
      id: (j['id'] as num?)?.toInt() ?? 0,
      dbId: (j['dbId'] as String?) ?? '',
      code: (j['code'] as String?) ?? '',
      status: (j['st'] as String?) ?? 'aguardando',
      loc: (j['loc'] as String?) ?? '',
      cust: j['cust'] as String?,
      ts: (j['ts'] as num?)?.toInt() ?? 0,
      note: j['note'] as String?,
      pay: (j['pay'] as String?) ?? 'pix',
      items: [
        for (var k = 0; k < rawItems.length; k++)
          () {
            final l = rawItems[k] as List;
            final opts = k < itemOpts.length ? (itemOpts[k] as List?) ?? const [] : const [];
            final st = k < itemStates.length ? itemStates[k] as Map<String, dynamic>? : null;
            return PanelOrderLine(
              qty: (l[0] as num).toInt(),
              name: l[1] as String,
              price: (l[2] as num).toDouble(),
              options: opts.map((e) => e.toString()).toList(),
              state: st == null ? null : PanelItemState.fromJson(st),
            );
          }(),
      ],
      split: splits == null
          ? null
          : PanelSplit(
              people: (splits['people'] as num).toInt(),
              paid: (splits['paid'] as num).toInt(),
            ),
      waiterName: (j['waiterName'] is String && (j['waiterName'] as String).trim().isNotEmpty)
          ? (j['waiterName'] as String).trim()
          : null,
    );
  }
}

/// Classificação fiscal de um item (preenchida pelo contador). Strings —
/// vazio = não informado.
class PanelFiscal {
  final String ncm;
  final String cest;
  final String cfop;
  final String origem;
  final String cstIcms;
  final String csosnIcms;
  final String cClassTrib;
  final String unidadeComercial;

  const PanelFiscal({
    this.ncm = '',
    this.cest = '',
    this.cfop = '',
    this.origem = '',
    this.cstIcms = '',
    this.csosnIcms = '',
    this.cClassTrib = '',
    this.unidadeComercial = '',
  });

  factory PanelFiscal.fromJson(Map<String, dynamic> j) => PanelFiscal(
        ncm: (j['ncm'] as String?) ?? '',
        cest: (j['cest'] as String?) ?? '',
        cfop: (j['cfop'] as String?) ?? '',
        origem: (j['origem'] as String?) ?? '',
        cstIcms: (j['cstIcms'] as String?) ?? '',
        csosnIcms: (j['csosnIcms'] as String?) ?? '',
        cClassTrib: (j['cClassTrib'] as String?) ?? '',
        unidadeComercial: (j['unidadeComercial'] as String?) ?? '',
      );
}

/// Item do cardápio no painel do estabelecimento (de `/establishment/menu`).
class PanelMenuItem {
  final String dbId;
  final String name;
  final String desc;
  final double price;
  final double? oldPrice;
  final String photo;
  final String cat;
  final String sub;
  final bool active;
  final PanelFiscal fiscal;

  const PanelMenuItem({
    required this.dbId,
    required this.name,
    required this.desc,
    required this.price,
    this.oldPrice,
    required this.photo,
    required this.cat,
    required this.sub,
    required this.active,
    this.fiscal = const PanelFiscal(),
  });

  factory PanelMenuItem.fromJson(Map<String, dynamic> j) => PanelMenuItem(
        dbId: (j['dbId'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        desc: (j['desc'] as String?) ?? '',
        price: (j['price'] as num?)?.toDouble() ?? 0,
        oldPrice: j['old'] == null ? null : (j['old'] as num).toDouble(),
        photo: (j['photo'] as String?) ?? '',
        cat: (j['cat'] as String?) ?? '',
        sub: (j['sub'] as String?) ?? '',
        active: (j['active'] as bool?) ?? true,
        fiscal: j['fiscal'] is Map<String, dynamic>
            ? PanelFiscal.fromJson(j['fiscal'] as Map<String, dynamic>)
            : const PanelFiscal(),
      );
}

/// Uma nota fiscal (linha do painel de Notas). `status` null = pedido pago
/// ainda sem nota.
class FiscalNota {
  final String orderId;
  final String orderCode;
  final double total;
  final String? status; // QUEUED|PROCESSING|AUTHORIZED|REJECTED|ERROR
  final int? numero;
  final String? danfeUrl;
  final String? rejeicao;

  const FiscalNota({
    required this.orderId,
    required this.orderCode,
    required this.total,
    this.status,
    this.numero,
    this.danfeUrl,
    this.rejeicao,
  });

  factory FiscalNota.fromJson(Map<String, dynamic> j) => FiscalNota(
        orderId: (j['orderId'] as String?) ?? '',
        orderCode: (j['orderCode'] as String?) ?? '',
        total: (j['total'] as num?)?.toDouble() ?? 0,
        status: j['status'] as String?,
        numero: (j['numero'] as num?)?.toInt(),
        danfeUrl: j['danfeUrl'] as String?,
        rejeicao: j['rejeicao'] as String?,
      );
}

/// Estado fiscal do estabelecimento pro app (de `/establishment/fiscal`).
class FiscalData {
  final String mode; // AUTO_ON_PRINT|MANUAL|OFF
  final String env; // HOMOLOGACAO|PRODUCAO
  final List<FiscalNota> rows;

  const FiscalData({required this.mode, required this.env, required this.rows});

  factory FiscalData.fromJson(Map<String, dynamic> j) => FiscalData(
        mode: (j['mode'] as String?) ?? 'OFF',
        env: (j['env'] as String?) ?? 'HOMOLOGACAO',
        rows: ((j['rows'] as List?) ?? [])
            .map((e) => FiscalNota.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// Ponto de QR (mesa/guarda-sol) no painel do estabelecimento.
class QrSpot {
  final String id;
  final String label;
  const QrSpot({required this.id, required this.label});

  factory QrSpot.fromJson(Map<String, dynamic> j) =>
      QrSpot(id: (j['id'] as String?) ?? '', label: (j['label'] as String?) ?? '');
}

/// Pedido no painel do estabelecimento.
class EstabOrder {
  final int id;
  final String status; // aguardando | producao | entregue
  final String loc;
  final String? customer;
  final int minutesAgo;
  final String? method; // pix | credito | debito | usdc
  final String? note;
  final List<(int qty, String name, int price)> items;
  final (int people, int paid)? split;

  const EstabOrder({
    required this.id,
    required this.status,
    required this.loc,
    this.customer,
    required this.minutesAgo,
    this.method,
    this.note,
    required this.items,
    this.split,
  });

  int get total => items.fold(0, (s, i) => s + i.$1 * i.$3);
}

/// Visão geral da plataforma (Admin) — de `/api/public/admin/overview`.
class AdminEstablishment {
  final String id;
  final String name;
  final String owner;
  final String type;
  final String city;
  final String plan;
  final String ownerEmail;
  final int feePct;
  final int orders;
  final double gmv;
  final double fees;
  final bool active;
  final bool waiterModule;

  const AdminEstablishment({
    required this.id,
    required this.name,
    required this.owner,
    required this.type,
    required this.city,
    required this.plan,
    required this.ownerEmail,
    required this.feePct,
    required this.orders,
    required this.gmv,
    required this.fees,
    required this.active,
    this.waiterModule = false,
  });

  factory AdminEstablishment.fromJson(Map<String, dynamic> j) => AdminEstablishment(
        id: (j['id'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        owner: (j['owner'] as String?) ?? '',
        type: (j['type'] as String?) ?? 'Bar',
        city: (j['city'] as String?) ?? '—',
        plan: (j['plan'] as String?) ?? '',
        ownerEmail: (j['ownerEmail'] as String?) ?? '',
        feePct: (j['feePct'] as num?)?.toInt() ?? 0,
        orders: (j['orders'] as num?)?.toInt() ?? 0,
        gmv: (j['gmv'] as num?)?.toDouble() ?? 0,
        fees: (j['fees'] as num?)?.toDouble() ?? 0,
        active: (j['active'] as bool?) ?? true,
        waiterModule: (j['waiterModuleEnabled'] as bool?) ?? false,
      );
}

class AdminBacklogOrder {
  final String code;
  final String estab;
  final String city;
  final String method;
  final String card;
  final String items;
  final double total;
  final int ts;

  const AdminBacklogOrder({
    required this.code,
    required this.estab,
    required this.city,
    required this.method,
    required this.card,
    required this.items,
    required this.total,
    required this.ts,
  });

  factory AdminBacklogOrder.fromJson(Map<String, dynamic> j) => AdminBacklogOrder(
        code: (j['code'] as String?) ?? '',
        estab: (j['estab'] as String?) ?? '—',
        city: (j['city'] as String?) ?? '—',
        method: (j['method'] as String?) ?? 'pix',
        card: (j['card'] as String?) ?? '',
        items: (j['items'] as String?) ?? '',
        total: (j['total'] as num?)?.toDouble() ?? 0,
        ts: (j['ts'] as num?)?.toInt() ?? 0,
      );
}

class AdminOverview {
  final List<AdminEstablishment> establishments;
  final Map<String, double> byPayment;
  final double gmv;
  final double fees;
  final int orders;
  final int count;
  final List<AdminBacklogOrder> backlog;

  /// Mês ("YYYY-MM", BRT) do pedido mais antigo — limite do seletor de mês.
  final String? firstMonth;

  const AdminOverview({
    required this.establishments,
    required this.byPayment,
    required this.gmv,
    required this.fees,
    required this.orders,
    required this.count,
    required this.backlog,
    this.firstMonth,
  });

  factory AdminOverview.fromJson(Map<String, dynamic> j) {
    final pay = (j['byPayment'] as Map<String, dynamic>? ?? const {});
    final totals = (j['totals'] as Map<String, dynamic>? ?? const {});
    return AdminOverview(
      establishments: ((j['establishments'] as List?) ?? const [])
          .cast<Map<String, dynamic>>()
          .map(AdminEstablishment.fromJson)
          .toList(),
      byPayment: {for (final e in pay.entries) e.key: (e.value as num?)?.toDouble() ?? 0},
      gmv: (totals['gmv'] as num?)?.toDouble() ?? 0,
      fees: (totals['fees'] as num?)?.toDouble() ?? 0,
      orders: (totals['orders'] as num?)?.toInt() ?? 0,
      count: (totals['count'] as num?)?.toInt() ?? 0,
      backlog: ((j['backlog'] as List?) ?? const [])
          .cast<Map<String, dynamic>>()
          .map(AdminBacklogOrder.fromJson)
          .toList(),
      firstMonth: j['firstMonth'] as String?,
    );
  }
}

/// Buscas dos visitantes por dimensão (Admin) — de `/api/public/admin/searches`.
class AdminSearchRow {
  final String label;
  final int count;
  const AdminSearchRow({required this.label, required this.count});
  factory AdminSearchRow.fromJson(Map<String, dynamic> j) =>
      AdminSearchRow(label: (j['label'] as String?) ?? '', count: (j['count'] as num?)?.toInt() ?? 0);
}

class AdminSearches {
  final int total;
  final Map<String, List<AdminSearchRow>> dims; // city | bairro | culinaria | tipo
  const AdminSearches({required this.total, required this.dims});

  factory AdminSearches.fromJson(Map<String, dynamic> j) {
    final d = (j['dims'] as Map<String, dynamic>? ?? const {});
    return AdminSearches(
      total: (j['total'] as num?)?.toInt() ?? 0,
      dims: {
        for (final e in d.entries)
          e.key: ((e.value as List?) ?? const [])
              .cast<Map<String, dynamic>>()
              .map(AdminSearchRow.fromJson)
              .toList(),
      },
    );
  }
}

/// Repasse de débito (Pix) por bar e gateway — de `/api/public/admin/debit-payout`.
/// `aRepassar` = total menos a taxa Jurandir (ou o split configurado no pagamento).
class DebitPayoutRow {
  final String establishmentId;
  final String nome;
  final int qtd;
  final double bruto;
  final double taxa;
  final double aRepassar;

  /// "PAGARME" | "PAGBANK"; '' se o backend for antigo (sem o campo).
  final String gateway;

  const DebitPayoutRow({
    required this.establishmentId,
    required this.nome,
    required this.qtd,
    required this.bruto,
    required this.taxa,
    required this.aRepassar,
    this.gateway = '',
  });

  factory DebitPayoutRow.fromJson(Map<String, dynamic> j) => DebitPayoutRow(
        establishmentId: (j['establishmentId'] as String?) ?? '',
        nome: (j['nome'] as String?) ?? '',
        qtd: (j['qtd'] as num?)?.toInt() ?? 0,
        bruto: (j['bruto'] as num?)?.toDouble() ?? 0,
        taxa: (j['taxa'] as num?)?.toDouble() ?? 0,
        aRepassar: (j['aRepassar'] as num?)?.toDouble() ?? 0,
        gateway: (j['gateway'] as String?) ?? '',
      );
}

/// Compra no backlog da plataforma (Admin).
class BacklogPurchase {
  final String code;
  final String estab;
  final String city;
  final int minutesAgo;
  final String method;
  final String card; // vazio = sem cartão
  final double total;
  final String items;

  const BacklogPurchase({
    required this.code,
    required this.estab,
    required this.city,
    required this.minutesAgo,
    required this.method,
    required this.card,
    required this.total,
    required this.items,
  });
}
