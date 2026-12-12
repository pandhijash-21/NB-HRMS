import '../network/dio_client.dart';

/// Thin API client for `/api/push/*`.
class PushApi {
  PushApi(this._dio);

  final DioClient _dio;

  Future<Map<String, dynamic>> vapidPublicKey() async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'push/vapid-public-key',
      parse: (data) => Map<String, dynamic>.from(data as Map),
    );
  }

  /// Authenticated ntfy public URL + bearer token for SSE subscribe.
  Future<Map<String, dynamic>> ntfyConfig() async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'push/ntfy-config',
      parse: (data) => Map<String, dynamic>.from(data as Map),
    );
  }

  Future<Map<String, dynamic>> sendTest({String? title, String? body}) {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'push/test',
      data: {
        if (title != null) 'title': title,
        if (body != null) 'body': body,
      },
      parse: (data) => Map<String, dynamic>.from(data as Map),
    );
  }

  Future<Map<String, dynamic>> registerEndpoint({
    required String channel,
    required String endpoint,
    String? p256dh,
    String? auth,
    String? platform,
    String? deviceId,
    String? appVersion,
  }) {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'push/endpoints',
      data: {
        'channel': channel,
        'endpoint': endpoint,
        if (p256dh != null) 'p256dh': p256dh,
        if (auth != null) 'auth': auth,
        if (platform != null) 'platform': platform,
        if (deviceId != null) 'deviceId': deviceId,
        if (appVersion != null) 'appVersion': appVersion,
      },
      parse: (data) => Map<String, dynamic>.from(data as Map),
    );
  }

  Future<void> revokeAll() async {
    await _dio.postEnvelope<Map<String, dynamic>>(
      'push/endpoints/revoke-all',
      data: const {},
      parse: (data) => Map<String, dynamic>.from(data as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> getPreferences() {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'push/preferences',
      parse: (data) => Map<String, dynamic>.from(data as Map),
    );
  }

  Future<Map<String, dynamic>> updatePreferences(Map<String, dynamic> body) {
    return _dio.putEnvelope<Map<String, dynamic>>(
      'push/preferences',
      data: body,
      parse: (data) => Map<String, dynamic>.from(data as Map),
    );
  }

  Future<List<Map<String, dynamic>>> catchUp({DateTime? since}) async {
    final q = <String, dynamic>{};
    if (since != null) q['since'] = since.toUtc().toIso8601String();
    final res = await _dio.getEnvelope<Map<String, dynamic>>(
      'push/catch-up',
      queryParameters: q,
      parse: (data) => Map<String, dynamic>.from(data as Map),
    );
    final items = res['items'];
    if (items is! List) return const [];
    return items
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }
}
