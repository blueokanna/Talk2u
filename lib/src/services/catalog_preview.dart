import 'dart:async';

import 'package:audioplayers/audioplayers.dart';

/// Each audition owns its preparation and completion events. A late network
/// response cannot start playback after the user leaves or chooses another song.
class CatalogPreview {
  CatalogPreview({AudioPlayer? player}) : _player = player ?? AudioPlayer();
  final AudioPlayer _player;
  final _ended = Completer<void>();
  Future<void>? _closing;

  Future<void> play(
    Uri url,
    Duration fullDuration,
    void Function() started,
  ) async {
    final subscription = _player.onPlayerComplete.listen(
      (_) => _finish(),
      onError: (Object error, StackTrace stack) {
        if (!_ended.isCompleted) _ended.completeError(error, stack);
      },
    );
    Future<void> start() async {
      await _player
          .setSource(UrlSource(url.toString()))
          .timeout(const Duration(seconds: 20));
      if (_ended.isCompleted) return;
      final duration = await _player.getDuration();
      if (_ended.isCompleted) return;
      // Allow encoder padding and player rounding, including on short songs.
      final toleranceMs = (fullDuration.inMilliseconds ~/ 100).clamp(1, 1500);
      if (fullDuration <= Duration.zero ||
          duration == null ||
          (duration - fullDuration).inMilliseconds.abs() > toleranceMs) {
        throw const FormatException(
          'Media duration differs from the full recording',
        );
      }
      await _player.resume();
      if (!_ended.isCompleted) started();
      await _ended.future;
    }

    try {
      await Future.any([_ended.future, start()]);
    } finally {
      await subscription.cancel();
      await close();
    }
  }

  void _finish() {
    if (!_ended.isCompleted) _ended.complete();
  }

  Future<void> close() {
    _finish();
    return _closing ??= _player.dispose();
  }
}
