import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../../core/data/app_language.dart';
import '../../../core/data/client_profile.dart';
import '../../../core/data/onboarding_controller.dart';
import '../../../core/deeplink/menu_link.dart';
import '../../auth/auth_controller.dart';
import '../../../core/theme/app_colors.dart';

/// Próxima tela do cliente depois do splash (ou da escolha de idioma).
/// O perfil local (nome+telefone) é OBRIGATÓRIO e vem ANTES do tour. Sem
/// perfil → onboarding de perfil; com perfil → tour (só 1x) ou app.
String clientStartPath(WidgetRef ref) {
  final profile = ref.read(clientProfileProvider);
  if (!profile.isComplete) return '/profile-onboarding';
  // Abriu pelo QR da mesa (link do app): direto pro cardápio, sem o tour.
  final pending = takePendingRoute(ref);
  if (pending != null) return pending;
  return ref.read(onboardingProvider).seen ? '/home' : '/onboarding';
}

/// Splash: logo animado + tagline + barra de progresso; auto-avança em 2s.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..forward();
    _timer = Timer(const Duration(milliseconds: 2000), () {
      if (!mounted) return;
      // Sessão persistida: estab/admin/garçom voltam direto pro painel.
      final auth = ref.read(authProvider);
      if (auth.isAuthed && auth.role == 'estab') {
        context.go('/estab/pedidos');
        return;
      }
      if (auth.isAuthed && auth.role == 'admin') {
        context.go('/admin/dashboard');
        return;
      }
      if (auth.isAuthed && auth.role == 'waiter') {
        context.go('/waiter');
        return;
      }
      // Cliente: 1ª abertura → escolha do idioma; depois o fluxo normal.
      if (!ref.read(appLanguageProvider.notifier).hasChosen) {
        context.go('/language');
        return;
      }
      context.go(clientStartPath(ref));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final logo = CurvedAnimation(
      parent: _c,
      curve: const Interval(0, 0.7, curve: Curves.easeOutBack),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.ink,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedBuilder(
                animation: _c,
                builder: (context, child) {
                  final t = logo.value.clamp(0.0, 1.0);
                  return Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset(0, (1 - t) * 16),
                      child: Transform.scale(
                        scale: 0.94 + 0.06 * t,
                        child: child,
                      ),
                    ),
                  );
                },
                // Rosto do Jurandir (mascote) + logo escrito.
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipOval(
                      child: Image.asset('assets/images/mascot.png', width: 124, height: 124),
                    ),
                    const SizedBox(height: 22),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SvgPicture.asset(
                        'assets/images/jurandir-logo-horizontal.svg',
                        width: 260,
                      ),
                    ),
                  ],
                ),
              ),
              // A frase "Seu garçom digital" já vem no logo (não repete aqui).
              const SizedBox(height: 40),
              AnimatedBuilder(
                animation: _c,
                builder: (context, _) => Container(
                  width: 180,
                  height: 4,
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: AppColors.duneA(0.15),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: FractionallySizedBox(
                    widthFactor: _c.value,
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppColors.coral,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
