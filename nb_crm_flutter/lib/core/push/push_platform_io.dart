import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../logging/app_logger.dart';
import '../network/app_config.dart';
import '../services/app_push_notifier.dart';
import '../storage/secure_storage_service.dart';
import 'ntfy_listener.dart';
import 'push_api.dart';

const _apnsChannel = MethodChannel('nb_crm/apns');
const catchUpUniqueName = 'nb_push_catchup';

/// Native iOS (APNs) + Android/desktop (API-proxied ntfy SSE + WorkManager / local).
/// No FCM.
class PushPlatform {
  static Future<void> register(PushApi api) async {
    await AppPushNotifier.ensureInitialized();
    if (Platform.isIOS) {
      await _registerApns(api);
      return;
    }
    if (Platform.isAndroid) {
      await _registerNtfy(api);
      return;
    }
    // Windows / macOS / Linux: live socket + local notifications (already
    // hooked via AppNotifications). Optionally also listen on ntfy when configured.
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      await _registerNtfy(api, platformLabel: Platform.operatingSystem);
    }
  }

  static Future<void> unsubscribeLocal() async {
    await NtfyListener.stop();
  }

  static Future<void> ensureAndroidCatchUpScheduled() async {
    if (!Platform.isAndroid) return;
    try {
      await Workmanager().initialize(callbackDispatcher);
      await Workmanager().registerPeriodicTask(
        catchUpUniqueName,
        catchUpUniqueName,
        frequency: const Duration(minutes: 15),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      );
    } catch (e) {
      AppLogger.app.w('WorkManager catch-up schedule failed: $e');
    }
  }

  static Future<void> _registerApns(PushApi api) async {
    try {
      final token = await _apnsChannel.invokeMethod<String>('requestToken');
      if (token == null || token.isEmpty) {
        AppLogger.app.i('APNs: no device token yet');
        return;
      }
      await api.registerEndpoint(
        channel: 'apns',
        endpoint: token,
        platform: 'ios',
        deviceId: token.substring(0, token.length.clamp(0, 16)),
      );
      AppLogger.app.i('APNs: device token registered');
    } on MissingPluginException {
      AppLogger.app.w('APNs channel missing — rebuild iOS runner with Push capability');
    } catch (e) {
      AppLogger.app.w('APNs register failed: $e');
    }
  }

  static Future<void> _registerNtfy(
    PushApi api, {
    String platformLabel = 'android',
  }) async {
    try {
      final cfg = await api.ntfyConfig();
      final configured = cfg['configured'] == true;
      if (!configured) {
        AppLogger.app.i('ntfy: not configured on server — socket + catch-up only');
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      var topic = prefs.getString('ntfy_topic');
      topic ??=
          'nb-${DateTime.now().millisecondsSinceEpoch}-${Platform.localHostname.hashCode.abs()}';
      await prefs.setString('ntfy_topic', topic);

      await api.registerEndpoint(
        channel: 'ntfy',
        endpoint: topic,
        platform: platformLabel,
        deviceId: topic,
      );

      final jwt = await _sessionJwt();
      if (jwt == null || jwt.isEmpty) {
        AppLogger.app.w('ntfy SSE: missing session JWT');
        return;
      }

      final apiBase = AppConfig.apiBaseUrl.replaceAll(RegExp(r'/+$'), '');
      await prefs.setString('push_api_base_url', apiBase);
      final sseUrl = '$apiBase/push/ntfy/sse/${Uri.encodeComponent(topic)}';
      await NtfyListener.start(sseUrl: sseUrl, authorizationBearer: jwt);
      AppLogger.app.i('ntfy topic registered: $topic');
    } catch (e) {
      AppLogger.app.w('ntfy register failed: $e');
    }
  }

  static Future<String?> _sessionJwt() async {
    try {
      final token = await SecureStorageService().readToken();
      if (token != null && token.isNotEmpty) return token;
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      final fromPrefs = prefs.getString('access_token');
      if (fromPrefs != null && fromPrefs.isNotEmpty) return fromPrefs;
    } catch (_) {}
    return null;
  }
}

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final apiBase = (prefs.getString('push_api_base_url') ?? AppConfig.apiBaseUrl)
          .replaceAll(RegExp(r'/+$'), '');
      String? jwt;
      try {
        jwt = await SecureStorageService().readToken();
      } catch (_) {}
      jwt ??= prefs.getString('access_token');
      if (jwt == null || jwt.isEmpty) return true;

      final since = prefs.getString('push_catchup_since');
      final uri = Uri.parse('$apiBase/push/catch-up').replace(
        queryParameters: {
          if (since != null && since.isNotEmpty) 'since': since,
        },
      );

      final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
      try {
        final req = await client.getUrl(uri);
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $jwt');
        req.headers.set(HttpHeaders.acceptHeader, 'application/json');
        final res = await req.close();
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final body = await res.transform(utf8.decoder).join();
          final decoded = jsonDecode(body);
          final items = decoded is Map && decoded['data'] is List
              ? decoded['data'] as List
              : (decoded is List ? decoded : const []);
          for (final raw in items) {
            if (raw is Map) {
              final title = raw['title']?.toString() ?? 'NB CRM';
              final msg = raw['body']?.toString() ?? '';
              final path = raw['path']?.toString();
              await AppPushNotifier.show(title: title, body: msg, payload: path);
            }
          }
          await prefs.setString(
            'push_catchup_since',
            DateTime.now().toUtc().toIso8601String(),
          );
        }
      } finally {
        client.close(force: true);
      }
    } catch (_) {}
    return Future.value(true);
  });
}
