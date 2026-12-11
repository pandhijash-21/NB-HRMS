import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../logging/app_logger.dart';
import '../services/app_push_notifier.dart';
import 'push_api.dart';

const _apnsChannel = MethodChannel('nb_crm/apns');
const _ntfyChannel = MethodChannel('nb_crm/ntfy');
const catchUpUniqueName = 'nb_push_catchup';

/// Native iOS (APNs) + Android (ntfy topic + WorkManager catch-up). No FCM.
class PushPlatform {
  static Future<void> register(PushApi api) async {
    await AppPushNotifier.ensureInitialized();
    if (Platform.isIOS) {
      await _registerApns(api);
      return;
    }
    if (Platform.isAndroid) {
      await _registerNtfy(api);
    }
  }

  static Future<void> unsubscribeLocal() async {
    // Native tokens are revoked server-side; local unsubscribe is a no-op.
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
      AppLogger.app.w('APNs channel missing — rebuild iOS runner');
    } catch (e) {
      AppLogger.app.w('APNs register failed: $e');
    }
  }

  static Future<void> _registerNtfy(PushApi api) async {
    try {
      // Prefer server-assigned private topic stored locally after first register.
      final prefs = await SharedPreferences.getInstance();
      var topic = prefs.getString('ntfy_topic');
      topic ??= 'nb-${DateTime.now().millisecondsSinceEpoch}-${Platform.localHostname.hashCode.abs()}';
      await prefs.setString('ntfy_topic', topic);

      await api.registerEndpoint(
        channel: 'ntfy',
        endpoint: topic,
        platform: 'android',
        deviceId: topic,
      );

      // Ask native side to open ntfy websocket/SSE if NTFY_BASE_URL is compiled in.
      try {
        await _ntfyChannel.invokeMethod('subscribe', {'topic': topic});
      } on MissingPluginException {
        // Optional — WorkManager + Socket cover the gap until native ntfy lands.
      }
      AppLogger.app.i('Android ntfy topic registered: $topic');
    } catch (e) {
      AppLogger.app.w('Android ntfy register failed: $e');
    }
  }
}

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    // Catch-up runs when the app process is spun up by WorkManager.
    // Full Dio auth may be unavailable here — best-effort local only.
    // Foreground path uses PushService.runCatchUp after login.
    return Future.value(true);
  });
}
