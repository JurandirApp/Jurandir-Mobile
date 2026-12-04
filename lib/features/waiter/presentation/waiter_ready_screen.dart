import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../pickup/presentation/pickup_scan_screen.dart';
import '../../../core/alert/alert_service.dart';
import '../../../core/data/public_api.dart';
import '../../../core/push/push_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/brutal_card.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/dark_header.dart';
import '../../auth/auth_controller.dart';
import '../data/waiter_models.dart';
import 'waiter_back_button.dart';
import '../../../l10n/i18n.dart';

/// Tela do garçom: fila de **pedidos** com algo pronto pra entregar. Tocar num
/// pedido abre o detalhe (`/waiter/order`), onde ele seleciona os itens prontos
/// e confirma a entrega com o código do cliente.
///
/// Faz polling a cada ~4s (mesmo padrão do `pix_screen.dart`) — sem push ainda.
class WaiterReadyScreen extends ConsumerStatefulWidget {
  const WaiterReadyScreen({super.key});

  @override
  ConsumerState<WaiterReadyScreen> createState() => _WaiterReadyScreenState();
}

class _WaiterReadyScreenState extends ConsumerState<WaiterReadyScreen> {
  Timer? _poll;
  List<WaiterOrder>? _orders; // null = carregando (primeira vez)
  bool _error = false;
  List<HelpCall> _calls = const [];
  final Set<String> _seenCallIds = {};
  bool _firstCallLoad = true;

  @override
  void initState() {
    super.initState();
    AlertService.ensurePermission();
    final fcmAuthToken = ref.read(authProvider).token;
    if (fcmAuthToken != null) {
      PushService.registerWaiter((fcm) => ref.read(publicApiProvider).registerDeviceWaiter(fcmAuthToken, fcm));
    }
    _load();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    final token = ref.read(authProvider).token;
    if (token == null) return;
    try {
      final orders = await ref.read(publicApiProvider).waiterOrders(token);
      if (!mounted) return;
      setState(() {
        _orders = orders;
        _error = false;
      });
      // CALLS (isolado — nunca derruba a fila de pedidos)
      try {
        final calls = await ref.read(publicApiProvider).waiterCalls(token);
        final novos = calls.where((c) => !_seenCallIds.contains(c.id)).toList();
        for (final c in calls) { _seenCallIds.add(c.id); }
        if (!mounted) return;
        setState(() => _calls = calls);
        if (!_firstCallLoad && novos.isNotEmpty) {
          AlertService.ring(title: tr('waiter.callTitle'), body: tr('waiter.callBody', {'table': novos.first.locationLabel}));
        }
        _firstCallLoad = false; // só vira após um fetch de calls bem-sucedido
      } catch (_) {}
    } catch (_) {
      if (!mounted) return;
      if (!silent || _orders == null) setState(() => _error = true);
    }
  }

