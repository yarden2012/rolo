import '../models/repeat.dart';
import '../models/schedule.dart';

/// The result of reading a reminder written in plain English, like
/// "call mom tomorrow at 5pm" or "every weekday at 7 standup".
class ParsedReminder {
  const ParsedReminder({
    required this.title,
    this.when,
    this.repeat = const Repeat.none(),
  });

  /// What to be reminded of, with the date and time words taken out.
  final String title;

  /// When it is due, or null when the text names no time.
  final DateTime? when;
  final Repeat repeat;

  @override
  String toString() => 'ParsedReminder("$title", $when, $repeat)';
}

/// Reads a reminder from [input], relative to [now] (local time).
ParsedReminder parseReminder(String input, DateTime now) {
  final p = _Parser(input.trim(), now.toLocal());
  return p.run();
}

/// Reads a timer length such as "15", "2.5", "1:30", "90s", "1h30m" or
/// "20 minutes". A bare number means minutes; "m:ss" means minutes and
/// seconds. Returns null when the text is not a length.
Duration? parseDuration(String input) {
  final text = input.trim().toLowerCase();
  if (text.isEmpty) return null;
  final bare = RegExp(r'^(\d+(?:[.,]\d+)?)$').firstMatch(text);
  if (bare != null) {
    return _seconds(_number(bare[1]!) * 60);
  }
  final clock = RegExp(r'^(\d+):(\d{1,2})(?::(\d{1,2}))?$').firstMatch(text);
  if (clock != null) {
    final a = int.parse(clock[1]!);
    final b = int.parse(clock[2]!);
    if (clock[3] != null) {
      return Duration(hours: a, minutes: b, seconds: int.parse(clock[3]!));
    }
    return Duration(minutes: a, seconds: b);
  }
  final tokens = _tokenize(text);
  if (tokens.isEmpty) return null;
  final read = _readDuration(text, tokens, 0);
  if (read == null || read.nextToken != tokens.length) return null;
  return read.duration;
}

// ---------------------------------------------------------------------------
// Tokens and durations

class _Tok {
  const _Tok(this.text, this.start, this.end);
  final String text;
  final int start;
  final int end;
}

final RegExp _tokenRe = RegExp(
  r"[a-z]+(?:-[a-z]+)?|\d+(?:[.,]\d+)?[a-z]*(?:\d+[a-z]*)?|[,&]",
  caseSensitive: false,
);

List<_Tok> _tokenize(String s) => [
  for (final m in _tokenRe.allMatches(s))
    _Tok(m[0]!.toLowerCase(), m.start, m.end),
];

bool _adjacent(String s, int from, int to) =>
    from <= to && s.substring(from, to).trim().isEmpty;

const Map<String, int> _unitSeconds = {
  's': 1,
  'sec': 1,
  'secs': 1,
  'second': 1,
  'seconds': 1,
  'm': 60,
  'min': 60,
  'mins': 60,
  'minute': 60,
  'minutes': 60,
  'h': 3600,
  'hr': 3600,
  'hrs': 3600,
  'hour': 3600,
  'hours': 3600,
  'd': 86400,
  'day': 86400,
  'days': 86400,
  'w': 604800,
  'wk': 604800,
  'wks': 604800,
  'week': 604800,
  'weeks': 604800,
};

/// The unit a bare second number means after a compact first unit, as in
/// "1h30" (30 minutes) or "5m30" (30 seconds).
const Map<int, int> _nextSmallerUnit = {3600: 60, 60: 1, 86400: 3600};

const Map<String, int> _numberWords = {
  'a': 1,
  'an': 1,
  'one': 1,
  'two': 2,
  'three': 3,
  'four': 4,
  'five': 5,
  'six': 6,
  'seven': 7,
  'eight': 8,
  'nine': 9,
  'ten': 10,
  'eleven': 11,
  'twelve': 12,
  'thirteen': 13,
  'fourteen': 14,
  'fifteen': 15,
  'sixteen': 16,
  'seventeen': 17,
  'eighteen': 18,
  'nineteen': 19,
  'twenty': 20,
  'thirty': 30,
  'forty': 40,
  'fourty': 40,
  'fifty': 50,
  'sixty': 60,
  'ninety': 90,
  'couple': 2,
  'few': 3,
};

double _number(String text) => double.parse(text.replaceAll(',', '.'));

