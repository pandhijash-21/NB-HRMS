import 'package:flutter_test/flutter_test.dart';
import 'package:nb_crm_flutter/core/push/os_permission_ux.dart';

void main() {
  test('permission state enum covers required UX cases', () {
    expect(OsNotifyPermissionState.values.map((e) => e.name), containsAll([
      'notAsked',
      'granted',
      'denied',
      'blocked',
      'unsupported',
    ]));
  });
}
