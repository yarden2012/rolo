import 'repeat.dart';
import 'schedule.dart';

export 'repeat.dart';

/// The three kinds of things Rolo can alert you about.
enum ItemKind { reminder, timer, alarm }

/// Something that alerts at a point in time: a reminder, a timer or an alarm.
///
/// Items are immutable; every change makes a copy.
sealed class Item {
  const Item({
    required this.id,
    required this.title,
    required this.createdAt,
    this.origin,
  });

  final String id;

  /// What the user typed or said. May be empty for timers and alarms.
  final String title;

  final DateTime createdAt;

  /// The name of the device that created this item remotely, if one did.
  final String? origin;

  ItemKind get kind;

  /// When this item should next alert, or null when it won't. May be in the
  /// past when an alert was missed (for example while the PC was off).
  DateTime? nextFire(DateTime now);

  /// This item after it alerted at [now].
  Item afterFiring(DateTime now);

  /// Whether the item is finished and only kept for history.
  bool get isFinished;

  Map<String, Object?> toJson();

  static Item? fromJson(Object? json) {
    if (json is! Map) return null;
    final map = json.cast<String, Object?>();
    try {
      return switch (map['type']) {
        'reminder' => Reminder.fromJson(map),
        'timer' => TimerItem.fromJson(map),
        'alarm' => Alarm.fromJson(map),
        _ => null,
      };
    } on Object {
      return null; // Skip a damaged entry rather than lose the whole list.
    }
  }

  Map<String, Object?> _baseJson(String type) => {
    'type': type,
    'id': id,
    'title': title,
    'createdAt': _encode(createdAt),
    if (origin != null) 'origin': origin,
  };
}

/// A message that alerts at a date and time, once or on a repeat.
class Reminder extends Item {
  const Reminder({
    required super.id,
    required super.title,
    required super.createdAt,
    super.origin,
    required this.due,
    this.repeat = const Repeat.none(),
    this.done = false,
    this.lastFiredAt,
    this.snoozedUntil,
  });

  /// The first (or only) time the reminder is due.
  final DateTime due;
  final Repeat repeat;

  /// A one-off reminder that already alerted.
  final bool done;
  final DateTime? lastFiredAt;
  final DateTime? snoozedUntil;

  @override
  ItemKind get kind => ItemKind.reminder;

  @override
  bool get isFinished => done && snoozedUntil == null;

  @override
  DateTime? nextFire(DateTime now) {
    if (snoozedUntil != null) return snoozedUntil;
    if (!repeat.repeats) return done ? null : due;
    final base = lastFiredAt ?? due.subtract(const Duration(microseconds: 1));
    return nextOccurrence(due, repeat, base);
  }

  /// The next time this reminder is due as the user would describe it,
  /// ignoring snoozes: for a done one-off reminder that is [due].
  DateTime displayTime(DateTime now) =>
      (repeat.repeats ? nextFire(now) : null) ?? due;

  @override
  Reminder afterFiring(DateTime now) => Reminder(
    id: id,
    title: title,
    createdAt: createdAt,
    origin: origin,
    due: due,
    repeat: repeat,
    done: !repeat.repeats,
    lastFiredAt: now,
  );

  Reminder snooze(DateTime until) => Reminder(
    id: id,
    title: title,
    createdAt: createdAt,
    origin: origin,
    due: due,
    repeat: repeat,
    done: done,
    lastFiredAt: lastFiredAt,
    snoozedUntil: until,
  );

  Reminder copyWith({String? title, DateTime? due, Repeat? repeat}) {
    final changedTime = due != null || repeat != null;
    return Reminder(
      id: id,
      title: title ?? this.title,
      createdAt: createdAt,
      origin: origin,
      due: due ?? this.due,
      repeat: repeat ?? this.repeat,
      // Rescheduling brings a finished reminder back.
      done: changedTime ? false : done,
      lastFiredAt: changedTime ? null : lastFiredAt,
      snoozedUntil: changedTime ? null : snoozedUntil,
    );
  }

  @override
  Map<String, Object?> toJson() => {
    ..._baseJson('reminder'),
    'due': _encode(due),
    'repeat': repeat.toJson(),
    if (done) 'done': true,
    if (lastFiredAt != null) 'lastFiredAt': _encode(lastFiredAt!),
    if (snoozedUntil != null) 'snoozedUntil': _encode(snoozedUntil!),
  };

  factory Reminder.fromJson(Map<String, Object?> json) => Reminder(
    id: json['id']! as String,
    title: (json['title'] as String?) ?? '',
    createdAt: _decode(json['createdAt']) ?? DateTime.now(),
    origin: json['origin'] as String?,
    due: _decode(json['due'])!,
    repeat: Repeat.fromJson(json['repeat']),
    done: json['done'] == true,
    lastFiredAt: _decode(json['lastFiredAt']),
    snoozedUntil: _decode(json['snoozedUntil']),
  );
}

enum TimerState { running, paused, finished }

