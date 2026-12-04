import 'parsing/quick_parse.dart';

/// What a command line asks Rolo to do.
///
///     rolo-reminders                  open the window
///     rolo-reminders --background     start hidden (used at login)
///     rolo-reminders --quick-timer    open the small "how many minutes?" box
///     rolo-reminders --timer 25       start a 25 minute timer right away
///     rolo-reminders --remind "stretch in 20 min"
///     rolo-reminders --quit           stop the running copy
class LaunchOptions {
  const LaunchOptions({
    this.background = false,
    this.quickTimer = false,
    this.timer,
    this.timerLabel,
    this.remind,
    this.quit = false,
  });

  final bool background;
  final bool quickTimer;
  final Duration? timer;
  final String? timerLabel;
  final String? remind;
  final bool quit;

  /// Nothing special asked for: show the main window.
  bool get showWindow =>
      !background && !quickTimer && timer == null && remind == null && !quit;

  static LaunchOptions parse(List<String> args) {
    var background = false;
    var quickTimer = false;
    var quit = false;
    Duration? timer;
    String? label;
    String? remind;

    String? valueOf(String arg, int index, String name) {
      if (arg.startsWith('$name=')) return arg.substring(name.length + 1);
      if (arg == name && index + 1 < args.length) return args[index + 1];
      return null;
    }

    for (var i = 0; i < args.length; i++) {
      final arg = args[i];
      if (arg == '--background' || arg == '--hidden') {
        background = true;
      } else if (arg == '--quick-timer') {
        quickTimer = true;
      } else if (arg == '--quit') {
        quit = true;
      } else if (arg == '--timer' || arg.startsWith('--timer=')) {
        final value = valueOf(arg, i, '--timer');
        if (arg == '--timer') i++;
        timer = value == null ? null : parseDuration(value);
        if (timer == null) quickTimer = true;
      } else if (arg == '--label' || arg.startsWith('--label=')) {
        label = valueOf(arg, i, '--label');
        if (arg == '--label') i++;
      } else if (arg == '--remind' || arg.startsWith('--remind=')) {
        remind = valueOf(arg, i, '--remind');
        if (arg == '--remind') i++;
      }
    }
    return LaunchOptions(
      background: background,
      quickTimer: quickTimer,
      timer: timer,
      timerLabel: label,
      remind: remind,
      quit: quit,
    );
  }
}
