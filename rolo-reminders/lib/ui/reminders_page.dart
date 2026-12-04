import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../models/item.dart';
import '../parsing/quick_parse.dart';
import '../util/format.dart';
import 'common.dart';
import 'reminder_sheet.dart';
import 'targets.dart';

/// Reminders: a box to type (or say) one in plain English, and the list.
class RemindersPage extends StatelessWidget {
  const RemindersPage({super.key, required this.compose});

  /// Text the app wants put in the box (for example from the command line).
  final ValueNotifier<String?> compose;

  @override
  Widget build(BuildContext context) {
    final rolo = context.rolo;
    return ListenableBuilder(
      listenable: rolo.store,
      builder: (context, _) {
        return Ticking(
          interval: const Duration(seconds: 30),
          builder: (context, now) {
            final all = rolo.store.reminders.toList();
            final upcoming = all.where((r) => !r.isFinished).toList()
              ..sort(
                (a, b) => (a.nextFire(now) ?? a.due).compareTo(
                  b.nextFire(now) ?? b.due,
                ),
              );
            final done = all.where((r) => r.isFinished).toList()
              ..sort((a, b) => b.due.compareTo(a.due));
            return CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: PageBody(child: ReminderComposer(compose: compose)),
                ),
                if (all.isEmpty)
                  const SliverToBoxAdapter(
                    child: EmptyState(
                      icon: Icons.notifications_none,
                      title: 'No reminders yet',
                      message:
                          'Type what to remember and when, like "water the '
                          'plants every Sunday at 10" or "call mom in 20 min".',
                    ),
                  ),
                if (upcoming.isNotEmpty) ...[
                  const SliverToBoxAdapter(
                    child: PageBody(child: SectionHeader('Upcoming')),
                  ),
                  SliverList.list(
                    children: [
                      for (final r in upcoming)
                        PageBody(
                          child: ReminderTile(reminder: r, now: now),
                        ),
                    ],
                  ),
                ],
                if (done.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: PageBody(
                      child: SectionHeader(
                        'Done',
                        trailing: TextButton(
                          onPressed: () =>
                              rolo.store.clearFinished(ItemKind.reminder),
                          child: const Text('Clear'),
                        ),
                      ),
                    ),
                  ),
                  SliverList.list(
                    children: [
                      for (final r in done)
                        PageBody(
                          child: ReminderTile(reminder: r, now: now),
                        ),
                    ],
                  ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 96)),
              ],
            );
          },
        );
      },
    );
  }
}

/// The plain-English input with a live preview of what it understood.
class ReminderComposer extends StatefulWidget {
  const ReminderComposer({super.key, required this.compose});

  final ValueNotifier<String?> compose;

  @override
  State<ReminderComposer> createState() => _ReminderComposerState();
}

