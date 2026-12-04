import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/item_store.dart';
import '../models/item.dart';
import '../models/schedule.dart';
import '../util/ids.dart';
import 'alert_text.dart';
import 'engine.dart';

/// Android notifications. Every alert is handed to the system's alarm
/// manager ahead of time, so it fires even when Rolo is not running.
class AndroidAlertPresenter implements AlertPresenter {
  AndroidAlertPresenter({required this.use24h, required this.snoozeMinutes});

  final bool Function() use24h;
  final int Function() snoozeMinutes;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final StreamController<NotificationAction> _actions =
      StreamController<NotificationAction>.broadcast();
  bool _ready = false;
  Future<void> _queue = Future<void>.value();

  /// The notification that opened the app, if one did.
  NotificationAction? launchAction;

  /// Called before each reschedule so snoozes made from notification buttons
  /// (in a background isolate) reach the store first.
  Future<void> Function()? beforeReschedule;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Stream<NotificationAction> get actions => _actions.stream;

  @override
  Future<void> init() async {
    await initTimeZones();
    try {
      _ready =
          await _plugin.initialize(
            settings: const InitializationSettings(
              android: AndroidInitializationSettings('ic_notification'),
            ),
            onDidReceiveNotificationResponse: _onResponse,
            onDidReceiveBackgroundNotificationResponse:
                notificationBackgroundHandler,
          ) ??
          false;
      for (final channel in _channels) {
        await _android?.createNotificationChannel(channel);
      }
      final launch = await _plugin.getNotificationAppLaunchDetails();
      final payload = AlertPayload.decode(
        launch?.notificationResponse?.payload,
      );
      if (launch?.didNotificationLaunchApp == true && payload != null) {
        launchAction = NotificationAction(payload.itemId, null);
      }
    } on Object catch (error) {
      debugPrint('Notifications are not available: $error');
    }
  }

  void _onResponse(NotificationResponse response) {
    final payload = AlertPayload.decode(response.payload);
    if (payload == null) return;
    final action = response.actionId;
    _actions.add(
      NotificationAction(
        payload.itemId,
        action == null || action.isEmpty ? null : action,
      ),
    );
  }

  // Permissions

  Future<bool> notificationsAllowed() async =>
      await _android?.areNotificationsEnabled() ?? true;

  Future<bool> exactAlarmsAllowed() async =>
      await _android?.canScheduleExactNotifications() ?? true;

  Future<void> requestPermissions() async {
    final android = _android;
    if (android == null) return;
    await android.requestNotificationsPermission();
    if (!(await android.canScheduleExactNotifications() ?? true)) {
      await android.requestExactAlarmsPermission();
    }
    await android.requestFullScreenIntentPermission();
  }

  Future<void> openNotificationSettings() async =>
      _android?.openAppNotificationSettings();

  // Scheduling

  @override
  Future<void> present(Alert alert) async {
    // The system already showed it at the scheduled time.
  }

  @override
  Future<void> reschedule(List<Item> items, DateTime now) {
    // One at a time, in order.
    final next = _queue.then((_) => _reschedule(items));
    _queue = next.catchError((Object error) {
      debugPrint('Rescheduling failed: $error');
    });
    return _queue;
  }

  Future<void> _reschedule(List<Item> items) async {
    if (!_ready) return;
    await beforeReschedule?.call();
    final now = DateTime.now();
    final exact = await exactAlarmsAllowed();
    await _plugin.cancelAllPendingNotifications();
    for (final item in items) {
      for (final s in plannedNotifications(item, now)) {
        await _schedule(item, s, exact: exact);
      }
    }
    await _syncCountdowns(items, now);
  }

  Future<void> _schedule(
    Item item,
    PlannedNotification plan, {
    required bool exact,
  }) async {
    final text = alertText(
      item,
      dueAt: plan.at,
      now: plan.at,
      use24h: use24h(),
    );
    final mode = !exact
        ? AndroidScheduleMode.inexactAllowWhileIdle
        : item.kind == ItemKind.reminder
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.alarmClock;
    await _plugin.zonedSchedule(
      id: notificationId(item.id, plan.slot),
      title: text.title,
      body: text.body,
      scheduledDate: tz.TZDateTime.from(plan.at, tz.local),
      notificationDetails: alertDetails(item.kind),
      androidScheduleMode: mode,
      matchDateTimeComponents: plan.match,
      payload: AlertPayload(
        itemId: item.id,
        kind: item.kind,
        title: text.title,
        body: text.body,
        snoozeMinutes: snoozeMinutes(),
      ).encode(),
    );
  }

