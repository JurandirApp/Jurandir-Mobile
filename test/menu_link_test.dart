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

  group('parseShareLink (conta dividida)', () {
    String? p(String u) => parseShareLink(Uri.parse(u));
    test('aceita /pagar/<código> (maiúsc./minúsc., com idioma)', () {
      expect(p('https://jurandir.app.br/pagar/K7Q2MD'), 'K7Q2MD');
      expect(p('https://jurandir.app.br/pagar/k7q2md'), 'K7Q2MD');
      expect(p('https://www.jurandir.app.br/en/pagar/K7Q2MD'), 'K7Q2MD');
    });
    test('recusa código inválido, outro host e outros caminhos', () {
      expect(p('https://jurandir.app.br/pagar/K7Q2M'), isNull);
      expect(p('https://jurandir.app.br/pagar/K7Q2M0'), isNull);
      expect(p('https://outro.com/pagar/K7Q2MD'), isNull);
      expect(p('https://jurandir.app.br/bar-do-ze'), isNull);
    });
    test('link da parte não é cardápio', () {
      expect(parseMenuLink(Uri.parse('https://jurandir.app.br/pagar/K7Q2MD')), isNull);
      expect(parseMenuLink(Uri.parse('https://jurandir.app.br/pagar')), isNull);
    });
  });
}
