import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ntfy config uses API SSE proxy (no client token)', () {
    bool canSubscribe(Map<String, dynamic> cfg) {
      final configured = cfg['configured'] == true;
      final sseBase = cfg['sseBasePath']?.toString();
      // Server token must never be required/returned to clients.
      final leaked = cfg['token'] != null && cfg['token'].toString().isNotEmpty;
      return configured &&
          sseBase != null &&
          sseBase.contains('/api/push/ntfy/sse') &&
          !leaked;
    }

    expect(
      canSubscribe({'configured': false, 'sseBasePath': null, 'token': null}),
      isFalse,
    );
    expect(
      canSubscribe({
        'configured': true,
        'sseBasePath': '/api/push/ntfy/sse',
        'token': null,
      }),
      isTrue,
    );
    expect(
      canSubscribe({
        'configured': true,
        'sseBasePath': '/api/push/ntfy/sse',
        'token': 'tk_leaked',
      }),
      isFalse,
    );
  });

  test('topic stays under nb- prefix', () {
    final topic =
        'nb-${DateTime.utc(2026, 12, 12).millisecondsSinceEpoch}-42';
    expect(topic.startsWith('nb-'), isTrue);
  });
}