  /// Keeps an ongoing countdown notification for each running timer.
  Future<void> _syncCountdowns(List<Item> items, DateTime now) async {
    final running = {
      for (final t in items.whereType<TimerItem>())
        if (t.isRunning && t.endsAt!.isAfter(now)) notificationId(t.id, 9): t,
    };
    try {
      final active = await _android?.getActiveNotifications() ?? const [];
      for (final n in active) {
        final id = n.id;
        if (id != null && id % 10 == 9 && !running.containsKey(id)) {
          await _plugin.cancel(id: id);
        }
      }
    } on Object {
      // Older Android versions: nothing to clean up.
    }
    for (final entry in running.entries) {
      final timer = entry.value;
      final left = timer.endsAt!.difference(now);
      await _plugin.show(
        id: entry.key,
        title: timer.title.isEmpty ? 'Timer' : timer.title,
        body: 'Ends at ${_clock(timer.endsAt!)}',
        payload: AlertPayload(itemId: timer.id, kind: ItemKind.timer).encode(),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'countdown',
            'Running timers',
            channelDescription: 'Shows the time left on running timers',
            importance: Importance.low,
            priority: Priority.low,
            ongoing: true,
            autoCancel: false,
            onlyAlertOnce: true,
            silent: true,
            showWhen: true,
            when: timer.endsAt!.millisecondsSinceEpoch,
            usesChronometer: true,
            chronometerCountDown: true,
            timeoutAfter: left.inMilliseconds,
            category: AndroidNotificationCategory.stopwatch,
            requestPromotedOngoing: true,
            shortCriticalText: _clock(timer.endsAt!),
          ),
        ),
      );
    }
  }

  String _clock(DateTime time) {
    final h = time.hour;
    final mm = time.minute.toString().padLeft(2, '0');
    if (use24h()) return '${h.toString().padLeft(2, '0')}:$mm';
    return '${h % 12 == 0 ? 12 : h % 12}:$mm ${h < 12 ? 'AM' : 'PM'}';
  }

  @override
  Future<void> dismiss(String itemId) async {
    if (!_ready) return;
    try {
      final active = await _android?.getActiveNotifications() ?? const [];
      for (final n in active) {
        final id = n.id;
        if (id != null &&
            id ~/ 10 == notificationId(itemId, 0) ~/ 10 &&
            id % 10 != 9) {
          await _plugin.cancel(id: id);
        }
      }
    } on Object {
      for (var slot = 0; slot <= 8; slot++) {
        await _plugin.cancel(id: notificationId(itemId, slot));
      }
    }
  }

  @override
  Future<void> info(String title, String body) async {
    if (!_ready) return;
    await _plugin.show(
      id: 9999990,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'info',
          'Updates',
          channelDescription: 'Pairing and other updates',
        ),
      ),
    );
  }

  @override
  void dispose() {
    _actions.close();
  }
}

// ---------------------------------------------------------------------------
// Shared with the background isolate

/// The data carried by a notification, enough to snooze it again from a
/// background isolate.
class AlertPayload {
  const AlertPayload({
    required this.itemId,
    required this.kind,
    this.title = '',
    this.body = '',
    this.snoozeMinutes = 10,
  });

  final String itemId;
  final ItemKind kind;
  final String title;
  final String body;
  final int snoozeMinutes;

  String encode() => jsonEncode({
    'i': itemId,
    'k': kind.name,
    't': title,
    'b': body,
    's': snoozeMinutes,
  });

  static AlertPayload? decode(String? text) {
    if (text == null || text.isEmpty) return null;
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      return AlertPayload(
        itemId: json['i']! as String,
        kind: ItemKind.values.byName(json['k']! as String),
        title: (json['t'] as String?) ?? '',
        body: (json['b'] as String?) ?? '',
        snoozeMinutes: (json['s'] as int?) ?? 10,
      );
    } on Object {
      return null;
    }
  }
}

/// A notification to schedule: [slot] 0 is the main one, 1-7 one per
/// weekday, 8 a snooze. Slot 9 is the running-timer countdown.
class PlannedNotification {
  const PlannedNotification(this.slot, this.at, [this.match]);
  final int slot;
  final DateTime at;
  final DateTimeComponents? match;

  @override
  String toString() => 'Planned($slot, $at, $match)';
}