/// A countdown.
class TimerItem extends Item {
  const TimerItem({
    required super.id,
    required super.title,
    required super.createdAt,
    super.origin,
    required this.duration,
    required this.total,
    required this.state,
    this.endsAt,
    this.remaining = Duration.zero,
    this.finishedAt,
  });

  /// Starts a new timer at [now].
  factory TimerItem.start({
    required String id,
    required Duration duration,
    required DateTime now,
    String title = '',
    String? origin,
  }) => TimerItem(
    id: id,
    title: title,
    createdAt: now,
    origin: origin,
    duration: duration,
    total: duration,
    state: TimerState.running,
    endsAt: now.add(duration),
  );

  /// The length the timer was set to.
  final Duration duration;

  /// The length of the current run, including added minutes. Used for
  /// progress.
  final Duration total;
  final TimerState state;

  /// When a running timer ends.
  final DateTime? endsAt;

  /// Time left on a paused timer.
  final Duration remaining;
  final DateTime? finishedAt;

  @override
  ItemKind get kind => ItemKind.timer;

  @override
  bool get isFinished => state == TimerState.finished;

  bool get isRunning => state == TimerState.running;

  @override
  DateTime? nextFire(DateTime now) => isRunning ? endsAt : null;

  Duration remainingAt(DateTime now) => switch (state) {
    TimerState.running => _nonNegative(endsAt!.difference(now)),
    TimerState.paused => remaining,
    TimerState.finished => Duration.zero,
  };

  /// Progress from 0 (just started) to 1 (done).
  double progressAt(DateTime now) {
    if (total.inMilliseconds <= 0) return 1;
    final left = remainingAt(now).inMilliseconds / total.inMilliseconds;
    return (1 - left).clamp(0.0, 1.0);
  }

  @override
  TimerItem afterFiring(DateTime now) => _copy(
    state: TimerState.finished,
    endsAt: null,
    remaining: Duration.zero,
    finishedAt: now,
  );

  TimerItem pause(DateTime now) => isRunning
      ? _copy(
          state: TimerState.paused,
          endsAt: null,
          remaining: remainingAt(now),
        )
      : this;

  TimerItem resume(DateTime now) => state == TimerState.paused
      ? _copy(
          state: TimerState.running,
          endsAt: now.add(remaining),
          remaining: Duration.zero,
        )
      : this;

  /// Adds [extra] time. A finished timer starts again with just [extra].
  TimerItem extend(Duration extra, DateTime now) => switch (state) {
    TimerState.running => _copy(
      endsAt: endsAt!.add(extra),
      total: total + extra,
    ),
    TimerState.paused => _copy(
      remaining: remaining + extra,
      total: total + extra,
    ),
    TimerState.finished => _copy(
      state: TimerState.running,
      endsAt: now.add(extra),
      total: extra,
      finishedAt: null,
    ),
  };

  /// Starts again from the full [duration].
  TimerItem restart(DateTime now) => _copy(
    state: TimerState.running,
    endsAt: now.add(duration),
    total: duration,
    remaining: Duration.zero,
    finishedAt: null,
  );

  TimerItem copyWith({String? title}) => _copy(title: title);

  TimerItem _copy({
    String? title,
    Duration? total,
    TimerState? state,
    Object? endsAt = _keep,
    Duration? remaining,
    Object? finishedAt = _keep,
  }) => TimerItem(
    id: id,
    title: title ?? this.title,
    createdAt: createdAt,
    origin: origin,
    duration: duration,
    total: total ?? this.total,
    state: state ?? this.state,
    endsAt: identical(endsAt, _keep) ? this.endsAt : endsAt as DateTime?,
    remaining: remaining ?? this.remaining,
    finishedAt: identical(finishedAt, _keep)
        ? this.finishedAt
        : finishedAt as DateTime?,
  );

  @override
  Map<String, Object?> toJson() => {
    ..._baseJson('timer'),
    'durationMs': duration.inMilliseconds,
    'totalMs': total.inMilliseconds,
    'state': state.name,
    if (endsAt != null) 'endsAt': _encode(endsAt!),
    if (remaining > Duration.zero) 'remainingMs': remaining.inMilliseconds,
    if (finishedAt != null) 'finishedAt': _encode(finishedAt!),
  };

  factory TimerItem.fromJson(Map<String, Object?> json) {
    final duration = Duration(
      milliseconds: (json['durationMs']! as num).toInt(),
    );
    return TimerItem(
      id: json['id']! as String,
      title: (json['title'] as String?) ?? '',
      createdAt: _decode(json['createdAt']) ?? DateTime.now(),
      origin: json['origin'] as String?,
      duration: duration,
      total: json['totalMs'] is num
          ? Duration(milliseconds: (json['totalMs']! as num).toInt())
          : duration,
      state: TimerState.values.byName((json['state'] as String?) ?? 'finished'),
      endsAt: _decode(json['endsAt']),
      remaining: Duration(
        milliseconds: ((json['remainingMs'] as num?) ?? 0).toInt(),
      ),
      finishedAt: _decode(json['finishedAt']),
    );
  }
}

