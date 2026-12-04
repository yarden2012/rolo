import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A JSON document on disk that is written atomically (temp file + rename)
/// and one write at a time.
class JsonFile {
  JsonFile(this.file);

  final File file;
  Future<void> _pending = Future<void>.value();

  /// Reads the document, or returns null when it is missing or unreadable.
  Future<Object?> read() async {
    try {
      if (!await file.exists()) return null;
      final text = await file.readAsString();
      if (text.trim().isEmpty) return null;
      return jsonDecode(text);
    } on Object {
      // A damaged file should not stop the app from starting. Keep a copy so
      // nothing is lost for good, then start fresh.
      try {
        await file.copy('${file.path}.damaged');
      } on Object {
        // Nothing more to do.
      }
      return null;
    }
  }

  /// Queues a write of [value]. Writes happen in order.
  Future<void> write(Object? value) {
    final text = const JsonEncoder.withIndent('  ').convert(value);
    final next = _pending.then((_) => _writeNow(text));
    _pending = next.catchError((Object _) {});
    return next;
  }

  Future<void> _writeNow(String text) async {
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(text, flush: true);
    await temp.rename(file.path);
  }

  /// Completes when every queued write is on disk.
  Future<void> flush() => _pending;
}