Duration _seconds(double seconds) =>
    Duration(milliseconds: (seconds * 1000).round());

/// A number written as digits or words ("20", "twenty", "twenty-five").
double? _wordNumber(String token) {
  if (RegExp(r'^\d+(?:[.,]\d+)?$').hasMatch(token)) return _number(token);
  final direct = _numberWords[token];
  if (direct != null) return direct.toDouble();
  if (token.contains('-')) {
    var sum = 0;
    for (final part in token.split('-')) {
      final value = _numberWords[part];
      if (value == null || part == 'a' || part == 'an') return null;
      sum += value;
    }
    return sum.toDouble();
  }
  return null;
}

class _DurationRead {
  const _DurationRead(this.duration, this.nextToken, this.end);
  final Duration duration;
  final int nextToken;
  final int end;
}

/// Reads a length of time starting at token [i]: "5 min", "an hour and a
/// half", "1h30m", "2 hours, 15 minutes", "half an hour"...
_DurationRead? _readDuration(String s, List<_Tok> toks, int i) {
  var total = 0.0;
  var idx = i;
  int? end;
  int? lastUnit;
  var parts = 0;

  String? at(int k) => k < toks.length ? toks[k].text : null;
  bool joined(int k) => k > i && k < toks.length
      ? _adjacent(s, toks[k - 1].end, toks[k].start)
      : k == i && k < toks.length;

  while (idx < toks.length && joined(idx)) {
    var j = idx;
    if (parts > 0 && (at(j) == 'and' || at(j) == ',' || at(j) == '&')) {
      j++;
      if (!joined(j)) break;
    }

    // "... and a half" after a unit: "an hour and a half".
    if (lastUnit != null) {
      var k = j;
      if (at(k) == 'a' && at(k + 1) == 'half') k++;
      if (at(k) == 'half' &&
          (k == j || joined(k)) &&
          !_unitSeconds.containsKey(at(k + 1)) &&
          at(k + 1) != 'an' &&
          at(k + 1) != 'a') {
        total += lastUnit / 2;
        end = toks[k].end;
        idx = k + 1;
        lastUnit = null;
        parts++;
        continue;
      }
    }

    // "half an hour", "half a minute", "half hour".
    if (at(j) == 'half') {
      var k = j + 1;
      if (at(k) == 'an' || at(k) == 'a') k++;
      final unit = _unitSeconds[at(k) ?? ''];
      if (unit != null && joined(k)) {
        total += unit / 2;
        end = toks[k].end;
        idx = k + 1;
        lastUnit = null;
        parts++;
        continue;
      }
      break;
    }

    // "a quarter of an hour", "quarter hour".
    {
      var k = j;
      if (at(k) == 'a') k++;
      if (at(k) == 'quarter') {
        k++;
        if (at(k) == 'of') k++;
        if (at(k) == 'an' || at(k) == 'a') k++;
        if (at(k) == 'hour' && joined(k)) {
          total += 900;
          end = toks[k].end;
          idx = k + 1;
          lastUnit = null;
          parts++;
          continue;
        }
        break;
      }
    }

    // Compact forms in one token: "10m", "1h30m", "1h30", "90s", "1.5h".
    final compact = RegExp(r'^(\d+(?:[.,]\d+)?)([a-z]+)(?:(\d+)([a-z]+)?)?$')
        .firstMatch(at(j) ?? '');
    if (compact != null) {
      final unit = _unitSeconds[compact[2]!];
      if (unit == null) break;
      var value = _number(compact[1]!) * unit;
      var smallest = unit;
      if (compact[3] != null) {
        final second = compact[4] == null
            ? _nextSmallerUnit[unit]
            : _unitSeconds[compact[4]!];
        if (second == null) break;
        value += int.parse(compact[3]!) * second;
        smallest = second;
      }
      total += value;
      end = toks[j].end;
      idx = j + 1;
      lastUnit = smallest;
      parts++;
      continue;
    }

    // An amount, then a unit: "5 minutes", "a couple of hours",
    // "twenty five min", "2 and a half hours".
    var k = j;
    if (at(k) == 'a' && (at(k + 1) == 'couple' || at(k + 1) == 'few')) k++;
    var amount = _wordNumber(at(k) ?? '');
    if (amount == null) break;
    if (at(k) == 'couple' || at(k) == 'few') {
      if (at(k + 1) == 'of') k++;
    }
    k++;
    // "twenty five"
    final tens = amount >= 20 && amount % 10 == 0 && amount < 100;
    final ones = _wordNumber(at(k) ?? '');
    if (tens &&
        ones != null &&
        ones < 10 &&
        joined(k) &&
        !RegExp(r'^\d').hasMatch(at(k)!)) {
      amount += ones;
      k++;
    }
    // "2 and a half hours"
    if (at(k) == 'and' &&
        at(k + 1) == 'a' &&
        at(k + 2) == 'half' &&
        _unitSeconds.containsKey(at(k + 3))) {
      amount += 0.5;
      k += 3;
    }
    final unit = _unitSeconds[at(k) ?? ''];
    if (unit == null || !joined(k)) break;
    total += amount * unit;
    end = toks[k].end;
    idx = k + 1;
    lastUnit = unit;
    parts++;
  }

  if (parts == 0 || end == null || total <= 0) return null;
  return _DurationRead(_seconds(total), idx, end);
}