class _ReminderComposerState extends State<ReminderComposer> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();
  SpeechToText? _speech;
  bool _listening = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
    widget.compose.addListener(_onCompose);
    _onCompose();
  }

  void _onCompose() {
    final value = widget.compose.value;
    if (value == null) return;
    widget.compose.value = null;
    if (value.isNotEmpty) {
      _text.text = value;
      _text.selection = TextSelection.collapsed(offset: value.length);
    }
    _focus.requestFocus();
  }

  @override
  void dispose() {
    widget.compose.removeListener(_onCompose);
    _speech?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  static DateTime _defaultDue(DateTime now) {
    // The next whole hour, at least 30 minutes away.
    final next = DateTime(now.year, now.month, now.day, now.hour + 1);
    return next.difference(now).inMinutes < 30
        ? next.add(const Duration(hours: 1))
        : next;
  }

  Future<void> _submit({bool moreOptions = false}) async {
    if (_busy) return;
    final now = DateTime.now();
    final parsed = parseReminder(_text.text, now);
    if (!moreOptions && parsed.when != null && _text.text.trim().isNotEmpty) {
      await _create(parsed.title, parsed.when!, parsed.repeat);
      return;
    }
    final draft = await showReminderSheet(
      context,
      title: parsed.title,
      due: parsed.when ?? _defaultDue(now),
      repeat: parsed.repeat,
    );
    if (draft != null && mounted) {
      await _create(draft.title, draft.due, draft.repeat);
    }
  }

  Future<void> _create(String title, DateTime due, Repeat repeat) async {
    setState(() => _busy = true);
    final ok = await Create.reminder(
      context,
      title: title,
      due: due,
      repeat: repeat,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) _text.clear();
  }

  Future<void> _toggleVoice() async {
    final speech = _speech ??= SpeechToText();
    if (_listening) {
      await speech.stop();
      setState(() => _listening = false);
      return;
    }
    final ready = await speech.initialize(
      onStatus: (status) {
        if (!mounted) return;
        if (status == 'done' || status == 'notListening') {
          setState(() => _listening = false);
        }
      },
      onError: (error) {
        if (!mounted) return;
        setState(() => _listening = false);
        context.toast("Didn't catch that. Try again or type it.");
      },
    );
    if (!mounted) return;
    if (!ready) {
      context.toast('Speech recognition is not available on this phone.');
      return;
    }
    setState(() => _listening = true);
    await speech.listen(
      onResult: (SpeechRecognitionResult result) {
        if (!mounted) return;
        _text.text = result.recognizedWords;
        _text.selection = TextSelection.collapsed(offset: _text.text.length);
        if (result.finalResult) {
          setState(() => _listening = false);
          // Said with a time: add it straight away.
          if (parseReminder(_text.text, DateTime.now()).when != null) {
            unawaited(_submit());
          }
        }
      },
      listenOptions: SpeechListenOptions(
        partialResults: true,
        listenMode: ListenMode.dictation,
        cancelOnError: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final text = _text.text.trim();
    final parsed = text.isEmpty ? null : parseReminder(text, now);
    final voice = Platform.isAndroid;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const TargetChooser(),
          const SizedBox(height: 4),
          TextField(
            controller: _text,
            focusNode: _focus,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            // On a PC, stay in the box so the next reminder can be typed
            // straight away. On a phone, Done closes the keyboard.
            onEditingComplete: Platform.isLinux ? () {} : null,
            decoration: InputDecoration(
              hintText: _listening ? 'Listening…' : 'Remind me to…',
              filled: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: BorderSide.none,
              ),
              prefixIcon: const Icon(Icons.edit_note),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (voice)
                    IconButton(
                      tooltip: _listening ? 'Stop listening' : 'Say it',
                      onPressed: _toggleVoice,
                      icon: Icon(_listening ? Icons.mic : Icons.mic_none),
                      color: _listening ? context.colors.primary : null,
                    ),
                  IconButton(
                    tooltip: 'More options',
                    onPressed: () => _submit(moreOptions: true),
                    icon: const Icon(Icons.tune),
                  ),
                  IconButton.filled(
                    tooltip: 'Add reminder',
                    onPressed: _busy ? null : _submit,
                    icon: const Icon(Icons.arrow_upward),
                  ),
                  const SizedBox(width: 6),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 150),
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: _Preview(parsed: parsed, now: now),
            ),
          ),
        ],
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.parsed, required this.now});

  final ParsedReminder? parsed;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final muted = context.text.bodySmall?.copyWith(
      color: context.colors.onSurfaceVariant,
    );
    final p = parsed;
    if (p == null) {
      return Text(
        'Try "call mom tomorrow at 5pm", "stretch in 20 min" or '
        '"every weekday at 7 standup".',
        style: muted,
      );
    }
    if (p.when == null) {
      return Text(
        'No time yet. Add one like "at 5pm" or "in 20 min", or press Enter '
        'to pick it.',
        style: muted,
      );
    }
    final when = p.when!;
    final past = !p.repeat.repeats && !when.isAfter(now);
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Chip(
          avatar: Icon(
            past ? Icons.history : Icons.schedule,
            size: 18,
            color: past ? context.colors.error : null,
          ),
          label: Text(formatWhen(when, now, use24h: context.use24h)),
          visualDensity: VisualDensity.compact,
        ),
        if (p.repeat.repeats)
          Chip(
            avatar: const Icon(Icons.repeat, size: 18),
            label: Text(formatRepeat(p.repeat, when)),
            visualDensity: VisualDensity.compact,
          ),
        Text(
          p.title.isEmpty ? '(no text)' : p.title,
          style: context.text.bodyMedium,
          overflow: TextOverflow.ellipsis,
        ),
        if (past)
          Text(
            'That time has passed',
            style: TextStyle(color: context.colors.error),
          ),
      ],
    );
  }
}

