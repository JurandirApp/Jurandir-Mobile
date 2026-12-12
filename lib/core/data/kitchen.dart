// Horário da cozinha — regras puras (testáveis) do lado do app.
//
// Decisão do produto (nov/2026): fora do horário da cozinha os itens de
// COMIDA (marcados `kitchen` pelo servidor) continuam pedíveis — o app só
// AVISA bem claro (faixa vermelha no cardápio, aviso no item e no checkout) e
// pede confirmação antes de pagar. Servidor novo não recusa mais; o tratamento
// do erro `kitchenClosed` fica só por compatibilidade com servidor antigo.
//
// Compatibilidade: servidor antigo não manda os campos → cozinha sempre aberta
// e nenhum item é de cozinha (comportamento de antes).

import 'package:dio/dio.dart';

import 'models.dart';
import 'open_status.dart';
import '../../l10n/i18n.dart';

/// Mensagem amigável (checkout/erro do servidor) quando a cozinha fechou.
String get kKitchenClosedMsg => tr('data.kitchenClosedMsg');

/// Situação da cozinha de um bar, de `est` em `GET /api/public/{slug}`.
class KitchenStatus {
  final bool openNow;

  /// Rótulo de quando reabre (ex.: "abre às 18:00"), já formatado pelo servidor.
  final String? nextOpenLabel;

  /// Quando a cozinha (aberta agora) fecha — `est.kitchenClosesAt` (ISO). Null
  /// = sem config, fechada, cozinha 24h ou servidor antigo.
  final DateTime? closesAt;

  const KitchenStatus({this.openNow = true, this.nextOpenLabel, this.closesAt});

  /// Sem info (servidor antigo / ainda carregando): cozinha aberta.
  static const open = KitchenStatus();

  factory KitchenStatus.fromEst(Object? est) {
    if (est is! Map) return open;
    final label = est['kitchenNextOpenLabel'];
    final closes = est['kitchenClosesAt'];
    return KitchenStatus(
      // Só `false` explícito fecha; ausente/nulo/outro tipo = aberta.
      openNow: est['kitchenOpenNow'] != false,
      nextOpenLabel: label is String && label.trim().isNotEmpty ? label.trim() : null,
      closesAt: closes is String ? DateTime.tryParse(closes) : null,
    );
  }

  /// "Cozinha fechada · abre às 18:00" (ou só "Cozinha fechada").
  String get closedLabel =>
      nextOpenLabel == null ? tr('data.kitchenClosed') : tr('data.kitchenClosedNext', {'next': nextOpenLabel});
}

/// Cardápio + situação da cozinha + bar aberto agora (tudo da MESMA resposta
/// de `GET /api/public/{slug}` — uma requisição só alimenta os dois avisos).
class MenuData {
  final List<MenuItem> items;

  /// Categorias do bar (ordem do painel), só as que têm item. Vazio = servidor
  /// antigo (o app monta pela ordem dos itens).
  final List<MenuCategory> categories;
  final KitchenStatus kitchen;

  /// Bar aberto agora (`est.openNow`/`nextOpenLabel`). Sem campos = aberto.
  final BarOpenStatus open;

  /// Nome do bar (`est.name`) — usado no aviso "cozinha finalizando".
  final String? estName;

  const MenuData({
    required this.items,
    this.categories = const [],
    this.kitchen = KitchenStatus.open,
    this.open = const BarOpenStatus(),
    this.estName,
  });

  factory MenuData.fromJson(Map<String, dynamic> j) {
    final est = j['est'];
    return MenuData(
      items: ((j['menu'] as List?) ?? const [])
          .cast<Map<String, dynamic>>()
          .map(MenuItem.fromJson)
          .toList(),
      categories: MenuCategory.listFromJson(j['categories']),
      kitchen: KitchenStatus.fromEst(est),
      open: BarOpenStatus.fromJson(est is Map<String, dynamic> ? est : null),
      estName: est is Map && est['name'] is String ? est['name'] as String : null,
    );
  }
}

