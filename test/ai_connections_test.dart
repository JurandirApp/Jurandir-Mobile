import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/core/data/public_api.dart';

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

void main() {
  test('aiConnections lê endereço, conexões ativas/desconectadas e histórico', () async {
    final t = _api(200, {
      'connectorUrl': 'https://jurandir.app.br/api/mcp',
      'connections': [
        {'id': 'c1', 'clientName': 'Claude', 'createdAt': '2026-12-01T12:00:00.000Z', 'lastUsedAt': '2026-12-02T10:00:00.000Z', 'revokedAt': null},
        {'id': 'c2', 'clientName': 'ChatGPT', 'createdAt': '2026-11-30T12:00:00.000Z', 'lastUsedAt': null, 'revokedAt': '2026-12-01T09:00:00.000Z'},
      ],
      'audit': [
        {'tool': 'cardapio_criar_itens', 'summary': '3 itens', 'clientName': 'Claude', 'createdAt': '2026-12-02T10:00:00.000Z'},
      ],
    });
    final d = await t.api.aiConnections('TOK');
    expect(t.fake.last!.path, '/establishment/ai-connections');
    expect(t.fake.last!.headers['Authorization'], 'Bearer TOK');
    expect(d.connectorUrl, 'https://jurandir.app.br/api/mcp');
    expect(d.active.map((c) => c.id), ['c1']);
    expect(d.revoked.map((c) => c.id), ['c2']);
    expect(d.active.first.lastUsedAt, DateTime.parse('2026-12-02T10:00:00.000Z').toLocal());
    expect(d.audit.single.summary, '3 itens');
    expect(d.audit.single.clientName, 'Claude');
  });

  test('revokeAiConnection: true no 200, false no 404', () async {
    final ok = _api(200, {'ok': true});
    expect(await ok.api.revokeAiConnection('TOK', 'c1'), isTrue);
    expect(ok.fake.last!.data, {'connectionId': 'c1'});
    expect(ok.fake.last!.method, 'POST');
    final nf = _api(404, {'error': 'not found'});
    expect(await nf.api.revokeAiConnection('TOK', 'x'), isFalse);
  });
}
