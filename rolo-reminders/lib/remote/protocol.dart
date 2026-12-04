import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../util/ids.dart';

/// The local-network protocol between a phone and a PC.
///
/// * The PC listens on TCP [port] for HTTP and on UDP [port] for discovery.
/// * Pairing: the PC shows a one-time secret (in a QR code, and a shorter
///   code to type). The phone proves it knows the secret by signing its
///   pairing request with it; nothing secret is sent. Both sides then derive
///   the same per-phone key from the secret and a nonce.
/// * Every later request is signed with that key (HMAC-SHA256 over the
///   method, path, time, a nonce and the body hash). The PC rejects unknown
///   phones, bad signatures, stale times and repeated nonces.
abstract final class RoloProtocol {
  static const int port = 47823;
  static const int apiVersion = 1;
  static const String app = 'rolo-reminders';
  static const String discoveryRequest = 'ROLO-DISCOVER-1';

  /// How far apart the phone's and the PC's clocks may be.
  static const Duration maxClockSkew = Duration(minutes: 5);

  static const String headerDevice = 'x-rolo-device';
  static const String headerTime = 'x-rolo-time';
  static const String headerNonce = 'x-rolo-nonce';
  static const String headerSignature = 'x-rolo-signature';
  static const String headerPairVia = 'x-rolo-pair-via';
}

/// Crockford base32, without letters that look like digits.
const String _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

/// A random code of [length] characters from an unambiguous alphabet.
String newPairingCode([int length = 10]) {
  final bytes = randomBytes(length);
  return String.fromCharCodes(bytes.map((b) => _alphabet.codeUnitAt(b & 31)));
}

/// Shows a code in groups of five: "K7QFM-2XA9P".
String formatPairingCode(String code) {
  final buffer = StringBuffer();
  for (var i = 0; i < code.length; i++) {
    if (i > 0 && i % 5 == 0) buffer.write('-');
    buffer.write(code[i]);
  }
  return buffer.toString();
}

/// Reads a typed code leniently: any case, dashes and spaces ignored, and
/// O, I and L read as 0, 1 and 1.
String normalizePairingCode(String input) => input
    .toUpperCase()
    .replaceAll(RegExp(r'[\s\-_]'), '')
    .replaceAll('O', '0')
    .replaceAll(RegExp('[IL]'), '1');

String base64UrlNoPad(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

List<int> base64UrlDecodeLoose(String text) =>
    base64Url.decode(base64Url.normalize(text));

/// The string a request signature covers.
String canonicalRequest({
  required String method,
  required String path,
  required int timeMs,
  required String nonce,
  required List<int> body,
}) =>
    'ROLO1\n${method.toUpperCase()}\n$path\n$timeMs\n$nonce\n'
    '${sha256.convert(body)}';

String signRequest(
  List<int> key, {
  required String method,
  required String path,
  required int timeMs,
  required String nonce,
  required List<int> body,
}) {
  final mac = Hmac(sha256, key).convert(
    utf8.encode(
      canonicalRequest(
        method: method,
        path: path,
        timeMs: timeMs,
        nonce: nonce,
        body: body,
      ),
    ),
  );
  return base64UrlNoPad(mac.bytes);
}

/// Compares in constant time, so timing does not leak the signature.
bool constantTimeEquals(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}

/// The secret bytes behind a pairing code or QR key.
List<int> pairingSecretBytes(String secret) => utf8.encode('rolo-pair:$secret');

/// The per-phone key both sides derive after pairing.
List<int> deriveDeviceKey(
  List<int> pairingSecret,
  String deviceId,
  String nonce,
) => Hmac(
  sha256,
  pairingSecret,
).convert(utf8.encode('rolo-device-key|$deviceId|$nonce')).bytes;

/// The PC's proof that it derived the same key.
String pairingProof(List<int> deviceKey, String pcId, String nonce) =>
    base64UrlNoPad(
      Hmac(
        sha256,
        deviceKey,
      ).convert(utf8.encode('rolo-pair-ok|$pcId|$nonce')).bytes,
    );

/// What a pairing QR code holds.
class PairingInvite {
  const PairingInvite({
    required this.host,
    required this.port,
    required this.pcId,
    required this.pcName,
    required this.key,
    this.otherHosts = const [],
  });

  final String host;
  final int port;
  final String pcId;
  final String pcName;

  /// The long secret only the QR code carries.
  final String key;

  /// More addresses the PC has, tried if [host] is not reachable.
  final List<String> otherHosts;

  Uri toUri() => Uri(
    scheme: 'rolo',
    host: 'pair',
    queryParameters: {
      'h': host,
      'p': '$port',
      'id': pcId,
      'n': pcName,
      'k': key,
      if (otherHosts.isNotEmpty) 'a': otherHosts.join(','),
    },
  );

  static PairingInvite? parse(String text) {
    final uri = Uri.tryParse(text.trim());
    if (uri == null || uri.scheme != 'rolo' || uri.host != 'pair') return null;
    final q = uri.queryParameters;
    final host = q['h'];
    final port = int.tryParse(q['p'] ?? '');
    final id = q['id'];
    final key = q['k'];
    if (host == null || port == null || id == null || key == null) {
      return null;
    }
    return PairingInvite(
      host: host,
      port: port,
      pcId: id,
      pcName: q['n'] ?? 'Computer',
      key: key,
      otherHosts: (q['a'] ?? '').split(',').where((s) => s.isNotEmpty).toList(),
    );
  }
}

/// A computer that answered a discovery broadcast.
class DiscoveredComputer {
  const DiscoveredComputer({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
  });

  final String id;
  final String name;
  final String host;
  final int port;

  Map<String, Object?> toJson() => {
    'app': RoloProtocol.app,
    'apiVersion': RoloProtocol.apiVersion,
    'id': id,
    'name': name,
    'port': port,
  };

  static DiscoveredComputer? fromJson(Object? json, String host) {
    if (json is! Map || json['app'] != RoloProtocol.app) return null;
    final id = json['id'];
    final port = json['port'];
    if (id is! String || port is! int) return null;
    return DiscoveredComputer(
      id: id,
      name: (json['name'] as String?) ?? 'Computer',
      host: host,
      port: port,
    );
  }
}

/// Remembers recent nonces so a captured request cannot be replayed.
class NonceCache {
  NonceCache({this.lifetime = const Duration(minutes: 11)});

  final Duration lifetime;
  final Map<String, DateTime> _seen = {};

  /// Records [nonce]; false if it was already used.
  bool use(String nonce, DateTime now) {
    _seen.removeWhere((_, at) => now.difference(at) > lifetime);
    if (_seen.containsKey(nonce)) return false;
    _seen[nonce] = now;
    return true;
  }
}