/// O item é de cozinha e a cozinha está fechada (mostra aviso; não bloqueia).
bool itemBlockedByKitchen(MenuItem item, KitchenStatus kitchen) =>
    item.kitchen && !kitchen.openNow;

/// Itens do carrinho afetados pela cozinha fechada (vazio = sem aviso).
List<MenuItem> kitchenBlockedItems(Iterable<MenuItem> items, KitchenStatus kitchen) =>
    kitchen.openNow ? const [] : items.where((i) => i.kitchen).toList();

/// O erro (do Dio ou o corpo já decodificado) é o `kitchenClosed` do servidor?
bool isKitchenClosedError(Object? e) {
  Object? data = e;
  if (e is DioException) data = e.response?.data;
  return data is Map && data['error'] == 'kitchenClosed';
}

// ---------------------------------------------------------------------------
// Lado do estabelecimento: configuração (GET/POST /establishment/kitchen).
// ---------------------------------------------------------------------------

/// Uma semana de horários: 7 dias (índice 0 = domingo, igual ao horário do bar
/// em `weeklyHours`), cada dia com 0..2 janelas `{o: "HH:MM", c: "HH:MM"}`.
/// Dia sem janela = cozinha fechada o dia todo.
typedef WeeklyHours = List<List<Map<String, String>>>;

final _hhmm = RegExp(r'^\d{2}:\d{2}$');

/// Lê `kitchenHours` no MESMO formato do horário do bar. Devolve null quando o
/// formato é desconhecido (o app não sabe editar → não sobrescreve).
/// `null`/ausente = ainda não configurado → semana vazia (editável).
WeeklyHours? parseKitchenHours(Object? raw) {
  if (raw == null) return List.generate(7, (_) => <Map<String, String>>[]);
  if (raw is! List || raw.length != 7) return null;
  final week = <List<Map<String, String>>>[];
  for (final day in raw) {
    if (day is! List || day.length > 2) return null;
    final windows = <Map<String, String>>[];
    for (final w in day) {
      if (w is! Map) return null;
      final o = w['o'], c = w['c'];
      if (o is! String || c is! String || !_hhmm.hasMatch(o) || !_hhmm.hasMatch(c)) return null;
      windows.add({'o': o, 'c': c});
    }
    week.add(windows);
  }
  return week;
}

/// Configuração da cozinha do bar logado.
class KitchenConfig {
  /// Horário editável; null = formato desconhecido (configurar no painel web).
  final WeeklyHours? hours;

  /// `kitchenHours` cru como veio do servidor — devolvido intacto ao salvar
  /// quando o app não entende o formato (nunca sobrescreve o que não conhece).
  final Object? rawHours;

  /// Categorias do cardápio que são "cozinha" (comida).
  final List<String> categories;

  const KitchenConfig({required this.hours, required this.rawHours, required this.categories});

  bool get hoursEditable => hours != null;

  factory KitchenConfig.fromJson(Map<String, dynamic> j) {
    final raw = j['kitchenHours'];
    return KitchenConfig(
      hours: parseKitchenHours(raw),
      rawHours: raw,
      categories: ((j['kitchenCategories'] as List?) ?? const [])
          .whereType<String>()
          .toList(),
    );
  }

  /// Corpo do POST. Horário em formato desconhecido volta exatamente como veio.
  Map<String, dynamic> toJson() => {
        'kitchenHours': hours ?? rawHours,
        'kitchenCategories': categories,
      };

  KitchenConfig copyWith({WeeklyHours? hours, List<String>? categories}) => KitchenConfig(
        hours: hours ?? this.hours,
        rawHours: rawHours,
        categories: categories ?? this.categories,
      );
}

/// Cópia profunda da semana (o editor mexe na cópia; o original serve pro
/// rollback se o POST falhar).
WeeklyHours copyWeek(WeeklyHours w) =>
    [for (final d in w) [for (final x in d) Map<String, String>.from(x)]];
