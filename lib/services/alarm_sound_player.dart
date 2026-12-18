import 'dart:async';

import 'package:audioplayers/audioplayers.dart';

class AlarmSoundPlayer {
  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<void>? _completionSubscription;
  Completer<void>? _completion;
  int _playbackRequestId = 0;

  Future<void> playAlarm({
    String assetPath = 'sounds/alarm.mp3',
    int repeatCount = 1,
  }) async {
    if (repeatCount < 1) {
      throw ArgumentError.value(repeatCount, 'repeatCount', 'Must be positive');
    }

    final requestId = ++_playbackRequestId;
    await _interruptCurrentPlayback();

    for (var i = 0; i < repeatCount; i++) {
      if (requestId != _playbackRequestId) return;

      final completion = Completer<void>();
      final subscription = _player.onPlayerComplete.listen(
        (_) {
          if (!completion.isCompleted) completion.complete();
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!completion.isCompleted) {
            completion.completeError(error, stackTrace);
          }
        },
      );
      _completion = completion;
      _completionSubscription = subscription;

      try {
        await _player.play(AssetSource(assetPath));
        await completion.future;
      } finally {
        if (identical(_completion, completion)) _completion = null;
        if (identical(_completionSubscription, subscription)) {
          _completionSubscription = null;
        }
        await subscription.cancel();
      }
    }
  }

  Future<void> stop() async {
    _playbackRequestId++;
    await _interruptCurrentPlayback();
  }

  Future<void> _interruptCurrentPlayback() async {
    final completion = _completion;
    if (completion != null && !completion.isCompleted) completion.complete();

    final subscription = _completionSubscription;
    _completion = null;
    _completionSubscription = null;
    if (subscription != null) await subscription.cancel();

    await _player.stop();
  }

  Future<void> dispose() async {
    await stop();
    await _player.dispose();
  }
}
