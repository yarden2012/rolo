import 'repeat.dart';

/// Pure date math used by reminders and alarms. All times are local.

/// The first time after [from] (or at it, when [inclusive]) that falls on
/// [hour]:[minute], on one of [weekdays] when that set is not empty.
DateTime nextTimeOfDay(
  DateTime from,
  int hour,
  int minute, {
  Set<int> weekdays = const <int>{},
  bool inclusive = false,
}) {
  final local = from.toLocal();
  for (var offset = 0; offset <= 8; offset++) {
    final candidate = DateTime(
      local.year,
      local.month,
      local.day + offset,
      hour,
      minute,
    );
    if (weekdays.isNotEmpty && !weekdays.contains(candidate.weekday)) continue;
    final ok = inclusive
        ? !candidate.isBefore(local)
        : candidate.isAfter(local);
    if (ok) return candidate;
  }
  // Unreachable for valid input: within 8 days every weekday comes round.
  throw StateError('No matching day for $hour:$minute on $weekdays');
}

/// The number of days in [month] of [year].
int daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

/// [day] of the given month at [hour]:[minute], clamped to the month's last
/// day (a reminder on the 31st fires on the 30th in a 30-day month).
DateTime monthDay(int year, int month, int day, int hour, int minute) {
  final normalized = DateTime(year, month);
  final clamped = day.clamp(1, daysInMonth(normalized.year, normalized.month));
  return DateTime(normalized.year, normalized.month, clamped, hour, minute);
}

/// The first occurrence of a series that is strictly after [after].
///
/// The series starts at [anchor] and repeats by [repeat]. A one-off series has
/// a single occurrence, [anchor], so this returns null once that has passed.
DateTime? nextOccurrence(DateTime anchor, Repeat repeat, DateTime after) {
  final start = anchor.toLocal();
  final afterLocal = after.toLocal();
  if (repeat.kind == RepeatKind.none) {
    return start.isAfter(afterLocal) ? start : null;
  }
  // Occurrences never come before the anchor itself.
  final from = afterLocal.isBefore(start)
      ? start.subtract(const Duration(microseconds: 1))
      : afterLocal;
  switch (repeat.kind) {
    case RepeatKind.daily:
      return nextTimeOfDay(from, start.hour, start.minute);
    case RepeatKind.weekly:
      return nextTimeOfDay(
        from,
        start.hour,
        start.minute,
        weekdays: repeat.daysFor(start.weekday),
      );
    case RepeatKind.monthly:
      for (var i = 0; i <= 13; i++) {
        final candidate = monthDay(
          from.year,
          from.month + i,
          start.day,
          start.hour,
          start.minute,
        );
        if (candidate.isAfter(from)) return candidate;
      }
      return null;
    case RepeatKind.none:
      return null;
  }
}

/// Same calendar day.
bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Midnight at the start of [time]'s day.
DateTime startOfDay(DateTime time) => DateTime(time.year, time.month, time.day);
