import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/core/data/app_language.dart';
import 'package:jurandir/core/data/onboarding_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('idioma do aparelho sugere en/es; o resto cai no português', () {
    expect(languageFromDeviceCode('en'), AppLanguage.en);
    expect(languageFromDeviceCode('EN'), AppLanguage.en);
    expect(languageFromDeviceCode('es'), AppLanguage.es);
    expect(languageFromDeviceCode('pt'), AppLanguage.pt);
    expect(languageFromDeviceCode('fr'), AppLanguage.pt);
    expect(languageFromDeviceCode(null), AppLanguage.pt);
  });

  test('preview não grava; continuar grava mesmo se for o padrão', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    addTearDown(c.dispose);
    final n = c.read(appLanguageProvider.notifier);

    expect(n.hasChosen, isFalse);
    n.preview(AppLanguage.es);
    expect(c.read(appLanguageProvider), AppLanguage.es);
    expect(n.hasChosen, isFalse);

    n.preview(AppLanguage.pt);
    await n.set(AppLanguage.pt, persistSame: true);
    expect(n.hasChosen, isTrue);
    expect(prefs.getString(kAppLanguagePrefKey), 'pt');
  });

  test('primeira abertura (nada salvo): português e ainda sem escolha', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    addTearDown(c.dispose);
    expect(c.read(appLanguageProvider), AppLanguage.pt);
    expect(c.read(appLanguageProvider.notifier).hasChosen, isFalse);
  });
}
