import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';
import 'package:talk2u/src/lexicon/song_score.dart';

/// One local songbook per installation. Only scores are persisted. A page
/// keeps its own playback history so replay and next also work during calls.
class Songbook {
  Songbook({Future<Directory> Function()? directory, Random? random})
    : _directory = directory ?? getApplicationSupportDirectory,
      _random = random ?? Random();

  static final instance = Songbook();

  final Future<Directory> Function() _directory;
  final Random _random;
  final _custom = <SongScore>[];
  Future<void>? _loading;
  Future<void> _write = Future.value();
  bool _loaded = false;
  List<SongScore> get songs => [...builtInSongs, ..._custom];
  bool get full => _custom.length >= 64;

  Future<File> _file() async =>
      File('${(await _directory()).path}/companion-songs.json');

  Future<void> load() async {
    if (_loaded) return;
    final loading = _loading ??= _read();
    try {
      await loading;
    } finally {
      if (identical(loading, _loading)) _loading = null;
    }
  }

  Future<void> _read() async {
    final file = await _file();
    if (await file.exists()) {
      if (await file.length() > 512 * 1024) {
        throw const FormatException('Songbook is too large');
      }
      final list = jsonDecode(await file.readAsString());
      if (list is! List || list.length > 64) {
        throw const FormatException('Invalid songbook');
      }
      final entries = <SongScore>[];
      for (final row in list) {
        if (row case {
          'title': final String title,
          'notes': final String notes,
        }) {
          final score = _customScore(title, notes);
          if ([...builtInSongs, ...entries].any((s) => s.matches(title))) {
            throw const FormatException('Duplicate entry');
          }
          entries.add(score);
        } else {
          throw const FormatException('Invalid songbook entry');
        }
      }
      _custom.addAll(entries);
    }
    _loaded = true;
  }

  SongScore? named(String name) {
    for (final song in songs) {
      if (song.matches(name)) return song;
    }
    return null;
  }

  SongScore next(SongScore? previous, {bool repeat = false}) {
    final all = songs;
    final last = all.indexOf(previous ?? all.first);
    if (previous == null || last < 0) return all[_random.nextInt(all.length)];
    return repeat ? all[last] : all[(last + 1) % all.length];
  }

  static SongScore _customScore(String title, String notes) {
    final name = title.trim();
    if (name.length > 64 ||
        songNameKey(name).isEmpty ||
        RegExp(r'[\x00-\x1f]').hasMatch(name)) {
      throw const FormatException('Invalid song title');
    }
    parseSongScore(notes, 450);
    return SongScore(name, name, 450, notes.trim());
  }

  Future<SongScore> add(String title, String notes) async {
    final entry = _customScore(title, notes);
    await _update(() {
      if (named(title) != null) {
        throw const FormatException('Duplicate song title');
      }
      if (full) throw const FormatException('Songbook is full');
      return [..._custom, entry];
    });
    return entry;
  }

  Future<void> remove(SongScore song) =>
      _update(() => [..._custom]..remove(song));

  Future<void> _update(List<SongScore> Function() change) {
    final pending = _write.then((_) async {
      await load();
      final updated = change();
      final file = await _file();
      await file.parent.create(recursive: true);
      final staging = File('${file.path}.tmp');
      await staging.writeAsString(
        jsonEncode([
          for (final song in updated)
            {'title': song.zh, 'notes': song.notation},
        ]),
        flush: true,
      );
      await staging.rename(file.path);
      _custom
        ..clear()
        ..addAll(updated);
    });
    _write = pending.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return pending;
  }
}
