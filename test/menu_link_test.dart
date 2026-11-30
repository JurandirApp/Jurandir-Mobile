import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/core/deeplink/menu_link.dart';

void main() {
  MenuLink? p(String s) => parseMenuLink(Uri.parse(s));

  test('QR de mesa do site → cardápio + mesa', () {
    expect(p('https://jurandir.app.br/bruxa-bar-latino-ms7t7pkx?local=Mesa%2001'),
        (slug: 'bruxa-bar-latino-ms7t7pkx', local: 'Mesa 01'));
    expect(p('https://jurandir.app.br/es/bar-do-ze?local=Guarda-sol%203'),
        (slug: 'bar-do-ze', local: 'Guarda-sol 3'));
  });

  test('formato antigo do app (?est=) também abre', () {
    expect(p('https://jurandir.app.br/?est=bar-do-ze&local=Mesa%202'), (slug: 'bar-do-ze', local: 'Mesa 2'));
  });

  test('sem mesa → só o cardápio', () {
    expect(p('https://jurandir.app.br/bar-do-ze'), (slug: 'bar-do-ze', local: null));
  });

  test('páginas do site e outros domínios não são cardápio', () {
    expect(p('https://jurandir.app.br/'), isNull);
    expect(p('https://jurandir.app.br/painel'), isNull);
    expect(p('https://jurandir.app.br/painel/qr-lote?local=x'), isNull);
    expect(p('https://jurandir.app.br/login'), isNull);
    expect(p('https://jurandir.app.br/en'), isNull);
    expect(p('https://outro.com/bar-do-ze?local=Mesa%201'), isNull);
  });
}
