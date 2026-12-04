import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/item.dart';
import '../util/ids.dart';
import 'devices.dart';
import 'protocol.dart';

/// A problem talking to a computer, with a message fit to show the user.
class RemoteException implements Exception {
  const RemoteException(this.code, this.message);
  final String code;
  final String message;

  /// The computer has forgotten this phone, so it must pair again.
  bool get needsPairing => code == 'unknown_device';

  /// The computer could not be reached at all.
  bool get offline => code == 'offline';

  @override
  String toString() => message;
}

/// An item that lives on a computer, as this phone sees it.
class RemoteItem {
  const RemoteItem(this.item, this.nextFire);

  /// The item, with timer end times moved onto this phone's clock.
  final Item item;

  /// When it next alerts, on this phone's clock.
  final DateTime? nextFire;
}

/// The phone side: pairs with computers and sends them commands.
class RemoteClient {
  RemoteClient({
    required this.devices,
    this.timeout = const Duration(seconds: 6),
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now;

  final DeviceRegistry devices;
  final Duration timeout;
  final DateTime Function() clock;

  /// Per computer: how far its clock is ahead of ours, learned from a
  /// clock_skew answer.
  final Map<String, int> _offsetMs = {};

  // -------------------------------------------------------------------------
  // Pairing

  /// Pairs with the computer at [host]:[port] using [secret], either the QR
  /// key ([viaQr]) or the typed code.
  Future<PairedComputer> pair({
    required String host,
    required int port,
    required String secret,
    required bool viaQr,
    List<String> otherHosts = const [],
  }) async {
    final normalized = viaQr ? secret : normalizePairingCode(secret);
    final secretBytes = pairingSecretBytes(normalized);
    final nonce = base64UrlNoPad(randomBytes(18));
    final body = utf8.encode(
      jsonEncode({'deviceId': devices.id, 'deviceName': devices.name}),
    );

    Object? lastError;
    for (final h in [host, ...otherHosts.where((h) => h != host)]) {
      final uri = Uri(scheme: 'http', host: h, port: port, path: '/v1/pair');
      try {
        for (var attempt = 0; attempt < 2; attempt++) {
          final time = clock().millisecondsSinceEpoch + (_offsetMs[h] ?? 0);
          final response = await _request(
            'POST',
            uri,
            body,
            headers: {
              RoloProtocol.headerTime: '$time',
              RoloProtocol.headerNonce: nonce,
              RoloProtocol.headerPairVia: viaQr ? 'qr' : 'code',
              RoloProtocol.headerSignature: signRequest(
                secretBytes,
                method: 'POST',
                path: '/v1/pair',
                timeMs: time,
                nonce: nonce,
                body: body,
              ),
            },
          );
          if (response.status == 200) {
            final json = response.json;
            final pcId = json['id'] as String;
            final key = deriveDeviceKey(secretBytes, devices.id, nonce);
            if (json['proof'] != pairingProof(key, pcId, nonce)) {
              throw const RemoteException(
                'bad_proof',
                'The computer answered, but it could not prove it is the one '
                    'showing this code.',
              );
            }
            final computer = PairedComputer(
              id: pcId,
              name: (json['name'] as String?) ?? 'Computer',
              host: h,
              port: port,
              key: base64UrlNoPad(key),
              pairedAt: clock(),
              otherHosts: otherHosts,
            );
            devices.addComputer(computer);
            return computer;
          }
          final error = response.json['error'];
          if (error == 'clock_skew' && attempt == 0) {
            _learnOffset(h, response.json);
            continue;
          }
          throw _pairingError(error as String?);
        }
      } on RemoteException catch (e) {
        if (!e.offline) rethrow;
        lastError = e;
      }
    }
    throw lastError is RemoteException
        ? lastError
        : RemoteException(
            'offline',
            'Could not reach the computer at $host:$port. Check that both are '
                'on the same Wi-Fi and that the app is running on the computer.',
          );
  }

  static RemoteException _pairingError(String? code) => switch (code) {
    'wrong_code' => const RemoteException(
      'wrong_code',
      "That code doesn't match. Check the code shown on your computer.",
    ),
    'not_pairing' => const RemoteException(
      'not_pairing',
      'Open the app on your computer and choose Phones > "Pair a phone" first.',
    ),
    'too_many_attempts' => const RemoteException(
      'too_many_attempts',
      'Too many wrong codes. Close and reopen "Pair a phone" on your computer.',
    ),
    'clock_skew' => const RemoteException(
      'clock_skew',
      "Your phone's clock and your computer's clock are too far apart.",
    ),
    _ => RemoteException(
      code ?? 'error',
      'Pairing failed (${code ?? 'error'}).',
    ),
  };

  /// Asks a computer for its name and id without signing anything.
  Future<Map<String, Object?>> info(String host, int port) async {
    final response = await _request(
      'GET',
      Uri(scheme: 'http', host: host, port: port, path: '/v1/info'),
      const [],
    );
    return response.json;
  }

  // -------------------------------------------------------------------------
  // Commands

  Future<List<RemoteItem>> items(PairedComputer pc) async {
    final response = await _signed(pc, 'GET', '/v1/items');
    final received = clock();
    return [
      for (final json in (response['items'] as List? ?? const []))
        ?_remoteItem(json, received),
    ];
  }

  Future<RemoteItem?> startTimer(
    PairedComputer pc,
    Duration duration, {
    String title = '',
  }) async => _one(
    await _signed(pc, 'POST', '/v1/timers', {
      'seconds': duration.inSeconds,
      'title': title,
    }),
  );

  Future<RemoteItem?> addAlarm(
    PairedComputer pc, {
    required int hour,
    required int minute,
    Set<int> days = const {},
    String title = '',
  }) async => _one(
    await _signed(pc, 'POST', '/v1/alarms', {
      'hour': hour,
      'minute': minute,
      'days': days.toList()..sort(),
      'title': title,
    }),
  );

  Future<RemoteItem?> addReminder(
    PairedComputer pc, {
    required String title,
    required DateTime due,
    Repeat repeat = const Repeat.none(),
  }) async => _one(
    await _signed(pc, 'POST', '/v1/reminders', {
      'title': title,
      'due': due.toUtc().toIso8601String(),
      'repeat': repeat.toJson(),
    }),
  );

  /// pause, resume, restart, extend ({"seconds": n}), enable
  /// ({"enabled": bool}) or stop.
  Future<RemoteItem?> action(
    PairedComputer pc,
    String itemId,
    String action, [
    Map<String, Object?> body = const {},
  ]) async => _one(
    await _signed(
      pc,
      'POST',
      '/v1/items/${Uri.encodeComponent(itemId)}/$action',
      body,
    ),
  );

  Future<void> delete(PairedComputer pc, String itemId) async =>
      _signed(pc, 'DELETE', '/v1/items/${Uri.encodeComponent(itemId)}');

  /// Tells the computer to forget this phone, then forgets the computer.
  Future<void> unpair(PairedComputer pc) async {
    try {
      await _signed(pc, 'POST', '/v1/unpair', const {});
    } on RemoteException {
      // Forget it here anyway.
    }
    devices.removeComputer(pc.id);
  }

  RemoteItem? _one(Map<String, Object?> json) =>
      _remoteItem(json['item'], clock());

  static RemoteItem? _remoteItem(Object? json, DateTime received) {
    if (json is! Map) return null;
    var item = Item.fromJson(json);
    if (item == null) return null;
    final remaining = json['remainingMs'];
    if (item is TimerItem && item.isRunning && remaining is int) {
      // Re-anchor the end time on this phone's clock.
      item = TimerItem(
        id: item.id,
        title: item.title,
        createdAt: item.createdAt,
        origin: item.origin,
        duration: item.duration,
        total: item.total,
        state: item.state,
        endsAt: received.add(Duration(milliseconds: remaining)),
        remaining: item.remaining,
        finishedAt: item.finishedAt,
      );
    }
    final nextIn = json['nextFireInMs'];
    return RemoteItem(
      item,
      nextIn is int ? received.add(Duration(milliseconds: nextIn)) : null,
    );
  }

  // -------------------------------------------------------------------------
  // Transport

  Future<Map<String, Object?>> _signed(
    PairedComputer pc,
    String method,
    String path, [
    Map<String, Object?>? json,
  ]) async {
    final body = json == null ? const <int>[] : utf8.encode(jsonEncode(json));
    var computer = pc;
    var triedDiscovery = false;
    var triedSkew = false;
    while (true) {
      try {
        final response = await _sendSigned(computer, method, path, body);
        if (response.status >= 200 && response.status < 300) {
          return response.json;
        }
        final error = response.json['error'] as String?;
        if (error == 'clock_skew' && !triedSkew) {
          triedSkew = true;
          _learnOffset(computer.id, response.json);
          continue;
        }
        throw switch (error) {
          'unknown_device' => RemoteException(
            'unknown_device',
            '${computer.name} no longer knows this phone. Pair again.',
          ),
          'not_found' => const RemoteException(
            'not_found',
            'That item is no longer on the computer.',
          ),
          _ => RemoteException(
            error ?? 'error',
            (response.json['message'] as String?) ??
                'The computer refused the request (${response.status}).',
          ),
        };
      } on RemoteException catch (e) {
        if (!e.offline || triedDiscovery) rethrow;
        triedDiscovery = true;
        // The computer may have a new address. Look for it.
        final moved = await _relocate(computer);
        if (moved == null) rethrow;
        computer = moved;
      }
    }
  }

  Future<_Response> _sendSigned(
    PairedComputer pc,
    String method,
    String path,
    List<int> body,
  ) {
    final time = clock().millisecondsSinceEpoch + (_offsetMs[pc.id] ?? 0);
    final nonce = base64UrlNoPad(randomBytes(18));
    final uri = Uri.parse('http://${_hostForUri(pc.host)}:${pc.port}$path');
    return _request(
      method,
      uri,
      body,
      headers: {
        RoloProtocol.headerDevice: devices.id,
        RoloProtocol.headerTime: '$time',
        RoloProtocol.headerNonce: nonce,
        RoloProtocol.headerSignature: signRequest(
          base64UrlDecodeLoose(pc.key),
          method: method,
          path: uri.path + (uri.hasQuery ? '?${uri.query}' : ''),
          timeMs: time,
          nonce: nonce,
          body: body,
        ),
      },
      offlineName: pc.name,
    );
  }

  static String _hostForUri(String host) =>
      host.contains(':') ? '[$host]' : host;

  void _learnOffset(String key, Map<String, Object?> json) {
    final serverTime = json['serverTime'];
    if (serverTime is int) {
      _offsetMs[key] = serverTime - clock().millisecondsSinceEpoch;
    }
  }

  /// Finds [pc] at another address: its other known addresses first, then
  /// a discovery broadcast.
  Future<PairedComputer?> _relocate(PairedComputer pc) async {
    for (final host in pc.otherHosts) {
      if (host == pc.host) continue;
      try {
        final info = await this.info(host, pc.port);
        if (info['id'] == pc.id) return _moveTo(pc, host, pc.port);
      } on RemoteException {
        // Try the next one.
      }
    }
    final found = await discover();
    for (final c in found) {
      if (c.id == pc.id) return _moveTo(pc, c.host, c.port);
    }
    return null;
  }

  PairedComputer _moveTo(PairedComputer pc, String host, int port) {
    final moved = pc.copyWith(host: host, port: port);
    devices.updateComputer(moved);
    return moved;
  }

  Future<_Response> _request(
    String method,
    Uri uri,
    List<int> body, {
    Map<String, String> headers = const {},
    String? offlineName,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..idleTimeout = const Duration(seconds: 2);
    try {
      final request = await client.openUrl(method, uri).timeout(timeout);
      headers.forEach(request.headers.set);
      if (body.isNotEmpty) {
        request.headers.contentType = ContentType.json;
        request.contentLength = body.length;
        request.add(body);
      }
      final response = await request.close().timeout(timeout);
      final text = await utf8.decodeStream(response).timeout(timeout);
      Map<String, Object?> json;
      try {
        final decoded = text.isEmpty ? null : jsonDecode(text);
        json = decoded is Map<String, Object?> ? decoded : {};
      } on FormatException {
        json = {};
      }
      return _Response(response.statusCode, json);
    } on RemoteException {
      rethrow;
    } on Object {
      final who = offlineName ?? 'the computer';
      throw RemoteException(
        'offline',
        "Couldn't reach $who. Check that it's on, on the same Wi-Fi, and "
            'running the app.',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Looks for computers running Rolo on the local network.
  static Future<List<DiscoveredComputer>> discover({
    Duration wait = const Duration(milliseconds: 1500),
    int port = RoloProtocol.port,
    List<InternetAddress>? targets,
  }) async {
    final found = <String, DiscoveredComputer>{};
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      final s = socket;
      s.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = s.receive();
        if (datagram == null) return;
        try {
          final json = jsonDecode(utf8.decode(datagram.data));
          final c = DiscoveredComputer.fromJson(json, datagram.address.address);
          if (c != null) found[c.id] = c;
        } on Object {
          // Not one of ours.
        }
      });
      final message = utf8.encode(RoloProtocol.discoveryRequest);
      final addresses = targets ?? await _broadcastTargets();
      // Send a few times; UDP can drop packets.
      for (var round = 0; round < 3; round++) {
        for (final address in addresses) {
          try {
            s.send(message, address, port);
          } on Object {
            // Some networks refuse broadcasts.
          }
        }
        await Future<void>.delayed(wait ~/ 3);
      }
    } on Object {
      // No network.
    } finally {
      socket?.close();
    }
    return found.values.toList();
  }

  static Future<List<InternetAddress>> _broadcastTargets() async {
    final targets = <String>{'255.255.255.255'};
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      for (final iface in interfaces) {
        for (final address in iface.addresses) {
          if (address.isLoopback) continue;
          // Assume a /24 network, the usual home setup.
          final parts = address.address.split('.');
          if (parts.length == 4) targets.add('${parts.take(3).join('.')}.255');
        }
      }
    } on Object {
      // Just the global broadcast.
    }
    return [for (final t in targets) InternetAddress(t)];
  }
}

class _Response {
  const _Response(this.status, this.json);
  final int status;
  final Map<String, Object?> json;
}
