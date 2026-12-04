import 'package:material_ui/material_ui.dart';

import '../models/item.dart';
import '../util/format.dart';
import 'common.dart';
import 'quick_timer.dart';
import 'targets.dart';

/// Timers: one-tap presets and the running list.
class TimersPage extends StatelessWidget {
  const TimersPage({super.key});

  static const _presets = [1, 3, 5, 10, 15, 20, 30, 45, 60];

  @override
  Widget build(BuildContext context) {
    final rolo = context.rolo;
    return ListenableBuilder(
      listenable: rolo.store,
      builder: (context, _) {
        final timers = rolo.store.timers.toList()
          ..sort((a, b) {
            // Running first, by time left; then paused; then finished.
            int rank(TimerItem t) => t.state.index;
            final byState = rank(a).compareTo(rank(b));
            if (byState != 0) return byState;
            final now = DateTime.now();
            return a.remainingAt(now).compareTo(b.remainingAt(now));
          });
        final finished = timers.where((t) => t.isFinished).length;
        return ListView(
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            PageBody(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const TargetChooser(),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final m in _presets)
                          ActionChip(
                            avatar: const Icon(Icons.play_arrow, size: 18),
                            label: Text(m == 60 ? '1 hour' : '$m min'),
                            onPressed: () =>
                                Create.timer(context, Duration(minutes: m)),
                          ),
                        ActionChip(
                          avatar: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('Custom…'),
                          onPressed: () => showQuickTimerDialog(context),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (timers.isEmpty)
              const PageBody(
                child: EmptyState(
                  icon: Icons.hourglass_empty,
                  title: 'No timers running',
                  message: 'Tap a length above to start one.',
                ),
              )
            else ...[
              PageBody(
                child: SectionHeader(
                  'Timers',
                  trailing: finished > 0
                      ? TextButton(
                          onPressed: () =>
                              rolo.store.clearFinished(ItemKind.timer),
                          child: const Text('Clear finished'),
                        )
                      : null,
                ),
              ),
              for (final t in timers)
                PageBody(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    child: TimerCard(
                      timer: t,
                      onPause: () => rolo.store.pauseTimer(t.id),
                      onResume: () => rolo.store.resumeTimer(t.id),
                      onRestart: () => rolo.store.restartTimer(t.id),
                      onAddMinute: () => rolo.store.extendTimer(
                        t.id,
                        const Duration(minutes: 1),
                      ),
                      onDelete: () {
                        rolo.stopRinging(t.id);
                        rolo.store.remove(t.id);
                      },
                    ),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}

/// One timer: a ring of progress, the time left and its buttons.
class TimerCard extends StatelessWidget {
  const TimerCard({
    super.key,
    required this.timer,
    required this.onPause,
    required this.onResume,
    required this.onRestart,
    required this.onAddMinute,
    required this.onDelete,
  });

  final TimerItem timer;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onRestart;
  final VoidCallback onAddMinute;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = timer;
    return Card.filled(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        child: Ticking(
          builder: (context, now) {
            final left = t.remainingAt(now);
            final progress = t.progressAt(now);
            final colors = context.colors;
            return Row(
              children: [
                SizedBox(
                  width: 64,
                  height: 64,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CircularProgressIndicator(
                        value: t.isFinished ? 1 : 1 - progress,
                        strokeWidth: 6,
                        backgroundColor: colors.surfaceContainerHighest,
                        color: t.isFinished
                            ? colors.tertiary
                            : t.state == TimerState.paused
                            ? colors.outline
                            : colors.primary,
                      ),
                      Center(
                        child: Icon(
                          t.isFinished
                              ? Icons.alarm_on
                              : t.state == TimerState.paused
                              ? Icons.pause
                              : Icons.hourglass_bottom,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.isFinished ? 'Done' : formatCountdown(left),
                        style: context.text.headlineMedium?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        [
                          itemLabel(t, use24h: context.use24h),
                          if (t.isRunning)
                            'ends ${formatTime(t.endsAt!, use24h: context.use24h)}',
                          if (t.state == TimerState.paused) 'paused',
                          if (t.origin != null) 'from ${t.origin}',
                        ].join(' · '),
                        style: context.text.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (t.isRunning)
                  IconButton(
                    tooltip: 'Pause',
                    onPressed: onPause,
                    icon: const Icon(Icons.pause),
                  ),
                if (t.state == TimerState.paused)
                  IconButton(
                    tooltip: 'Resume',
                    onPressed: onResume,
                    icon: const Icon(Icons.play_arrow),
                  ),
                if (!t.isFinished)
                  IconButton(
                    tooltip: 'Add a minute',
                    onPressed: onAddMinute,
                    icon: const Icon(Icons.exposure_plus_1),
                  ),
                if (t.isFinished)
                  IconButton(
                    tooltip: 'Start again',
                    onPressed: onRestart,
                    icon: const Icon(Icons.replay),
                  ),
                IconButton(
                  tooltip: t.isFinished ? 'Remove' : 'Cancel timer',
                  onPressed: onDelete,
                  icon: const Icon(Icons.close),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