/// The notifications that cover [item] from [now] on.
List<PlannedNotification> plannedNotifications(Item item, DateTime now) {
  final plans = <PlannedNotification>[];
  DateTime later(DateTime? a, DateTime b) => a == null || b.isAfter(a) ? b : a;

  switch (item) {
    case Reminder():
      final snooze = item.snoozedUntil;
      if (snooze != null && snooze.isAfter(now)) {
        plans.add(PlannedNotification(8, snooze));
      }
      final base = later(item.lastFiredAt, now);
      switch (item.repeat.kind) {
        case RepeatKind.none:
          if (!item.done && item.due.isAfter(now)) {
            plans.add(PlannedNotification(0, item.due));
          }
        case RepeatKind.daily:
          final next = nextOccurrence(item.due, item.repeat, base);
          if (next != null) {
            plans.add(PlannedNotification(0, next, DateTimeComponents.time));
          }
        case RepeatKind.weekly:
          for (final day in item.repeat.daysFor(item.due.weekday)) {
            final next = nextOccurrence(item.due, Repeat.weekly([day]), base);
            if (next != null) {
              plans.add(
                PlannedNotification(
                  day,
                  next,
                  DateTimeComponents.dayOfWeekAndTime,
                ),
              );
            }
          }
        case RepeatKind.monthly:
          final next = nextOccurrence(item.due, item.repeat, base);
          if (next != null) {
            plans.add(
              PlannedNotification(
                0,
                next,
                DateTimeComponents.dayOfMonthAndTime,
              ),
            );
          }
      }
    case Alarm():
      if (!item.enabled) break;
      final snooze = item.snoozedUntil;
      if (snooze != null && snooze.isAfter(now)) {
        plans.add(PlannedNotification(8, snooze));
      }
      if (!item.repeats) {
        final at = item.onceAt;
        if (snooze == null && at != null && at.isAfter(now)) {
          plans.add(PlannedNotification(0, at));
        }
      } else {
        final base = later(item.lastFiredAt ?? item.enabledAt, now);
        for (final day in item.days) {
          plans.add(
            PlannedNotification(
              day,
              nextTimeOfDay(base, item.hour, item.minute, weekdays: {day}),
              DateTimeComponents.dayOfWeekAndTime,
            ),
          );
        }
      }
    case TimerItem():
      final end = item.endsAt;
      if (item.isRunning && end != null && end.isAfter(now)) {
        plans.add(PlannedNotification(0, end));
      }
  }
  return plans;
}

/// The Android notification id for [slot] of an item.
int notificationId(String itemId, int slot) =>
    (stableHash(itemId) % 100000000) * 10 + slot;

/// How an alert of [kind] looks and sounds.
NotificationDetails alertDetails(ItemKind kind) {
  const snooze = AndroidNotificationAction(AlertActions.snooze, 'Snooze');
  switch (kind) {
    case ItemKind.reminder:
      return const NotificationDetails(
        android: AndroidNotificationDetails(
          'reminders',
          'Reminders',
          channelDescription: 'Reminders you set',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.reminder,
          visibility: NotificationVisibility.public,
          actions: [
            snooze,
            AndroidNotificationAction(AlertActions.done, 'Done'),
          ],
        ),
      );
    case ItemKind.alarm:
    case ItemKind.timer:
      final alarm = kind == ItemKind.alarm;
      return NotificationDetails(
        android: AndroidNotificationDetails(
          alarm ? 'alarms' : 'timers',
          alarm ? 'Alarms' : 'Timers',
          channelDescription: alarm
              ? 'Alarms ring until you stop them'
              : 'Timers ring when they finish',
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.alarm,
          visibility: NotificationVisibility.public,
          fullScreenIntent: true,
          ongoing: true,
          autoCancel: false,
          audioAttributesUsage: AudioAttributesUsage.alarm,
          sound: _alarmSound,
          // FLAG_INSISTENT: keep sounding until the notification is
          // answered.
          additionalFlags: Int32List.fromList(const [4]),
          actions: [
            if (alarm)
              snooze
            else
              const AndroidNotificationAction(AlertActions.addMinute, '+1 min'),
            const AndroidNotificationAction(AlertActions.stop, 'Stop'),
          ],
        ),
      );
  }
}

const UriAndroidNotificationSound _alarmSound = UriAndroidNotificationSound(
  'content://settings/system/alarm_alert',
);

