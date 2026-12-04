import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:talk2u/src/lexicon/companion_lexicon.dart';
import 'package:talk2u/src/lexicon/song_score.dart';

class RecordedTrack implements SongEntry {
  const RecordedTrack(this.id, this.name, this.artist);
  final String id, name, artist;
  @override
  String title(String language) => artist.isEmpty ? name : '$name · $artist';

  factory RecordedTrack.fromMap(Map<dynamic, dynamic> row) => RecordedTrack(
    row['id'] as String,
    row['title'] as String,
    row['artist'] as String,
  );
}

class RecordingLibrary {
  RecordingLibrary({
    MethodChannel channel = const MethodChannel('talk2u/recordings'),
    bool? supported,
  }) : _channel = channel,
       supported =
           supported ??
           (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);
  static final instance = RecordingLibrary();
  final MethodChannel _channel;
  final bool supported;
  List<RecordedTrack> tracks = const [];
  Future<void>? _loading;
  bool _loaded = false;

  Future<void> load() async {
    if (!supported || _loaded) return;
    final pending = _loading ??= _refresh();
    try {
      await pending;
    } finally {
      if (identical(_loading, pending)) _loading = null;
    }
  }

  Future<void> _refresh() async {
    final rows = await _channel.invokeListMethod<dynamic>('list') ?? [];
    tracks = [for (final row in rows) RecordedTrack.fromMap(row as Map)];
    _loaded = true;
  }

  Future<RecordedTrack?> import() async {
    await load();
    final row = await _channel.invokeMapMethod<dynamic, dynamic>('import');
    if (row == null) return null;
    final song = RecordedTrack.fromMap(row);
    tracks = [song, ...tracks.where((t) => t.id != song.id)];
    return song;
  }

  Future<void> remove(RecordedTrack song) async {
    await _channel.invokeMethod<void>('remove', {'id': song.id});
    tracks = tracks.where((t) => t.id != song.id).toList();
  }

  Future<({String path, Uint8List envelope})> source(
    RecordedTrack track,
  ) async {
    final response = await _channel.invokeMapMethod<dynamic, dynamic>(
      'source',
      {'id': track.id},
    );
    if (response case {
      'path': final String path,
      'envelope': final Uint8List levels,
    } when levels.isNotEmpty) {
      return (path: path, envelope: levels);
    }
    throw const FormatException('Recording is unavailable');
  }

  Future<void> openMusic(String query) {
    final request = recordingQuery(query);
    final artist = artistKey(request.artist) == 'theweeknd'
        ? 'The Weeknd'
        : request.artist;
    return _channel.invokeMethod('openMusic', {
      'query': '${request.title} $artist'.trim(),
      'title': request.title,
      'artist': artist,
    });
  }

  Future<void> openTrack(Uri store) =>
      _channel.invokeMethod('openTrack', {'url': store.toString()});

  List<RecordedTrack> matching(String? query) {
    var matches = tracks;
    if (query != null) {
      final exact = tracks
          .where((t) => songNameKey(t.name) == songNameKey(query))
          .toList();
      final request = recordingQuery(query);
      final title = songNameKey(request.title);
      final artist = artistKey(request.artist);
      bool byArtist(RecordedTrack track) =>
          artist.isEmpty || artistKey(track.artist) == artist;
      matches = exact.isNotEmpty
          ? exact
          : tracks
                .where(
                  (t) =>
                      byArtist(t) &&
                      (title.isEmpty || songNameKey(t.name) == title),
                )
                .toList();
      if (matches.isEmpty && title.isNotEmpty) {
        matches = tracks
            .where(
              (t) =>
                  byArtist(t) &&
                  recordingTitleAlias(t.name) ==
                      recordingTitleAlias(request.title),
            )
            .toList();
      }
      if (matches.isEmpty && artist.isEmpty) {
        matches = tracks
            .where((t) => artistKey(t.artist) == artistKey(query))
            .toList();
      }
    }
    return matches;
  }
}
