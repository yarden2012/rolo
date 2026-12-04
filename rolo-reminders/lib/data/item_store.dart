import 'package:flutter/foundation.dart';

import '../models/item.dart';
import '../models/schedule.dart';
import '../util/ids.dart';
import 'json_file.dart';

/// Every reminder, timer and alarm on this device, saved to disk.
class ItemStore extends ChangeNotifier {
  ItemStore({JsonFile? file, DateTime Function()? clock})
    : _file = file, // ignore: prefer_initializing_formals
      clock = clock ?? DateTime.now;

  final JsonFile? _file;
  final DateTime Function() clock;
  final List<Item> _items = [];

  List<Item> get items => List<Item>.unmodifiable(_items);
  Iterable<Reminder> get reminders => _items.whereType<Reminder>();
  Iterable<TimerItem> get timers => _items.whereType<TimerItem>();
  Iterable<Alarm> get alarms => _items.whereType<Alarm>();

  Item? byId(String id) {
    for (final item in _items) {
      if (item.id == id) return item;
    }
    return null;
  }

  Future<void> load() async {
    final json = await _file?.read();
    _items.clear();
    if (json is Map && json['items'] is List) {
      for (final entry in json['items'] as List) {
        final item = Item.fromJson(entry);
        if (item != null) _items.add(item);
      }
    }
    notifyListeners();
  }

  Future<void> flush() async => _file?.flush();

  void _changed() {
    _file?.write({
      'version': 1,
      'items': [for (final item in _items) item.toJson()],
    });
    notifyListeners();
  }

  /// Adds [item], or replaces the item with the same id.
  void put(Item item) {
    final index = _items.indexWhere((i) => i.id == item.id);
    if (index >= 0) {
      _items[index] = item;
    } else {
      _items.add(item);
    }
    _changed();
  }

  /// Removes and returns the item, or null when there is none.
  Item? remove(String id) {
    final index = _items.indexWhere((i) => i.id == id);
    if (index < 0) return null;
    final removed = _items.removeAt(index);
    _changed();
    return removed;
  }

  /// Removes finished items of [kind] (done reminders, finished timers).
  int clearFinished(ItemKind kind) {
    final before = _items.length;
    _items.removeWhere((i) => i.kind == kind && i.isFinished);
    final removed = before - _items.length;
    if (removed > 0) _changed();
    return removed;
  }

  void _update<T extends Item>(String id, T Function(T item) change) {
    final item = byId(id);
    if (item is T) put(change(item));
  }

  Reminder addReminder({
    required String title,
    required DateTime due,
    Repeat repeat = const Repeat.none(),
    String? origin,
  }) {
    final now = clock();
    var start = due;
    // A repeating reminder starts at its next occurrence, not in the past.
    if (repeat.repeats && !start.isAfter(now)) {
      start = nextOccurrence(start, repeat, now) ?? start;
    }
    final reminder = Reminder(
      id: newId(),
      title: title.trim(),
      createdAt: now,
      origin: origin,
      due: start,
      repeat: repeat,
    );
    put(reminder);
    return reminder;
  }

  void editReminder(
    String id, {
    String? title,
    DateTime? due,
    Repeat? repeat,
  }) => _update<Reminder>(
    id,
    (r) => r.copyWith(title: title?.trim(), due: due, repeat: repeat),
  );

  TimerItem startTimer(Duration duration, {String title = '', String? origin}) {
    final timer = TimerItem.start(
      id: newId(),
      duration: duration,
      now: clock(),
      title: title.trim(),
      origin: origin,
    );
    put(timer);
    return timer;
  }

  void pauseTimer(String id) => _update<TimerItem>(id, (t) => t.pause(clock()));
  void resumeTimer(String id) =>
      _update<TimerItem>(id, (t) => t.resume(clock()));
  void extendTimer(String id, Duration extra) =>
      _update<TimerItem>(id, (t) => t.extend(extra, clock()));
  void restartTimer(String id) =>
      _update<TimerItem>(id, (t) => t.restart(clock()));
  void renameTimer(String id, String title) =>
      _update<TimerItem>(id, (t) => t.copyWith(title: title.trim()));

  Alarm addAlarm({
    required int hour,
    required int minute,
    Set<int> days = const <int>{},
    String title = '',
    String? origin,
  }) {
    final alarm = Alarm.create(
      id: newId(),
      hour: hour,
      minute: minute,
      days: days,
      now: clock(),
      title: title.trim(),
      origin: origin,
    );
    put(alarm);
    return alarm;
  }

  void editAlarm(
    String id, {
    int? hour,
    int? minute,
    Set<int>? days,
    String? title,
  }) => _update<Alarm>(
    id,
    (a) => a.edit(
      now: clock(),
      hour: hour,
      minute: minute,
      days: days,
      title: title?.trim(),
    ),
  );

  void setAlarmEnabled(String id, bool enabled) =>
      _update<Alarm>(id, (a) => enabled ? a.enable(clock()) : a.disable());

  /// Alerts again after [delay]. Works for reminders and alarms; a timer
  /// gets [delay] added instead.
  void snooze(String id, Duration delay) {
    final item = byId(id);
    final until = clock().add(delay);
    switch (item) {
      case Reminder():
        put(item.snooze(until));
      case Alarm():
        put(item.snooze(until));
      case TimerItem():
        put(item.extend(delay, clock()));
      case null:
        break;
    }
  }

  /// Records that [id] alerted at [at].
  void markFired(String id, DateTime at) {
    final item = byId(id);
    if (item != null) put(item.afterFiring(at));
  }

  /// The soonest time any item alerts, or null.
  DateTime? nextFireTime(DateTime now) {
    DateTime? best;
    for (final item in _items) {
      final fire = item.nextFire(now);
      if (fire != null && (best == null || fire.isBefore(best))) best = fire;
    }
    return best;
  }
}
