import 'package:material_ui/material_ui.dart';

import '../models/item.dart';
import '../util/format.dart';
import 'common.dart';

/// What the reminder sheet was left with.
class ReminderDraft {
  const ReminderDraft({
    required this.title,
    required this.due,
    required this.repeat,
    this.delete = false,
  });

  final String title;
  final DateTime due;
  final Repeat repeat;

  /// The user pressed Delete.
  final bool delete;
}

enum _RepeatChoice { once, daily, weekdays, weekly, monthly }

/// Opens the full reminder editor.
Future<ReminderDraft?> showReminderSheet(
  BuildContext context, {
  required String title,
  required DateTime due,
  Repeat repeat = const Repeat.none(),
  bool existing = false,
}) {
  return showModalBottomSheet<ReminderDraft>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _ReminderSheet(
      title: title,
      due: due,
      repeat: repeat,
      existing: existing,
    ),
  );
}

class _ReminderSheet extends StatefulWidget {
  const _ReminderSheet({
    required this.title,
    required this.due,
    required this.repeat,
    required this.existing,
  });

  final String title;
  final DateTime due;
  final Repeat repeat;
  final bool existing;

  @override
  State<_ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends State<_ReminderSheet> {
  late final TextEditingController _title = TextEditingController(
    text: widget.title,
  );
  late DateTime _due = widget.due;
  late _RepeatChoice _choice = switch (widget.repeat.kind) {
    RepeatKind.none => _RepeatChoice.once,
    RepeatKind.daily => _RepeatChoice.daily,
    RepeatKind.monthly => _RepeatChoice.monthly,
    RepeatKind.weekly =>
      widget.repeat.weekdays.length == 5 &&
              widget.repeat.weekdays.containsAll(const [1, 2, 3, 4, 5])
          ? _RepeatChoice.weekdays
          : _RepeatChoice.weekly,
  };
  late Set<int> _days =
      widget.repeat.kind == RepeatKind.weekly &&
          widget.repeat.weekdays.isNotEmpty
      ? {...widget.repeat.weekdays}
      : {widget.due.weekday};

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Repeat get _repeat => switch (_choice) {
    _RepeatChoice.once => const Repeat.none(),
    _RepeatChoice.daily => const Repeat.daily(),
    _RepeatChoice.weekdays => Repeat.weekdaysOnly,
    _RepeatChoice.weekly => Repeat.weekly(
      _days.isEmpty ? {_due.weekday} : _days,
    ),
    _RepeatChoice.monthly => const Repeat.monthly(),
  };

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _due.isBefore(now) ? now : _due,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 10),
    );
    if (picked != null) {
      setState(() {
        _due = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _due.hour,
          _due.minute,
        );
      });
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_due),
    );
    if (picked != null) {
      setState(() {
        _due = DateTime(
          _due.year,
          _due.month,
          _due.day,
          picked.hour,
          picked.minute,
        );
      });
    }
  }

  void _save() {
    Navigator.pop(
      context,
      ReminderDraft(title: _title.text.trim(), due: _due, repeat: _repeat),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final past = _choice == _RepeatChoice.once && !_due.isAfter(now);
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
            widget.existing ? 'Edit reminder' : 'New reminder',
            style: context.text.titleLarge,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            autofocus: !widget.existing && widget.title.isEmpty,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Remind me to…',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pickDate,
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text(formatDay(_due, now)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pickTime,
                  icon: const Icon(Icons.schedule),
                  label: Text(formatTime(_due, use24h: context.use24h)),
                ),
              ),
            ],
          ),
          if (past)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'That time has already passed.',
                style: TextStyle(color: context.colors.error),
              ),
            ),
          const SizedBox(height: 16),
          DropdownMenu<_RepeatChoice>(
            initialSelection: _choice,
            expandedInsets: EdgeInsets.zero,
            label: const Text('Repeat'),
            leadingIcon: const Icon(Icons.repeat),
            onSelected: (c) => setState(() => _choice = c ?? _choice),
            dropdownMenuEntries: [
              const DropdownMenuEntry(value: _RepeatChoice.once, label: 'Once'),
              const DropdownMenuEntry(
                value: _RepeatChoice.daily,
                label: 'Every day',
              ),
              const DropdownMenuEntry(
                value: _RepeatChoice.weekdays,
                label: 'Every weekday (Mon–Fri)',
              ),
              const DropdownMenuEntry(
                value: _RepeatChoice.weekly,
                label: 'Every week on…',
              ),
              DropdownMenuEntry(
                value: _RepeatChoice.monthly,
                label: 'Every month on the ${_due.day}',
              ),
            ],
          ),
          if (_choice == _RepeatChoice.weekly) ...[
            const SizedBox(height: 12),
            WeekdayPicker(
              days: _days,
              onChanged: (d) => setState(() => _days = d),
            ),
          ],
          const SizedBox(height: 24),
          Row(
            children: [
              if (widget.existing)
                TextButton.icon(
                  onPressed: () => Navigator.pop(
                    context,
                    ReminderDraft(
                      title: _title.text,
                      due: _due,
                      repeat: _repeat,
                      delete: true,
                    ),
                  ),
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
              FilledButton(onPressed: _save, child: const Text('Save')),
            ],
          ),
        ],
      ),
    );
  }
}
