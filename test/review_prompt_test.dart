import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/core/data/models.dart';
import 'package:jurandir/core/review_prompt.dart';
import 'package:shared_preferences/shared_preferences.dart';

ClientOrder _order(String status) => ClientOrder(
  code: 'A1',
  ts: 0,
  items: const [],
  total: 10,
  grand: 10,
  status: status,
  name: 'Ana',
  note: '',
);

void main() {
  late SharedPreferences prefs;
  late int requests;
  late bool available;

  ReviewPrompter prompter() => ReviewPrompter(
    prefs: prefs,
    isAvailable: () async => available,
    request: () async => requests++,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    requests = 0;
    available = true;
  });

  test('pedido entregue → pede a avaliação', () async {
    expect(await prompter().maybeAsk([_order('entregue')]), isTrue);
    expect(requests, 1);
  });

  test('só pago ou aguardando → não pede (ainda não recebeu)', () async {
    expect(await prompter().maybeAsk([_order('aguardando'), _order('producao')]), isFalse);
    expect(requests, 0);
  });

  test('pede uma vez só, mesmo com novos pedidos entregues', () async {
    await prompter().maybeAsk([_order('entregue')]);
    expect(await prompter().maybeAsk([_order('entregue'), _order('entregue')]), isFalse);
    expect(requests, 1);
  });

  test('celular sem a janelinha de avaliação → não marca, tenta de novo depois', () async {
    available = false;
    expect(await prompter().maybeAsk([_order('entregue')]), isFalse);
    expect(requests, 0);
    available = true;
    expect(await prompter().maybeAsk([_order('entregue')]), isTrue);
    expect(requests, 1);
  });

  test('duas chamadas ao mesmo tempo (tela redesenhada) → uma janelinha só', () async {
    final p = prompter();
    final r = await Future.wait([
      p.maybeAsk([_order('entregue')]),
      p.maybeAsk([_order('entregue')]),
    ]);
    expect(r.where((x) => x).length, 1);
    expect(requests, 1);
  });

  test('erro da loja não derruba a tela e não fica pedindo em loop', () async {
    final p = ReviewPrompter(
      prefs: prefs,
      isAvailable: () async => true,
      request: () async => throw Exception('play indisponível'),
    );
    expect(await p.maybeAsk([_order('entregue')]), isFalse);
    expect(await prompter().maybeAsk([_order('entregue')]), isFalse);
    expect(requests, 0);
  });
}
