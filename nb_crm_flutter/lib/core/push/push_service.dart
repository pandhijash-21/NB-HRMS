import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../logging/app_logger.dart';
import '../router/app_navigation_service.dart';
import '../services/app_push_notifier.dart';
import '../../features/auth/presentation/auth_providers.dart';
import 'push_api.dart';
import 'push_platform.dart';

final pushApiProvider = Provider<PushApi>((ref) {
  return PushApi(ref.watch(dioClientProvider));
});

/// Orchestrates platform push registration after login / cleanup on logout.
class PushService {
  PushService._();

  static bool _registering = false;

  static Future<void> registerAfterLogin(PushApi api) async {
    if (_registering) return;
    _registering = true;
    try {
      await AppPushNotifier.ensureInitialized();
      await PushPlatform.register(api);
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        await PushPlatform.ensureAndroidCatchUpScheduled();
      }
    } catch (e, st) {
      AppLogger.app.w('Push register skipped: $e', error: e, stackTrace: st);
    } finally {
      _registering = false;
    }
  }

  static Future<void> revokeOnLogout(PushApi api) async {
    try {
      await PushPlatform.unsubscribeLocal();
      await api.revokeAll();
    } catch (e) {
      AppLogger.app.w('Push revoke skipped: $e');
    }
  }

  /// WorkManager / manual catch-up for Android offline fallback.
  static Future<void> runCatchUp(PushApi api) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final sinceIso = prefs.getString('push_catchup_since');
      final since = sinceIso != null ? DateTime.tryParse(sinceIso) : null;
      final items = await api.catchUp(since: since);
      for (final item in items) {
        final title = item['title']?.toString() ?? 'Notification';
        final body = item['body']?.toString() ?? '';
        final path = item['path']?.toString();
        await AppPushNotifier.show(title: title, body: body, payload: path);
      }
      await prefs.setString('push_catchup_since', DateTime.now().toUtc().toIso8601String());
    } catch (e) {
      AppLogger.app.w('Push catch-up failed: $e');
    }
  }

  static void handleTapPath(String? path) {
    if (path == null || path.trim().isEmpty) return;
    AppNavigationService.navigateTo(path);
  }
}

/// Convenience helpers from Riverpod contexts.
Future<void> registerPushForSession(WidgetRef ref) async {
  final api = ref.read(pushApiProvider);
  unawaited(PushService.registerAfterLogin(api));
}

Future<void> revokePushForSession(ProviderContainer container) async {
  final api = container.read(pushApiProvider);
  await PushService.revokeOnLogout(api);
}
