import 'package:flutter_test/flutter_test.dart';
import 'package:rolo_reminders/models/repeat.dart';
import 'package:rolo_reminders/parsing/quick_parse.dart';

void main() {
  // Wednesday 2 December 2026, 10:00.
  final now = DateTime(2026, 12, 2, 10, 0);

  ParsedReminder p(String text, [DateTime? at]) =>
      parseReminder(text, at ?? now);

  group('relative times', () {
    test('in N minutes', () {
      final r = p('call mom in 20 minutes');
      expect(r.title, 'Call mom');
      expect(r.when, now.add(const Duration(minutes: 20)));
      expect(r.repeat, const Repeat.none());
    });

    test('leading relative phrase and remind-me prefix', () {
      final r = p('Remind me in 10 min to stretch');
      expect(r.title, 'Stretch');
      expect(r.when, now.add(const Duration(minutes: 10)));
    });

    test('compact and compound lengths', () {
      expect(p('in 1h30m tea').when, now.add(const Duration(minutes: 90)));
      expect(p('in 1h30 tea').when, now.add(const Duration(minutes: 90)));
      expect(
        p('in 1 hour and 30 minutes tea').when,
        now.add(const Duration(minutes: 90)),
      );
      expect(
        p('in 2 hours, 15 minutes tea').when,
        now.add(const Duration(minutes: 135)),
      );
      expect(p('in 90s tea').when, now.add(const Duration(seconds: 90)));
      expect(p('in 1.5 hours tea').when, now.add(const Duration(minutes: 90)));
    });

    test('word amounts', () {
      expect(
        p('in an hour check oven').when,
        now.add(const Duration(hours: 1)),
      );
      expect(p('in half an hour x').when, now.add(const Duration(minutes: 30)));
      expect(
        p('in an hour and a half x').when,
        now.add(const Duration(minutes: 90)),
      );
      expect(
        p('in twenty five minutes x').when,
        now.add(const Duration(minutes: 25)),
      );
      expect(
        p('in a couple of hours x').when,
        now.add(const Duration(hours: 2)),
      );
      expect(
        p('in 2 and a half hours x').when,
        now.add(const Duration(minutes: 150)),
      );
      expect(
        p('in a quarter of an hour x').when,
        now.add(const Duration(minutes: 15)),
      );
    });

    test('from now', () {
      final r = p('45 minutes from now leave for the bus');
      expect(r.when, now.add(const Duration(minutes: 45)));
      expect(r.title, 'Leave for the bus');
    });

    test('in N days keeps a stated time', () {
      final r = p('in 2 days at 9am dentist');
      expect(r.when, DateTime(2026, 12, 4, 9));
      expect(r.title, 'Dentist');
    });

    test('"in" that is not a length stays in the title', () {
      final r = p('put the laundry in the dryer at 3');
      expect(r.title, 'Put the laundry in the dryer');
      expect(r.when, DateTime(2026, 12, 2, 15));
    });
  });

  group('days and times', () {
    test('tomorrow at 5pm', () {
      final r = p('Remind me to call mom tomorrow at 5pm');
      expect(r.title, 'Call mom');
      expect(r.when, DateTime(2026, 12, 3, 17));
    });

    test('24-hour and minutes', () {
      expect(p('standup at 17:30').when, DateTime(2026, 12, 2, 17, 30));
      expect(p('standup at 07:30').when, DateTime(2026, 12, 3, 7, 30));
      expect(p('pills 9.30pm').when, DateTime(2026, 12, 2, 21, 30));
    });

    test('ambiguous hours', () {
      // 1-6 means the afternoon.
      expect(p('meeting at 3').when, DateTime(2026, 12, 2, 15));
      // 8 has passed this morning, so tonight.
      expect(p('meeting at 8').when, DateTime(2026, 12, 2, 20));
      // Later this morning.
      expect(p('meeting at 11').when, DateTime(2026, 12, 2, 11));
      // With a day, morning.
      expect(p('meeting tomorrow at 8').when, DateTime(2026, 12, 3, 8));
      expect(p('meeting at noon').when, DateTime(2026, 12, 2, 12));
      expect(p('meeting at 12').when, DateTime(2026, 12, 2, 12));
    });

    test('a time that has passed today means tomorrow', () {
      expect(p('feed cat at 9am').when, DateTime(2026, 12, 3, 9));
      final late = DateTime(2026, 12, 2, 22, 0);
      expect(p('meeting at 8', late).when, DateTime(2026, 12, 3, 8));
    });

    test('parts of the day', () {
      expect(p('read tonight').when, DateTime(2026, 12, 2, 21));
      expect(p('read tonight at 8').when, DateTime(2026, 12, 2, 20));
      expect(p('gym tomorrow morning').when, DateTime(2026, 12, 3, 9));
      expect(p('call bank this afternoon').when, DateTime(2026, 12, 2, 15));
      expect(p('walk at 7 in the evening').when, DateTime(2026, 12, 2, 19));
      expect(p('lights off at midnight').when, DateTime(2026, 12, 3));
    });

    test('half past and quarter to', () {
      expect(p('bus at half past 4').when, DateTime(2026, 12, 2, 16, 30));
      expect(p('bus at quarter to 9 am').when, DateTime(2026, 12, 3, 8, 45));
    });

    test('weekdays', () {
      // Friday this week.
      expect(p('submit report friday at 2pm').when, DateTime(2026, 12, 4, 14));
      expect(p('submit report on fri').when, DateTime(2026, 12, 4, 9));
      // Wednesday is today and 9:00 has passed, so next Wednesday.
      expect(p('team lunch wednesday at 9').when, DateTime(2026, 12, 9, 9));
      expect(p('team lunch next wednesday').when, DateTime(2026, 12, 9, 9));
      // Monday is next week.
      expect(p('gym monday').when, DateTime(2026, 12, 7, 9));
    });

    test('short day names need a lead-in word', () {
      final r = p('sat down with sun at 4pm');
      expect(r.title, 'Sat down with sun');
      expect(r.when, DateTime(2026, 12, 2, 16));
    });

    test('calendar dates', () {
      expect(p('gifts on 24 december').when, DateTime(2026, 12, 24, 9));
      expect(p('gifts december 24th at 6pm').when, DateTime(2026, 12, 24, 18));
      expect(p('tax on the 3rd of march').when, DateTime(2027, 3, 3, 9));
      expect(p('renew 1/2').when, DateTime(2027, 2, 1, 9));
      expect(p('renew on 15/12/2026').when, DateTime(2026, 12, 15, 9));
      expect(p('renew 2027-01-05 at 10:00').when, DateTime(2027, 1, 5, 10));
      expect(p('renew on 5.1.2027').when, DateTime(2027, 1, 5, 9));
      expect(p('pay rent on the 1st').when, DateTime(2027, 1, 1, 9));
      expect(p('day after tomorrow party').when, DateTime(2026, 12, 4, 9));
      expect(p('plan next week').when, DateTime(2026, 12, 9, 9));
    });

    test('a past date without a year means next year', () {
      expect(p('birthday on 1 march').when, DateTime(2027, 3, 1, 9));
    });

    test('invalid dates are left in the title', () {
      final r = p('code 31/2 thing');
      expect(r.title, 'Code 31/2 thing');
      expect(r.when, isNull);
    });
  });

  group('repeats', () {
    test('every day', () {
      final r = p('take vitamins every day at 8am');
      expect(r.title, 'Take vitamins');
      expect(r.repeat, const Repeat.daily());
      expect(r.when, DateTime(2026, 12, 3, 8));
    });

    test('every day at an ambiguous hour keeps the morning', () {
      final r = p('every day at 8 vitamins');
      expect(r.when, DateTime(2026, 12, 3, 8));
    });

    test('daily with no time defaults to 9', () {
      final r = p('water plants daily');
      expect(r.repeat, const Repeat.daily());
      expect(r.when, DateTime(2026, 12, 3, 9));
    });

    test('every weekday', () {
      final r = p('every weekday at 7 standup');
      expect(r.title, 'Standup');
      expect(r.repeat, Repeat.weekly(const [1, 2, 3, 4, 5]));
      expect(r.when, DateTime(2026, 12, 3, 7));
    });

    test('specific days', () {
      final r = p('gym every monday and thursday at 6pm');
      expect(r.title, 'Gym');
      expect(r.repeat, Repeat.weekly(const [1, 4]));
      expect(r.when, DateTime(2026, 12, 3, 18));
    });

    test('plural days', () {
      final r = p('piano on tuesdays at 5pm');
      expect(r.repeat, Repeat.weekly(const [2]));
      expect(r.when, DateTime(2026, 12, 8, 17));
      expect(r.title, 'Piano');
    });

    test('every morning', () {
      final r = p('stretch every morning');
      expect(r.repeat, const Repeat.daily());
      expect(r.when, DateTime(2026, 12, 3, 9));
    });

    test('weekly and monthly', () {
      final weekly = p('call grandma every week on sunday at 11am');
      expect(weekly.repeat.kind, RepeatKind.weekly);
      expect(weekly.when, DateTime(2026, 12, 6, 11));
      final monthly = p('pay rent every month on the 1st');
      expect(monthly.repeat, const Repeat.monthly());
      expect(monthly.when, DateTime(2027, 1, 1, 9));
      expect(monthly.title, 'Pay rent');
    });
  });

  group('titles', () {
    test('no time', () {
      final r = p('buy milk');
      expect(r.title, 'Buy milk');
      expect(r.when, isNull);
    });

    test('words that look like connectors inside the title survive', () {
      final r = p('tomato soup at 6pm');
      expect(r.title, 'Tomato soup');
      final r2 = p('feed the cat at 6pm');
      expect(r2.title, 'Feed the cat');
    });

    test('empty title', () {
      expect(p('in 5 minutes').title, '');
      expect(p('remind me tomorrow').title, '');
    });
  });

  group('parseDuration', () {
    test('bare numbers are minutes', () {
      expect(parseDuration('15'), const Duration(minutes: 15));
      expect(parseDuration('2.5'), const Duration(minutes: 2, seconds: 30));
      expect(parseDuration(' 1,5 '), const Duration(seconds: 90));
    });

    test('clock forms', () {
      expect(parseDuration('1:30'), const Duration(minutes: 1, seconds: 30));
      expect(parseDuration('1:05:00'), const Duration(hours: 1, minutes: 5));
    });

    test('units', () {
      expect(parseDuration('90s'), const Duration(seconds: 90));
      expect(parseDuration('1h30m'), const Duration(minutes: 90));
      expect(parseDuration('20 minutes'), const Duration(minutes: 20));
      expect(parseDuration('1 hour 15 min'), const Duration(minutes: 75));
      expect(parseDuration('half an hour'), const Duration(minutes: 30));
    });

    test('rejects other text', () {
      expect(parseDuration(''), isNull);
      expect(parseDuration('soon'), isNull);
      expect(parseDuration('5 minutes please'), isNull);
    });
  });
}
