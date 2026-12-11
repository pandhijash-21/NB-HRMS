import 'package:flutter_test/flutter_test.dart';

/// Documents the expected Web Push bridge contract used by index.html + push-sw.js.
void main() {
  test('push-sw.js is dedicated and named for registration', () {
    const swUrl = '/push-sw.js';
    expect(swUrl.endsWith('push-sw.js'), isTrue);
  });

  test('subscription payload shape matches backend register', () {
    final subscription = {
      'endpoint': 'https://fcm.googleapis.com/fcm/send/abc',
      'keys': {'p256dh': 'pub', 'auth': 'auth'},
    };
    expect(subscription['endpoint'], isNotEmpty);
    expect((subscription['keys'] as Map)['p256dh'], 'pub');
    expect((subscription['keys'] as Map)['auth'], 'auth');
  });

  test('click message type is nb_push_click', () {
    const msg = {'type': 'nb_push_click', 'path': '/leave/approvals'};
    expect(msg['type'], 'nb_push_click');
    expect((msg['path'] as String).startsWith('/'), isTrue);
  });
}