// ---------------------------------------------------------------------------
// The reminder parser

const Map<String, int> _months = {
  'january': 1,
  'jan': 1,
  'february': 2,
  'feb': 2,
  'march': 3,
  'mar': 3,
  'april': 4,
  'apr': 4,
  'may': 5,
  'june': 6,
  'jun': 6,
  'july': 7,
  'jul': 7,
  'august': 8,
  'aug': 8,
  'september': 9,
  'sept': 9,
  'sep': 9,
  'october': 10,
  'oct': 10,
  'november': 11,
  'nov': 11,
  'december': 12,
  'dec': 12,
};

const String _monthNames =
    'january|february|march|april|may|june|july|august|september|october|'
    'november|december|jan|feb|mar|apr|jun|jul|aug|sept|sep|oct|nov|dec';

const String _fullDays =
    'monday|tuesday|wednesday|thursday|friday|saturday|sunday';
const String _shortDays = 'mon|tues|tue|wed|thurs|thur|thu|fri|sat|sun';

int? _weekday(String word) {
  final w = word.toLowerCase();
  if (w.startsWith('mon')) return DateTime.monday;
  if (w.startsWith('tue')) return DateTime.tuesday;
  if (w.startsWith('wed')) return DateTime.wednesday;
  if (w.startsWith('thu')) return DateTime.thursday;
  if (w.startsWith('fri')) return DateTime.friday;
  if (w.startsWith('sat')) return DateTime.saturday;
  if (w.startsWith('sun')) return DateTime.sunday;
  return null;
}

/// Part of the day a phrase points at. Sets a default time and tips bare
/// hours like "at 8" towards the morning or the evening.
enum _Period { morning, afternoon, evening, night }

const Map<_Period, int> _periodHour = {
  _Period.morning: 9,
  _Period.afternoon: 15,
  _Period.evening: 18,
  _Period.night: 21,
};

_Period? _period(String? word) => switch (word?.toLowerCase()) {
  'morning' => _Period.morning,
  'afternoon' => _Period.afternoon,
  'evening' => _Period.evening,
  'night' || 'tonight' => _Period.night,
  _ => null,
};

class _Time {
  const _Time(this.hour, this.minute, {this.ambiguous = false});
  final int hour;
  final int minute;

  /// Written without am/pm and could be either ("at 8", "7:30").
  final bool ambiguous;
}

class _Parser {
  _Parser(this.original, this.now) : work = original;

  final String original;
  final DateTime now;

  /// The text with every recognised phrase blanked out, so what is left is
  /// the title.
  String work;

  Repeat repeat = const Repeat.none();
  Duration? relative;
  DateTime? date;
  bool dateIsWeekday = false;
  bool dateIsExplicitDay = false;
  _Time? time;
  _Period? period;

  void blank(int start, int end) {
    work = work.replaceRange(start, end, ' ' * (end - start));
  }

  /// Finds [re] in what is left of the text, blanks it out and hands the
  /// match to [onMatch]. A false return from [onMatch] keeps the text.
  bool take(RegExp re, bool? Function(RegExpMatch m) onMatch) {
    for (final m in re.allMatches(work)) {
      if (onMatch(m) != false) {
        blank(m.start, m.end);
        return true;
      }
    }
    return false;
  }

  RegExp rx(String pattern) => RegExp(pattern, caseSensitive: false);