  /// Sai da conta do garçom (device pode ser compartilhado → confirma antes).
  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(tr('waiter.signOutQ'), style: AppText.display(size: 17, letterSpacing: -0.2)),
        content: Text(tr('waiter.signOutBody'),
            style: AppText.body(size: 13, weight: FontWeight.w500, color: AppColors.inkA(0.6))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('waiter.cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('waiter.signOut'), style: AppText.body(size: 14, weight: FontWeight.w800, color: AppColors.danger)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _poll?.cancel();
    ref.read(authProvider.notifier).logout();
    if (mounted) context.go('/login');
  }

  Future<void> _handleCall(HelpCall c) async {
    final token = ref.read(authProvider).token;
    if (token == null) return;
    setState(() => _calls = _calls.where((x) => x.id != c.id).toList());
    _seenCallIds.add(c.id); // evita re-alertar se voltar no próximo poll antes de sumir
    try { await ref.read(publicApiProvider).handleWaiterCall(token, c.id); } catch (_) {}
  }

  Widget _callsBanner() => Container(
        width: double.infinity,
        color: AppColors.danger,
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
        child: Column(
          children: _calls.map((c) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                const Icon(Symbols.notifications_active, size: 20, color: Colors.white),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(tr('waiter.callNeedsHelp', {'table': c.locationLabel}),
                      style: AppText.body(size: 13, weight: FontWeight.w800, color: Colors.white)),
                ),
                TextButton(
                  onPressed: () => _handleCall(c),
                  style: TextButton.styleFrom(
                    backgroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(tr('waiter.attended'), style: AppText.body(size: 12, weight: FontWeight.w800, color: AppColors.danger)),
                ),
              ],
            ),
          )).toList(),
        ),
      );

  void _openOrder(WaiterOrder order) {
    context.push('/waiter/order', extra: order).then((_) {
      if (mounted) _load(silent: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: Column(
        children: [
          DarkHeader(
            eyebrow: tr('waiter.waiter'),
            title: tr('waiter.queue'),
            // Voltar SEM deslogar: a fila é a raiz do garçom (o login usa go),
            // então sem histórico volta pro Perfil — de onde ele entrou no
            // login. A faixa "Voltar à fila do garçom" traz ele de volta.
            leading: waiterBackButton(() => context.canPop() ? context.pop() : context.go('/perfil')),
            trailing: GestureDetector(
              onTap: _logout,
              behavior: HitTestBehavior.opaque,
              child: Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppColors.duneA(0.12), borderRadius: BorderRadius.circular(12)),
                child: const Icon(Symbols.logout, size: 20, color: AppColors.dune),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: AppButton.dark(
              label: context.tr('pickup.scanButton'),
              icon: Symbols.qr_code_scanner,
              onPressed: () => openPickupScanner(context, waiter: true),
            ),
          ),
          if (_calls.isNotEmpty) _callsBanner(),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    final orders = _orders;
    if (orders == null && !_error) {
      return const Center(child: CircularProgressIndicator(color: AppColors.coral, strokeWidth: 3));
    }
    if (_error && (orders == null || orders.isEmpty)) {
      return _errorState();
    }
    final list = orders ?? const <WaiterOrder>[];
    if (list.isEmpty) return _emptyState();
    return RefreshIndicator(
      color: AppColors.coral,
      onRefresh: () => _load(),
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        itemCount: list.length,
        itemBuilder: (_, i) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: _orderCard(list[i]),
        ),
      ),
    );
  }

  Widget _orderCard(WaiterOrder order) {
    final ready = order.readyLines;
    final total = order.items.length;
    return BrutalCard(
      padding: const EdgeInsets.all(18),
      onTap: () => _openOrder(order),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(order.cliente.isEmpty ? tr('waiter.customer') : order.cliente,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.display(size: 20, letterSpacing: -0.4)),
              ),
              Icon(Symbols.chevron_right, size: 24, color: AppColors.inkA(0.4)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Symbols.table_restaurant, size: 16, color: AppColors.inkA(0.5)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(order.mesa,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body(size: 14, weight: FontWeight.w600, color: AppColors.inkA(0.65))),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: AppColors.successBg, borderRadius: BorderRadius.circular(999)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Symbols.check_circle, size: 16, color: AppColors.successText),
                const SizedBox(width: 6),
                Text(
                  ready == 1 ? tr('waiter.oneReady') : tr('waiter.nReady', {'ready': ready, 'total': total}),
                  style: AppText.body(size: 13, weight: FontWeight.w800, color: AppColors.successText),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyState() {
    return LayoutBuilder(
      builder: (_, c) => RefreshIndicator(
        color: AppColors.coral,
        onRefresh: () => _load(),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: c.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Symbols.task_alt, size: 44, color: AppColors.inkA(0.35)),
                    const SizedBox(height: 12),
                    Text(tr('waiter.queueEmpty'),
                        style: AppText.body(size: 14, weight: FontWeight.w700, color: AppColors.inkA(0.5))),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _errorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.cloud_off, size: 40, color: AppColors.inkA(0.4)),
            const SizedBox(height: 12),
            Text(tr('waiter.queueError'),
                textAlign: TextAlign.center,
                style: AppText.body(size: 13, weight: FontWeight.w600, color: AppColors.inkA(0.5))),
            const SizedBox(height: 14),
            GestureDetector(
              onTap: () => _load(),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(999)),
                child: Text(tr('waiter.retry'),
                    style: AppText.body(size: 13, weight: FontWeight.w800, color: AppColors.dune)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
