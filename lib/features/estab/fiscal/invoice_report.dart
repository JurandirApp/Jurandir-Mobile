// Relatório para nota fiscal (do servidor `/establishment/invoice-report`):
// vendas pagas do período organizadas pro bar emitir as notas no sistema dele,
// + links temporários da planilha e do PDF.

double _d(Object? v) => (v as num?)?.toDouble() ?? 0;
int _i(Object? v) => (v as num?)?.toInt() ?? 0;

class InvoiceItem {
  final String name;
  final int qty;
  final double amount;
  const InvoiceItem({required this.name, required this.qty, required this.amount});

  factory InvoiceItem.fromJson(Map<String, dynamic> j) =>
      InvoiceItem(name: (j['name'] as String?) ?? '', qty: _i(j['qty']), amount: _d(j['amount']));
}

class InvoiceRow {
  final String id;
  final int number;
  final String code;
  final DateTime at;
  final String table;
  final List<InvoiceItem> items;
  final double total;
  /// PIX | CREDIT | DEBIT | OTHER
  final List<String> methods;
  final bool split;
  final bool issued;
  /// Nota autorizada pela emissão automática do Jurandir (não desmarca à mão).
  final bool auto;

  const InvoiceRow({
    required this.id,
    required this.number,
    required this.code,
    required this.at,
    required this.table,
    required this.items,
    required this.total,
    required this.methods,
    required this.split,
    required this.issued,
    required this.auto,
  });

  factory InvoiceRow.fromJson(Map<String, dynamic> j) => InvoiceRow(
        id: (j['id'] as String?) ?? '',
        number: _i(j['number']),
        code: (j['code'] as String?) ?? '',
        at: DateTime.tryParse((j['at'] as String?) ?? '')?.toLocal() ?? DateTime.fromMillisecondsSinceEpoch(0),
        table: (j['table'] as String?) ?? '',
        items: ((j['items'] as List?) ?? const [])
            .map((e) => InvoiceItem.fromJson(e as Map<String, dynamic>))
            .toList(),
        total: _d(j['total']),
        methods: ((j['methods'] as List?) ?? const []).whereType<String>().toList(),
        split: j['split'] == true,
        issued: j['issued'] == true,
        auto: j['issuedBy'] == 'auto',
      );
}

class InvoiceProduct {
  final String name;
  final int qty;
  final double amount;
  final String? ncm;
  const InvoiceProduct({required this.name, required this.qty, required this.amount, this.ncm});

  factory InvoiceProduct.fromJson(Map<String, dynamic> j) => InvoiceProduct(
        name: (j['name'] as String?) ?? '',
        qty: _i(j['qty']),
        amount: _d(j['amount']),
        ncm: (j['fiscal'] is Map) ? (j['fiscal'] as Map)['ncm'] as String? : null,
      );
}

class InvoiceSummary {
  final int orders;
  final double subtotal;
  final double total;
  final int pending;
  final Map<String, double> byMethod;
  final List<InvoiceProduct> byProduct;

  const InvoiceSummary({
    required this.orders,
    required this.subtotal,
    required this.total,
    required this.pending,
    required this.byMethod,
    required this.byProduct,
  });

  factory InvoiceSummary.fromJson(Map<String, dynamic> j) => InvoiceSummary(
        orders: _i(j['orders']),
        subtotal: _d(j['subtotal']),
        total: _d(j['total']),
        pending: _i(j['pending']),
        byMethod: {
          for (final e in ((j['byMethod'] as Map?) ?? const {}).entries) e.key as String: _d(e.value),
        },
        byProduct: ((j['byProduct'] as List?) ?? const [])
            .map((e) => InvoiceProduct.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class InvoiceReportData {
  final List<InvoiceRow> rows;
  final InvoiceSummary summary;
  final String sheetUrl;
  final String pdfUrl;

  const InvoiceReportData({required this.rows, required this.summary, required this.sheetUrl, required this.pdfUrl});

  factory InvoiceReportData.fromJson(Map<String, dynamic> j) {
    final r = (j['report'] as Map<String, dynamic>?) ?? const {};
    return InvoiceReportData(
      rows: ((r['rows'] as List?) ?? const []).map((e) => InvoiceRow.fromJson(e as Map<String, dynamic>)).toList(),
      summary: InvoiceSummary.fromJson((r['summary'] as Map<String, dynamic>?) ?? const {}),
      sheetUrl: (j['sheetUrl'] as String?) ?? '',
      pdfUrl: (j['pdfUrl'] as String?) ?? '',
    );
  }
}

/// Pedidos pra tela: mais novo primeiro; opcionalmente só os sem nota.
List<InvoiceRow> visibleRows(List<InvoiceRow> rows, {required bool onlyPending}) {
  final list = rows.where((r) => !onlyPending || !r.issued).toList()
    ..sort((a, b) => b.at.compareTo(a.at));
  return list;
}

enum InvoicePreset { hoje, ontem, d7, custom }

String ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Período rápido em datas "AAAA-MM-DD" (data local do aparelho).
({String from, String to}) presetRange(InvoicePreset p, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  switch (p) {
    case InvoicePreset.ontem:
      final y = today.subtract(const Duration(days: 1));
      return (from: ymd(y), to: ymd(y));
    case InvoicePreset.d7:
      return (from: ymd(today.subtract(const Duration(days: 6))), to: ymd(today));
    case InvoicePreset.hoje:
    case InvoicePreset.custom:
      return (from: ymd(today), to: ymd(today));
  }
}
