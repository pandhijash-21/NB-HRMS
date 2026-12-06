import 'package:flutter_test/flutter_test.dart';
import 'package:nb_crm_flutter/core/utils/calendar_date.dart';

void main() {
  group('Calendar date timezone-safe helpers', () {
    test('toUtcCalendarIsoString preserves selected calendar day at UTC midnight', () {
      final picked12 = DateTime(2004, 6, 12);
      final picked13 = DateTime(2004, 6, 13);

      expect(toUtcCalendarIsoString(picked12), '2004-06-12T00:00:00.000Z');
      expect(toUtcCalendarIsoString(picked13), '2004-06-13T00:00:00.000Z');
    });

    test('normalizeCalendarDate preserves UTC midnight date in any timezone', () {
      final parsed = DateTime.parse('2004-06-12T00:00:00.000Z');
      final normalized = normalizeCalendarDate(parsed);

      expect(normalized.year, 2004);
      expect(normalized.month, 6);
      expect(normalized.day, 12);
      expect(normalized.isUtc, isFalse);
    });

    test('normalizeCalendarDate converts non-midnight UTC timestamp via local time', () {
      final legacy = DateTime.parse('2004-06-11T18:30:00.000Z');
      final expectedLocal = legacy.toLocal();
      final normalized = normalizeCalendarDate(legacy);

      expect(normalized.year, expectedLocal.year);
      expect(normalized.month, expectedLocal.month);
      expect(normalized.day, expectedLocal.day);
    });

    test('calendarDateKey matches between local picked date and UTC midnight date', () {
      final local = DateTime(2004, 6, 12);
      final utc = DateTime.parse('2004-06-12T00:00:00.000Z');

      expect(calendarDateKey(local), '2004-06-12');
      expect(calendarDateKey(utc), '2004-06-12');
      expect(calendarDateKey(null), isNull);
    });
  });
}
