import 'package:material_ui/material_ui.dart';

import '../models/item.dart';
import '../notify/engine.dart';
import '../util/format.dart';
import 'common.dart';

/// Full-window screen for a ringing alarm or timer, with Stop and Snooze.
class RingingScreen extends StatefulWidget {
  const RingingScreen({super.key, required this.alert, this.more = 0});

  final Alert alert;

  /// How many other alerts are ringing too.
  final int more;

  @override
  State<RingingScreen> createState() => _RingingScreenState();
}

class _RingingScreenState extends State<RingingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rolo = context.rolo;
    final item = widget.alert.item;
    final colors = context.colors;
    final isTimer = item.kind == ItemKind.timer;
    final title = switch (item) {
      TimerItem() => "Time's up",
      Alarm(:final title) => title.isEmpty ? 'Alarm' : title,
      Reminder(:final title) => title.isEmpty ? 'Reminder' : title,
    };
    final subtitle = switch (item) {
      TimerItem() => itemLabel(item, use24h: context.use24h),
      Alarm(:final hour, :final minute) => formatClock(
        hour,
        minute,
        use24h: context.use24h,
      ),
      Reminder() => formatTime(widget.alert.dueAt, use24h: context.use24h),
    };
    return Material(
      color: colors.primaryContainer,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ScaleTransition(
                    scale: Tween<double>(begin: 0.92, end: 1.08).animate(
                      CurvedAnimation(parent: _pulse, curve: Curves.easeInOut),
                    ),
                    child: Container(
                      width: 120,
                      height: 120,
                      decoration: BoxDecoration(
                        color: colors.primary,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isTimer ? Icons.hourglass_bottom : Icons.alarm,
                        size: 60,
                        color: colors.onPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: context.text.headlineLarge?.copyWith(
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: context.text.titleMedium?.copyWith(
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  if (item.origin != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Set from ${item.origin}',
                      style: context.text.bodySmall?.copyWith(
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  ],
                  const SizedBox(height: 36),
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: FilledButton.icon(
                      autofocus: true,
                      onPressed: () => rolo.stopRinging(item.id),
                      icon: const Icon(Icons.stop_circle_outlined),
                      label: const Text('Stop', style: TextStyle(fontSize: 18)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: OutlinedButton.icon(
                      onPressed: () => isTimer
                          ? rolo.addMinute(item.id)
                          : rolo.snooze(item.id),
                      icon: Icon(
                        isTimer ? Icons.exposure_plus_1 : Icons.snooze,
                      ),
                      label: Text(
                        isTimer
                            ? 'Add 1 minute'
                            : 'Snooze ${rolo.settings.snoozeMinutes} min',
                      ),
                    ),
                  ),
                  if (widget.more > 0) ...[
                    const SizedBox(height: 16),
                    Text(
                      '${widget.more} more ringing',
                      style: context.text.bodyMedium?.copyWith(
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
