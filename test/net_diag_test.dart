import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/core/api/net_diag.dart';

DioException ex(DioExceptionType t, [Object? error]) =>
    DioException(requestOptions: RequestOptions(path: '/establishments'), type: t, error: error);

void main() {
  test('timeouts e o tempo máximo viram net_timeout', () {
    expect(NetDiagInterceptor.classify(ex(DioExceptionType.connectionTimeout)).ev, 'net_timeout');
    expect(NetDiagInterceptor.classify(ex(DioExceptionType.receiveTimeout)).ev, 'net_timeout');
    final hard = NetDiagInterceptor.classify(ex(DioExceptionType.cancel, 'hard-timeout'));
    expect(hard.ev, 'net_timeout');
    expect(hard.type, 'hardTimeout');
  });

  test('falha de conexão/certificado vira net_error', () {
    expect(NetDiagInterceptor.classify(ex(DioExceptionType.connectionError, 'HandshakeException')).ev, 'net_error');
    expect(NetDiagInterceptor.classify(ex(DioExceptionType.badCertificate)).ev, 'net_error');
  });

  test('cancelamento pelo próprio app não é relatado', () {
    expect(NetDiagInterceptor.classify(ex(DioExceptionType.cancel)).ev, '');
  });
}