  ParsedReminder run() {
    stripPrefix();
    readRepeat();
    readRelative();
    readDate();
    readTime();
    return ParsedReminder(title: cleanTitle(), when: resolve(), repeat: repeat);
  }

  void stripPrefix() {
    take(
      rx(
        r'^\s*(?:hey\s+)?(?:please\s+)?(?:(?:can|could)\s+you\s+)?'
        r'(?:remind\s+me\s+(?:to\s+|that\s+|about\s+|of\s+)?|'
        r'reminder\b\s*(?::|to\b)?\s*|remember\s+to\s+|set\s+a\s+reminder\s+'
        r'(?:to\s+|for\s+)?)',
      ),
      (_) => true,
    );
  }

  void readRepeat() {
    final dayList =
        '(?:$_fullDays|$_shortDays)s?'
        r'(?:\s*(?:,|and|&|\+|/)\s*'
        '(?:$_fullDays|$_shortDays)s?)*';
    Set<int> daySet(String list) => {
      for (final m in rx('$_fullDays|$_shortDays').allMatches(list))
        _weekday(m[0]!)!,
    };

    if (take(rx(r'\b(?:every|each)\s+(?:single\s+)?day\b|\bdaily\b'), (_) {
      repeat = const Repeat.daily();
      return true;
    })) {
      return;
    }
    if (take(rx(r'\b(?:every|each)\s+(morning|afternoon|evening|night)\b'), (
      m,
    ) {
      repeat = const Repeat.daily();
      period = _period(m[1]);
      return true;
    })) {
      return;
    }
    if (take(rx(r'\b(?:(?:every|each)\s+weekday|on\s+weekdays|weekdays)\b'), (
      _,
    ) {
      repeat = Repeat.weekdaysOnly;
      return true;
    })) {
      return;
    }
    if (take(rx(r'\b(?:(?:every|each)\s+weekend|on\s+weekends|weekends)\b'), (
      _,
    ) {
      repeat = Repeat.weekends;
      return true;
    })) {
      return;
    }
    if (take(rx('\\b(?:every|each)\\s+($dayList)\\b'), (m) {
      repeat = Repeat.weekly(daySet(m[1]!));
      return true;
    })) {
      return;
    }
    // "on mondays", "mondays and thursdays" (plural day names).
    final pluralList =
        '(?:$_fullDays)s'
        '(?:\\s*(?:,|and|&|\\+|/)\\s*(?:$_fullDays)s)*';
    if (take(rx('\\b(?:on\\s+)?($pluralList)\\b'), (m) {
      repeat = Repeat.weekly(daySet(m[1]!));
      return true;
    })) {
      return;
    }
    if (take(rx(r'\b(?:(?:every|each)\s+week|weekly)\b'), (_) {
      repeat = Repeat.weekly();
      return true;
    })) {
      return;
    }
    take(rx(r'\b(?:(?:every|each)\s+month|monthly)\b'), (_) {
      repeat = const Repeat.monthly();
      return true;
    });
  }

  void readRelative() {
    final toks = _tokenize(work);
    for (var i = 0; i < toks.length; i++) {
      // "in 20 minutes"
      if (toks[i].text == 'in' || toks[i].text == 'within') {
        final read = _readDuration(work, toks, i + 1);
        if (read != null && _adjacent(work, toks[i].end, toks[i + 1].start)) {
          relative = read.duration;
          blank(toks[i].start, read.end);
          return;
        }
      }
      // "20 minutes from now"
      final read = _readDuration(work, toks, i);
      if (read != null &&
          read.nextToken + 1 < toks.length &&
          toks[read.nextToken].text == 'from' &&
          toks[read.nextToken + 1].text == 'now') {
        relative = read.duration;
        blank(toks[i].start, toks[read.nextToken + 1].end);
        return;
      }
    }
  }

