import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';

import '../logging/app_logger.dart';
import '../router/app_navigation_service.dart';
import 'push_api.dart';

@JS('nbPush')
external JSObject? get _nbPush;

@JS('nbPush.subscribe')
external JSPromise<JSAny?> _nbPushSubscribe(String vapidPublicKey);

@JS('nbPush.unsubscribe')
external JSPromise<JSAny?> _nbPushUnsubscribe();

@JS('JSON.stringify')
external String _jsonStringify(JSAny? value);

/// Web Push via `window.nbPush` helpers in index.html + dedicated `push-sw.js`.
class PushPlatform {
  static bool _clickHooked = false;

  static Future<void> register(PushApi api) async {
    if (!kIsWeb) return;
    _hookNotificationClicks();

    if (_nbPush == null) {
      AppLogger.app.w('Web Push: nbPush bridge missing');
      return;
    }

    final vapid = await api.vapidPublicKey();
    final publicKey = vapid['publicKey']?.toString();
    if (publicKey == null || publicKey.isEmpty) {
      AppLogger.app.i('Web Push: VAPID not configured — skipping subscribe');
      return;
    }

    final raw = await _nbPushSubscribe(publicKey).toDart;
    if (raw == null) {
      AppLogger.app.i('Web Push: subscribe returned null (permission denied?)');
      return;
    }
    final map = jsonDecode(_jsonStringify(raw)) as Map<String, dynamic>;
    final endpoint = map['endpoint']?.toString() ?? '';
    final keys = (map['keys'] as Map?) ?? {};
    final p256dh = keys['p256dh']?.toString();
    final auth = keys['auth']?.toString();
    if (endpoint.isEmpty || p256dh == null || auth == null) {
      throw StateError('Invalid PushSubscription from nbPush.subscribe');
    }

    await api.registerEndpoint(
      channel: 'web_push',
      endpoint: endpoint,
      p256dh: p256dh,
      auth: auth,
      platform: 'web',
      appVersion: 'web',
    );
    AppLogger.app.i('Web Push: endpoint registered');
  }

  static Future<void> unsubscribeLocal() async {
    if (!kIsWeb || _nbPush == null) return;
    try {
      await _nbPushUnsubscribe().toDart;
    } catch (_) {}
  }

  static Future<void> ensureAndroidCatchUpScheduled() async {}

  static void _hookNotificationClicks() {
    if (_clickHooked) return;
    _clickHooked = true;
    // Message listener is also installed from index.html → Dart via custom event.
    // Keep a JS interop-free path: poll custom events through window.
    _listenNbPushClick();
  }

  static void _listenNbPushClick() {
    try {
      // ignore: avoid_web_libraries_in_flutter
      // Using JS interop callback registered once from HTML side posting CustomEvent.
      _registerClickListener((path) {
        if (path.trim().isNotEmpty) {
          AppNavigationService.navigateTo(path);
        }
      });
    } catch (_) {}
  }
}

@JS('nbPushOnClick')
external set _nbPushOnClick(JSFunction fn);

void _registerClickListener(void Function(String path) onClick) {
  _nbPushOnClick = ((JSString path) {
    onClick(path.toDart);
  }).toJS;
}
