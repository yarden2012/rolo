import 'package:material_ui/material_ui.dart';

import '../models/item.dart';
import '../remote/client.dart';
import '../remote/devices.dart';
import '../util/format.dart';
import 'common.dart';

/// Where new items go: this device, or (on a phone) a paired computer.
class TargetChooser extends StatelessWidget {
  const TargetChooser({super.key});

  @override
  Widget build(BuildContext context) {
    final rolo = context.rolo;
    if (rolo.isDesktop) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([rolo.devices, rolo.settings]),
      builder: (context, _) {
        final computers = rolo.devices.computers;
        if (computers.isEmpty) return const SizedBox.shrink();
        final selected = currentTarget(context)?.id;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Row(
            children: [
              Text('Set on', style: context.text.labelLarge),
              const SizedBox(width: 10),
              ChoiceChip(
                avatar: const Icon(Icons.smartphone, size: 18),
                label: const Text('This phone'),
                selected: selected == null,
                onSelected: (_) => rolo.settings.defaultTarget = null,
              ),
              for (final pc in computers) ...[
                const SizedBox(width: 8),
                ChoiceChip(
                  avatar: const Icon(Icons.computer, size: 18),
                  label: Text(pc.name),
                  selected: selected == pc.id,
                  onSelected: (_) => rolo.settings.defaultTarget = pc.id,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// The computer new items go to, or null for this device.
PairedComputer? currentTarget(BuildContext context) {
  final rolo = context.rolo;
  final id = rolo.settings.defaultTarget;
  if (id == null || rolo.isDesktop) return null;
  return rolo.devices.computer(id);
}

/// Creates items on the chosen target and tells the user how it went.
abstract final class Create {
  static Future<bool> timer(
    BuildContext context,
    Duration duration, {
    String title = '',
    PairedComputer? on,
  }) async {
    final rolo = context.rolo;
    final pc = on ?? currentTarget(context);
    rolo.settings.rememberTimer(duration);
    if (pc == null) {
      final timer = rolo.store.startTimer(duration, title: title);
      context.toast(
        '${formatLength(duration)} timer · ends at '
        '${formatTime(timer.endsAt!, use24h: context.use24h)}',
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => rolo.store.remove(timer.id),
        ),
      );
      return true;
    }
    return _remote(
      context,
      pc,
      () => rolo.client.startTimer(pc, duration, title: title),
      '${formatLength(duration)} timer set on ${pc.name}',
    );
  }

  static Future<bool> alarm(
    BuildContext context, {
    required int hour,
    required int minute,
    Set<int> days = const {},
    String title = '',
    PairedComputer? on,
  }) async {
    final rolo = context.rolo;
    final pc = on ?? currentTarget(context);
    final clock = formatClock(hour, minute, use24h: context.use24h);
    if (pc == null) {
      final alarm = rolo.store.addAlarm(
        hour: hour,
        minute: minute,
        days: days,
        title: title,
      );
      final next = alarm.nextFire(DateTime.now());
      context.toast(
        next == null
            ? 'Alarm set for $clock'
            : 'Alarm set for $clock · ${formatUntil(next, DateTime.now())}',
      );
      return true;
    }
    return _remote(
      context,
      pc,
      () => rolo.client.addAlarm(
        pc,
        hour: hour,
        minute: minute,
        days: days,
        title: title,
      ),
      'Alarm for $clock set on ${pc.name}',
    );
  }

  static Future<bool> reminder(
    BuildContext context, {
    required String title,
    required DateTime due,
    Repeat repeat = const Repeat.none(),
    PairedComputer? on,
  }) async {
    final rolo = context.rolo;
    final pc = on ?? currentTarget(context);
    final when = formatWhen(due, DateTime.now(), use24h: context.use24h);
    if (pc == null) {
      final reminder = rolo.store.addReminder(
        title: title,
        due: due,
        repeat: repeat,
      );
      context.toast(
        'Reminder set · ${formatWhen(reminder.due, DateTime.now(), use24h: context.use24h)}',
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => rolo.store.remove(reminder.id),
        ),
      );
      return true;
    }
    return _remote(
      context,
      pc,
      () => rolo.client.addReminder(pc, title: title, due: due, repeat: repeat),
      'Reminder set on ${pc.name} · $when',
    );
  }

  static Future<bool> _remote(
    BuildContext context,
    PairedComputer pc,
    Future<Object?> Function() send,
    String success,
  ) async {
    try {
      await send();
      if (context.mounted) context.toast(success);
      return true;
    } on RemoteException catch (e) {
      if (context.mounted) context.toast(e.message);
      return false;
    }
  }
}