  void readDate() {
    final today = startOfDay(now);

    if (take(rx(r'\b(?:the\s+)?day\s+after\s+tomorrow\b'), (_) {
      date = today.add(const Duration(days: 2));
      return true;
    })) {
      return;
    }
    // "tomorrow", "tomorrow morning", "tmrw at night"
    if (take(
      rx(
        r'\b(?:tomorrow|tmrw|tmr|tomorow|tommorow|tommorrow)'
        r'(?:\s+(?:in\s+the\s+)?(morning|afternoon|evening|night))?\b',
      ),
      (m) {
        date = DateTime(now.year, now.month, now.day + 1);
        period ??= _period(m[1]);
        return true;
      },
    )) {
      return;
    }
    if (take(rx(r'\btonight\b'), (_) {
      date = today;
      period ??= _Period.night;
      return true;
    })) {
      return;
    }
    if (take(rx(r'\bthis\s+(morning|afternoon|evening)\b'), (m) {
      date = today;
      period ??= _period(m[1]);
      return true;
    })) {
      return;
    }
    if (take(rx(r'\btoday\b'), (_) {
      date = today;
      return true;
    })) {
      return;
    }
    // Weekday: "monday", "on fri", "next tuesday", "this sat morning".
    if (take(
      rx(
        '\\b(?:(on|next|this|coming)\\s+(?:the\\s+)?)?'
        '(?:(next|this|coming)\\s+)?'
        '($_fullDays|$_shortDays)\\b'
        r'(?:\s+(?:in\s+the\s+)?(morning|afternoon|evening|night))?',
      ),
      (m) {
        final word = m[3]!.toLowerCase();
        final prefixed = m[1] != null || m[2] != null;
        // Short forms such as "sat" or "sun" are ordinary words too, so
        // they only count after "on", "next" or "this".
        final full = RegExp('^(?:$_fullDays)\$').hasMatch(word);
        if (!full && !prefixed) return false;
        final weekday = _weekday(word)!;
        var offset = (weekday - now.weekday) % 7;
        final next =
            (m[1]?.toLowerCase() == 'next' || m[2]?.toLowerCase() == 'next');
        if (next && offset == 0) offset = 7;
        date = DateTime(now.year, now.month, now.day + offset);
        dateIsWeekday = true;
        period ??= _period(m[4]);
        return true;
      },
    )) {
      return;
    }
    if (take(rx(r'\bnext\s+week\b'), (_) {
      date = DateTime(now.year, now.month, now.day + 7);
      return true;
    })) {
      return;
    }
    if (take(rx(r'\bnext\s+month\b'), (_) {
      date = monthDay(now.year, now.month + 1, now.day, 0, 0);
      return true;
    })) {
      return;
    }
    // "25 december", "the 3rd of march 2027"
    if (take(
      rx(
        r'\b(?:on\s+)?(?:the\s+)?(\d{1,2})(?:st|nd|rd|th)?(?:\s+of)?\s+'
        '($_monthNames)\\b'
        r'(?:,?\s+(\d{4}))?',
      ),
      (m) => setDate(
        int.parse(m[1]!),
        _months[m[2]!.toLowerCase()]!,
        m[3] == null ? null : int.parse(m[3]!),
      ),
    )) {
      return;
    }
    // "december 25", "dec 3rd, 2027"
    if (take(
      rx(
        '\\b(?:on\\s+)?($_monthNames)\\s+(?:the\\s+)?'
        r'(\d{1,2})(?:st|nd|rd|th)?\b'
        r'(?:,?\s+(\d{4}))?',
      ),
      (m) => setDate(
        int.parse(m[2]!),
        _months[m[1]!.toLowerCase()]!,
        m[3] == null ? null : int.parse(m[3]!),
      ),
    )) {
      return;
    }
    // "on the 15th": the next time that day of the month comes round.
    if (take(rx(r'\b(?:on\s+)?the\s+(\d{1,2})(?:st|nd|rd|th)\b'), (m) {
      final day = int.parse(m[1]!);
      if (day < 1 || day > 31) return false;
      var candidate = monthDay(now.year, now.month, day, 0, 0);
      if (candidate.isBefore(startOfDay(now))) {
        candidate = monthDay(now.year, now.month + 1, day, 0, 0);
      }
      date = candidate;
      dateIsExplicitDay = true;
      return true;
    })) {
      return;
    }
    // ISO: 2027-03-14
    if (take(rx(r'\b(?:on\s+)?(\d{4})-(\d{1,2})-(\d{1,2})\b'), (m) {
      return setDate(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
    })) {
      return;
    }
    // Day first: 25/12, 25/12/2027, 25.12.2027
    if (take(
      rx(
        r'\b(?:on\s+)?(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?\b|'
        r'\b(?:on\s+)?(\d{1,2})\.(\d{1,2})\.(\d{2,4})\b',
      ),
      (m) {
        final day = int.parse(m[1] ?? m[4]!);
        final month = int.parse(m[2] ?? m[5]!);
        final yearText = m[3] ?? m[6];
        var year = yearText == null ? null : int.parse(yearText);
        if (year != null && year < 100) year += 2000;
        return setDate(day, month, year);
      },
    )) {
      return;
    }
  }

  /// Sets an explicit calendar date. Without a year, a date that has
  /// already gone by this year means next year.
  bool setDate(int day, int month, int? year) {
    if (month < 1 || month > 12 || day < 1 || day > 31) return false;
    var y = year ?? now.year;
    if (day > daysInMonth(y, month)) return false;
    var candidate = DateTime(y, month, day);
    if (year == null && candidate.isBefore(startOfDay(now))) {
      y++;
      candidate = DateTime(y, month, day);
    }
    date = candidate;
    dateIsExplicitDay = true;
    return true;
  }

  void readTime() {
    // A trailing part of day: "in the evening", "at night".
    if (period == null) {
      take(rx(r'\bin\s+the\s+(morning|afternoon|evening)\b|\bat\s+night\b'), (
        m,
      ) {
        period = m[1] == null ? _Period.night : _period(m[1]);
        return true;
      });
    }

    if (take(rx(r'\b(?:at\s+)?noon\b|\bmidday\b'), (_) {
      time = const _Time(12, 0);
      return true;
    })) {
      return;
    }
    if (take(rx(r'\b(?:at\s+)?midnight\b'), (_) {
      time = const _Time(0, 0);
      // "at midnight" with no day means the coming midnight.
      date ??= DateTime(now.year, now.month, now.day + 1);
      return true;
    })) {
      return;
    }
    // "half past 5", "quarter to 9"
    if (take(
      rx(
        r'\b(?:at\s+)?(half|quarter)\s+(past|after|to|before)\s+'
        r'(\d{1,2}|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)\b'
        r'(?:\s*(a\.?m\.?|p\.?m\.?))?',
      ),
      (m) {
        final base = _wordNumber(m[3]!.toLowerCase())!.toInt();
        if (base < 1 || base > 12) return false;
        final minutes = m[1]!.toLowerCase() == 'half' ? 30 : 15;
        final before = const {'to', 'before'}.contains(m[2]!.toLowerCase());
        var hour = before ? base - 1 : base;
        final minute = before ? 60 - minutes : minutes;
        if (hour == 0) hour = 12;
        time = applyMeridiem(hour, minute, m[4]);
        return true;
      },
    )) {
      return;
    }
    // "17:30", "at 7:45 pm", "9.30am"
    if (take(
      rx(
        r'(?:\b(?:at|by|around)\s+|@\s*|\b)(\d{1,2})[:.](\d{2})(?![\d:])'
        r'(?:\s*(a\.?m\.?|p\.?m\.?)(?![a-z]))?',
      ),
      (m) {
        final hour = int.parse(m[1]!);
        final minute = int.parse(m[2]!);
        if (hour > 23 || minute > 59) return false;
        if (m[3] == null) {
          // A leading zero ("07:30") or an hour past 12 is clearly 24-hour.
          final clear = hour > 12 || hour == 0 || m[1]!.startsWith('0');
          time = _Time(hour, minute, ambiguous: !clear);
        } else {
          if (hour > 12) return false;
          time = applyMeridiem(hour, minute, m[3]);
        }
        return true;
      },
    )) {
      return;
    }
    // "5pm", "at 5 pm", "11 a.m."
    if (take(
      rx(
        r'(?:\b(?:at|by|around)\s+|@\s*|\b)(\d{1,2})\s*'
        r'(a\.?m\.?|p\.?m\.?)(?![a-z])',
      ),
      (m) {
        final hour = int.parse(m[1]!);
        if (hour < 1 || hour > 12) return false;
        time = applyMeridiem(hour, 0, m[2]);
        return true;
      },
    )) {
      return;
    }
    // "at 5", "at 17", "@9"
    take(
      rx(
        r"(?:\b(?:at|around)\s+|@\s*)(\d{1,2}|one|two|three|four|five|six|"
        r"seven|eight|nine|ten|eleven|twelve)\b(?!\s*(?:%|percent|minutes?|"
        r"mins?|hours?|days?|people|kg|km|euros?|dollars?))(?:\s*o'?clock)?",
      ),
      (m) {
        final hour = _wordNumber(m[1]!.toLowerCase())!.toInt();
        if (hour > 23) return false;
        final clear = hour > 12 || hour == 0;
        time = _Time(hour, 0, ambiguous: !clear);
        return true;
      },
    );
  }

  _Time applyMeridiem(int hour, int minute, String? meridiem) {
    if (meridiem == null) return _Time(hour, minute, ambiguous: true);
    final pm = meridiem.toLowerCase().startsWith('p');
    final h = hour % 12 + (pm ? 12 : 0);
    return _Time(h, minute);
  }

  /// Works out the due time from everything that was found.
  DateTime? resolve() {
    if (relative != null) {
      final target = now.add(relative!);
      if (time == null) return target;
      return at(startOfDay(target), time!);
    }

    if (date == null && time == null && period == null && !repeat.repeats) {
      return null;
    }

    final t = time ?? _Time(_periodHour[period] ?? 9, 0);

    if (repeat.repeats && date == null) {
      // Start the series at its next occurrence.
      final hm = pick(startOfDay(now), t);
      return switch (repeat.kind) {
        RepeatKind.weekly when repeat.weekdays.isNotEmpty => nextTimeOfDay(
          now,
          hm.hour,
          hm.minute,
          weekdays: repeat.weekdays,
          inclusive: true,
        ),
        RepeatKind.monthly => _futureMonthly(hm),
        _ => nextTimeOfDay(now, hm.hour, hm.minute, inclusive: true),
      };
    }

    if (date == null) {
      // A time with no day: today if it is still ahead, else tomorrow.
      final today = startOfDay(now);
      final candidate = pick(today, t, todayIsFlexible: true);
      if (candidate.isAfter(now)) return candidate;
      return pick(DateTime(now.year, now.month, now.day + 1), t);
    }

    var result = pick(date!, t);
    // "monday at 9" said on a Monday after 9 means next Monday.
    if (dateIsWeekday && !result.isAfter(now) && isSameDay(result, now)) {
      result = pick(DateTime(date!.year, date!.month, date!.day + 7), t);
    }
    return result;
  }

  DateTime _futureMonthly(DateTime first) {
    if (first.isAfter(now)) return first;
    return monthDay(
      first.year,
      first.month + 1,
      first.day,
      first.hour,
      first.minute,
    );
  }

  DateTime at(DateTime day, _Time t) =>
      DateTime(day.year, day.month, day.day, t.hour, t.minute);

  /// Turns a possibly ambiguous time into a time on [day].
  ///
  /// An ambiguous hour ("at 8") follows the part of day when there is one.
  /// Otherwise 1 to 6 o'clock means the afternoon, and on the current day
  /// ([todayIsFlexible]) 7 to 11 means whichever of morning or evening comes
  /// first.
  DateTime pick(DateTime day, _Time t, {bool todayIsFlexible = false}) {
    if (!t.ambiguous) return at(day, t);
    final am = t.hour % 12;
    final pm = am + 12;
    if (t.hour == 12) return at(day, _Time(12, t.minute));
    if (period != null) {
      final evening = period != _Period.morning;
      return at(day, _Time(evening ? pm : am, t.minute));
    }
    if (am >= 1 && am <= 6) return at(day, _Time(pm, t.minute));
    final morning = at(day, _Time(am, t.minute));
    if (todayIsFlexible && isSameDay(day, now) && !morning.isAfter(now)) {
      final evening = at(day, _Time(pm, t.minute));
      if (evening.isAfter(now)) return evening;
    }
    return morning;
  }

  String cleanTitle() {
    var title = work.replaceAll(RegExp(r'\s+'), ' ').trim();
    final edge = RegExp(
      r'^(?:(?:(?:to|that|about|at|on|in|by|for|and|then)\b|[,\-–—:])\s*)+|'
      r'(?:\s*(?:\b(?:at|on|in|by|for|to|and|then|from)|[,\-–—:]))+$',
      caseSensitive: false,
    );
    String previous;
    do {
      previous = title;
      title = title.replaceAll(edge, '').trim();
    } while (title != previous);
    title = title.replaceAll(RegExp(r'\s+([,.!?])'), r'$1');
    title = title.replaceAll(RegExp(r'^[,.;:!?\s]+|[,;:\s]+$'), '');
    if (title.isEmpty) return '';
    return title[0].toUpperCase() + title.substring(1);
  }
}
