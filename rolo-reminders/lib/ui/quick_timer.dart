import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../parsing/quick_parse.dart';
import '../util/format.dart';
import 'common.dart';
import 'targets.dart';

/// "How many minutes?" A number box, preset buttons and an optional label.
/// Used for the Linux quick-timer window, the dialog over the main window,
/// and "Custom" on the timers page.
class QuickTimerPanel extends StatefulWidget {
  const QuickTimerPanel({
    super.key,
    required this.onStart,
    required this.onCancel,
    this.initialMinutes = 10,
    this.compact = false,
  });

  final Future<void> Function(Duration duration, String label) onStart;
  final VoidCallback onCancel;
  final int initialMinutes;

  /// The small standalone window: tighter spacing, no title row.
  final bool compact;

  static const presets = [1, 5, 10, 15, 25, 30, 45, 60];

  @override
  State<QuickTimerPanel> createState() => _QuickTimerPanelState();
}

class _QuickTimerPanelState extends State<QuickTimerPanel> {
  late final TextEditingController _minutes = TextEditingController(
    text: '${widget.initialMinutes}',
  );
  final TextEditingController _label = TextEditingController();
  final FocusNode _focus = FocusNode();
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    _minutes.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _minutes.text.length,
    );
    _minutes.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _minutes.dispose();
    _label.dispose();
    _focus.dispose();
    super.dispose();
  }

  Duration? get _duration {
    final d = parseDuration(_minutes.text);
    if (d == null || d <= Duration.zero || d > const Duration(hours: 100)) {
      return null;
    }
    return d;
  }

  Future<void> _start([Duration? preset]) async {
    final duration = preset ?? _duration;
    if (duration == null || _starting) return;
    setState(() => _starting = true);
    await widget.onStart(duration, _label.text.trim());
    if (mounted) setState(() => _starting = false);
  }

  @override
  Widget build(BuildContext context) {
    final duration = _duration;
    final now = DateTime.now();
    final gap = widget.compact ? 10.0 : 16.0;
    // Tab goes from the minutes straight to the label; the preset buttons
    // come after it, then Cancel and Start.
    Widget ordered(double order, Widget child) =>
        FocusTraversalOrder(order: NumericFocusOrder(order), child: child);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.onCancel,
      },
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ordered(
              1,
              TextField(
                controller: _minutes,
                focusNode: _focus,
                autofocus: true,
                textAlign: TextAlign.center,
                style: context.text.displaySmall,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Minutes',
                  helperText: _minutes.text.trim().isEmpty
                      ? 'Like 15, 1:30 or 1h 20m'
                      : duration == null
                      ? "That isn't a length of time"
                      : '${formatLength(duration)} · ends at '
                            '${formatTime(now.add(duration), use24h: context.use24h)}',
                  helperStyle:
                      duration == null && _minutes.text.trim().isNotEmpty
                      ? TextStyle(color: context.colors.error)
                      : null,
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: (_) => _start(),
              ),
            ),
            SizedBox(height: gap),
            ordered(
              3,
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  for (final m in QuickTimerPanel.presets)
                    ActionChip(
                      label: Text(m == 60 ? '1 h' : '$m min'),
                      onPressed: () => _start(Duration(minutes: m)),
                    ),
                ],
              ),
            ),
            SizedBox(height: gap),
            ordered(
              2,
              TextField(
                controller: _label,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Label (optional)',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _start(),
              ),
            ),
            SizedBox(height: gap),
            Row(
              children: [
                Expanded(
                  child: ordered(
                    4,
                    OutlinedButton(
                      onPressed: widget.onCancel,
                      child: const Text('Cancel'),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ordered(
                    5,
                    FilledButton.icon(
                      onPressed: duration == null || _starting ? null : _start,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Start'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The quick timer as a dialog over the app.
Future<void> showQuickTimerDialog(BuildContext context) {
  final rolo = context.rolo;
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: const Icon(Icons.timer_outlined),
      title: const Text('Start a timer'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const TargetChooser(),
            QuickTimerPanel(
              initialMinutes: rolo.settings.lastTimerMinutes,
              onCancel: () => Navigator.pop(dialogContext),
              onStart: (duration, label) async {
                final ok = await Create.timer(context, duration, title: label);
                if (ok && dialogContext.mounted) Navigator.pop(dialogContext);
              },
            ),
          ],
        ),
      ),
    ),
  );
}

/// The whole window while it is the small quick-timer box (Linux).
class QuickTimerWindow extends StatelessWidget {
  const QuickTimerWindow({super.key});

  @override
  Widget build(BuildContext context) {
    final rolo = context.rolo;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.timer_outlined, color: context.colors.primary),
                      const SizedBox(width: 8),
                      Text(
                        'How many minutes?',
                        style: context.text.titleMedium,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  QuickTimerPanel(
                    compact: true,
                    initialMinutes: rolo.settings.lastTimerMinutes,
                    onCancel: rolo.closeQuickTimer,
                    onStart: (duration, label) async {
                      final h24 = rolo.use24h(context);
                      rolo.settings.rememberTimer(duration);
                      final timer = rolo.store.startTimer(
                        duration,
                        title: label,
                      );
                      await rolo.closeQuickTimer();
                      await rolo.presenter.info(
                        'Timer started',
                        '${itemLabel(timer, use24h: h24)} · ends at '
                            '${formatTime(timer.endsAt!, use24h: h24)}',
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
