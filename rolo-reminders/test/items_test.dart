import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rolo_reminders/data/item_store.dart';
import 'package:rolo_reminders/data/json_file.dart';
import 'package:rolo_reminders/models/item.dart';
import 'package:rolo_reminders/models/schedule.dart';
import 'package:rolo_reminders/notify/android_presenter.dart';
import 'package:rolo_reminders/notify/engine.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    show DateTimeComponents;

class FakePresenter implements AlertPresenter {
  final presented = <Alert>[];
  final rescheduled = <List<Item>>[];

  @override
  Future<void> init() async {}
  @override
  Future<void> present(Alert alert) async => presented.add(alert);
  @override
  Future<void> reschedule(List<Item> items, DateTime now) async =>
      rescheduled.add(items);
  @override
  Future<void> dismiss(String itemId) async {}
  @override
  Future<void> info(String title, String body) async {}
  @override
  Stream<NotificationAction> get actions => const Stream.empty();
  @override
  void dispose() {}
}

void main() {
  group('schedule math', () {
    test('nextTimeOfDay', () {
      final wed10 = DateTime(2026, 12, 2, 10);
      expect(nextTimeOfDay(wed10, 11, 0), DateTime(2026, 12, 2, 11));
      expect(nextTimeOfDay(wed10, 9, 0), DateTime(2026, 12, 3, 9));
      expect(nextTimeOfDay(wed10, 10, 0), DateTime(2026, 12, 3, 10));
      expect(
        nextTimeOfDay(wed10, 10, 0, inclusive: true),
        DateTime(2026, 12, 2, 10),
      );
      expect(
        nextTimeOfDay(wed10, 7, 0, weekdays: {1}),
        DateTime(2026, 12, 7, 7),
      );
      // Saturday or Sunday from a Wednesday.
      expect(
        nextTimeOfDay(wed10, 8, 0, weekdays: {6, 7}),
        DateTime(2026, 12, 5, 8),
      );
    });

    test('monthly clamps to short months', () {
      final jan31 = DateTime(2027, 1, 31, 9);
      final feb = nextOccurrence(jan31, const Repeat.monthly(), jan31);
      expect(feb, DateTime(2027, 2, 28, 9));
      final march = nextOccurrence(jan31, const Repeat.monthly(), feb!);
      expect(march, DateTime(2027, 3, 31, 9));
    });

    test('one-off and weekly series', () {
      final anchor = DateTime(2026, 12, 2, 9); // Wednesday
      expect(
        nextOccurrence(anchor, const Repeat.none(), DateTime(2026, 12, 1)),
        anchor,
      );
      expect(nextOccurrence(anchor, const Repeat.none(), anchor), isNull);
      // Weekly on the anchor's weekday.
      expect(
        nextOccurrence(anchor, Repeat.weekly(), anchor),
        DateTime(2026, 12, 9, 9),
      );
      // Mondays and Fridays, starting from the anchor.
      expect(
        nextOccurrence(anchor, Repeat.weekly([1, 5]), DateTime(2026, 11, 1)),
        DateTime(2026, 12, 4, 9),
      );
    });
  });

  group('items', () {
    final now = DateTime(2026, 12, 2, 10);

    test('one-off reminder fires once', () {
      final r = Reminder(
        id: 'r',
        title: 'Call',
        createdAt: now,
        due: now.add(const Duration(hours: 1)),
      );
      expect(r.nextFire(now), now.add(const Duration(hours: 1)));
      final fired = r.afterFiring(now.add(const Duration(hours: 1)));
      expect(fired.done, isTrue);
      expect(fired.isFinished, isTrue);
      expect(fired.nextFire(now), isNull);
      final snoozed = fired.snooze(now.add(const Duration(hours: 2)));
      expect(snoozed.isFinished, isFalse);
      expect(snoozed.nextFire(now), now.add(const Duration(hours: 2)));
      expect(snoozed.afterFiring(now).nextFire(now), isNull);
    });

    test('repeating reminder moves on after firing', () {
      final r = Reminder(
        id: 'r',
        title: 'Vitamins',
        createdAt: now,
        due: DateTime(2026, 12, 3, 8),
        repeat: const Repeat.daily(),
      );
      expect(r.nextFire(now), DateTime(2026, 12, 3, 8));
      final fired = r.afterFiring(DateTime(2026, 12, 3, 8, 0, 1));
      expect(fired.done, isFalse);
      expect(fired.nextFire(now), DateTime(2026, 12, 4, 8));
      // Missed for days: the next fire is in the past, then moves past now.
      final late = DateTime(2026, 12, 10, 12);
      expect(fired.nextFire(late)!.isBefore(late), isTrue);
      expect(fired.afterFiring(late).nextFire(late), DateTime(2026, 12, 11, 8));
    });

    test('timer pause, resume, extend and finish', () {
      var t = TimerItem.start(
        id: 't',
        duration: const Duration(minutes: 10),
        now: now,
      );
      expect(t.nextFire(now), now.add(const Duration(minutes: 10)));
      final later = now.add(const Duration(minutes: 4));
      t = t.pause(later);
      expect(
        t.remainingAt(later.add(const Duration(hours: 1))),
        const Duration(minutes: 6),
      );
      expect(t.nextFire(later), isNull);
      t = t.resume(later);
      expect(t.nextFire(later), later.add(const Duration(minutes: 6)));
      t = t.extend(const Duration(minutes: 1), later);
      expect(t.remainingAt(later), const Duration(minutes: 7));
      expect(t.total, const Duration(minutes: 11));
      expect(t.progressAt(later), closeTo(4 / 11, 0.0001));
      t = t.afterFiring(later);
      expect(t.isFinished, isTrue);
      t = t.extend(const Duration(minutes: 1), later);
      expect(t.isRunning, isTrue);
      expect(t.remainingAt(later), const Duration(minutes: 1));
      t = t.restart(later);
      expect(t.remainingAt(later), const Duration(minutes: 10));
    });

    test('one-off alarm rings once and switches off', () {
      final a = Alarm.create(id: 'a', hour: 7, minute: 30, now: now);
      expect(a.nextFire(now), DateTime(2026, 12, 3, 7, 30));
      final fired = a.afterFiring(DateTime(2026, 12, 3, 7, 30));
      expect(fired.enabled, isFalse);
      expect(fired.nextFire(now), isNull);
      final snoozed = fired.snooze(DateTime(2026, 12, 3, 7, 40));
      expect(snoozed.nextFire(now), DateTime(2026, 12, 3, 7, 40));
      final again = snoozed.afterFiring(DateTime(2026, 12, 3, 7, 40));
      expect(again.enabled, isFalse);
      expect(again.nextFire(now), isNull);
    });

    test('repeating alarm', () {
      final a = Alarm.create(
        id: 'a',
        hour: 7,
        minute: 0,
        days: {1, 2, 3, 4, 5},
        now: now,
      );
      // Wednesday 10:00, so Thursday.
      expect(a.nextFire(now), DateTime(2026, 12, 3, 7));
      final fired = a.afterFiring(DateTime(2026, 12, 3, 7));
      expect(fired.enabled, isTrue);
      // Friday, then the weekend is skipped.
      expect(fired.nextFire(now), DateTime(2026, 12, 4, 7));
      final fri = fired.afterFiring(DateTime(2026, 12, 4, 7));
      expect(fri.nextFire(now), DateTime(2026, 12, 7, 7));
      expect(fri.disable().nextFire(now), isNull);
    });

    test('json round trip', () {
      final items = <Item>[
        Reminder(
          id: 'r',
          title: 'Rent',
          createdAt: now,
          due: DateTime(2027, 1, 1, 9),
          repeat: Repeat.weekly([1, 3]),
          origin: 'Pixel',
        ),
        TimerItem.start(
          id: 't',
          duration: const Duration(minutes: 3),
          now: now,
        ).pause(now.add(const Duration(minutes: 1))),
        Alarm.create(id: 'a', hour: 6, minute: 5, days: {6}, now: now),
      ];
      for (final item in items) {
        final copy = Item.fromJson(item.toJson())!;
        expect(copy.toJson(), item.toJson());
        expect(copy.nextFire(now), item.nextFire(now));
      }
      expect(Item.fromJson({'type': 'nope'}), isNull);
      expect(Item.fromJson({'type': 'alarm'}), isNull);
    });
  });

  group('store and engine', () {
    late DateTime clock;
    late ItemStore store;
    late FakePresenter presenter;
    late AlertEngine engine;

    setUp(() {
      clock = DateTime(2026, 12, 2, 10);
      store = ItemStore(clock: () => clock);
      presenter = FakePresenter();
      engine = AlertEngine(
        store: store,
        presenter: presenter,
        clock: () => clock,
        maxSleep: const Duration(hours: 1),
      )..start();
    });

    tearDown(() => engine.dispose());

    test('fires due items once and records them', () {
      final t = store.startTimer(const Duration(minutes: 5));
      final r = store.addReminder(
        title: 'Call',
        due: clock.add(const Duration(minutes: 5)),
      );
      final alerts = <Alert>[];
      engine.alerts.listen(alerts.add);
      engine.check();
      expect(presenter.presented, isEmpty);

      clock = clock.add(const Duration(minutes: 5, seconds: 1));
      engine.check();
      expect(presenter.presented.map((a) => a.item.id), [t.id, r.id]);
      expect(presenter.presented.every((a) => !a.missed), isTrue);
      expect((store.byId(t.id)! as TimerItem).isFinished, isTrue);
      expect((store.byId(r.id)! as Reminder).done, isTrue);

      engine.check();
      expect(presenter.presented, hasLength(2));
    });

    test('late alerts are marked missed', () {
      store.addAlarm(hour: 10, minute: 30);
      clock = DateTime(2026, 12, 2, 11);
      engine.check();
      expect(presenter.presented.single.missed, isTrue);
      expect(presenter.presented.single.rings, isFalse);
    });

    test('a repeating reminder created in the past starts in the future', () {
      final r = store.addReminder(
        title: 'Stretch',
        due: DateTime(2026, 12, 2, 9),
        repeat: const Repeat.daily(),
      );
      expect(r.due, DateTime(2026, 12, 3, 9));
    });

    test('snooze brings a reminder back', () {
      final r = store.addReminder(title: 'Call', due: clock);
      engine.check();
      expect(presenter.presented, hasLength(1));
      store.snooze(r.id, const Duration(minutes: 10));
      clock = clock.add(const Duration(minutes: 10));
      engine.check();
      expect(presenter.presented, hasLength(2));
      expect((store.byId(r.id)! as Reminder).isFinished, isTrue);
    });

    test('saves to disk and loads back', () async {
      final dir = await Directory.systemTemp.createTemp('rolo-test');
      addTearDown(() => dir.delete(recursive: true));
      final file = JsonFile(File('${dir.path}/items.json'));
      final a = ItemStore(file: file, clock: () => clock);
      a.addReminder(title: 'One', due: clock.add(const Duration(days: 1)));
      a.startTimer(const Duration(minutes: 2), title: 'Tea');
      a.addAlarm(hour: 7, minute: 0, days: {1});
      await a.flush();
      final b = ItemStore(file: JsonFile(File('${dir.path}/items.json')));
      await b.load();
      expect(b.items.map((i) => i.toJson()), a.items.map((i) => i.toJson()));
    });

    test('a damaged file is kept aside and the app starts empty', () async {
      final dir = await Directory.systemTemp.createTemp('rolo-test');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/items.json';
      await File(path).writeAsString('{not json');
      final s = ItemStore(file: JsonFile(File(path)));
      await s.load();
      expect(s.items, isEmpty);
      expect(File('$path.damaged').existsSync(), isTrue);
    });
  });

  group('android plan', () {
    final now = DateTime(2026, 12, 2, 10);

    test('repeating alarm gets one notification per weekday', () {
      final a = Alarm.create(
        id: 'a',
        hour: 7,
        minute: 0,
        days: {1, 3},
        now: now,
      );
      final plans = plannedNotifications(a, now);
      expect(plans.map((p) => p.slot).toSet(), {1, 3});
      expect(
        plans.every((p) => p.match == DateTimeComponents.dayOfWeekAndTime),
        isTrue,
      );
      expect(plans.firstWhere((p) => p.slot == 3).at, DateTime(2026, 12, 9, 7));
      expect(plans.firstWhere((p) => p.slot == 1).at, DateTime(2026, 12, 7, 7));
    });

    test('snoozed one-off alarm only schedules the snooze', () {
      final a = Alarm.create(id: 'a', hour: 10, minute: 5, now: now)
          .afterFiring(now.add(const Duration(minutes: 5)))
          .snooze(now.add(const Duration(minutes: 15)));
      final plans = plannedNotifications(
        a,
        now.add(const Duration(minutes: 6)),
      );
      expect(plans.single.slot, 8);
    });

    test('daily reminder and finished items', () {
      final r = Reminder(
        id: 'r',
        title: 'x',
        createdAt: now,
        due: DateTime(2026, 12, 3, 8),
        repeat: const Repeat.daily(),
      );
      final plan = plannedNotifications(r, now).single;
      expect(plan.match, DateTimeComponents.time);
      expect(plan.at, DateTime(2026, 12, 3, 8));
      final done = Reminder(
        id: 'd',
        title: 'x',
        createdAt: now,
        due: now,
        done: true,
      );
      expect(plannedNotifications(done, now), isEmpty);
    });

    test('notification ids stay in range and differ by slot', () {
      final id0 = notificationId('3f9c1a7be04d2c88', 0);
      expect(id0, lessThan(1 << 31));
      expect(notificationId('3f9c1a7be04d2c88', 9), id0 + 9);
    });
  });
}