const List<AndroidNotificationChannel> _channels = [
  AndroidNotificationChannel(
    'reminders',
    'Reminders',
    description: 'Reminders you set',
    importance: Importance.high,
  ),
  AndroidNotificationChannel(
    'alarms',
    'Alarms',
    description: 'Alarms ring until you stop them',
    importance: Importance.max,
    sound: _alarmSound,
    audioAttributesUsage: AudioAttributesUsage.alarm,
  ),
  AndroidNotificationChannel(
    'timers',
    'Timers',
    description: 'Timers ring when they finish',
    importance: Importance.max,
    sound: _alarmSound,
    audioAttributesUsage: AudioAttributesUsage.alarm,
  ),
  AndroidNotificationChannel(
    'countdown',
    'Running timers',
    description: 'Shows the time left on running timers',
    importance: Importance.low,
    playSound: false,
    enableVibration: false,
    showBadge: false,
  ),
  AndroidNotificationChannel(
    'info',
    'Updates',
    description: 'Pairing and other updates',
  ),
];

bool _timeZonesReady = false;

/// Loads time zone data and sets the local zone, for scheduling.
Future<void> initTimeZones() async {
  if (_timeZonesReady) return;
  tzdata.initializeTimeZones();
  try {
    final info = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(info.identifier));
  } on Object {
    // Unknown zone name: fall back to UTC offsets, which still fire at the
    // right instant for one-off alerts.
  }
  _timeZonesReady = true;
}

// ---------------------------------------------------------------------------
// Notification buttons pressed while the app is not in front

/// Runs in a background isolate when a notification button is pressed.
@pragma('vm:entry-point')
void notificationBackgroundHandler(NotificationResponse response) {
  unawaited(_handleInBackground(response));
}

Future<void> _handleInBackground(NotificationResponse response) async {
  WidgetsFlutterBinding.ensureInitialized();
  final payload = AlertPayload.decode(response.payload);
  if (payload == null) return;
  final Duration delay;
  switch (response.actionId) {
    case AlertActions.snooze:
      delay = Duration(minutes: payload.snoozeMinutes);
    case AlertActions.addMinute:
      delay = const Duration(minutes: 1);
    default:
      return; // Stop and Done only close the notification.
  }
  final until = DateTime.now().add(delay);
  await PendingActions.add(
    itemId: payload.itemId,
    action: response.actionId!,
    until: until,
  );
  tzdata.initializeTimeZones();
  final plugin = FlutterLocalNotificationsPlugin();
  await plugin.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('ic_notification'),
    ),
  );
  await plugin.zonedSchedule(
    id: notificationId(payload.itemId, 8),
    title: payload.title,
    body: payload.body,
    scheduledDate: tz.TZDateTime.from(until, tz.UTC),
    notificationDetails: alertDetails(payload.kind),
    androidScheduleMode: AndroidScheduleMode.alarmClock,
    payload: payload.encode(),
  );
}

/// Snoozes and added minutes from notification buttons, waiting to be
/// applied to the store by the main isolate. Each is its own small file so
/// the two isolates never write the same file.
abstract final class PendingActions {
  static Future<Directory> _dir() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}${Platform.pathSeparator}pending');
  }

  static Future<void> add({
    required String itemId,
    required String action,
    required DateTime until,
  }) async {
    final dir = await _dir();
    await dir.create(recursive: true);
    final name = '${DateTime.now().microsecondsSinceEpoch}-${newId(4)}';
    final temp = File('${dir.path}${Platform.pathSeparator}$name.tmp');
    await temp.writeAsString(
      jsonEncode({
        'item': itemId,
        'action': action,
        'until': until.toUtc().toIso8601String(),
      }),
      flush: true,
    );
    await temp.rename('${dir.path}${Platform.pathSeparator}$name.json');
  }

  /// Applies and deletes every waiting action.
  static Future<void> applyTo(ItemStore store) async {
    final dir = await _dir();
    if (!await dir.exists()) return;
    final files = await dir
        .list()
        .where((e) => e is File && e.path.endsWith('.json'))
        .cast<File>()
        .toList();
    files.sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      try {
        final json = jsonDecode(await file.readAsString()) as Map;
        final itemId = json['item'] as String;
        final until = DateTime.parse(json['until'] as String).toLocal();
        final now = store.clock();
        final item = store.byId(itemId);
        if (until.isAfter(now) && item != null) {
          final delay = until.difference(now);
          switch (json['action']) {
            case AlertActions.snooze:
              store.snooze(itemId, delay);
            case AlertActions.addMinute:
              if (item is TimerItem) store.extendTimer(itemId, delay);
          }
        }
      } on Object catch (error) {
        debugPrint('Skipping a pending action: $error');
      }
      try {
        await file.delete();
      } on Object {
        // Gone already.
      }
    }
  }
}
