import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../data/item_store.dart';
import '../models/item.dart';
import '../util/format.dart';
import 'devices.dart';
import 'protocol.dart';

/// A pairing window opened from "Pair a phone" on the PC.
class PairingSession {
  PairingSession({
    required this.code,
    required this.qrKey,
    required this.expiresAt,
  });

  /// Short code for typing: 10 characters (about 50 bits).
  final String code;

  /// Long secret carried only in the QR code: 26 characters (130 bits).
  final String qrKey;
  final DateTime expiresAt;
  int failures = 0;

  static const int maxFailures = 10;
}

enum ServerState { stopped, running, failed }

/// Something a phone did on this PC, for an optional notification.
class RemoteChange {
  const RemoteChange(this.phoneName, this.description, {this.itemId});
  final String phoneName;
  final String description;
  final String? itemId;
}

/// The PC side: lets paired phones see and change this PC's items.
class RemoteServer extends ChangeNotifier {
  RemoteServer({
    required this.store,
    required this.devices,
    this.port = RoloProtocol.port,
    this.version = '1.0.0',
    DateTime Function()? clock,
    bool Function()? use24h,
  }) : clock = clock ?? DateTime.now,
       use24h = use24h ?? (() => false);

  final ItemStore store;
  final DeviceRegistry devices;
  final int port;
  final String version;
  final DateTime Function() clock;
  final bool Function() use24h;

  /// A phone changed something.
  void Function(RemoteChange change)? onChange;

  /// A phone paired.
  void Function(PairedPhone phone)? onPaired;

  /// A phone asked to stop a ringing alert.
  void Function(String itemId)? onStop;

  HttpServer? _http;
  RawDatagramSocket? _udp;
  final NonceCache _nonces = NonceCache();
  ServerState _state = ServerState.stopped;
  String? _error;
  PairingSession? _pairing;
  Timer? _pairingTimer;

  ServerState get state => _state;
  String? get error => _error;
  PairingSession? get pairing => _pairing;

  /// The port actually in use (differs from [port] only when that was 0).
  int get boundPort => _http?.port ?? port;

