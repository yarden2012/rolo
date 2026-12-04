import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services.dart';

/// Gives widgets below it the app's [Rolo].
class RoloScope extends InheritedWidget {
  const RoloScope({super.key, required this.rolo, required super.child});

  final Rolo rolo;

  static Rolo of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RoloScope>()!.rolo;

  @override
  bool updateShouldNotify(RoloScope oldWidget) => rolo != oldWidget.rolo;
}

extension RoloContext on BuildContext {
  Rolo get rolo => RoloScope.of(this);
  bool get use24h => rolo.use24h(this);
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get text => Theme.of(this).textTheme;

  void toast(String message, {SnackBarAction? action}) {
    final messenger = ScaffoldMessenger.maybeOf(this);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(message),
        action: action,
        behavior: SnackBarBehavior.floating,
        // Messages with Undo go away by themselves too.
        persist: false,
        duration: Duration(seconds: action == null ? 4 : 6),
      ),
    );
  }
}

/// Rebuilds every [interval] with the current time, for countdowns.
class Ticking extends StatefulWidget {
  const Ticking({
    super.key,
    required this.builder,
    this.interval = const Duration(seconds: 1),
  });

  final Widget Function(BuildContext context, DateTime now) builder;
  final Duration interval;

  @override
  State<Ticking> createState() => _TickingState();
}

class _TickingState extends State<Ticking> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  void _schedule() {
    // Tick on the second boundary so countdowns change together.
    final now = DateTime.now();
    final ms = widget.interval.inMilliseconds;
    final wait = ms - now.millisecondsSinceEpoch % ms;
    _timer = Timer(Duration(milliseconds: wait + 5), () {
      if (!mounted) return;
      setState(() {});
      _schedule();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, DateTime.now());
}

/// A friendly placeholder for an empty list.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: context.colors.secondaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              size: 34,
              color: context.colors.onSecondaryContainer,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            style: context.text.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            message,
            style: context.text.bodyMedium?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

/// A small heading above a group of items.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.label, {super.key, this.trailing});

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 12, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: context.text.labelLarge?.copyWith(
                color: context.colors.primary,
                letterSpacing: 0.4,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Lays a page out at a comfortable reading width on big windows.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.child, this.maxWidth = 760});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

/// Weekday toggles, Monday first.
class WeekdayPicker extends StatelessWidget {
  const WeekdayPicker({super.key, required this.days, required this.onChanged});

  final Set<int> days;
  final ValueChanged<Set<int>> onChanged;

  static const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const _names = [
    'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday',
    'Sunday', //
  ];

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (var d = 1; d <= 7; d++)
          Tooltip(
            message: _names[d - 1],
            child: SizedBox(
              width: 40,
              height: 40,
              child: FilterChip(
                label: Text(_letters[d - 1]),
                showCheckmark: false,
                padding: EdgeInsets.zero,
                labelPadding: EdgeInsets.zero,
                shape: const CircleBorder(),
                selected: days.contains(d),
                onSelected: (on) {
                  final next = {...days};
                  on ? next.add(d) : next.remove(d);
                  onChanged(next);
                },
              ),
            ),
          ),
      ],
    );
  }
}

/// Asks before deleting.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String action = 'Delete',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return result ?? false;
}
