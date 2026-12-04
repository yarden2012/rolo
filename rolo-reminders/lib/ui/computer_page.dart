import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/item.dart';
import '../remote/client.dart';
import '../remote/devices.dart';
import '../util/format.dart';
import 'alarms_page.dart';
import 'common.dart';
import 'quick_timer.dart';
import 'reminder_sheet.dart';
import 'targets.dart';
import 'timers_page.dart';

/// On a phone: one paired computer, what is set on it, and buttons to add
/// timers, alarms and reminders there.
class ComputerPage extends StatefulWidget {
  const ComputerPage({super.key, required this.computerId});

  final String computerId;

  @override
  State<ComputerPage> createState() => _ComputerPageState();
}

class _ComputerPageState extends State<ComputerPage> {
  List<RemoteItem>? _items;
  RemoteException? _error;
  bool _loading = false;
  Timer? _poll;

  PairedComputer? get _pc => context.rolo.devices.computer(widget.computerId);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final pc = _pc;
    if (pc == null || _loading || !mounted) return;
    setState(() => _loading = true);
    try {
      final items = await context.rolo.client.items(pc);
      if (!mounted) return;
      setState(() {
        _items = items;
        _error = null;
      });
    } on RemoteException catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(Future<Object?> Function(PairedComputer pc) action) async {
    final pc = _pc;
    if (pc == null) return;
    try {
      await action(pc);
    } on RemoteException catch (e) {
      if (mounted) context.toast(e.message);
    }
    await _refresh();
  }

