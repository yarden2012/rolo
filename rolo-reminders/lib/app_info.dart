import 'dart:io';

import 'desktop/background.dart';

/// Names and ids shared across the app.
abstract final class AppInfo {
  static const name = 'Rolo Reminders';
  static const version = '1.0.0';

  /// The Flatpak and desktop-entry id on Linux.
  static const linuxId = 'io.github.yarden2012.RoloReminders';

  /// The command a desktop shortcut runs to open the quick timer: through
  /// Flatpak, or else this program's own path.
  static String get quickTimerCommand {
    if (LinuxBackground.inFlatpak) return 'flatpak run $linuxId --quick-timer';
    var exe = Platform.resolvedExecutable;
    if (exe.startsWith('/usr/bin/') || exe.startsWith('/usr/local/bin/')) {
      exe = exe.substring(exe.lastIndexOf('/') + 1);
    } else if (exe.contains(' ')) {
      exe = "'$exe'";
    }
    return '$exe --quick-timer';
  }
}
