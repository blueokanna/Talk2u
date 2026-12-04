import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:talk2u/src/lexicon/companion_lexicon.dart';
import 'package:talk2u/src/lexicon/song_score.dart';

class CatalogTrack implements SongEntry {
  const CatalogTrack(
    this.id,
    this.name,
    this.artist, {
    this.requestedArtist,
    this.fullDuration,
    this.requiresAccount = false,
  });
  final int id;
  final String name, artist;
  final String? requestedArtist;
  final Duration? fullDuration;
  final bool requiresAccount;
  bool sameSongAs(CatalogTrack other) =>
      id == other.id || songNameKey(name) == songNameKey(other.name);
  Uri get store => Uri.https('music.163.com', '/song', {'id': '$id'});

  @override
  String title(String language) => '$name · $artist';
}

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
      final limit = uri.path == '/api/playlist/detail'
          ? 2 * 1024 * 1024
          : 512 * 1024;
      await for (final chunk in response) {
        if (bytes.length + chunk.length > limit) {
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

  Future<List<CatalogTrack>> search(String query) async {
    final request = recordingQuery(query);
    final artist = artistKey(request.artist) == 'theweeknd'
        ? 'The Weeknd'
        : request.artist;
    final title = switch (artistKey(request.title)) {
      'theweeknd' => 'The Weeknd',
      _ when songNameKey(request.title) == 'thatsgirl' => 'That Girl',
      _ => request.title,
    };
    Future<List<CatalogTrack>> lookup(String title, String artist) async {
      var receivedResults = false;
      for (final host in ['music.163.com', ..._gdHosts]) {
        try {
          final official = host == 'music.163.com';
          final term = '$title $artist'.trim();
          final data = await _fetch(
            official
                ? Uri.https(host, '/api/search/get/web', {
                    's': term,
                    'type': '1',
                    'limit': '12',
                  })
                : Uri.https(host, '/api.php', {
                    'types': 'search',
                    'source': 'netease',
                    'name': term,
                    'count': '12',
                    'pages': '1',
                  }),
          );
          final result = official && data is Map ? data['result'] : null;
          final rows = official
              ? (result is Map
                    ? result['songs'] ??
                          (result['songCount'] == 0 ? const [] : null)
                    : null)
              : data;
          if (rows is! List) continue;
          receivedResults = true;
          final tracks = <int, CatalogTrack>{};
          for (final row in rows.whereType<Map>()) {
            final id = int.tryParse('${row['id']}');
            final name = row['name'],
                artists = row[official ? 'artists' : 'artist'];
            if (id == null ||
                id <= 0 ||
                name is! String ||
                artists is! List ||
                (!official && row['source'] != 'netease')) {
              continue;
            }
            final names = official
                ? artists
                      .whereType<Map>()
                      .map((entry) => entry['name'])
                      .whereType<String>()
                      .toList()
                : artists.whereType<String>().toList();
            if (names.isEmpty) continue;
            bool includes(String value) =>
                names.any((s) => artistKey(s) == artistKey(value));
            if (artist.isNotEmpty && !includes(artist)) continue;
            if (title.isNotEmpty &&
                recordingTitleAlias(title) != songNameKey(name) &&
                !(artist.isEmpty && includes(title))) {
              continue;
            }
            final ms = row['duration'];
            tracks[id] = CatalogTrack(
              id,
              name,
              names.join(' / '),
              fullDuration: official && ms is int && ms > 0
                  ? Duration(milliseconds: ms)
                  : null,
              requiresAccount: official && (row['fee'] == 1 || row['fee'] == 4),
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
      if (!receivedResults) {
        throw const HttpException('Music catalog unavailable');
      }
      return [];
    }

    final results = await lookup(title, artist);
    // A Chinese possessive may be part of the actual title (e.g. 你的答案).
    if (results.isEmpty &&
        title.isNotEmpty &&
        artist.isNotEmpty &&
        possiblePossessiveSongTitle.hasMatch(query)) {
      return lookup(query, '');
    }
    return results;
  }

  Future<Duration> duration(CatalogTrack track) async {
    final known = track.fullDuration;
    if (known != null) return known;
    final detail = await _fetch(
      Uri.https('music.163.com', '/api/song/detail/', {'ids': '[${track.id}]'}),
    );
    if (detail case {'songs': final List rows}) {
      for (final row in rows) {
        if (row case {
          'id': final int id,
          'duration': final int ms,
        } when id == track.id && ms > 0) {
          return Duration(milliseconds: ms);
        }
      }
    }
    throw const FormatException('Missing full track duration');
  }

  Future<Uri> playbackUrl(CatalogTrack track, {Uri? failedUrl}) async {
    final hosts = [if (!track.requiresAccount) ..._gdHosts, 'music.163.com'];
    for (final host in hosts) {
      try {
        final official = host == 'music.163.com';
        final data = await _fetch(
          official
              ? Uri.https(host, '/api/song/enhance/player/url', {
                  'ids': '[${track.id}]',
                  'br': '320000',
                })
              : Uri.https(host, '/api.php', {
                  'types': 'url',
                  'source': 'netease',
                  'id': '${track.id}',
                  'br': '320',
                }),
        );
        final row = official
            ? (data is Map && data['data'] is List
                  ? (data['data'] as List)
                        .whereType<Map>()
                        .where((r) => r['id'] == track.id && r['code'] == 200)
                        .firstOrNull
                  : null)
            : data;
        if (row is! Map ||
            row['url'] is! String ||
            row['freeTrialInfo'] != null ||
            row['trial'] == true) {
          continue;
        }
        final url = Uri.tryParse(row['url'] as String);
        if (url != null &&
            url != failedUrl &&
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
    throw const FormatException('No full track URL');
  }

  Future<List<CatalogTrack>> popular() async {
    // The chart supplies song identities only. Resolve audio by recording ID.
    final data = await _fetch(
      Uri.https('music.163.com', '/api/playlist/detail', {
        'id': '3778678',
        'n': '12',
      }),
    );
    if (data case {'result': {'tracks': final List rows}}) {
      return [
        for (final row in rows.take(12))
          if (row case {
            'id': final int id,
            'name': final String name,
            'artists': final List artists,
          })
            CatalogTrack(
              id,
              name,
              artists
                  .whereType<Map>()
                  .map((a) => a['name'])
                  .whereType<String>()
                  .join(' / '),
            ),
      ];
    }
    throw const FormatException('Missing music chart');
  }
}
