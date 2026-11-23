import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:talk2u/src/lexicon/companion_lexicon.dart';
import 'package:talk2u/src/lexicon/song_score.dart';

class CatalogTrack implements SongEntry {
  const CatalogTrack(
    this.id,
    this.name,
    this.artist,
    this.preview,
    this.store, {
    this.gdSource,
    this.requestedArtist,
  });
  final int id;
  final String name, artist;
  final Uri preview, store;
  final String? gdSource;
  final String? requestedArtist;

  @override
  String title(String language) => '$name · $artist';
}

/// Only search metadata is read here. Audio previews are streamed by the player.
class MusicCatalog {
  MusicCatalog({Future<Object?> Function(Uri)? fetch})
    : _fetch = fetch ?? _read;
  static final instance = MusicCatalog();
  final Future<Object?> Function(Uri) _fetch;
  static const _gdHosts = ['music-api.gdstudio.xyz', 'music.gdstudio.org'];

  static Future<Object?> _read(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    Future<Object?> read() async {
      final response = await (await client.getUrl(uri)).close();
      if (response.statusCode != 200) {
        throw HttpException('Catalog HTTP ${response.statusCode}');
      }
      final bytes = <int>[];
      await for (final chunk in response) {
        if (bytes.length + chunk.length > 512 * 1024) {
          throw const FormatException('Catalog response too large');
        }
        bytes.addAll(chunk);
      }
      return jsonDecode(utf8.decode(bytes));
    }

    try {
      return await read().timeout(const Duration(seconds: 9));
    } finally {
      client.close(force: true);
    }
  }

  static List<CatalogTrack> _tracks(Object? json) {
    if (json is! Map || json['results'] is! List) {
      throw const FormatException('Missing catalog results');
    }
    final seen = <int>{};
    final tracks = <CatalogTrack>[];
    for (final row in json['results'] as List) {
      if (row case {
        'kind': 'song',
        'trackId': final int id,
        'trackName': final String title,
        'artistName': final String artist,
        'previewUrl': final String audio,
        'trackViewUrl': final String page,
      }) {
        final preview = Uri.tryParse(audio), store = Uri.tryParse(page);
        if (preview?.scheme == 'https' &&
            preview!.host.endsWith('.itunes.apple.com') &&
            store?.scheme == 'https' &&
            store!.host == 'music.apple.com' &&
            seen.add(id)) {
          tracks.add(CatalogTrack(id, title, artist, preview, store));
        }
      }
    }
    return tracks;
  }

  Future<List<CatalogTrack>> search(String query) async {
    final request = recordingQuery(query);
    final artist = artistKey(request.artist) == 'theweeknd'
        ? 'The Weeknd'
        : request.artist;
    final title = artistKey(request.title) == 'theweeknd'
        ? 'The Weeknd'
        : request.title;
    final term = '$title $artist'.trim();
    for (final host in _gdHosts) {
      try {
        final rows = await _fetch(
          Uri.https(host, '/api.php', {
            'types': 'search',
            'source': 'netease',
            'name': term,
            'count': '12',
            'pages': '1',
          }),
        );
        if (rows is! List) continue;
        final tracks = <int, CatalogTrack>{};
        for (final row in rows.whereType<Map>()) {
          final id = int.tryParse('${row['id']}');
          final name = row['name'], artists = row['artist'];
          if (id == null ||
              id <= 0 ||
              name is! String ||
              artists is! List ||
              row['source'] != 'netease') {
            continue;
          }
          final names = artists.whereType<String>().toList();
          bool includes(String value) =>
              names.any((s) => artistKey(s) == artistKey(value));
          if (artist.isNotEmpty && !includes(artist)) continue;
          if (title.isNotEmpty &&
              recordingTitleAlias(title) != songNameKey(name) &&
              !(artist.isEmpty && includes(title))) {
            continue;
          }
          final page = Uri.https('music.163.com', '/song', {'id': '$id'});
          tracks[id] = CatalogTrack(
            id,
            name,
            names.join(' / '),
            page,
            page,
            gdSource: 'netease',
            requestedArtist: artist.isNotEmpty
                ? artist
                : includes(title)
                ? title
                : null,
          );
        }
        if (tracks.isNotEmpty) return tracks.values.toList();
      } on Exception {
        continue;
      }
    }
    return searchPreviews(query);
  }

  Future<List<CatalogTrack>> searchPreviews(
    String query, {
    bool literalTitleFallback = true,
  }) async {
    final request = recordingQuery(query);
    final artist = artistKey(request.artist) == 'theweeknd'
        ? 'The Weeknd'
        : request.artist;
    final title = artistKey(request.title) == 'theweeknd'
        ? 'The Weeknd'
        : request.title;
    Future<List<CatalogTrack>> lookup(String term) async => _tracks(
      await _fetch(
        Uri.https('itunes.apple.com', '/search', {
          'term': term,
          'media': 'music',
          'entity': 'song',
          'limit': '20',
        }),
      ),
    );
    final results = await lookup('$title $artist'.trim());
    final titleKey = songNameKey(title);
    List<CatalogTrack> select(List<CatalogTrack> rows, String key) =>
        rows.where((track) {
          final artistMatches =
              artist.isEmpty || artistKey(track.artist) == artistKey(artist);
          return artistMatches &&
              (key.isEmpty ||
                  songNameKey(track.name) == key ||
                  artist.isEmpty &&
                      artistKey(track.artist) == artistKey(title));
        }).toList();
    final exact = select(results, titleKey);
    if (exact.isNotEmpty) return exact;
    if (titleKey == 'thatsgirl') {
      return select(await lookup('That Girl $artist'.trim()), 'thatgirl');
    }
    // A title/artist separator can also be part of the song's actual name.
    if (literalTitleFallback && artist.isNotEmpty && title.isNotEmpty) {
      return (await lookup(
        query,
      )).where((t) => songNameKey(t.name) == songNameKey(query)).toList();
    }
    return [];
  }

  /// Resolve immediately before playback because the CDN signs expiring URLs.
  Future<Uri> playbackUrl(CatalogTrack track) async {
    if (track.gdSource == null) return track.preview;
    for (final host in _gdHosts) {
      try {
        final row = await _fetch(
          Uri.https(host, '/api.php', {
            'types': 'url',
            'source': track.gdSource!,
            'id': '${track.id}',
            'br': '320',
          }),
        );
        if (row is! Map || row['url'] is! String) continue;
        final url = Uri.tryParse(row['url'] as String);
        if (url != null &&
            url.scheme == 'https' &&
            url.userInfo.isEmpty &&
            !url.hasPort &&
            (url.host.endsWith('.music.126.net') ||
                url.host.endsWith('.music.163.com'))) {
          return url;
        }
      } on Exception {
        continue;
      }
    }
    throw const FormatException('No playable GD Studio audio URL');
  }

  Future<List<CatalogTrack>> popular() async {
    final feed = await _fetch(
      Uri.https('itunes.apple.com', '/us/rss/topsongs/limit=10/json'),
    );
    if (feed case {'feed': {'entry': final List entries}}) {
      final ids = <int>[];
      for (final entry in entries) {
        if (entry case {'id': {'attributes': {'im:id': final String value}}}) {
          final id = int.tryParse(value);
          if (id != null) ids.add(id);
        }
      }
      if (ids.isEmpty) return [];
      return _tracks(
        await _fetch(
          Uri.https('itunes.apple.com', '/lookup', {'id': ids.join(',')}),
        ),
      );
    }
    throw const FormatException('Missing music chart');
  }
}