  Future<void> _addTimer() async {
    final pc = _pc;
    if (pc == null) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.timer_outlined),
        title: Text('Timer on ${pc.name}'),
        content: SizedBox(
          width: 360,
          child: QuickTimerPanel(
            initialMinutes: context.rolo.settings.lastTimerMinutes,
            onCancel: () => Navigator.pop(dialogContext),
            onStart: (duration, label) async {
              final ok = await Create.timer(
                context,
                duration,
                title: label,
                on: pc,
              );
              if (ok && dialogContext.mounted) Navigator.pop(dialogContext);
            },
          ),
        ),
      ),
    );
    await _refresh();
  }

  Future<void> _addAlarm() async {
    final pc = _pc;
    if (pc == null) return;
    final draft = await showAlarmSheet(context, hour: 7, minute: 0);
    if (draft == null || !mounted) return;
    await Create.alarm(
      context,
      hour: draft.hour,
      minute: draft.minute,
      days: draft.days,
      title: draft.title,
      on: pc,
    );
    await _refresh();
  }

  Future<void> _addReminder() async {
    final pc = _pc;
    if (pc == null) return;
    final now = DateTime.now();
    final draft = await showReminderSheet(
      context,
      title: '',
      due: DateTime(now.year, now.month, now.day, now.hour + 1),
    );
    if (draft == null || !mounted) return;
    await Create.reminder(
      context,
      title: draft.title,
      due: draft.due,
      repeat: draft.repeat,
      on: pc,
    );
    await _refresh();
  }

  Future<void> _forget(PairedComputer pc) async {
    final ok = await confirm(
      context,
      title: 'Forget ${pc.name}?',
      message:
          'This phone will no longer control it. You can pair again later.',
      action: 'Forget',
    );
    if (!ok || !mounted) return;
    await context.rolo.client.unpair(pc);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final pc = _pc;
    if (pc == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This computer was removed.')),
      );
    }
    final items = _items ?? const <RemoteItem>[];
    final timers = items.where((r) => r.item is TimerItem).toList();
    final alarms = items.where((r) => r.item is Alarm).toList()
      ..sort((a, b) {
        final x = a.item as Alarm;
        final y = b.item as Alarm;
        return (x.hour * 60 + x.minute).compareTo(y.hour * 60 + y.minute);
      });
    final reminders =
        items.where((r) => r.item is Reminder && !r.item.isFinished).toList()
          ..sort(
            (a, b) => (a.nextFire ?? DateTime(9999)).compareTo(
              b.nextFire ?? DateTime(9999),
            ),
          );

    return Scaffold(
      appBar: AppBar(
        title: Text(pc.name),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'forget') _forget(pc);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'forget',
                child: Text('Forget this computer'),
              ),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            if (_loading && _items == null) const LinearProgressIndicator(),
            _StatusBanner(pc: pc, error: _error, loaded: _items != null),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _addTimer,
                      icon: const Icon(Icons.timer_outlined),
                      label: const Text('Timer'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _addAlarm,
                      icon: const Icon(Icons.alarm_add),
                      label: const Text('Alarm'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _addReminder,
                      icon: const Icon(Icons.add_alert_outlined),
                      label: const Text('Reminder'),
                    ),
                  ),
                ],
              ),
            ),
            if (_items != null && items.isEmpty)
              const EmptyState(
                icon: Icons.computer,
                title: 'Nothing set on this computer',
                message:
                    'Add a timer, alarm or reminder with the buttons above.',
              ),
            if (timers.isNotEmpty) const SectionHeader('Timers'),
            for (final r in timers)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: TimerCard(
                  timer: r.item as TimerItem,
                  onPause: () => _run(
                    (pc) => context.rolo.client.action(pc, r.item.id, 'pause'),
                  ),
                  onResume: () => _run(
                    (pc) => context.rolo.client.action(pc, r.item.id, 'resume'),
                  ),
                  onRestart: () => _run(
                    (pc) =>
                        context.rolo.client.action(pc, r.item.id, 'restart'),
                  ),
                  onAddMinute: () => _run(
                    (pc) => context.rolo.client.action(
                      pc,
                      r.item.id,
                      'extend',
                      {'seconds': 60},
                    ),
                  ),
                  onDelete: () =>
                      _run((pc) => context.rolo.client.delete(pc, r.item.id)),
                ),
              ),
            if (alarms.isNotEmpty) const SectionHeader('Alarms'),
            for (final r in alarms) _remoteAlarm(context, r),
            if (reminders.isNotEmpty) const SectionHeader('Reminders'),
            for (final r in reminders) _remoteReminder(context, r),
          ],
        ),
      ),
    );
  }

  Widget _remoteAlarm(BuildContext context, RemoteItem r) {
    final a = r.item as Alarm;
    final now = DateTime.now();
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: const CircleAvatar(child: Icon(Icons.alarm)),
      title: Text(formatClock(a.hour, a.minute, use24h: context.use24h)),
      subtitle: Text(
        [
          if (a.title.isNotEmpty) a.title,
          formatDays(a.days),
          if (a.enabled && r.nextFire != null) formatUntil(r.nextFire!, now),
        ].join(' · '),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            value: a.enabled,
            onChanged: (v) => _run(
              (pc) => context.rolo.client.action(pc, a.id, 'enable', {
                'enabled': v,
              }),
            ),
          ),
          IconButton(
            tooltip: 'Delete',
            onPressed: () => _run((pc) => context.rolo.client.delete(pc, a.id)),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
    );
  }

  Widget _remoteReminder(BuildContext context, RemoteItem r) {
    final reminder = r.item as Reminder;
    final now = DateTime.now();
    final when = r.nextFire ?? reminder.due;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: CircleAvatar(
        child: Icon(
          reminder.repeat.repeats ? Icons.repeat : Icons.notifications_outlined,
        ),
      ),
      title: Text(reminder.title.isEmpty ? 'Reminder' : reminder.title),
      subtitle: Text(
        [
          formatWhen(when, now, use24h: context.use24h),
          if (reminder.repeat.repeats)
            formatRepeat(reminder.repeat, reminder.due),
        ].join(' · '),
      ),
      trailing: IconButton(
        tooltip: 'Delete',
        onPressed: () =>
            _run((pc) => context.rolo.client.delete(pc, reminder.id)),
        icon: const Icon(Icons.delete_outline),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.pc,
    required this.error,
    required this.loaded,
  });

  final PairedComputer pc;
  final RemoteException? error;
  final bool loaded;

  @override
  Widget build(BuildContext context) {
    final e = error;
    final colors = context.colors;
    final (IconData icon, Color color, String text) = e == null
        ? loaded
              ? (
                  Icons.check_circle,
                  Colors.green.shade600,
                  'Connected · ${pc.host}',
                )
              : (Icons.sync, colors.onSurfaceVariant, 'Connecting…')
        : e.needsPairing
        ? (Icons.link_off, colors.error, e.message)
        : (Icons.cloud_off, colors.error, e.message);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: context.text.bodyMedium)),
        ],
      ),
    );
  }
}
