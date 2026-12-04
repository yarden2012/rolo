import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

import '../app_info.dart';
import 'portal.dart';

/// Running in the background and starting at login, on Linux.
abstract final class LinuxBackground {
  static bool get inFlatpak =>
      Platform.environment.containsKey('FLATPAK_ID') ||
      File('/.flatpak-info').existsSync();

  /// Asks the desktop to let Rolo run without a window and, when
  /// [autostart], to start it hidden at login. Returns whether autostart is
  /// on afterwards.
  static Future<bool> request({required bool autostart}) async {
    if (!Platform.isLinux) return false;
    if (!inFlatpak) return _writeAutostartFile(autostart);
    final client = DBusClient.session();
    try {
      final results = await Portal(client).request(
        'org.freedesktop.portal.Background',
        'RequestBackground',
        (token) => [
          const DBusString(''),
          DBusDict.stringVariant({
            'handle_token': DBusString(token),
            'reason': const DBusString(
              'The app keeps running so your reminders, timers and alarms go '
              'off, and so your phone can reach it.',
            ),
            'autostart': DBusBoolean(autostart),
            'commandline': DBusArray.string(const [
              'rolo-reminders',
              '--background',
            ]),
            'dbus-activatable': const DBusBoolean(false),
          }),
        ],
      );
      return results['autostart']?.asBoolean() ?? autostart;
    } on Object catch (e) {
      debugPrint('Background request failed: $e');
      return false;
    } finally {
      await client.close();
    }
  }

  /// Outside Flatpak: a desktop file in ~/.config/autostart.
  static Future<bool> _writeAutostartFile(bool enabled) async {
    final config =
        Platform.environment['XDG_CONFIG_HOME'] ??
        '${Platform.environment['HOME']}/.config';
    final file = File('$config/autostart/${AppInfo.linuxId}.desktop');
    try {
      if (!enabled) {
        if (await file.exists()) await file.delete();
        return false;
      }
      await file.parent.create(recursive: true);
      await file.writeAsString(
        '[Desktop Entry]\n'
        'Type=Application\n'
        'Name=${AppInfo.name}\n'
        'Exec="${Platform.resolvedExecutable}" --background\n'
        'Icon=${AppInfo.linuxId}\n'
        'X-GNOME-Autostart-enabled=true\n'
        'NoDisplay=true\n',
      );
      return true;
    } on Object catch (e) {
      debugPrint('Could not change autostart: $e');
      return false;
    }
  }
}
