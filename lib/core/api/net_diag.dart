// Diagnóstico de conexão (sem dado pessoal): quando uma chamada à API falha ou
// estoura o tempo, o app avisa o servidor (`GET /diag?ev=net_*`, guardado na
// tabela DiagEvent) com o tipo do erro + modelo/Android do aparelho. Serve pra
// investigar "o app fica só carregando" em celulares que a gente não tem.
//
// Também garante um TEMPO MÁXIMO por chamada: o connect/receiveTimeout do Dio não
// cobre tudo (ex.: a resolução do endereço), e a tela não pode ficar no
// esqueleto pra sempre — estourou, vira erro com "Tentar de novo".

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';

const kRequestHardTimeout = Duration(seconds: 25);
const _hardTimeoutReason = 'hard-timeout';

/// Interceptor: tempo máximo por chamada + relato do erro (1 por rota/minuto).
class NetDiagInterceptor extends Interceptor {
  NetDiagInterceptor(this._baseUrl);
  final String _baseUrl;
  final Map<String, DateTime> _lastSent = {};
  Map<String, Object?>? _device;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (!options.path.contains('/diag')) {
      final token = options.cancelToken ?? CancelToken();
      options.cancelToken = token;
      Timer(kRequestHardTimeout, () {
        if (!token.isCancelled) token.cancel(_hardTimeoutReason);
      });
    }
    handler.next(options);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    unawaited(_report(err));
    handler.next(err);
  }

  /// Classifica o erro pra o relatório (pura — testável).
  static ({String ev, String type}) classify(DioException e) {
    final hard = e.type == DioExceptionType.cancel && e.error == _hardTimeoutReason;
    if (e.type == DioExceptionType.cancel && !hard) return (ev: '', type: 'cancel');
    final timeout = hard ||
        e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.sendTimeout;
    return (ev: timeout ? 'net_timeout' : 'net_error', type: hard ? 'hardTimeout' : e.type.name);
  }

  Future<void> _report(DioException e) async {
    try {
      final c = classify(e);
      if (c.ev.isEmpty) return; // cancelado pelo próprio app
      final path = e.requestOptions.path;
      if (path.contains('/diag')) return;
      final status = e.response?.statusCode;
      if (status != null && status < 500) return; // 401/404/409 são respostas válidas
      final now = DateTime.now();
      final last = _lastSent[path];
      if (last != null && now.difference(last) < const Duration(minutes: 1)) return;
      _lastSent[path] = now;
      _device ??= await _deviceInfo();
      final dio = Dio(BaseOptions(baseUrl: _baseUrl, connectTimeout: const Duration(seconds: 10)));
      await dio.get<void>('/diag', queryParameters: {
        'ev': c.ev,
        'type': c.type,
        'path': path.length > 80 ? path.substring(0, 80) : path,
        'status': status?.toString() ?? '',
        'err': '${e.error ?? e.message ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim(),
        'model': '${_device?['model'] ?? ''}',
        'android': '${_device?['android'] ?? ''}',
        'sdk': '${_device?['sdk'] ?? ''}',
      });
    } catch (_) {
      // diagnóstico nunca atrapalha o app
    }
  }

  static Future<Map<String, Object?>> _deviceInfo() async {
    try {
      final r = await const MethodChannel('jurandir/device').invokeMapMethod<String, Object?>('info');
      return r ?? const {};
    } catch (_) {
      return const {}; // iOS / sem o canal
    }
  }
}