class ReminderTile extends StatelessWidget {
  const ReminderTile({super.key, required this.reminder, required this.now});

  final Reminder reminder;
  final DateTime now;

  Future<void> _edit(BuildContext context) async {
    final rolo = context.rolo;
    final r = reminder;
    final DateTime start;
    if (r.repeat.repeats) {
      start = r.displayTime(now);
    } else if (r.due.isAfter(now)) {
      start = r.due;
    } else {
      // Rescheduling a past reminder: suggest the next whole hour.
      start = DateTime(now.year, now.month, now.day, now.hour + 1);
    }
    final draft = await showReminderSheet(
      context,
      title: r.title,
      due: start,
      repeat: r.repeat,
      existing: true,
    );
    if (draft == null) return;
    if (draft.delete) {
      rolo.store.remove(r.id);
      return;
    }
    rolo.store.editReminder(
      r.id,
      title: draft.title,
      due: draft.due,
      repeat: draft.repeat,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rolo = context.rolo;
    final r = reminder;
    final time = r.displayTime(now);
    final overdue = !r.isFinished && !r.repeat.repeats && !r.due.isAfter(now);
    final parts = <String>[
      formatWhen(time, now, use24h: context.use24h),
      if (r.repeat.repeats) formatRepeat(r.repeat, r.due),
      if (r.snoozedUntil != null)
        'snoozed until ${formatTime(r.snoozedUntil!, use24h: context.use24h)}',
      if (r.origin != null) 'from ${r.origin}',
    ];
    return Dismissible(
      key: ValueKey(r.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        color: context.colors.errorContainer,
        child: Icon(
          Icons.delete_outline,
          color: context.colors.onErrorContainer,
        ),
      ),
      onDismissed: (_) {
        final removed = rolo.store.remove(r.id);
        context.toast(
          'Reminder deleted',
          action: removed == null
              ? null
              : SnackBarAction(
                  label: 'Undo',
                  onPressed: () => rolo.store.put(removed),
                ),
        );
      },
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
        leading: CircleAvatar(
          backgroundColor: r.isFinished
              ? context.colors.surfaceContainerHighest
              : context.colors.primaryContainer,
          foregroundColor: r.isFinished
              ? context.colors.onSurfaceVariant
              : context.colors.onPrimaryContainer,
          child: Icon(
            r.isFinished
                ? Icons.check
                : r.snoozedUntil != null
                ? Icons.snooze
                : r.repeat.repeats
                ? Icons.repeat
                : Icons.notifications_outlined,
          ),
        ),
        title: Text(
          r.title.isEmpty ? 'Reminder' : r.title,
          style: r.isFinished
              ? TextStyle(
                  decoration: TextDecoration.lineThrough,
                  color: context.colors.onSurfaceVariant,
                )
              : null,
        ),
        subtitle: Text(
          parts.join(' · '),
          style: overdue ? TextStyle(color: context.colors.error) : null,
        ),
        trailing: r.isFinished
            ? IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.close),
                onPressed: () => rolo.store.remove(r.id),
              )
            : Text(
                formatUntil(r.nextFire(now) ?? time, now),
                style: context.text.labelMedium?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
        onTap: () => _edit(context),
      ),
    );
  }
}
