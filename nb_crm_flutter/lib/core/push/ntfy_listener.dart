import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../logging/app_logger.dart';
import '../services/app_push_notifier.dart';

/// Foreground/background-while-alive ntfy listener via authenticated API SSE proxy.
/// Survives while the Dart isolate is alive; WorkManager catch-up covers gaps.
/// Does not talk to ntfy directly (ntfy is internal-only; no public /ntfy path).
class NtfyListener {
  NtfyListener._();

  static HttpClient? _client;
  static StreamSubscription<String>? _sub;
  static String? _activeKey;
  static String? _activeBearer;
  static Timer? _reconnectTimer;
  static bool _manuallyStopped = false;
  static int _reconnectAttempts = 0;

  static Future<void> start({
    required String sseUrl,
    required String authorizationBearer,
  }) async {
    final key = sseUrl;
    if (_activeKey == key && _sub != null) return;
    await stop();
    _manuallyStopped = false;
    _reconnectAttempts = 0;
    _activeKey = key;
    _activeBearer = authorizationBearer;
    await _connect();
  }

  static Future<void> _connect() async {
    final sseUrl = _activeKey;
    final bearer = _activeBearer;
    if (_manuallyStopped || sseUrl == null || bearer == null) return;

    try {
      await _sub?.cancel();
      _sub = null;
      _client?.close(force: true);
      _client = HttpClient();
      final req = await _client!.getUrl(Uri.parse(sseUrl));
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearer');
      req.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
      req.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      final res = await req.close();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        AppLogger.app.w('ntfy SSE proxy HTTP ${res.statusCode}');
        if (res.statusCode == 401 || res.statusCode == 403) {
          await stop();
          return;
        }
        _scheduleReconnect();
        return;
      }

      _reconnectAttempts = 0;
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
          _scheduleReconnect();
        },
        onDone: () {
          AppLogger.app.i('ntfy SSE closed');
          _scheduleReconnect();
        },
        cancelOnError: false,
      );
      AppLogger.app.i('ntfy SSE subscribed via API proxy');
    } catch (e) {
      AppLogger.app.w('ntfy SSE start failed: $e');
      _scheduleReconnect();
    }
  }

  static void _scheduleReconnect() {
    if (_manuallyStopped || _activeKey == null) return;
    _reconnectTimer?.cancel();
    final delaySec = (3 * (1 << _reconnectAttempts.clamp(0, 3))).clamp(3, 30);
    _reconnectAttempts++;
    _reconnectTimer = Timer(Duration(seconds: delaySec), () {
      if (!_manuallyStopped) {
        unawaited(_connect());
      }
    });
  }

  static Future<void> updateBearer(String newBearer) async {
    if (_manuallyStopped || _activeKey == null || newBearer.isEmpty) return;
    _activeBearer = newBearer;
    if (_sub == null) {
      unawaited(_connect());
    }
  }

  static Future<void> stop() async {
    _manuallyStopped = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _sub?.cancel();
    _sub = null;
    _client?.close(force: true);
    _client = null;
    _activeKey = null;
    _activeBearer = null;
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
