import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/core/data/public_api.dart';
import 'package:jurandir/features/estab/fiscal/invoice_report.dart';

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

const _json = {
  'report': {
    'rows': [
      {
        'id': 'o1',
        'number': 101,
        'code': 'PED-ABC',
        'at': '2026-12-02T00:35:00.000Z',
        'table': 'Mesa 4',
        'items': [
          {'name': 'Chopp', 'qty': 2, 'unitPrice': 15, 'amount': 30, 'fiscal': null},
        ],
        'subtotal': 30,
        'serviceFee': 3,
        'platformFee': 0.33,
        'total': 33.33,
        'methods': ['PIX', 'DEBIT'],
        'split': true,
        'issued': true,
        'issuedBy': 'auto',
      },
    ],
    'summary': {
      'orders': 1,
      'subtotal': 30,
      'serviceFee': 3,
      'platformFee': 0.33,
      'total': 33.33,
      'issued': 1,
      'pending': 0,
      'byMethod': {'PIX': 20, 'CREDIT': 0, 'DEBIT': 13.33, 'OTHER': 0},
      'byProduct': [
        {'name': 'Chopp', 'qty': 2, 'amount': 30, 'fiscal': {'ncm': '22030000'}},
      ],
    },
  },
  'sheetUrl': 'https://x/api/painel/relatorio-nf?de=2026-12-01&ate=2026-12-01&t=T',
  'pdfUrl': 'https://x/painel/relatorio-nf?de=2026-12-01&ate=2026-12-01&t=T',
};

void main() {
  test('InvoiceReportData lê resumo, pedidos e links', () {
    final r = InvoiceReportData.fromJson(Map<String, dynamic>.from(_json));
    expect(r.sheetUrl, endsWith('t=T'));
    expect(r.summary.total, 33.33);
    expect(r.summary.byMethod['DEBIT'], 13.33);
    expect(r.summary.byProduct.single.ncm, '22030000');
    final row = r.rows.single;
    expect(row.number, 101);
    expect(row.auto, isTrue);
    expect(row.split, isTrue);
    expect(row.methods, ['PIX', 'DEBIT']);
    expect(row.at.toUtc(), DateTime.utc(2026, 12, 2, 0, 35));
    expect(row.items.single.qty, 2);
  });

  test('pedidos do mais novo para o mais antigo e filtro de pendentes', () {
    final rows = [
      InvoiceRow.fromJson({'id': 'a', 'at': '2026-12-01T10:00:00Z', 'issued': false}),
      InvoiceRow.fromJson({'id': 'b', 'at': '2026-12-01T12:00:00Z', 'issued': true, 'issuedBy': 'manual'}),
    ];
    expect(visibleRows(rows, onlyPending: false).map((r) => r.id), ['b', 'a']);
    expect(visibleRows(rows, onlyPending: true).map((r) => r.id), ['a']);
  });

  test('períodos rápidos em datas', () {
    final now = DateTime(2026, 12, 2, 15);
    expect(presetRange(InvoicePreset.hoje, now), (from: '2026-12-02', to: '2026-12-02'));
    expect(presetRange(InvoicePreset.ontem, now), (from: '2026-12-01', to: '2026-12-01'));
    expect(presetRange(InvoicePreset.d7, now), (from: '2026-11-26', to: '2026-12-02'));
  });

  test('invoiceReport chama a rota com período, idioma e token', () async {
    final a = _api(200, _json);
    final r = await a.api.invoiceReport('TOK', from: '2026-12-01', to: '2026-12-01', lang: 'es');
    expect(r.rows, hasLength(1));
    expect(a.fake.last!.path, '/establishment/invoice-report');
    expect(a.fake.last!.queryParameters, {'de': '2026-12-01', 'ate': '2026-12-01', 'lang': 'es'});
    expect(a.fake.last!.headers['Authorization'], 'Bearer TOK');
  });

  test('markInvoiceIssued manda ids e estado; erro vira -1', () async {
    final ok = _api(200, {'ok': true, 'count': 2});
    expect(await ok.api.markInvoiceIssued('TOK', ['a', 'b'], true), 2);
    expect(ok.fake.last!.method, 'POST');
    expect(ok.fake.last!.data, {'orderIds': ['a', 'b'], 'issued': true});
    final bad = _api(422, {'error': 'invalid'});
    expect(await bad.api.markInvoiceIssued('TOK', ['a'], true), -1);
  });
}