/// An alarm at a time of day, once or on chosen weekdays.
class Alarm extends Item {
  const Alarm({
    required super.id,
    required super.title,
    required super.createdAt,
    super.origin,
    required this.hour,
    required this.minute,
    this.days = const <int>{},
    this.enabled = true,
    this.enabledAt,
    this.onceAt,
    this.lastFiredAt,
    this.snoozedUntil,
  });

  /// A new, enabled alarm.
  factory Alarm.create({
    required String id,
    required int hour,
    required int minute,
    required DateTime now,
    Set<int> days = const <int>{},
    String title = '',
    String? origin,
  }) => Alarm(
    id: id,
    title: title,
    createdAt: now,
    origin: origin,
    hour: hour,
    minute: minute,
    days: Set<int>.unmodifiable(days),
    enabled: false,
  ).enable(now);

  final int hour;
  final int minute;

  /// Weekdays it rings on (1 = Monday). Empty means once.
  final Set<int> days;
  final bool enabled;

  /// When the alarm was last switched on or changed.
  final DateTime? enabledAt;

  /// For a one-off alarm, the time it rings.
  final DateTime? onceAt;
  final DateTime? lastFiredAt;
  final DateTime? snoozedUntil;

  bool get repeats => days.isNotEmpty;

  @override
  ItemKind get kind => ItemKind.alarm;

  @override
  bool get isFinished => false;

  @override
  DateTime? nextFire(DateTime now) {
    if (!enabled) return null;
    if (snoozedUntil != null) return snoozedUntil;
    if (!repeats) return onceAt;
    final base = lastFiredAt ?? enabledAt ?? createdAt;
    return nextTimeOfDay(base, hour, minute, weekdays: days);
  }

  Alarm enable(DateTime now) => Alarm(
    id: id,
    title: title,
    createdAt: createdAt,
    origin: origin,
    hour: hour,
    minute: minute,
    days: days,
    enabled: true,
    enabledAt: now,
    onceAt: days.isEmpty ? nextTimeOfDay(now, hour, minute) : null,
  );

  Alarm disable() => Alarm(
    id: id,
    title: title,
    createdAt: createdAt,
    origin: origin,
    hour: hour,
    minute: minute,
    days: days,
    enabled: false,
    enabledAt: enabledAt,
    lastFiredAt: lastFiredAt,
  );

  @override
  Alarm afterFiring(DateTime now) => Alarm(
    id: id,
    title: title,
    createdAt: createdAt,
    origin: origin,
    hour: hour,
    minute: minute,
    days: days,
    // A one-off alarm switches itself off once it has rung.
    enabled: repeats,
    enabledAt: enabledAt,
    onceAt: repeats ? null : onceAt,
    lastFiredAt: now,
  );

  /// Rings again at [until]. Switches a one-off alarm back on for that.
  Alarm snooze(DateTime until) => Alarm(
    id: id,
    title: title,
    createdAt: createdAt,
    origin: origin,
    hour: hour,
    minute: minute,
    days: days,
    enabled: true,
    enabledAt: enabledAt,
    onceAt: onceAt,
    lastFiredAt: lastFiredAt,
    snoozedUntil: until,
  );

  /// Changes the alarm and switches it on.
  Alarm edit({
    required DateTime now,
    int? hour,
    int? minute,
    Set<int>? days,
    String? title,
  }) => Alarm(
    id: id,
    title: title ?? this.title,
    createdAt: createdAt,
    origin: origin,
    hour: hour ?? this.hour,
    minute: minute ?? this.minute,
    days: Set<int>.unmodifiable(days ?? this.days),
    enabled: false,
  ).enable(now);

  @override
  Map<String, Object?> toJson() => {
    ..._baseJson('alarm'),
    'hour': hour,
    'minute': minute,
    'days': days.toList()..sort(),
    'enabled': enabled,
    if (enabledAt != null) 'enabledAt': _encode(enabledAt!),
    if (onceAt != null) 'onceAt': _encode(onceAt!),
    if (lastFiredAt != null) 'lastFiredAt': _encode(lastFiredAt!),
    if (snoozedUntil != null) 'snoozedUntil': _encode(snoozedUntil!),
  };

  factory Alarm.fromJson(Map<String, Object?> json) => Alarm(
    id: json['id']! as String,
    title: (json['title'] as String?) ?? '',
    createdAt: _decode(json['createdAt']) ?? DateTime.now(),
    origin: json['origin'] as String?,
    hour: (json['hour']! as num).toInt(),
    minute: (json['minute']! as num).toInt(),
    days: Set<int>.unmodifiable(
      ((json['days'] as List?) ?? const []).whereType<int>(),
    ),
    enabled: json['enabled'] != false,
    enabledAt: _decode(json['enabledAt']),
    onceAt: _decode(json['onceAt']),
    lastFiredAt: _decode(json['lastFiredAt']),
    snoozedUntil: _decode(json['snoozedUntil']),
  );
}

const Object _keep = Object();

Duration _nonNegative(Duration d) => d.isNegative ? Duration.zero : d;

String _encode(DateTime time) => time.toUtc().toIso8601String();

DateTime? _decode(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toLocal() : null;
