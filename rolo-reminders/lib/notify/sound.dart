import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Plays alert sounds on Linux. (On Android the notification itself rings.)
class AlertSound {
  AlertSound({this.maxRing = const Duration(minutes: 5)});

  /// A ringing alarm or timer stops by itself after this long.
  final Duration maxRing;

  AudioPlayer? _loop;
  AudioPlayer? _once;
  Timer? _limit;
  String? _ringingFor;

  /// The item whose sound is looping, if any.
  String? get ringingFor => _ringingFor;

  /// Loops [asset] (a path under assets/) until [stop] or [maxRing].
  Future<void> ring(String itemId, String asset) async {
    await stop();
    _ringingFor = itemId;
    try {
      final player = _loop ??= AudioPlayer();
      await player.setReleaseMode(ReleaseMode.loop);
      await player.play(AssetSource(asset), volume: 1);
      _limit = Timer(maxRing, stop);
    } on Object catch (error) {
      debugPrint('Could not play $asset: $error');
    }
  }

  /// Plays [asset] once.
  Future<void> chime(String asset) async {
    try {
      final player = _once ??= AudioPlayer();
      await player.setReleaseMode(ReleaseMode.stop);
      await player.play(AssetSource(asset), volume: 1);
    } on Object catch (error) {
      debugPrint('Could not play $asset: $error');
    }
  }

  /// Stops the loop, or only if it is ringing for [itemId] when given.
  Future<void> stop([String? itemId]) async {
    if (itemId != null && itemId != _ringingFor) return;
    _limit?.cancel();
    _limit = null;
    _ringingFor = null;
    try {
      await _loop?.stop();
    } on Object {
      // Already stopped.
    }
  }

  void dispose() {
    _limit?.cancel();
    _loop?.dispose();
    _once?.dispose();
  }
}
