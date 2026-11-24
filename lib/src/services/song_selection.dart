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
  final next = request == CompanionPerformance.next;
  bool rotate(String artist) =>
      query == null ||
      recordingQuery(query).title.isEmpty ||
      artistKey(query) == artistKey(artist);
  if (next && previous != null && previous.queue.isNotEmpty) {
    final available = library.tracks.map((t) => t.id).toSet();
    final queue = previous.queue
        .where((t) => t is! RecordedTrack || available.contains(t.id))
        .toList();
    final index = queue.indexOf(previous.song);
    for (var offset = 1; offset <= queue.length; offset++) {
      final candidate = queue[(index + offset) % queue.length];
      if (candidate == last) continue;
      if (candidate is CatalogTrack &&
          last is CatalogTrack &&
          candidate.sameSongAs(last)) {
        continue;
      }
      return (song: candidate, queue: queue);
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

  final local = library
      .matching(query)
      .where((track) => !next || last is! RecordedTrack || track.id != last.id)
      .toList();
  if (local.isNotEmpty) {
    if (rotate(local.first.artist)) {
      return shuffled(local, (t) => last is RecordedTrack && t.id == last.id);
    }
    return (song: local.first, queue: const <SongEntry>[]);
  }
  if (request.kind == PerformanceKind.song || next && last is SongScore) {
    final score = query == null
        ? book.next(last is SongScore ? last : null)
        : book.named(query);
    if (score != null) return (song: score, queue: const <SongEntry>[]);
  }
  if (next && last is CatalogTrack) {
    final artist = last.requestedArtist ?? last.artist.split(' / ').first;
    final related = (await catalog.search(
      'music by $artist',
    )).where((track) => !track.sameSongAs(last)).toList();
    if (related.isNotEmpty) return shuffled(related, (_) => false);
  }
  final results = query == null
      ? await catalog.popular()
      : await catalog.search(query);
  final queue = next && last is CatalogTrack
      ? results.where((track) => !track.sameSongAs(last)).toList()
      : results;
  if (queue.isEmpty) return null;
  if (rotate(queue.first.requestedArtist ?? queue.first.artist)) {
    return shuffled(queue, (t) => last is CatalogTrack && t.id == last.id);
  }
  return (song: queue.first, queue: queue);
}

/// Keep the queue and the caption tied to the track the player actually starts.
Future<void> playCatalogSelection(
  SongSelection selection, {
  required bool replay,
  CatalogTrack? exclude,
  required MusicCatalog catalog,
  required bool Function() current,
  required Future<void> Function(CatalogTrack, Uri, Duration, void Function())
  play,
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
    Duration? duration;
    for (var attempt = 0; attempt < 2 && current(); attempt++) {
      try {
        duration ??= await catalog.duration(track);
        if (!current()) return true;
        final url = await catalog.playbackUrl(track, failedUrl: attemptedUrl);
        if (!current()) return true;
        attemptedUrl = url;
        await play(track, url, duration, () {
          if (!current()) return;
          playing = true;
          started((song: track, queue: tracks));
        });
        return playing || !current();
      } on Exception catch (error) {
        if (playing) rethrow;
        failure = error;
        // Only a GD audio URL that reached the player can need refreshing.
        if (attemptedUrl == null) break;
      }
    }
    return !current();
  }

  for (final track in candidates) {
    if (exclude != null && track.sameSongAs(exclude)) continue;
    if (await attempt(track, queue)) return;
    queue.remove(track);
  }
  if (current()) throw failure ?? const FormatException('No playable track');
}
