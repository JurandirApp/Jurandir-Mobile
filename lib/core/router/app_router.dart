import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/admin/presentation/admin_backlog_screen.dart';
import '../../features/admin/presentation/admin_buscas_screen.dart';
import '../../features/admin/presentation/admin_cadastros_screen.dart';
import '../../features/admin/presentation/admin_conta_screen.dart';
import '../../features/admin/presentation/admin_dashboard_screen.dart';
import '../../features/admin/presentation/admin_faturamento_screen.dart';
import '../../features/admin/presentation/admin_pagamentos_screen.dart';
import '../../features/admin/presentation/admin_repasse_debito_screen.dart';
import '../../features/admin/presentation/admin_taxas_screen.dart';
import '../../features/auth/auth_controller.dart';
import '../../features/buscar/presentation/buscar_screen.dart';
import '../../features/checkout/presentation/card_wait_screen.dart';
import '../../features/checkout/presentation/checkout_screen.dart';
import '../../features/checkout/presentation/pix_screen.dart';
import '../../features/checkout/presentation/split_screen.dart';
import '../../features/split/share_pay_screen.dart';
import '../deeplink/menu_link.dart';
import '../../features/done/presentation/done_screen.dart';
import '../../features/estab/presentation/estab_auditoria_screen.dart';
import '../../features/estab/presentation/estab_cardapio_screen.dart';
import '../../features/estab/presentation/estab_config_screen.dart';
import '../../features/estab/presentation/estab_fiscal_screen.dart';
import '../../features/estab/presentation/estab_ia_screen.dart';
import '../../features/estab/presentation/estab_tuna_bank_screen.dart';
import '../../features/estab/presentation/estab_conta_screen.dart';
import '../../features/estab/presentation/estab_garcons_screen.dart';
import '../../features/estab/presentation/estab_rastreio_screen.dart';
import '../../features/estab/presentation/estab_mesa_screen.dart';
import '../../features/estab/presentation/estab_kpis_screen.dart';
import '../../features/estab/presentation/estab_pedidos_screen.dart';
import '../../features/estab/presentation/estab_perfil_screen.dart';
import '../../features/estab/presentation/estab_qr_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/login/presentation/login_screen.dart';
import '../../features/menu/presentation/menu_screen.dart';
import '../../features/onboarding/presentation/language_onboarding_screen.dart';
import '../../features/onboarding/presentation/onboarding_screen.dart';
import '../../features/onboarding/presentation/profile_onboarding_screen.dart';
import '../../features/pedidos/presentation/pedidos_screen.dart';
import '../../features/perfil/presentation/perfil_screen.dart';
import '../../features/scanner/presentation/scanner_screen.dart';
import '../../features/shell/admin_scaffold.dart';
import '../../features/shell/client_mode.dart';
import '../../features/shell/client_scaffold.dart';
import '../../features/shell/estab_scaffold.dart';
import '../../features/splash/presentation/splash_screen.dart';
import '../../features/waiter/presentation/waiter_order_screen.dart';
import '../../features/waiter/presentation/waiter_ready_screen.dart';
import '../data/client_profile.dart';

/// Rotas que exigem perfil local do cliente completo (nome + telefone).
/// Fora dessa lista: splash, escolha de idioma, onboarding de perfil, login e as áreas de
/// estabelecimento/admin/garçom (não passam pelo gate — o garçom não tem
/// perfil local de cliente). A apresentação (tour) NÃO é isenta: o nome+telefone
/// é obrigatório e vem ANTES do tour.
bool _isClientGatedRoute(String location) {
  const openPrefixes = ['/estab', '/admin', '/waiter'];
  const openPaths = ['/', '/language', '/profile-onboarding', '/login'];
  if (openPaths.contains(location)) return false;
  return !openPrefixes.any((p) => location.startsWith(p));
}

/// Telas do cliente que uma sessão de equipe (estab/garçom logado) pode abrir
/// SEM o perfil local de cliente: só navegação, nada de pagar. É o "modo
/// cliente" do dono (ver o próprio cardápio) e o "voltar" do garçom (Perfil).
/// O checkout continua exigindo nome+telefone.
const _staffBrowsePaths = ['/perfil', '/menu'];

/// Precisa do perfil local de cliente pra abrir `location`?
/// No modo visualização (`preview`, equipe vendo como o cliente) nenhuma tela
/// do cliente exige o perfil — lá não se paga nem se cria pedido.
bool needsClientProfile(String location, {required bool staffSession, bool preview = false}) {
  if (!_isClientGatedRoute(location)) return false;
  if (preview) return false;
  if (staffSession && _staffBrowsePaths.contains(location)) return false;
  return true;
}

