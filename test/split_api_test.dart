import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/core/data/models.dart';
import 'package:jurandir/core/data/public_api.dart';
import 'package:jurandir/features/split/share_view.dart';
import 'package:jurandir/features/split/split_owner.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.status, this.body);
  final int status;
  final Object body;
  RequestOptions? last;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    last = options;
    return ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

({PublicApi api, _FakeAdapter fake}) _api(int status, Object body) {
  final fake = _FakeAdapter(status, body);
  final dio = Dio(BaseOptions(baseUrl: 'https://api.example/api/public'))..httpClientAdapter = fake;
  return (api: PublicApi(dio), fake: fake);
}

const _orderJson = {
  'dbId': 'o1',
  'code': 'PED-AAAA',
  'ts': 1,
  'items': [],
  'total': 100,
  'grand': 100,
  'status': 'aguardando',
  'name': '',
  'note': '',
  'splits': [
    {'amount': 60, 'paid': false, 'code': 'K7Q2MD', 'label': 'Ana', 'inPayment': true, 'items': [{'itemIndex': 0, 'units': 1}]},
    {'amount': 40, 'paid': false, 'code': 'AB23CD'},
  ],
};

void main() {
  test('ClientShare lê código, apelido, em pagamento e itens; parte antiga sem código', () {
    final o = ClientOrder.fromJson(Map<String, dynamic>.from(_orderJson));
    final a = o.splits![0];
    expect(a.code, 'K7Q2MD');
    expect(a.label, 'Ana');
    expect(a.inPayment, isTrue);
    expect(a.items, [(itemIndex: 0, units: 1)]);
    final b = o.splits![1];
    expect(b.label, isNull);
    expect(b.inPayment, isFalse);
    expect(b.items, isNull);
    final old = ClientShare.fromJson({'amount': 50, 'paid': true, 'pixPayload': 'p'});
    expect(old.code, isNull);
  });

  group('createSplitOrder', () {
    test('envia o corpo e devolve o pedido + token do dono', () async {
      final t = _api(200, {'ok': true, 'order': _orderJson, 'split': {'ownerToken': 'tok-1', 'shares': []}});
      final r = await t.api.createSplitOrder({'payment': {'kind': 'split'}});
      expect(r.order.code, 'PED-AAAA');
      expect(r.ownerToken, 'tok-1');
      expect(t.fake.last?.path, '/orders');
    });

    test('422 split_sum → SplitRuleException("sum")', () async {
      final t = _api(422, {'ok': false, 'error': 'split_sum'});
      expect(
        () => t.api.createSplitOrder({}),
        throwsA(isA<SplitRuleException>().having((e) => e.rule, 'rule', 'sum')),
      );
    });
  });

  group('shareView', () {
    test('404 → null', () async {
      expect(await _api(404, {'error': 'notFound'}).api.shareView('AAAAAA'), isNull);
    });
    test('200 → campos da parte', () async {
      final t = _api(200, {
        'share': {
          'code': 'K7Q2MD', 'label': 'Ana', 'personIndex': 0, 'amount': 25, 'paid': false, 'inPayment': false,
          'items': [{'name': 'Chopp', 'units': 1, 'unitPrice': 12}],
          'order': {'code': 'PED-AAAA', 'status': 'AWAITING_PAYMENT', 'total': 100, 'paidCount': 1, 'shareCount': 4, 'remaining': 75},
          'est': {'name': 'Bar', 'slug': 'bar-x', 'logo': null},
          'methods': {'pix': true, 'credit': true, 'debit': true, 'googlePay': true, 'applePay': false},
          'gateways': {'pix': 'TUNA', 'credit': 'TUNA', 'debit': 'TUNA', 'googlePay': 'TUNA', 'applePay': 'PAGARME'},
        },
      });
      final v = (await t.api.shareView('k7q2md'))!;
      expect(t.fake.last?.path, '/split/K7Q2MD');
      expect(v.amount, 25);
      expect(v.label, 'Ana');
      expect(v.items.single.name, 'Chopp');
      expect(v.order.paidCount, 1);
      expect(v.order.remaining, 75);
      expect(v.est.slug, 'bar-x');
      expect(v.googlePay, isTrue);
      expect(v.gatewayFor('debit'), 'TUNA');
    });
  });

  group('payShare', () {
    test('Pix → QR', () async {
      final t = _api(200, {'ok': true, 'status': 'pending', 'pix': {'payload': '000201', 'qrImage': 'img'}});
      final r = await t.api.payShare('K7Q2MD', {'method': 'pix'});
      expect(r.status, 'pending');
      expect(r.pix?.payload, '000201');
      expect(t.fake.last?.path, '/split/K7Q2MD/pay');
    });
    test('409 inPayment → error inPayment (sem lançar)', () async {
      final r = await _api(409, {'ok': false, 'status': 'pending', 'error': 'inPayment'}).api.payShare('K7Q2MD', {'method': 'pix'});
      expect(r.error, 'inPayment');
    });
    test('desafio 3DS vem parseado', () async {
      final r = await _api(200, {'ok': true, 'status': 'pending', 'challenge': {'url': 'https://acs.example', 'token': 'jwt'}})
          .api
          .payShare('K7Q2MD', {'method': 'debit'});
      expect(r.challenge, isNotNull);
    });
  });

  group('shareSession', () {
    for (final c in [(404, 'notFound'), (409, 'inPayment'), (403, 'notTuna'), (502, 'unavailable')]) {
      test('${c.$1} → erro sem lançar', () async {
        final r = await _api(c.$1, {'error': c.$2}).api.shareSession('K7Q2MD', 'credit');
        expect(r.session, isNull);
        expect(r.error, c.$1 == 502 ? 'unavailable' : c.$2);
      });
    }
    test('200 → sessão', () async {
      final t = _api(200, {'sessionId': 's', 'tokenUrl': 'https://token.example'});
      final r = await t.api.shareSession('K7Q2MD', 'debit');
      expect(r.session?.sessionId, 's');
      expect(t.fake.last?.data, {'method': 'debit'});
    });
  });

  test('shareStatus → status; erro → null', () async {
    expect(await _api(200, {'status': 'paid'}).api.shareStatus('K7Q2MD'), 'paid');
    expect(await _api(500, {}).api.shareStatus('K7Q2MD'), isNull);
  });

  group('editSplit', () {
    test('200 → ok', () async {
      final t = _api(200, {'ok': true});
      final r = await t.api.editSplit('o1', 'tok', [{'amount': 50}, {'amount': 50}]);
      expect(r.ok, isTrue);
      expect(t.fake.last?.method, 'PATCH');
      expect(t.fake.last?.path, '/split/order/o1');
    });
    test('409 → started; 403 → forbidden; 422 → regra', () async {
      expect((await _api(409, {'ok': false, 'error': 'started'}).api.editSplit('o1', 't', [])).error, 'started');
      expect((await _api(403, {'ok': false, 'error': 'forbidden'}).api.editSplit('o1', 't', [])).error, 'forbidden');
      expect((await _api(422, {'ok': false, 'error': 'split_min'}).api.editSplit('o1', 't', [])).error, 'min');
    });
  });

  test('token do dono: salva, lê e guarda no máximo 20', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = SplitOwnerStore(prefs);
    for (var i = 1; i <= 21; i++) {
      await store.save('o$i', 't$i');
    }
    expect(store.tokenFor('o1'), isNull);
    expect(store.tokenFor('o2'), 't2');
    expect(store.tokenFor('o21'), 't21');
  });
}
