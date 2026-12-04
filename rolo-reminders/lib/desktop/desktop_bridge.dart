import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The Linux window and single-instance glue in linux/runner. Rolo runs
/// once per session: starting it again (from the launcher, the quick-timer
/// shortcut or the command line) hands the new command line to the running
/// copy instead.
class DesktopBridge {
  DesktopBridge();

  static const MethodChannel _channel = MethodChannel('rolo/desktop');

  final StreamController<List<String>> _commandLines =
      StreamController<List<String>>.broadcast();
  final StreamController<void> _closed = StreamController<void>.broadcast();

  bool get available => Platform.isLinux;

  /// Command lines from later launches.
  Stream<List<String>> get commandLines => _commandLines.stream;

  /// The window was closed and hidden (Rolo keeps running).
  Stream<void> get windowClosed => _closed.stream;

  Future<void> init() async {
    if (!available) return;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'commandLine':
          _commandLines.add([
            for (final a in (call.arguments as List? ?? const [])) '$a',
          ]);
        case 'windowClosed':
          _closed.add(null);
      }
      return null;
    });
    await _invoke('ready');
  }

  Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    if (!available) return null;
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('rolo/desktop $method: ${e.message}');
      return null;
    }
  }

  /// Shows and focuses the window. [activationToken] comes from the desktop
  /// (for example with a shortcut press) and lets Wayland give focus.
  Future<void> show({String? activationToken}) =>
      _invoke('show', {'token': activationToken});

  Future<void> hide() => _invoke('hide');

  /// Switches between the small always-on-top quick-timer window and the
  /// normal window.
  Future<void> setPopup(bool popup, {String title = 'Rolo Reminders'}) =>
      _invoke('setPopup', {'popup': popup, 'title': title});

  /// Closing the window hides it instead of quitting.
  Future<void> setHideOnClose(bool value) => _invoke('setHideOnClose', value);

  Future<bool> isVisible() async => await _invoke<bool>('isVisible') ?? true;

  Future<void> quit() async {
    if (!available) return;
    await _invoke('quit');
  }
}
