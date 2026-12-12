import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ntfy config map requires baseUrl + token when configured', () {
    Map<String, dynamic> parse(Map<String, dynamic> cfg) {
      final configured = cfg['configured'] == true;
      final baseUrl = cfg['baseUrl']?.toString();
      final token = cfg['token']?.toString();
      final ok = configured &&
          baseUrl != null &&
          baseUrl.isNotEmpty &&
          token != null &&
          token.isNotEmpty;
      return {'ok': ok, 'baseUrl': baseUrl, 'hasToken': token?.isNotEmpty == true};
    }

    expect(
      parse({'configured': false, 'baseUrl': null, 'token': null})['ok'],
      isFalse,
    );
    expect(
      parse({
        'configured': true,
        'baseUrl': 'https://crm.nbsince1946.com/ntfy',
        'token': null,
      })['ok'],
      isFalse,
    );
    expect(
      parse({
        'configured': true,
        'baseUrl': 'https://crm.nbsince1946.com/ntfy',
        'token': 'tk_x',
      })['ok'],
      isTrue,
    );
  });

  test('topic stays under nb- prefix', () {
    final topic =
        'nb-${DateTime.utc(2026, 12, 12).millisecondsSinceEpoch}-42';
    expect(topic.startsWith('nb-'), isTrue);
  });
}
