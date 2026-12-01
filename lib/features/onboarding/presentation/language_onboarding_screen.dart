import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/data/app_language.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_button.dart';
import '../../../l10n/i18n.dart';
import '../../splash/presentation/splash_screen.dart';

/// Escolha do idioma na 1ª abertura do app (antes do perfil e do tour).
///
/// Já vem marcado o idioma do aparelho. Tocar numa opção troca a tela na hora
/// (sem gravar); "Continuar" grava a escolha — daí em diante não aparece mais
/// (dá pra trocar no Perfil).
class LanguageOnboardingScreen extends ConsumerStatefulWidget {
  const LanguageOnboardingScreen({super.key});

  @override
  ConsumerState<LanguageOnboardingScreen> createState() =>
      _LanguageOnboardingScreenState();
}

class _LanguageOnboardingScreenState
    extends ConsumerState<LanguageOnboardingScreen> {
  @override
  void initState() {
    super.initState();
    final suggested = deviceSuggestedLanguage();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(appLanguageProvider.notifier).preview(suggested);
    });
  }

  Future<void> _continue() async {
    final notifier = ref.read(appLanguageProvider.notifier);
    await notifier.set(ref.read(appLanguageProvider), persistSame: true);
    if (!mounted) return;
    context.go(clientStartPath(ref));
  }

  @override
  Widget build(BuildContext context) {
    final selected = ref.watch(appLanguageProvider);
    final pad = MediaQuery.paddingOf(context);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.ink,
        body: Padding(
          padding: EdgeInsets.fromLTRB(24, pad.top + 24, 24, pad.bottom + 40),
          child: Column(
            children: [
              // Rola quando não cabe (celular deitado) — antes o botão
              // "Continuar" ficava por cima das opções.
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 96,
                            height: 96,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: AppColors.coral,
                              borderRadius: BorderRadius.circular(28),
                            ),
                            child: const Icon(
                              Symbols.language,
                              size: 48,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 28),
                          Text(
                            context.tr('onboarding.langTitle').toUpperCase(),
                            textAlign: TextAlign.center,
                            style: AppText.onboardTitle.copyWith(
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 28),
                          for (final l in AppLanguage.values) ...[
                            _LangOption(
                              label: l.label,
                              selected: l == selected,
                              onTap: () => ref
                                  .read(appLanguageProvider.notifier)
                                  .preview(l),
                            ),
                            const SizedBox(height: 10),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              AppButton.primary(
                label: context.tr('common.continue'),
                onPressed: _continue,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LangOption extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _LangOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.coral.withValues(alpha: 0.14)
                : AppColors.duneA(0.06),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? AppColors.coral : AppColors.duneA(0.18),
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: AppText.body(
                    size: 16,
                    weight: FontWeight.w700,
                    color: selected ? Colors.white : AppColors.duneA(0.85),
                  ),
                ),
              ),
              Icon(
                selected
                    ? Symbols.check_circle
                    : Symbols.radio_button_unchecked,
                color: selected ? AppColors.coral : AppColors.duneA(0.4),
                fill: selected ? 1 : 0,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
