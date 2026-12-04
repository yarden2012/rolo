import 'dart:math';

final Random _random = Random.secure();

/// A random id like `3f9c1a7be04d2c88`, used for items and devices.
String newId([int bytes = 8]) {
  final buffer = StringBuffer();
  for (var i = 0; i < bytes; i++) {
    buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

/// Cryptographically secure random bytes.
List<int> randomBytes(int length) =>
    List<int>.generate(length, (_) => _random.nextInt(256));

/// A stable 32-bit FNV-1a hash of [text]. Used to turn item ids into
/// notification ids, which Android needs to be ints.
int stableHash(String text) {
  var hash = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash;
}