/// Rotas do app:
/// - Splash / Onboarding: tela cheia.
/// - Shell do cliente (bottom nav): /home, /buscar, /pedidos, /perfil.
/// - Tela cheia: /menu, /checkout, /done, /scanner, /login, /waiter,
///   /waiter/deliver.
///
/// TODO(migração): shells de Estabelecimento e Admin.
final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/',
    // Gate do perfil local do cliente: sem login, sem servidor — só nome e
    // telefone (`clientProfileProvider`, salvos em shared_preferences).
    // Se incompleto, qualquer rota "de cliente" redireciona pro onboarding
    // de perfil; uma vez salvo, o próprio gate libera a navegação normal
    // (não bloqueia depois de completo, nem trava se o usuário voltar lá).
    redirect: (context, state) {
      final loc = state.matchedLocation;
      // Área do garçom: exige sessão autenticada com role WAITER; senão,
      // manda pro login (não passa pelo gate de perfil do cliente abaixo).
      if (loc.startsWith('/waiter')) {
        final auth = ref.read(authProvider);
        if (!auth.isAuthed || auth.role != 'waiter') {
          return '/login';
        }
        return null;
      }
      final profile = ref.read(clientProfileProvider);
      final auth = ref.read(authProvider);
      final staff = auth.isAuthed && (auth.role == 'estab' || auth.role == 'waiter');
      final preview = ref.read(previewModeProvider);
      if (!profile.isComplete && needsClientProfile(loc, staffSession: staff, preview: preview)) {
        // Link da parte da conta dividida: guarda o código e volta pra ele
        // depois do cadastro (o perfil continua obrigatório).
        if (loc.startsWith('/pagar/')) {
          ref.read(pendingShareCodeProvider.notifier).set(loc.substring('/pagar/'.length).toUpperCase());
        }
        return '/profile-onboarding';
      }
      if (profile.isComplete && loc == '/profile-onboarding') {
        return '/home';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/', builder: (context, state) => const SplashScreen()),
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/language',
        builder: (context, state) => const LanguageOnboardingScreen(),
      ),
      GoRoute(
        path: '/profile-onboarding',
        builder: (context, state) => const ProfileOnboardingScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            ClientScaffold(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/home', builder: (context, state) => const HomeScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/buscar', builder: (context, state) => const BuscarScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/pedidos', builder: (context, state) => const PedidosScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/perfil', builder: (context, state) => const PerfilScreen()),
            ],
          ),
        ],
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            EstabScaffold(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(path: '/estab/pedidos', builder: (context, state) => const EstabPedidosScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/estab/cardapio', builder: (context, state) => const EstabCardapioScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/estab/qr', builder: (context, state) => const EstabQrScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/estab/kpis', builder: (context, state) => const EstabKpisScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/estab/conta',
              builder: (context, state) => const EstabContaScreen(),
              routes: [
                GoRoute(path: 'garcons', builder: (context, state) => const EstabGarconsScreen()),
                GoRoute(
                  path: 'rastreio',
                  builder: (context, state) => const EstabRastreioScreen(),
                  routes: [
                    GoRoute(path: 'mesa', builder: (context, state) => const EstabMesaScreen()),
                  ],
                ),
                GoRoute(path: 'auditoria', builder: (context, state) => const EstabAuditoriaScreen()),
                GoRoute(path: 'perfil', builder: (context, state) => const EstabPerfilScreen()),
                GoRoute(path: 'config', builder: (context, state) => const EstabConfigScreen()),
                GoRoute(path: 'fiscal', builder: (context, state) => const EstabFiscalScreen()),
                GoRoute(path: 'ia', builder: (context, state) => const EstabIaScreen()),
                GoRoute(path: 'banco', builder: (context, state) => const EstabTunaBankScreen()),
              ],
            ),
          ]),
        ],
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AdminScaffold(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(path: '/admin/dashboard', builder: (context, state) => const AdminDashboardScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/admin/faturamento', builder: (context, state) => const AdminFaturamentoScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/admin/buscas', builder: (context, state) => const AdminBuscasScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/admin/backlog', builder: (context, state) => const AdminBacklogScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/admin/conta',
              builder: (context, state) => const AdminContaScreen(),
              routes: [
                GoRoute(path: 'cadastros', builder: (context, state) => const AdminCadastrosScreen()),
                GoRoute(path: 'taxas', builder: (context, state) => const AdminTaxasScreen()),
                GoRoute(path: 'pagamentos', builder: (context, state) => const AdminPagamentosScreen()),
                GoRoute(path: 'repasse-debito', builder: (context, state) => const AdminRepasseDebitoScreen()),
              ],
            ),
          ]),
        ],
      ),
      GoRoute(path: '/menu', builder: (context, state) => const MenuScreen()),
      GoRoute(
        path: '/checkout',
        builder: (context, state) => const CheckoutScreen(),
      ),
      GoRoute(path: '/pix', builder: (context, state) => const PixScreen()),
      GoRoute(path: '/split', builder: (context, state) => const SplitScreen()),
      GoRoute(
        path: '/pagar/:code',
        builder: (context, state) => SharePayScreen(code: (state.pathParameters['code'] ?? '').toUpperCase()),
      ),
      GoRoute(path: '/pagamento', builder: (context, state) => const CardWaitScreen()),
      GoRoute(path: '/done', builder: (context, state) => const DoneScreen()),
      GoRoute(path: '/scanner', builder: (context, state) => const ScannerScreen()),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(path: '/waiter', builder: (context, state) => const WaiterReadyScreen()),
      GoRoute(path: '/waiter/order', builder: (context, state) => const WaiterOrderScreen()),
    ],
  );
});
