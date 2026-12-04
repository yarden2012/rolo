import 'package:intl/intl.dart';

import '../models/item.dart';
import '../models/schedule.dart';

const List<String> shortWeekdays = [
  'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun', //
];
const List<String> longWeekdays = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday',
  'Sunday', //
];

/// "5:30 PM" or "17:30".
String formatTime(DateTime time, {required bool use24h}) =>
    formatClock(time.hour, time.minute, use24h: use24h);

String formatClock(int hour, int minute, {required bool use24h}) {
  final mm = minute.toString().padLeft(2, '0');
  if (use24h) return '${hour.toString().padLeft(2, '0')}:$mm';
  final h = hour % 12 == 0 ? 12 : hour % 12;
  return '$h:$mm ${hour < 12 ? 'AM' : 'PM'}';
}

/// "Today", "Tomorrow", "Friday", "Fri 12 Dec" or "Fri 12 Dec 2027".
String formatDay(DateTime time, DateTime now) {
  final day = startOfDay(time);
  final today = startOfDay(now);
  final diff = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  if (diff == -1) return 'Yesterday';
  if (diff > 1 && diff < 7) return longWeekdays[time.weekday - 1];
  final base =
      '${shortWeekdays[time.weekday - 1]} ${time.day} '
      '${DateFormat.MMM().format(time)}';
  return time.year == now.year ? base : '$base ${time.year}';
}

/// "Tomorrow · 5:30 PM".
String formatWhen(DateTime time, DateTime now, {required bool use24h}) =>
    '${formatDay(time, now)} · ${formatTime(time, use24h: use24h)}';

/// A countdown: "4:05", "1:04:05".
String formatCountdown(Duration d) {
  // Round up so a timer shows 0:01 until it actually ends.
  final total = (d.inMilliseconds / 1000).ceil();
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  final ss = s.toString().padLeft(2, '0');
  if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$ss';
  return '$m:$ss';
}

/// A length in words: "1 h 30 min", "45 s", "2 days".
String formatLength(Duration d) {
  final total = d.inSeconds;
  if (total < 60) return '$total s';
  final days = total ~/ 86400;
  final h = (total % 86400) ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  final parts = <String>[
    if (days > 0) '$days ${days == 1 ? 'day' : 'days'}',
    if (h > 0) '$h h',
    if (m > 0) '$m min',
    if (s > 0 && days == 0 && h == 0) '$s s',
  ];
  return parts.join(' ');
}

/// "in 8 h 12 min", "in 30 s", "now".
String formatUntil(DateTime time, DateTime now) {
  final d = time.difference(now);
  if (d.inSeconds < 1) return 'now';
  if (d.inMinutes < 1) return 'in ${d.inSeconds} s';
  // A week or more away: whole days are enough.
  if (d.inDays >= 7) return 'in ${d.inDays} days';
  // Show whole minutes, rounding up so "in 1 min" lasts until it is due.
  final minutes = (d.inSeconds / 60).ceil();
  if (d.inDays >= 1) {
    // "in 2 days 4 h": minutes don't matter that far ahead.
    return 'in ${formatLength(Duration(hours: (minutes / 60).floor()))}';
  }
  return 'in ${formatLength(Duration(minutes: minutes))}';
}

/// "Weekdays", "Every day", "Mon, Wed, Fri", "Once".
String formatDays(Set<int> days) {
  if (days.isEmpty) return 'Once';
  if (days.length == 7) return 'Every day';
  if (days.length == 5 && days.containsAll(const [1, 2, 3, 4, 5])) {
    return 'Weekdays';
  }
  if (days.length == 2 && days.containsAll(const [6, 7])) return 'Weekends';
  final sorted = days.toList()..sort();
  return sorted.map((d) => shortWeekdays[d - 1]).join(', ');
}

String _ordinal(int n) {
  if (n % 100 >= 11 && n % 100 <= 13) return '${n}th';
  return switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  };
}

/// "Every day", "Every weekday", "Every Mon, Thu", "Every month on the 1st".
String formatRepeat(Repeat repeat, DateTime anchor) {
  switch (repeat.kind) {
    case RepeatKind.none:
      return 'Once';
    case RepeatKind.daily:
      return 'Every day';
    case RepeatKind.monthly:
      return 'Every month on the ${_ordinal(anchor.day)}';
    case RepeatKind.weekly:
      final days = repeat.daysFor(anchor.weekday);
      if (days.length == 7) return 'Every day';
      if (days.length == 5 && days.containsAll(const [1, 2, 3, 4, 5])) {
        return 'Every weekday';
      }
      if (days.length == 2 && days.containsAll(const [6, 7])) {
        return 'Every weekend';
      }
      if (days.length == 1) return 'Every ${longWeekdays[days.first - 1]}';
      return 'Every ${formatDays(days)}';
  }
}

/// A short name for an item, for notifications and lists.
String itemLabel(Item item, {required bool use24h}) {
  if (item.title.isNotEmpty) return item.title;
  return switch (item) {
    TimerItem(:final duration) => '${formatLength(duration)} timer',
    Alarm(:final hour, :final minute) =>
      'Alarm ${formatClock(hour, minute, use24h: use24h)}',
    Reminder() => 'Reminder',
  };
}
