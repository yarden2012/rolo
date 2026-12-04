import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

import '../util/ids.dart';
import 'portal.dart';

enum ShortcutStatus {
  /// Turned off in settings.
  off,

  /// Talking to the desktop.
  pending,

  /// The desktop has the shortcut and will tell Rolo when it is pressed.
  active,

  /// The desktop has no global-shortcuts portal (or Rolo is not on Linux).
  unsupported,

  /// The desktop refused, or the user declined.
  failed,
}

/// The quick-timer keyboard shortcut, registered with the desktop through
/// the XDG GlobalShortcuts portal (KDE Plasma, GNOME 48+, Hyprland and
/// others). Works on Wayland and X11, inside the Flatpak sandbox.
class GlobalShortcutService extends ChangeNotifier {
  GlobalShortcutService({required this.onActivated});

  static const String interface = 'org.freedesktop.portal.GlobalShortcuts';
  static const String shortcutId = 'quick-timer';

  /// Super+Alt+T, in the XDG shortcuts format.
  static const String preferredTrigger = 'LOGO+ALT+t';
  static const String defaultTriggerLabel = 'Super+Alt+T';

  /// Called with the activation token (for focusing the window) when the
  /// shortcut is pressed.
  final void Function(String? activationToken) onActivated;

  ShortcutStatus _status = ShortcutStatus.off;
  String? _trigger;
  String? _error;
  int? _version;
  DBusClient? _client;
  Portal? _portal;
  String? _session;
  StreamSubscription<DBusSignal>? _activated;

  ShortcutStatus get status => _status;

  /// How the desktop describes the key combination, e.g. "Meta+Alt+T".
  String? get trigger => _trigger;
  String? get error => _error;

  /// The desktop can open its own shortcut settings for Rolo.
  bool get canConfigure => (_version ?? 0) >= 2 && _session != null;

  void _set(ShortcutStatus status, {String? error}) {
    _status = status;
    _error = error;
    notifyListeners();
  }

  Future<void> start() async {
    if (_status == ShortcutStatus.pending || _status == ShortcutStatus.active) {
      return;
    }
    if (!Platform.isLinux) {
      _set(ShortcutStatus.unsupported);
      return;
    }
    _set(ShortcutStatus.pending);
    try {
      final client = _client = DBusClient.session();
      final portal = _portal = Portal(client);
      _version = await portal.version(interface);
      if (_version == null) {
        await _close();
        _set(ShortcutStatus.unsupported);
        return;
      }
      _activated = DBusSignalStream(
        client,
        interface: interface,
        name: 'Activated',
        path: Portal.path,
      ).listen(_onActivated);

      final created = await portal.request(
        interface,
        'CreateSession',
        (token) => [
          DBusDict.stringVariant({
            'handle_token': DBusString(token),
            'session_handle_token': DBusString('rolo_${newId(4)}'),
          }),
        ],
      );
      final handle = created['session_handle'];
      _session = handle is DBusObjectPath ? handle.value : handle?.asString();
      if (_session == null) throw const PortalException('No session');

      // Bound before (the desktop remembers)? Then don't ask again.
      final listed = await portal.request(
        interface,
        'ListShortcuts',
        (token) => [
          DBusObjectPath(_session!),
          DBusDict.stringVariant({'handle_token': DBusString(token)}),
        ],
      );
      var shortcuts = _parse(listed['shortcuts']);
      if (!shortcuts.containsKey(shortcutId)) {
        shortcuts = await _bind();
      }
      if (shortcuts.containsKey(shortcutId)) {
        _trigger = shortcuts[shortcutId];
        _set(ShortcutStatus.active);
      } else {
        _set(ShortcutStatus.failed, error: 'The desktop did not add it.');
      }
    } on PortalException catch (e) {
      await _close();
      _set(
        ShortcutStatus.failed,
        error: e.cancelled ? 'You declined the shortcut.' : e.message,
      );
    } on Object catch (e) {
      await _close();
      _set(ShortcutStatus.unsupported, error: '$e');
    }
  }

  Future<Map<String, String?>> _bind() async {
    final bound = await _portal!.request(
      interface,
      'BindShortcuts',
      (token) => [
        DBusObjectPath(_session!),
        DBusArray(DBusSignature('(sa{sv})'), [
          DBusStruct([
            const DBusString(shortcutId),
            DBusDict.stringVariant({
              'description': const DBusString('Open the quick timer'),
              'preferred_trigger': const DBusString(preferredTrigger),
            }),
          ]),
        ]),
        const DBusString(''),
        DBusDict.stringVariant({'handle_token': DBusString(token)}),
      ],
    );
    return _parse(bound['shortcuts']);
  }

  /// Lets the user change the key combination: opens the desktop's own
  /// settings where it can, otherwise asks the desktop to bind it again.
  Future<void> configure() async {
    final portal = _portal;
    final session = _session;
    if (portal == null || session == null) {
      await stop();
      await start();
      return;
    }
    try {
      if (canConfigure) {
        await portal.object.callMethod(interface, 'ConfigureShortcuts', [
          DBusObjectPath(session),
          const DBusString(''),
          DBusDict.stringVariant({}),
        ], replySignature: DBusSignature(''));
      } else {
        final shortcuts = await _bind();
        _trigger = shortcuts[shortcutId] ?? _trigger;
        notifyListeners();
      }
    } on Object catch (e) {
      debugPrint('Could not configure the shortcut: $e');
    }
  }

  static Map<String, String?> _parse(DBusValue? value) {
    final result = <String, String?>{};
    if (value is! DBusArray) return result;
    for (final entry in value.children) {
      if (entry is! DBusStruct || entry.children.length < 2) continue;
      final id = entry.children[0].asString();
      final props = entry.children[1].asStringVariantDict();
      result[id] = props['trigger_description']?.asString();
    }
    return result;
  }

  void _onActivated(DBusSignal signal) {
    final values = signal.values;
    if (values.length < 2) return;
    final session = values[0];
    final sessionPath = session is DBusObjectPath ? session.value : null;
    if (_session != null && sessionPath != null && sessionPath != _session) {
      return;
    }
    if (values[1].asString() != shortcutId) return;
    String? token;
    if (values.length >= 4 && values[3] is DBusDict) {
      final options = values[3].asStringVariantDict();
      final t = options['activation_token'];
      if (t is DBusString) token = t.value;
    }
    onActivated(token);
  }

  Future<void> stop() async {
    await _close();
    _trigger = null;
    _set(ShortcutStatus.off);
  }

  Future<void> _close() async {
    await _activated?.cancel();
    _activated = null;
    final client = _client;
    final session = _session;
    _client = null;
    _portal = null;
    _session = null;
    if (client != null) {
      if (session != null) {
        try {
          await DBusRemoteObject(
            client,
            name: Portal.busName,
            path: DBusObjectPath(session),
          ).callMethod('org.freedesktop.portal.Session', 'Close', const []);
        } on Object {
          // Closing the connection ends the session anyway.
        }
      }
      await client.close();
    }
  }

  @override
  void dispose() {
    unawaited(_close());
    super.dispose();
  }
}
