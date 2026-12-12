import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/alert/kitchen_reminder.dart';
import '../../../core/data/kitchen.dart';
import '../../../core/data/min_order.dart';
import '../../../core/data/models.dart';
import '../../../core/data/public_api.dart';
import '../../../core/data/seed_data.dart'; // só o slug padrão (kDemoSlug)
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/images.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/filter_pill.dart';
import '../../../core/widgets/network_image.dart';
import '../../../core/widgets/skeleton.dart';
import '../../cart/cart_controller.dart';
import '../../shell/client_mode.dart';
import '../../../l10n/i18n.dart';
import '../menu_search.dart';
import '../menu_sections.dart';
import 'item_sheet.dart';

/// Cardápio: header do estabelecimento, barra de categorias fixa (sticky),
/// lista de itens (add / stepper) e barra de carrinho flutuante.
class MenuScreen extends ConsumerStatefulWidget {
  const MenuScreen({super.key});

  @override
  ConsumerState<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends ConsumerState<MenuScreen> {
  // Sentinela interna "todas as categorias" (rótulo traduzido na barra);
  // categorias vêm do servidor e não são traduzidas.
  static const _all = '__all__';
  String _cat = _all;
  // Busca: com texto, procura em TODAS as categorias (ignora a selecionada).
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _search.clear();
    setState(() => _query = '');
  }

