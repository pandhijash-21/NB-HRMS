import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../logging/app_logger.dart';
import '../services/app_push_notifier.dart';

/// Foreground/background-while-alive ntfy SSE listener (no FCM).
/// Survives while the Dart isolate is alive; WorkManager catch-up covers gaps.
class NtfyListener {
  NtfyListener._();

  static HttpClient? _client;
  static StreamSubscription<String>? _sub;
  static String? _activeKey;

  static Future<void> start({
    required String baseUrl,
    required String topic,
    required String token,
  }) async {
    final key = '$baseUrl|$topic';
    if (_activeKey == key && _sub != null) return;
    await stop();
    _activeKey = key;

    final base = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/${Uri.encodeComponent(topic)}/sse');

    try {
      _client = HttpClient();
      final req = await _client!.getUrl(uri);
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      req.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
      req.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      final res = await req.close();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        AppLogger.app.w('ntfy SSE HTTP ${res.statusCode}');
        await stop();
        return;
      }

      final lines = res.transform(utf8.decoder).transform(const LineSplitter());
      final buf = StringBuffer();
      _sub = lines.listen(
        (line) async {
          if (line.startsWith('data:')) {
            buf.writeln(line.substring(5).trimLeft());
            return;
          }
          if (line.isEmpty && buf.isNotEmpty) {
            final raw = buf.toString().trim();
            buf.clear();
            await _handlePayload(raw);
          }
        },
        onError: (Object e) {
          AppLogger.app.w('ntfy SSE error: $e');
        },
        onDone: () {
          AppLogger.app.i('ntfy SSE closed');
        },
        cancelOnError: false,
      );
      AppLogger.app.i('ntfy SSE subscribed: $topic');
    } catch (e) {
      AppLogger.app.w('ntfy SSE start failed: $e');
      await stop();
    }
  }

  static Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    _client?.close(force: true);
    _client = null;
    _activeKey = null;
  }

  static Future<void> _handlePayload(String raw) async {
    if (raw.isEmpty || raw == 'open') return;
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return;
      final title = map['title']?.toString() ?? 'NB CRM';
      final body = map['message']?.toString() ?? map['body']?.toString() ?? '';
      String? path;
      final click = map['click']?.toString();
      if (click != null && click.isNotEmpty) {
        path = click.startsWith('nbhrms://')
            ? '/${click.substring('nbhrms://'.length)}'
            : click;
      }
      await AppPushNotifier.show(title: title, body: body, payload: path);
    } catch (e) {
      AppLogger.app.w('ntfy SSE payload parse failed: $e');
    }
  }
}
