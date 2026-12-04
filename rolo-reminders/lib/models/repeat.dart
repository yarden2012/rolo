/// How often a reminder repeats.
enum RepeatKind { none, daily, weekly, monthly }

/// A repeat rule. Weekdays use [DateTime.monday] (1) to [DateTime.sunday] (7).
///
/// A weekly rule with no weekdays repeats on the weekday of the reminder's
/// first due date.
class Repeat {
  const Repeat.none() : kind = RepeatKind.none, weekdays = const <int>{};
  const Repeat.daily() : kind = RepeatKind.daily, weekdays = const <int>{};
  const Repeat.monthly() : kind = RepeatKind.monthly, weekdays = const <int>{};
  Repeat.weekly([Iterable<int> days = const <int>[]])
    : kind = RepeatKind.weekly,
      weekdays = Set<int>.unmodifiable(days.where((d) => d >= 1 && d <= 7));

  /// Monday to Friday.
  static final Repeat weekdaysOnly = Repeat.weekly(const [1, 2, 3, 4, 5]);

  /// Saturday and Sunday.
  static final Repeat weekends = Repeat.weekly(const [6, 7]);

  final RepeatKind kind;
  final Set<int> weekdays;

  bool get repeats => kind != RepeatKind.none;

  /// The weekdays this rule fires on, given the weekday of the first due date.
  Set<int> daysFor(int anchorWeekday) =>
      weekdays.isEmpty ? <int>{anchorWeekday} : weekdays;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    if (kind == RepeatKind.weekly && weekdays.isNotEmpty)
      'days': weekdays.toList()..sort(),
  };

  static Repeat fromJson(Object? json) {
    if (json is! Map) return const Repeat.none();
    switch (json['kind']) {
      case 'daily':
        return const Repeat.daily();
      case 'monthly':
        return const Repeat.monthly();
      case 'weekly':
        final days = json['days'];
        return Repeat.weekly(days is List ? days.whereType<int>() : const []);
      default:
        return const Repeat.none();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is Repeat &&
      other.kind == kind &&
      other.weekdays.length == weekdays.length &&
      other.weekdays.containsAll(weekdays);

  @override
  int get hashCode => Object.hash(kind, Object.hashAllUnordered(weekdays));

  @override
  String toString() => 'Repeat(${kind.name}, $weekdays)';
}