  @override
  void initState() {
    super.initState();
    // Ao abrir o cardápio, recarrega o GET /{slug} (itens + cozinha + bar
    // aberto): o provider fica em memória e o horário pode ter virado.
    // Mantém o dado anterior na tela enquanto recarrega.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final slug = ref.read(selectedSlugProvider) ?? kDemoSlug;
      if (ref.exists(menuDataProvider(slug))) ref.invalidate(menuDataProvider(slug));
    });
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final ctrl = ref.read(cartProvider.notifier);
    final slug = ref.watch(selectedSlugProvider) ?? kDemoSlug;
    final menuAsync = ref.watch(menuProvider(slug));
    final kitchen = ref.watch(kitchenStatusProvider(slug));
    // `.value` (não `.asData`): ao reabrir, o cardápio é recarregado e o
    // `asData` some durante a recarga — os filtros caíam pra só "Todos".
    final menu = menuAsync.value ?? const <MenuItem>[];
    final ests = ref.watch(establishmentsProvider).asData?.value ?? const <Establishment>[];
    // Estabelecimento aberto pelo cliente; placeholder neutro (sem mock) até
    // a lista real chegar — a home/busca já deixam o provider em cache.
    final est = ests.firstWhere(
      (e) => e.slug == slug,
      orElse: () => Establishment(
        id: '', slug: slug, name: '', location: '', cuisine: '', orders: 0, rating: 0, open: true,
      ),
    );
    // Aberto agora? Status fresco do servidor (GET /{slug}); sem ele, o da lista.
    final openStatus = ref.watch(barOpenStatusProvider(slug)).asData?.value ?? est.openStatus;
    final barClosed = !openStatus.openNow;
    // Categorias na ordem do bar (painel); itens já vêm A-Z dentro de cada subcategoria.
    final cats = <String>[_all, ...menuCategoryNames(ref.watch(menuCategoriesProvider(slug)), menu)];
    final searching = _query.trim().isNotEmpty;
    final items = searching
        ? searchMenu(menu, _query)
        : (_cat == _all ? menu : menu.where((m) => m.category == _cat).toList());
    // Títulos de subcategoria entre os itens (na busca, lista corrida).
    final entries = searching ? <Object>[...items] : menuEntries(items, withCategory: _cat == _all);
    // Aviso no topo só se a cozinha fechada afeta algo deste cardápio.
    final showKitchenBanner = !searching && kitchenBlockedItems(menu, kitchen).isNotEmpty;
    // Cozinha aberta mas fechando em ≤ 30 min (e o cardápio tem comida).
    final closesIn = kitchen.closesAt?.difference(DateTime.now()).inMinutes;
    final kitchenClosingMin = (kitchen.openNow &&
            closesIn != null &&
            closesIn >= 0 &&
            closesIn <= 30 &&
            menu.any((m) => m.kitchen))
        ? (closesIn < 1 ? 1 : closesIn)
        : null;
    final count = cartCount(cart);
    final total = ctrl.total;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.canvas,
        body: Stack(
          children: [
            CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: _header(context, est)),
                // Dono do bar em "modo cliente" → atalho de volta ao painel.
                const SliverToBoxAdapter(child: BackToPanelBar()),
                if (openStatus.closedLabel != null)
                  SliverToBoxAdapter(child: _closedBanner(openStatus.closedLabel!)),
                // Consumo mínimo do bar (painel) — sempre visível no topo.
                if (est.minOrder != null) SliverToBoxAdapter(child: _minOrderBanner(est.minOrder!)),
                if (kitchenClosingMin != null)
                  SliverToBoxAdapter(child: _kitchenClosingBanner(kitchenClosingMin)),
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _CatBar(
                    cats: cats,
                    allLabel: context.tr('menu.all'),
                    // Buscando, nenhuma categoria fica marcada (o resultado é de todas).
                    selected: searching ? '' : _cat,
                    // Tocar numa categoria sai da busca e mostra a categoria.
                    onTap: (c) {
                      _search.clear();
                      setState(() {
                        _query = '';
                        _cat = c;
                      });
                    },
                    search: _search,
                    query: _query,
                    searchHint: context.tr('menu.searchHint'),
                    onQuery: (v) => setState(() => _query = v),
                    onClear: _clearSearch,
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    12,
                    20,
                    (count > 0 ? 96 : 20) + bottomSafe,
                  ),
                  // Recarga ao reabrir: mantém os itens na tela em vez do esqueleto.
                  sliver: menuAsync.when(
                    skipLoadingOnReload: true,
                    loading: () => SliverList.separated(
                      itemCount: 4,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (_, _) => _itemRowSkeleton(),
                    ),
                    error: (_, _) => SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 40),
                        child: _errorState(() => ref.invalidate(menuDataProvider(slug))),
                      ),
                    ),
                    data: (_) => items.isEmpty
                        ? SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 48),
                              child: Center(
                                child: Text(
                                    searching
                                        ? context.tr('menu.noResults', {'query': _query.trim()})
                                        : context.tr('menu.comingSoon'),
                                    textAlign: TextAlign.center,
                                    style: AppText.body(size: 14, color: AppColors.inkA(0.45))),
                              ),
                            ),
                          )
                        : SliverList.separated(
                            itemCount: entries.length + (showKitchenBanner ? 1 : 0),
                            separatorBuilder: (_, _) => const SizedBox(height: 10),
                            itemBuilder: (_, i) {
                              if (showKitchenBanner) {
                                if (i == 0) return _kitchenBanner(kitchen);
                                i--;
                              }
                              final e = entries[i];
                              if (e is MenuSectionHeader) return _sectionHeader(e.label, first: i == 0);
                              final m = e as MenuItem;
                              final row = _itemRow(m, ctrl.qtyOfItem(m.id), ctrl, slug,
                                  blocked: itemBlockedByKitchen(m, kitchen), kitchen: kitchen);
                              // Bar fechado → cardápio "apagado" (ainda dá pra pedir).
                              return barClosed ? Opacity(opacity: 0.5, child: row) : row;
                            },
                          ),
                  ),
                ),
              ],
            ),
            if (count > 0)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _cartBar(context, count, total, bottomSafe),
              ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context, Establishment est) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 20, 20, 20),
      decoration: const BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => context.go('/home'),
            child: Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.duneA(0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(Symbols.arrow_back, size: 19, color: AppColors.dune),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  est.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.display(size: 19, color: Colors.white),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    const Icon(Symbols.location_on, size: 12, color: AppColors.coral),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        est.location,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body(size: 11, weight: FontWeight.w600, color: AppColors.duneA(0.6)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Aviso de bar fechado (horário de funcionamento). Forte de propósito: o
  /// cardápio continua visível (apagado) e dá pra pedir com confirmação no
  /// checkout — o aviso não pode deixar dúvida.
  /// Título de seção (subcategoria) entre os itens do cardápio.
  Widget _sectionHeader(String label, {required bool first}) {
    return Padding(
      padding: EdgeInsets.only(top: first ? 2 : 12),
      child: Text(label.toUpperCase(),
          style: AppText.body(size: 12, weight: FontWeight.w800, letterSpacing: 0.6, color: AppColors.inkA(0.55))),
    );
  }

  /// Aviso de consumo mínimo (texto do painel, com o valor formatado).
  Widget _minOrderBanner(MinOrder min) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF7ED),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFFDBA74), width: 1.5),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Symbols.info, size: 20, color: Color(0xFF9A3412)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(min.text(money),
                  style: AppText.body(size: 13, weight: FontWeight.w700, color: const Color(0xFF9A3412))),
            ),
          ],
        ),
      ),
    );
  }

  Widget _closedBanner(String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: const Color(0xFFB91C1C),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.ink, width: 2),
          boxShadow: const [BoxShadow(color: AppColors.ink, offset: Offset(3, 3))],
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.15), shape: BoxShape.circle),
              child: const Icon(Symbols.door_front, size: 22, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.tr('menu.closedBannerTitle'),
                      style: AppText.display(size: 15, color: Colors.white, letterSpacing: 0.2)),
                  if (label.contains('·')) ...[
                    const SizedBox(height: 2),
                    Text(label.split('·').last.trim(),
                        style: AppText.body(size: 13, weight: FontWeight.w800, color: Colors.white)),
                  ],
                  const SizedBox(height: 3),
                  Text(context.tr('menu.closedBannerSub'),
                      style: AppText.body(size: 11, weight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.85))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Última chamada: a cozinha fecha em [min] minutos.
  Widget _kitchenClosingBanner(int min) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.warningBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.ink, width: 2),
        ),
        child: Row(
          children: [
            const Icon(Symbols.timer, size: 20, color: AppColors.warningText),
            const SizedBox(width: 10),
            Expanded(
              child: Text(kitchenClosingMsg(min),
                  style: AppText.body(size: 13, weight: FontWeight.w800, color: AppColors.warningText)),
            ),
          ],
        ),
      ),
    );
  }

  /// Faixa no topo da lista: cozinha fechada — aviso forte, sem bloquear
  /// (dá pra pedir e pagar; o checkout pede confirmação).
  Widget _kitchenBanner(KitchenStatus kitchen) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFB91C1C),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.ink, width: 2),
      ),
      child: Row(
        children: [
          const Icon(Symbols.skillet, size: 22, color: Colors.white),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(kitchen.closedLabel.toUpperCase(),
                    style: AppText.body(size: 13, weight: FontWeight.w900, color: Colors.white)),
                const SizedBox(height: 2),
                Text(context.tr('menu.kitchenBannerHint'),
                    style: AppText.body(size: 11, weight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.9))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _itemRow(MenuItem m, int qty, CartController ctrl, String slug,
      {bool blocked = false, KitchenStatus kitchen = KitchenStatus.open}) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showItemSheet(context, m, slug: slug),
      child: Opacity(
      // Item de cozinha com a cozinha fechada: continua pedível (só o aviso).
      opacity: 1,
      child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.ink, width: 2),
        boxShadow: const [BoxShadow(color: AppColors.ink, offset: Offset(4, 4))],
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 58,
              height: 58,
              color: const Color(0xFFE2E8F0),
              child: AppNetworkImage(
                squareThumbUrl(m.photoUrl)!,
                width: 58,
                height: 58,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body(size: 14, weight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  m.desc,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body(size: 11, weight: FontWeight.w500, color: AppColors.inkA(0.5)),
                ),
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (m.oldPrice != null) ...[
                      Text(
                        money(m.oldPrice!),
                        style: AppText.body(size: 11, color: AppColors.inkA(0.35))
                            .copyWith(decoration: TextDecoration.lineThrough),
                      ),
                      const SizedBox(width: 5),
                    ],
                    Text(
                      money(m.price),
                      style: AppText.body(size: 15, weight: FontWeight.w800, color: AppColors.coralDeep),
                    ),
                  ],
                ),
                if (blocked) ...[
                  const SizedBox(height: 3),
                  Text(
                    kitchen.closedLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body(size: 10, weight: FontWeight.w800, color: const Color(0xFFB91C1C)),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (qty == 0)
            _circleBtn(36, AppColors.coral, Symbols.add, Colors.white,
                () => m.hasGroups
                    ? showItemSheet(context, m, slug: slug)
                    : addToCartGuarded(ref, context, slug, () => ctrl.addSimple(m)))
          else if (!m.hasGroups)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _circleBtn(30, AppColors.duneA(0.6), Symbols.remove, AppColors.ink, () => ctrl.decSimple(m)),
                SizedBox(
                  width: 28,
                  child: Text(
                    '$qty',
                    textAlign: TextAlign.center,
                    style: AppText.body(size: 14, weight: FontWeight.w800),
                  ),
                ),
                _circleBtn(30, AppColors.coral, Symbols.add, Colors.white, () => ctrl.addSimple(m)),
              ],
            )
          else
            // Item com adicionais já no carrinho: badge da qtd + "+" reabre o modal
            // (cada combinação de opções é uma linha separada).
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: AppColors.duneA(0.4), borderRadius: BorderRadius.circular(999)),
                  child: Text('$qty', style: AppText.body(size: 13, weight: FontWeight.w800)),
                ),
                if (!blocked) ...[
                  const SizedBox(width: 8),
                  _circleBtn(36, AppColors.coral, Symbols.add, Colors.white, () => showItemSheet(context, m, slug: slug)),
                ],
              ],
            ),
        ],
      ),
    )));
  }

  Widget _itemRowSkeleton() {
    return Container(
      padding: const EdgeInsets.all(12),
      // Card "fantasma": mesmo formato do item real, mas com borda e sombra
      // suaves (o contorno preto grosso só entra quando o conteúdo chega).
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.inkA(0.10), width: 1.5),
        boxShadow: [BoxShadow(color: AppColors.duneA(0.6), offset: const Offset(3, 3))],
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: const SkeletonBox(width: 58, height: 58, radius: 0),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SkeletonBox(width: 120, height: 14),
                SizedBox(height: 8),
                SkeletonBox(width: 170, height: 11),
                SizedBox(height: 10),
                SkeletonBox(width: 60, height: 15),
              ],
            ),
          ),
          const SizedBox(width: 12),
          const SkeletonBox(width: 36, height: 36, radius: 999),
        ],
      ),
    );
  }

  Widget _errorState(VoidCallback onRetry) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.tr('menu.loadError'),
                textAlign: TextAlign.center,
                style: AppText.body(size: 15, weight: FontWeight.w700, color: AppColors.inkA(0.7))),
            const SizedBox(height: 6),
            Text(context.tr('menu.checkConnection'),
                textAlign: TextAlign.center,
                style: AppText.body(size: 13, color: AppColors.inkA(0.45))),
            const SizedBox(height: 16),
            GestureDetector(
              onTap: onRetry,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(999)),
                child: Text(context.tr('menu.retry'),
                    style: AppText.body(size: 14, weight: FontWeight.w700, color: AppColors.dune)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _circleBtn(double size, Color bg, IconData icon, Color fg, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
        child: Icon(icon, size: size * 0.5, color: fg),
      ),
    );
  }

  Widget _cartBar(BuildContext context, int count, double total, double bottomSafe) {
    return Container(
      padding: EdgeInsets.fromLTRB(16, 24, 16, 12 + bottomSafe),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            AppColors.canvas,
            AppColors.canvas,
            AppColors.canvas.withValues(alpha: 0),
          ],
          stops: const [0.0, 0.6, 1.0],
        ),
      ),
      child: Material(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          onTap: () => context.go('/checkout'),
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Symbols.shopping_cart, size: 18, color: AppColors.dune),
                    const SizedBox(width: 8),
                    Text('$count', style: AppText.body(size: 14, weight: FontWeight.w700, color: AppColors.dune)),
                  ],
                ),
                Text(
                  context.tr('menu.viewOrder', {'total': money(total)}),
                  style: AppText.body(size: 14, weight: FontWeight.w700, color: AppColors.dune),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Barra fixa (sticky) do cardápio: busca + categorias.
class _CatBar extends SliverPersistentHeaderDelegate {
  final List<String> cats;
  final String allLabel; // rótulo do 1º item (sentinela "todas")
  final String selected;
  final ValueChanged<String> onTap;
  final TextEditingController search;
  final String query;
  final String searchHint;
  final ValueChanged<String> onQuery;
  final VoidCallback onClear;

  _CatBar({
    required this.cats,
    required this.allLabel,
    required this.selected,
    required this.onTap,
    required this.search,
    required this.query,
    required this.searchHint,
    required this.onQuery,
    required this.onClear,
  });

  // 10 (topo) + 44 (busca) + 10 + 40 (categorias) + 4 (base)
  @override
  double get minExtent => 108;

  @override
  double get maxExtent => 108;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(
      color: AppColors.canvas,
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 44,
            child: TextField(
              controller: search,
              onChanged: onQuery,
              textInputAction: TextInputAction.search,
              style: AppText.body(size: 14, weight: FontWeight.w600),
              cursorColor: AppColors.ink,
              decoration: InputDecoration(
                isDense: true,
                // Ícones em 40px (o padrão é 48) pra caber no campo de 44.
                prefixIcon: Icon(Symbols.search, size: 18, color: AppColors.inkA(0.45)),
                prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                suffixIcon: query.isEmpty
                    ? null
                    : IconButton(
                        onPressed: onClear,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(width: 40, height: 40),
                        icon: Icon(Symbols.close, size: 18, color: AppColors.inkA(0.55)),
                        tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
                      ),
                suffixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                hintText: searchHint,
                hintStyle: AppText.body(size: 14, color: AppColors.inkA(0.4)),
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: BorderSide(color: AppColors.inkA(0.12), width: 2),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: const BorderSide(color: AppColors.ink, width: 2),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < cats.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      FilterPill(
                        label: i == 0 ? allLabel : cats[i],
                        selected: cats[i] == selected,
                        onTap: () => onTap(cats[i]),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  // Tem que comparar as CATEGORIAS: a barra nasce com o cardápio ainda vazio
  // (só "Todos") e, sem isso, não redesenhava quando os itens chegavam — os
  // filtros só apareciam 5–8 s depois, num redesenho por outro motivo.
  bool shouldRebuild(_CatBar oldDelegate) =>
      !listEquals(oldDelegate.cats, cats) ||
      oldDelegate.selected != selected ||
      oldDelegate.allLabel != allLabel ||
      oldDelegate.query != query ||
      oldDelegate.searchHint != searchHint;
}
