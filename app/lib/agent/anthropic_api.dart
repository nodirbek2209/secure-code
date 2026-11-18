import 'dart:async';
import 'dart:convert';
import 'dart:io';

class ApiException implements Exception {
  final int status;
  final String type;
  final String message;
  ApiException(this.status, this.type, this.message);
  bool get retryable => status == 429 || status == 408 || status == 409 || status >= 500 || status == 0;
  @override
  String toString() => 'API error $status ($type): $message';
}

/// Minimal Anthropic Messages API client over raw HTTP + SSE
/// (Dart has no official Anthropic SDK).
class AnthropicApi {
  static const apiVersion = '2026-10-21';
  String apiKey;
  String baseUrl;
  HttpClient? _active;

  AnthropicApi({required this.apiKey, this.baseUrl = 'https://api.anthropic.com'});

  /// Cancels the in-flight request, if any.
  void cancel() {
    _active?.close(force: true);
    _active = null;
  }

  /// POST /v1/messages with stream:true; yields parsed SSE event payloads.
  /// Retries connection errors / 429 / 5xx before the first event arrives.
  Stream<Map<String, dynamic>> stream(Map<String, dynamic> body, {List<String> betas = const []}) async* {
    var attempt = 0;
    while (true) {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 30);
      _active = client;
      HttpClientResponse res;
      try {
        final base = Uri.parse(baseUrl);
        final path = base.path.endsWith('/') ? base.path.substring(0, base.path.length - 1) : base.path;
        final req = await client.postUrl(base.replace(path: '$path/v1/messages'));
        req.headers
          ..set('x-api-key', apiKey)
          ..set('anthropic-version', apiVersion)
          ..set('content-type', 'application/json')
          ..set('accept', 'text/event-stream');
        if (betas.isNotEmpty) req.headers.set('anthropic-beta', betas.join(','));
        req.add(utf8.encode(jsonEncode({...body, 'stream': true})));
        res = await req.close();
      } on SocketException catch (e) {
        client.close(force: true);
        if (++attempt <= 3) {
          await Future<void>.delayed(Duration(seconds: 1 << attempt));
          continue;
        }
        throw ApiException(0, 'connection_error', e.message);
      } on HttpException catch (e) {
        throw ApiException(0, 'cancelled', e.message);
      }

      if (res.statusCode != 200) {
        final text = await res.transform(utf8.decoder).join();
        client.close(force: true);
        var type = 'api_error', message = text;
        try {
          final err = (jsonDecode(text) as Map)['error'] as Map;
          type = '${err['type']}';
          message = '${err['message']}';
        } catch (_) {}
        final e = ApiException(res.statusCode, type, message);
        final noRetry = res.headers.value('x-should-retry') == 'false';
        if (e.retryable && !noRetry && ++attempt <= 3) {
          final after = int.tryParse(res.headers.value('retry-after') ?? '') ?? (1 << attempt);
          await Future<void>.delayed(Duration(seconds: after.clamp(1, 60)));
          continue;
        }
        throw e;
      }

      var pending = '';
      try {
        await for (final chunk in res.transform(utf8.decoder)) {
          pending += chunk;
          while (true) {
            final idx = pending.indexOf('\n\n');
            if (idx < 0) break;
            final raw = pending.substring(0, idx);
            pending = pending.substring(idx + 2);
            final data = raw.split('\n').where((l) => l.startsWith('data:')).map((l) => l.substring(5).trimLeft()).join('\n');
            if (data.isEmpty) continue;
            final ev = jsonDecode(data) as Map<String, dynamic>;
            if (ev['type'] == 'error') {
              final err = (ev['error'] as Map?) ?? {};
              throw ApiException(500, '${err['type']}', '${err['message']}');
            }
            yield ev;
          }
        }
      } on HttpException catch (e) {
        throw ApiException(0, 'cancelled', e.message);
      } finally {
        client.close(force: true);
        if (identical(_active, client)) _active = null;
      }
      return;
    }
  }
}
