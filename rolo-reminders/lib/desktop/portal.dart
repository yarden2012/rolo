import 'dart:async';

import 'package:dbus/dbus.dart';

import '../util/ids.dart';

/// A refused or failed XDG desktop portal request.
class PortalException implements Exception {
  const PortalException(this.message, {this.cancelled = false});
  final String message;

  /// The user said no in the desktop's dialog.
  final bool cancelled;

  @override
  String toString() => message;
}

/// Talks to the XDG desktop portal (org.freedesktop.portal.Desktop), the
/// way sandboxed apps ask the desktop for things.
class Portal {
  Portal(this.client);

  final DBusClient client;

  static const String busName = 'org.freedesktop.portal.Desktop';
  static final DBusObjectPath path = DBusObjectPath(
    '/org/freedesktop/portal/desktop',
  );

  late final DBusRemoteObject object = DBusRemoteObject(
    client,
    name: busName,
    path: path,
  );

  /// The version of a portal [interface], or null when the desktop does not
  /// offer it.
  Future<int?> version(String interface) async {
    try {
      final value = await object.getProperty(
        interface,
        'version',
        signature: DBusSignature('u'),
      );
      return value.asUint32();
    } on Object {
      return null;
    }
  }

  /// Calls [method], which answers with a Request object, then waits for
  /// that request's Response signal and returns its results.
  ///
  /// [args] gets the handle token to put in the call's options.
  Future<Map<String, DBusValue>> request(
    String interface,
    String method,
    List<DBusValue> Function(String handleToken) args, {
    Duration timeout = const Duration(minutes: 5),
  }) async {
    await client.ping();
    final token = 'rolo_${newId(6)}';
    final sender = client.uniqueName.substring(1).replaceAll('.', '_');
    final expected = DBusObjectPath(
      '/org/freedesktop/portal/desktop/request/$sender/$token',
    );

    final completer = Completer<DBusSignal>();
    StreamSubscription<DBusSignal> listenOn(DBusObjectPath requestPath) =>
        DBusSignalStream(
          client,
          interface: 'org.freedesktop.portal.Request',
          name: 'Response',
          path: requestPath,
        ).listen((signal) {
          if (!completer.isCompleted) completer.complete(signal);
        });

    var subscription = listenOn(expected);
    // The bus handles messages in order, so once this returns the signal
    // match above is in place and no Response can be missed.
    await client.ping();
    try {
      final reply = await object.callMethod(
        interface,
        method,
        args(token),
        replySignature: DBusSignature('o'),
      );
      final handle = reply.values.first.asObjectPath();
      if (handle != expected) {
        // Very old portals pick their own path.
        await subscription.cancel();
        subscription = listenOn(handle);
      }
      final signal = await completer.future.timeout(timeout);
      final code = signal.values[0].asUint32();
      final results = signal.values[1].asStringVariantDict();
      if (code == 1) {
        throw const PortalException('Cancelled', cancelled: true);
      }
      if (code != 0) throw PortalException('$method failed ($code)');
      return results;
    } on DBusMethodResponseException catch (e) {
      throw PortalException('$method failed: ${e.errorName}');
    } on TimeoutException {
      throw PortalException('$method timed out');
    } finally {
      await subscription.cancel();
    }
  }
}