  Future<void> start() async {
    if (_state == ServerState.running) return;
    try {
      _http = await HttpServer.bind(InternetAddress.anyIPv4, port);
      _http!.listen(_handle, onError: (Object e) => debugPrint('HTTP: $e'));
      try {
        _udp = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          _http!.port,
          reuseAddress: true,
        );
        _udp!.listen(_onDatagram);
      } on SocketException catch (e) {
        // Discovery is a convenience; pairing by QR still works.
        debugPrint('Discovery is off: $e');
      }
      _state = ServerState.running;
      _error = null;
    } on SocketException catch (e) {
      _state = ServerState.failed;
      _error = e.osError?.errorCode == 98
          ? 'Port $port is already in use. Is the app already running?'
          : 'Could not listen on port $port: ${e.osError?.message ?? e.message}';
      await _http?.close(force: true);
      _http = null;
    }
    notifyListeners();
  }

  Future<void> stop() async {
    cancelPairing();
    await _http?.close(force: true);
    _udp?.close();
    _http = null;
    _udp = null;
    _state = ServerState.stopped;
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(stop());
    super.dispose();
  }

  /// Opens a pairing window for [ttl].
  PairingSession startPairing({Duration ttl = const Duration(minutes: 10)}) {
    _pairingTimer?.cancel();
    final session = PairingSession(
      code: newPairingCode(10),
      qrKey: newPairingCode(26),
      expiresAt: clock().add(ttl),
    );
    _pairing = session;
    _pairingTimer = Timer(ttl, cancelPairing);
    notifyListeners();
    return session;
  }

  void cancelPairing() {
    _pairingTimer?.cancel();
    _pairingTimer = null;
    if (_pairing != null) {
      _pairing = null;
      notifyListeners();
    }
  }

  /// This PC's addresses on the local network, most likely first.
  static Future<List<String>> localAddresses() async {
    final found = <(int, String)>[];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        final virtual = RegExp(
          r'^(docker|veth|br-|virbr|vmnet|vboxnet|tun|tap|wg|zt|lo)',
        ).hasMatch(name);
        for (final address in iface.addresses) {
          final a = address.address;
          if (address.isLoopback || a.startsWith('169.254.')) continue;
          var rank = 3;
          if (a.startsWith('192.168.')) {
            rank = 0;
          } else if (a.startsWith('10.')) {
            rank = 1;
          } else if (RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(a)) {
            rank = 2;
          }
          if (virtual) rank += 10;
          found.add((rank, a));
        }
      }
    } on Object {
      // No network information.
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final f in found) f.$2];
  }

  // -------------------------------------------------------------------------

  void _onDatagram(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final datagram = _udp?.receive();
    if (datagram == null) return;
    final text = utf8.decode(datagram.data, allowMalformed: true).trim();
    if (text != RoloProtocol.discoveryRequest) return;
    final reply = DiscoveredComputer(
      id: devices.id,
      name: devices.name,
      host: '',
      port: boundPort,
    ).toJson();
    _udp?.send(utf8.encode(jsonEncode(reply)), datagram.address, datagram.port);
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      final body = await _readBody(request);
      final result = await _route(request, body);
      await _reply(response, result.$1, result.$2);
    } on _HttpError catch (e) {
      await _reply(response, e.status, {
        'error': e.code,
        'message': e.message,
        ...e.extra,
      });
    } on Object catch (e, stack) {
      debugPrint('Request failed: $e\n$stack');
      await _reply(response, 500, {'error': 'internal'});
    }
  }

  static Future<List<int>> _readBody(HttpRequest request) async {
    final bytes = <int>[];
    await for (final chunk in request) {
      bytes.addAll(chunk);
      if (bytes.length > 64 * 1024) {
        throw const _HttpError(413, 'too_large', 'Request too large');
      }
    }
    return bytes;
  }

  static Future<void> _reply(
    HttpResponse response,
    int status,
    Object body,
  ) async {
    response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..headers.set('cache-control', 'no-store')
      ..write(jsonEncode(body));
    await response.close();
  }

  static String _signedPath(Uri uri) =>
      uri.path + (uri.hasQuery ? '?${uri.query}' : '');

  Future<(int, Object)> _route(HttpRequest request, List<int> body) async {
    final method = request.method.toUpperCase();
    final segments = request.uri.pathSegments;
    if (segments.isEmpty || segments.first != 'v1') {
      throw const _HttpError(404, 'not_found', 'No such endpoint');
    }
    final path = segments.skip(1).toList();

    if (method == 'GET' && path.length == 1 && path[0] == 'info') {
      return (
        200,
        {
          'app': RoloProtocol.app,
          'apiVersion': RoloProtocol.apiVersion,
          'id': devices.id,
          'name': devices.name,
          'version': version,
          'pairing': _pairing != null,
        },
      );
    }
    if (method == 'POST' && path.length == 1 && path[0] == 'pair') {
      return _pair(request, body);
    }

    final phone = _authenticate(request, body);
    final json = body.isEmpty ? const <String, Object?>{} : _decode(body);
    final now = clock();

    switch ((method, path)) {
      case ('GET', ['items']):
        return (
          200,
          {
            'items': [
              for (final item in store.items) remoteItemJson(item, now),
            ],
            'serverTime': now.millisecondsSinceEpoch,
          },
        );

      case ('POST', ['timers']):
        final seconds = _int(json, 'seconds', min: 1, max: 100 * 3600);
        final title = _title(json);
        final timer = store.startTimer(
          Duration(seconds: seconds),
          title: title,
          origin: phone.name,
        );
        _announce(phone, 'set a ${formatLength(timer.duration)} timer', timer);
        return (201, {'item': remoteItemJson(timer, now)});

      case ('POST', ['alarms']):
        final hour = _int(json, 'hour', min: 0, max: 23);
        final minute = _int(json, 'minute', min: 0, max: 59);
        final days = ((json['days'] as List?) ?? const [])
            .whereType<int>()
            .where((d) => d >= 1 && d <= 7)
            .toSet();
        final alarm = store.addAlarm(
          hour: hour,
          minute: minute,
          days: days,
          title: _title(json),
          origin: phone.name,
        );
        _announce(
          phone,
          'set an alarm for ${formatClock(hour, minute, use24h: use24h())}',
          alarm,
        );
        return (201, {'item': remoteItemJson(alarm, now)});

      case ('POST', ['reminders']):
        final due = DateTime.tryParse(json['due'] as String? ?? '');
        if (due == null) {
          throw const _HttpError(400, 'bad_request', 'A due time is needed');
        }
        final reminder = store.addReminder(
          title: _title(json),
          due: due.toLocal(),
          repeat: Repeat.fromJson(json['repeat']),
          origin: phone.name,
        );
        _announce(
          phone,
          'added a reminder: ${reminder.title.isEmpty ? 'Reminder' : reminder.title}',
          reminder,
        );
        return (201, {'item': remoteItemJson(reminder, now)});

      case ('DELETE', ['items', final id]):
        final removed = store.remove(id);
        if (removed == null) throw const _HttpError(404, 'not_found', 'Gone');
        onStop?.call(id);
        return (200, {'ok': true});

      case ('POST', ['items', final id, final action]):
        final item = store.byId(id);
        if (item == null) throw const _HttpError(404, 'not_found', 'Gone');
        switch (action) {
          case 'pause':
            store.pauseTimer(id);
          case 'resume':
            store.resumeTimer(id);
          case 'restart':
            store.restartTimer(id);
          case 'extend':
            store.extendTimer(
              id,
              Duration(seconds: _int(json, 'seconds', min: 1, max: 24 * 3600)),
            );
          case 'enable':
            store.setAlarmEnabled(id, json['enabled'] != false);
          case 'stop':
            onStop?.call(id);
          default:
            throw const _HttpError(404, 'not_found', 'Unknown action');
        }
        return (200, {'item': remoteItemJson(store.byId(id) ?? item, now)});

      case ('POST', ['unpair']):
        devices.removePhone(phone.id);
        return (200, {'ok': true});

      default:
        throw const _HttpError(404, 'not_found', 'No such endpoint');
    }
  }

  void _announce(PairedPhone phone, String description, Item item) =>
      onChange?.call(RemoteChange(phone.name, description, itemId: item.id));

  (int, Object) _pair(HttpRequest request, List<int> body) {
    final session = _pairing;
    final now = clock();
    if (session == null || now.isAfter(session.expiresAt)) {
      throw const _HttpError(
        403,
        'not_pairing',
        'Open "Pair a phone" on the PC first',
      );
    }
    if (session.failures >= PairingSession.maxFailures) {
      throw const _HttpError(
        429,
        'too_many_attempts',
        'Too many wrong codes. Start pairing again on the PC.',
      );
    }
    final time = int.tryParse(
      request.headers.value(RoloProtocol.headerTime) ?? '',
    );
    final nonce = request.headers.value(RoloProtocol.headerNonce);
    final signature = request.headers.value(RoloProtocol.headerSignature);
    final via = request.headers.value(RoloProtocol.headerPairVia);
    if (time == null ||
        nonce == null ||
        nonce.length < 16 ||
        signature == null) {
      throw const _HttpError(400, 'bad_request', 'Missing pairing headers');
    }
    _checkSkew(time, now);
    final secret = pairingSecretBytes(
      via == 'qr' ? session.qrKey : session.code,
    );
    final expected = signRequest(
      secret,
      method: 'POST',
      path: _signedPath(request.uri),
      timeMs: time,
      nonce: nonce,
      body: body,
    );
    if (!constantTimeEquals(expected, signature)) {
      session.failures++;
      throw const _HttpError(401, 'wrong_code', 'Wrong pairing code');
    }
    final json = _decode(body);
    final deviceId = json['deviceId'];
    if (deviceId is! String || deviceId.isEmpty || deviceId.length > 64) {
      throw const _HttpError(400, 'bad_request', 'Missing device id');
    }
    var name = (json['deviceName'] as String? ?? '').trim();
    if (name.isEmpty) name = 'Phone';
    if (name.length > 60) name = name.substring(0, 60);
    final key = deriveDeviceKey(secret, deviceId, nonce);
    final phone = PairedPhone(
      id: deviceId,
      name: name,
      key: base64UrlNoPad(key),
      pairedAt: now,
      lastSeen: now,
    );
    devices.addPhone(phone);
    cancelPairing();
    onPaired?.call(phone);
    return (
      200,
      {
        'id': devices.id,
        'name': devices.name,
        'apiVersion': RoloProtocol.apiVersion,
        'proof': pairingProof(key, devices.id, nonce),
      },
    );
  }

  void _checkSkew(int timeMs, DateTime now) {
    final skew = (now.millisecondsSinceEpoch - timeMs).abs();
    if (skew > RoloProtocol.maxClockSkew.inMilliseconds) {
      throw _HttpError(
        401,
        'clock_skew',
        'The clocks are too far apart',
        extra: {'serverTime': now.millisecondsSinceEpoch},
      );
    }
  }

  PairedPhone _authenticate(HttpRequest request, List<int> body) {
    final headers = request.headers;
    final deviceId = headers.value(RoloProtocol.headerDevice);
    final time = int.tryParse(headers.value(RoloProtocol.headerTime) ?? '');
    final nonce = headers.value(RoloProtocol.headerNonce);
    final signature = headers.value(RoloProtocol.headerSignature);
    if (deviceId == null ||
        time == null ||
        nonce == null ||
        signature == null) {
      throw const _HttpError(401, 'unsigned', 'Request is not signed');
    }
    final phone = devices.phone(deviceId);
    if (phone == null) {
      throw const _HttpError(
        401,
        'unknown_device',
        'This phone is not paired with this PC',
      );
    }
    final now = clock();
    _checkSkew(time, now);
    final expected = signRequest(
      base64UrlDecodeLoose(phone.key),
      method: request.method,
      path: _signedPath(request.uri),
      timeMs: time,
      nonce: nonce,
      body: body,
    );
    if (!constantTimeEquals(expected, signature)) {
      throw const _HttpError(401, 'bad_signature', 'Bad signature');
    }
    if (!_nonces.use('$deviceId:$nonce', now)) {
      throw const _HttpError(401, 'replayed', 'Request was already used');
    }
    devices.touchPhone(deviceId, now);
    return phone;
  }

  static Map<String, Object?> _decode(List<int> body) {
    try {
      final json = jsonDecode(utf8.decode(body));
      if (json is Map<String, Object?>) return json;
    } on Object {
      // Fall through.
    }
    throw const _HttpError(400, 'bad_request', 'Body must be a JSON object');
  }

  static int _int(
    Map<String, Object?> json,
    String key, {
    required int min,
    required int max,
  }) {
    final value = json[key];
    if (value is num && value == value.roundToDouble()) {
      final i = value.toInt();
      if (i >= min && i <= max) return i;
    }
    throw _HttpError(400, 'bad_request', '"$key" must be $min to $max');
  }

  static String _title(Map<String, Object?> json) {
    final title = (json['title'] as String? ?? '').trim();
    return title.length > 200 ? title.substring(0, 200) : title;
  }
}

/// An item as a phone sees it: the stored fields plus live values computed
/// on the PC, so differences between the two clocks do not matter.
Map<String, Object?> remoteItemJson(Item item, DateTime now) {
  final next = item.nextFire(now);
  return {
    ...item.toJson(),
    if (next != null) 'nextFireInMs': next.difference(now).inMilliseconds,
    if (item is TimerItem) 'remainingMs': item.remainingAt(now).inMilliseconds,
  };
}

class _HttpError implements Exception {
  const _HttpError(
    this.status,
    this.code,
    this.message, {
    this.extra = const {},
  });
  final int status;
  final String code;
  final String message;
  final Map<String, Object?> extra;
}
