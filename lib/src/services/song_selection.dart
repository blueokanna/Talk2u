import 'dart:math';

import 'package:talk2u/src/lexicon/companion_lexicon.dart';
import 'package:talk2u/src/lexicon/song_score.dart';
import 'package:talk2u/src/services/music_catalog.dart';
import 'package:talk2u/src/services/recording_library.dart';
import 'package:talk2u/src/services/songbook.dart';

typedef SongSelection = ({SongEntry song, List<SongEntry> queue});

Future<SongSelection?> selectSong(
  CompanionPerformance request, {
  required Songbook book,
  required RecordingLibrary library,
  required MusicCatalog catalog,
  SongSelection? previous,
  Random? random,
}) async {
  final selected = request.selected;
  if (selected != null) return (song: selected, queue: const <SongEntry>[]);
  final last = previous?.song;
  if (request == CompanionPerformance.replay) {
    if (last is! RecordedTrack ||
        library.tracks.any((track) => track.id == last.id)) {
      return previous;
    }
    return null;
  }
  final query = request.title;
  bool rotate(String artist) =>
      query == null ||
      recordingQuery(query).title.isEmpty ||
      artistKey(query) == artistKey(artist);
  if (query == null && previous != null && previous.queue.isNotEmpty) {
    final available = library.tracks.map((t) => t.id).toSet();
    final queue = previous.queue
        .where((t) => t is! RecordedTrack || available.contains(t.id))
        .toList();
    if (queue.isNotEmpty) {
      return (
        song: queue[(queue.indexOf(previous.song) + 1) % queue.length],
        queue: queue,
      );
    }
  }
  SongSelection shuffled<T extends SongEntry>(
    List<T> matches,
    bool Function(T) wasLast,
  ) {
    final queue = matches.toList()..shuffle(random);
    if (queue.length > 1 && wasLast(queue.first)) queue.add(queue.removeAt(0));
    return (song: queue.first, queue: queue);
  }

  final local = library.matching(query);
  if (local.isNotEmpty) {
    if (rotate(local.first.artist)) {
      return shuffled(local, (t) => last is RecordedTrack && t.id == last.id);
    }
    return (song: local.first, queue: const <SongEntry>[]);
  }
  final score = query == null
      ? book.next(last is SongScore ? last : null)
      : book.named(query);
  if (score != null) return (song: score, queue: const <SongEntry>[]);
  final queue = query == null
      ? await catalog.popular()
      : await catalog.search(query);
  if (queue.isEmpty) return null;
  if (rotate(queue.first.requestedArtist ?? queue.first.artist)) {
    return shuffled(
      queue,
      (t) =>
          last is CatalogTrack &&
          t.id == last.id &&
          t.gdSource == last.gdSource,
    );
  }
  return (song: queue.first, queue: const <SongEntry>[]);
}

/// Keep the queue and the caption tied to the track the player actually starts.
Future<void> playCatalogSelection(
  SongSelection selection, {
  required bool replay,
  required MusicCatalog catalog,
  required bool Function() current,
  required Future<void> Function(CatalogTrack, Uri, void Function()) play,
  required void Function(SongSelection) started,
}) async {
  final first = selection.song as CatalogTrack;
  final queue = selection.queue.whereType<CatalogTrack>().toList();
  final index = queue.indexOf(first);
  final candidates = [
    first,
    if (!replay && index >= 0) ...queue.skip(index + 1),
    if (!replay && index > 0) ...queue.take(index),
  ];
  Object? failure;
  Future<bool> attempt(CatalogTrack track, List<CatalogTrack> tracks) async {
    if (!current()) return true;
    var playing = false;
    Uri? attemptedUrl;
    for (var attempt = 0; attempt < 2 && current(); attempt++) {
      try {
        final url = await catalog.playbackUrl(track);
        if (!current()) return true;
        if (url == attemptedUrl) break;
        attemptedUrl = url;
        await play(track, url, () {
          if (!current()) return;
          playing = true;
          started((song: track, queue: tracks));
        });
        return playing || !current();
      } on Exception catch (error) {
        if (playing) rethrow;
        failure = error;
        // Only a GD audio URL that reached the player can need refreshing.
        if (attemptedUrl == null || track.gdSource == null) break;
      }
    }
    return !current();
  }

  for (final track in candidates.take(3)) {
    if (await attempt(track, queue)) return;
    queue.remove(track);
  }
  if (first.gdSource != null && current()) {
    final anyByArtist = !replay && selection.queue.isNotEmpty;
    final artist = first.requestedArtist ?? first.artist.split(' / ').first;
    final previews = await catalog.searchPreviews(
      anyByArtist ? 'music by $artist' : '${first.name} by $artist',
      literalTitleFallback: false,
    );
    for (final track in previews.take(3)) {
      final nextQueue = anyByArtist
          ? previews
          : [...selection.queue.whereType<CatalogTrack>()];
      if (replay && index >= 0) nextQueue[index] = track;
      if (await attempt(track, nextQueue)) return;
    }
  }
  if (current()) throw failure ?? const FormatException('No playable track');
}
