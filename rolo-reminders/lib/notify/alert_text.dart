import '../models/item.dart';
import '../util/format.dart';

/// The words on a notification.
class AlertText {
  const AlertText(this.title, this.body);
  final String title;
  final String body;
}

AlertText alertText(
  Item item, {
  required DateTime dueAt,
  required DateTime now,
  required bool use24h,
  bool missed = false,
}) {
  final from = item.origin == null ? '' : ' · from ${item.origin}';
  switch (item) {
    case Reminder():
      final title = item.title.isEmpty ? 'Reminder' : item.title;
      if (missed) {
        return AlertText(
          title,
          'Missed reminder · was due ${formatWhen(dueAt, now, use24h: use24h)}',
        );
      }
      final repeat = item.repeat.repeats
          ? ' · ${formatRepeat(item.repeat, item.due)}'
          : '';
      return AlertText(title, 'Reminder$repeat$from');
    case TimerItem():
      final label = itemLabel(item, use24h: use24h);
      if (missed) {
        return AlertText(
          'Timer finished',
          '$label · ended ${formatWhen(dueAt, now, use24h: use24h)}',
        );
      }
      return AlertText("Time's up", '$label$from');
    case Alarm():
      final clock = formatClock(item.hour, item.minute, use24h: use24h);
      final title = item.title.isEmpty ? 'Alarm' : item.title;
      if (missed) return AlertText(title, 'Missed alarm · $clock');
      return AlertText(title, '$clock$from');
  }
}
