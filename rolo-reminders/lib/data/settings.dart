import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import 'json_file.dart';

/// User preferences, saved to disk.
class AppSettings extends ChangeNotifier {
  AppSettings({JsonFile? file})
    : _file = file; // ignore: prefer_initializing_formals

  final JsonFile? _file;
  Map<String, Object?> _values = {};

  Future<void> load() async {
    final json = await _file?.read();
    _values = json is Map ? json.cast<String, Object?>() : {};
    notifyListeners();
  }

  Future<void> flush() async => _file?.flush();

  T _get<T>(String key, T fallback) {
    final value = _values[key];
    return value is T ? value : fallback;
  }

  void _set(String key, Object? value) {
    if (_values[key] == value) return;
    if (value == null) {
      _values.remove(key);
    } else {
      _values[key] = value;
    }
    _file?.write(_values);
    notifyListeners();
  }

  ThemeMode get themeMode => switch (_get<String>('theme', 'system')) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };
  set themeMode(ThemeMode mode) => _set('theme', mode.name);

  /// null follows the system setting.
  bool? get use24HourClock => _values['use24h'] as bool?;
  set use24HourClock(bool? value) => _set('use24h', value);

  int get snoozeMinutes => _get<int>('snoozeMinutes', 10);
  set snoozeMinutes(int value) => _set('snoozeMinutes', value);

  /// The quick timer's starting value, the last length used.
  int get lastTimerMinutes => _get<int>('lastTimerMinutes', 10);
  set lastTimerMinutes(int value) => _set('lastTimerMinutes', value);

  /// Remembers a timer's length for next time (whole minutes only).
  void rememberTimer(Duration length) {
    if (length.inMinutes >= 1) {
      lastTimerMinutes = length.inMinutes.clamp(1, 999);
    }
  }

  // Linux

  /// Closing the window keeps Rolo running so alerts still fire and phones
  /// can reach it.
  bool get keepRunningInBackground => _get<bool>('keepRunning', true);
  set keepRunningInBackground(bool value) => _set('keepRunning', value);

  bool get startAtLogin => _get<bool>('startAtLogin', false);
  set startAtLogin(bool value) => _set('startAtLogin', value);

  /// Ask the desktop for the global quick-timer shortcut.
  bool get quickTimerShortcut => _get<bool>('quickTimerShortcut', true);
  set quickTimerShortcut(bool value) => _set('quickTimerShortcut', value);

  /// Let paired phones control this PC over the local network.
  bool get phoneControl => _get<bool>('phoneControl', true);
  set phoneControl(bool value) => _set('phoneControl', value);

  /// Show a notification when a phone adds something on this PC.
  bool get announceRemoteChanges => _get<bool>('announceRemote', true);
  set announceRemoteChanges(bool value) => _set('announceRemote', value);

  // Android

  /// Where new items go on a phone: null for this phone, or a paired
  /// computer's id.
  String? get defaultTarget => _values['defaultTarget'] as String?;
  set defaultTarget(String? value) => _set('defaultTarget', value);

  bool get askedForPermissions => _get<bool>('askedPermissions', false);
  set askedForPermissions(bool value) => _set('askedPermissions', value);
}
