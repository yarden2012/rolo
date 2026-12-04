import 'package:material_ui/material_ui.dart';

import '../models/item.dart';
import '../util/format.dart';
import 'common.dart';
import 'targets.dart';

class AlarmDraft {
  const AlarmDraft({
    required this.hour,
    required this.minute,
    required this.days,
    required this.title,
    this.delete = false,
  });

  final int hour;
  final int minute;
  final Set<int> days;
  final String title;
  final bool delete;
}

/// Alarms: times of day, once or on chosen weekdays.
class AlarmsPage extends StatelessWidget {
  const AlarmsPage({super.key});

  static Future<void> add(BuildContext context) async {
    final draft = await showAlarmSheet(context, hour: 7, minute: 0);
    if (draft == null || !context.mounted) return;
    await Create.alarm(
      context,
      hour: draft.hour,
      minute: draft.minute,
      days: draft.days,
      title: draft.title,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rolo = context.rolo;
    return ListenableBuilder(
      listenable: rolo.store,
      builder: (context, _) {
        final alarms = rolo.store.alarms.toList()
          ..sort(
            (a, b) =>
                (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute),
          );
        return Ticking(
          interval: const Duration(seconds: 30),
          builder: (context, now) {
            DateTime? next;
            for (final a in alarms) {
              final f = a.nextFire(now);
              if (f != null && (next == null || f.isBefore(next))) next = f;
            }
            return ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                const PageBody(
                  child: Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: TargetChooser(),
                  ),
                ),
                if (alarms.isEmpty)
                  const PageBody(
                    child: EmptyState(
                      icon: Icons.alarm_off,
                      title: 'No alarms',
                      message: 'Add one with the button below.',
                    ),
                  )
                else ...[
                  PageBody(
                    child: SectionHeader(
                      next == null
                          ? 'All alarms are off'
                          : 'Next alarm ${formatUntil(next, now)}',
                    ),
                  ),
                  for (final a in alarms)
                    PageBody(
                      child: AlarmTile(alarm: a, now: now),
                    ),
                ],
              ],
            );
          },
        );
      },
    );
  }
}

class AlarmTile extends StatelessWidget {
  const AlarmTile({super.key, required this.alarm, required this.now});

  final Alarm alarm;
  final DateTime now;

  Future<void> _edit(BuildContext context) async {
    final rolo = context.rolo;
    final a = alarm;
    final draft = await showAlarmSheet(
      context,
      hour: a.hour,
      minute: a.minute,
      days: a.days,
      title: a.title,
      existing: true,
    );
    if (draft == null) return;
    if (draft.delete) {
      rolo.store.remove(a.id);
      return;
    }
    rolo.store.editAlarm(
      a.id,
      hour: draft.hour,
      minute: draft.minute,
      days: draft.days,
      title: draft.title,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rolo = context.rolo;
    final a = alarm;
    final colors = context.colors;
    final next = a.nextFire(now);
    final on = a.enabled;
    final clock = formatClock(a.hour, a.minute, use24h: context.use24h);
    final parts = clock.split(' ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      child: Card.filled(
        color: on ? colors.secondaryContainer : null,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _edit(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: parts.first,
                              style: context.text.displaySmall?.copyWith(
                                color: on
                                    ? colors.onSecondaryContainer
                                    : colors.onSurfaceVariant,
                              ),
                            ),
                            if (parts.length > 1)
                              TextSpan(
                                text: ' ${parts[1]}',
                                style: context.text.titleMedium?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      Text(
                        [
                          if (a.title.isNotEmpty) a.title,
                          formatDays(a.days),
                          if (on && a.snoozedUntil != null)
                            'snoozed until ${formatTime(a.snoozedUntil!, use24h: context.use24h)}'
                          else if (on && next != null)
                            formatUntil(next, now),
                          if (a.origin != null) 'from ${a.origin}',
                        ].join(' · '),
                        style: context.text.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: on,
                  onChanged: (value) => rolo.store.setAlarmEnabled(a.id, value),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<AlarmDraft?> showAlarmSheet(
  BuildContext context, {
  required int hour,
  required int minute,
  Set<int> days = const {},
  String title = '',
  bool existing = false,
}) {
  return showModalBottomSheet<AlarmDraft>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _AlarmSheet(
      hour: hour,
      minute: minute,
      days: days,
      title: title,
      existing: existing,
    ),
  );
}

class _AlarmSheet extends StatefulWidget {
  const _AlarmSheet({
    required this.hour,
    required this.minute,
    required this.days,
    required this.title,
    required this.existing,
  });

  final int hour;
  final int minute;
  final Set<int> days;
  final String title;
  final bool existing;

  @override
  State<_AlarmSheet> createState() => _AlarmSheetState();
}

class _AlarmSheetState extends State<_AlarmSheet> {
  late int _hour = widget.hour;
  late int _minute = widget.minute;
  late Set<int> _days = {...widget.days};
  late final TextEditingController _title = TextEditingController(
    text: widget.title,
  );

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _hour, minute: _minute),
    );
    if (picked != null) {
      setState(() {
        _hour = picked.hour;
        _minute = picked.minute;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    if (!widget.existing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pickTime();
      });
    }
  }

  void _done({bool delete = false}) => Navigator.pop(
    context,
    AlarmDraft(
      hour: _hour,
      minute: _minute,
      days: _days,
      title: _title.text.trim(),
      delete: delete,
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.existing ? 'Edit alarm' : 'New alarm',
            style: context.text.titleLarge,
          ),
          const SizedBox(height: 8),
          Center(
            child: TextButton(
              onPressed: _pickTime,
              child: Text(
                formatClock(_hour, _minute, use24h: context.use24h),
                style: context.text.displayMedium?.copyWith(
                  color: context.colors.primary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text('Repeat', style: context.text.labelLarge),
          const SizedBox(height: 8),
          WeekdayPicker(
            days: _days,
            onChanged: (d) => setState(() => _days = d),
          ),
          const SizedBox(height: 4),
          Text(
            _days.isEmpty ? 'Once, then it switches off' : formatDays(_days),
            style: context.text.bodySmall?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Label (optional)',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _done(),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              if (widget.existing)
                TextButton.icon(
                  onPressed: () => _done(delete: true),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Delete'),
                  style: TextButton.styleFrom(
                    foregroundColor: context.colors.error,
                  ),
                ),
              const Spacer(),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: _done, child: const Text('Save')),
            ],
          ),
        ],
      ),
    );
  }
}
