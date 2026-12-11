import 'package:flutter_test/flutter_test.dart';

/// Mirrors backend kind→module and CRM lock-screen redaction rules for client parity checks.
String kindToModule(String kind) {
  final k = kind.toLowerCase();
  if (k == 'leave' || k == 'wfh' || k == 'lwp' || k == 'absence') return 'leave';
  if (k == 'support') return 'support';
  if (k.startsWith('crm') || k == 'crm_lead') return 'crm';
  if (k.startsWith('visitor')) return 'visitor';
  if (k == 'punch' || k == 'punch_reminder') return 'punch';
  return 'announce';
}

String sanitizeCrmPushBody(String fullBody, String kind) {
  if (kindToModule(kind) != 'crm') return fullBody;
  return 'A new lead requires your attention';
}

String sanitizeInternalPath(String? path, [String fallback = '/notifications']) {
  final raw = (path ?? '').trim();
  if (raw.isEmpty) return fallback;
  if (RegExp(r'^https?:\/\/', caseSensitive: false).hasMatch(raw) ||
      raw.startsWith('//') ||
      raw.contains('://')) {
    return fallback;
  }
  if (raw.contains('..')) return fallback;
  return raw.startsWith('/') ? raw : '/$raw';
}

void main() {
  test('kindToModule maps known kinds', () {
    expect(kindToModule('crm_lead'), 'crm');
    expect(kindToModule('wfh'), 'leave');
    expect(kindToModule('visitor_checkin'), 'visitor');
  });

  test('CRM lock-screen body is generic', () {
    expect(
      sanitizeCrmPushBody('John (9999999999)', 'crm_lead'),
      'A new lead requires your attention',
    );
    expect(sanitizeCrmPushBody('Leave ok', 'leave'), 'Leave ok');
  });

  test('path sanitizer blocks external urls', () {
    expect(sanitizeInternalPath('/leave/approvals'), '/leave/approvals');
    expect(sanitizeInternalPath('https://evil.test'), '/notifications');
    expect(sanitizeInternalPath('../x'), '/notifications');
  });
}
