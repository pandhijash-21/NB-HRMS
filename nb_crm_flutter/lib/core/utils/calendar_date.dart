/// Utilities for calendar-only dates (DOB, joining date, passport dates, etc.).
///
/// Always serializes calendar dates as UTC midnight (`YYYY-MM-DDT00:00:00.000Z`)
/// so local timezones like IST (+05:30) never shift the day backward by 1.
/// When reading back, UTC-midnight timestamps preserve their exact UTC calendar
/// date in every timezone, while legacy non-midnight UTC timestamps (e.g.
/// `18:30:00.000Z` written from IST) are converted via `.toLocal()` to recover
/// the intended calendar date.
DateTime normalizeCalendarDate(DateTime date) {
  if (date.isUtc &&
      date.hour == 0 &&
      date.minute == 0 &&
      date.second == 0 &&
      date.millisecond == 0 &&
      date.microsecond == 0) {
    return DateTime(date.year, date.month, date.day);
  }
  final local = date.toLocal();
  return DateTime(local.year, local.month, local.day);
}

DateTime? normalizeCalendarDateOrNull(DateTime? date) =>
    date == null ? null : normalizeCalendarDate(date);

String toUtcCalendarIsoString(DateTime date) {
  final c = normalizeCalendarDate(date);
  return DateTime.utc(c.year, c.month, c.day).toIso8601String();
}

String? toUtcCalendarIsoStringOrNull(DateTime? date) =>
    date == null ? null : toUtcCalendarIsoString(date);

String? calendarDateKey(DateTime? date) {
  if (date == null) return null;
  final c = normalizeCalendarDate(date);
  final y = c.year.toString().padLeft(4, '0');
  final m = c.month.toString().padLeft(2, '0');
  final d = c.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}
