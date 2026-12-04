import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/src/lexicon/companion_lexicon.dart';
import 'package:talk2u/src/services/catalog_preview.dart';
import 'package:talk2u/src/services/music_catalog.dart';
import 'package:talk2u/src/services/recording_library.dart';
import 'package:talk2u/src/services/song_selection.dart';
import 'package:talk2u/src/services/songbook.dart';

Map<String, Object> row(int id, String artist, String name) => {
  'id': id,
  'source': 'netease',
  'artist': [artist],
  'name': name,
};

class _PreviewPlayer extends Fake implements AudioPlayer {
  final prepared = Completer<void>();
  final events = StreamController<void>.broadcast();
  int starts = 0, disposed = 0;
  Duration? mediaDuration = const Duration(minutes: 4);
  @override
  Future<Duration?> getDuration() async => mediaDuration;
  @override
  Source? source;
  @override
  Stream<void> get onPlayerComplete => events.stream;
  @override
  Future<void> setSource(Source source) {
    this.source = source;
    return prepared.future;
  }

  @override
  Future<void> resume() async {
    starts++;
  }

  @override
  Future<void> dispose() async {
    disposed++;
    await events.close();
  }
}

void main() {
  test(
    'a spoken mixed-language title resolves directly to the official account-only recording',
    () async {
      final catalog = MusicCatalog(
        fetch: (uri) async {
          expect(uri.host, 'music.163.com');
          if (uri.path == '/api/song/enhance/player/url') {
            return {
              'data': [
                {'id': 1424460203, 'code': -110, 'url': null},
              ],
            };
          }
          expect(uri.queryParameters['s'], 'after hours The Weeknd');
          return {
            'result': {
              'songs': [
                {
                  'id': 1424460203,
                  'name': 'After Hours',
                  'fee': 1,
                  'duration': 361026,
                  'artists': [
                    {'name': 'The Weeknd'},
                  ],
                },
              ],
            },
          };
        },
      );
      final request = performanceRequest('我想听the weekend的after hours')!;
      final track = (await catalog.search(request.title!)).single;
      expect(track.name, 'After Hours');
      expect(track.artist, 'The Weeknd');
      expect(track.requiresAccount, isTrue);
      expect(
        await catalog.duration(track),
        const Duration(milliseconds: 361026),
      );
      expect(track.store.queryParameters['id'], '1424460203');
      await expectLater(catalog.playbackUrl(track), throwsFormatException);
    },
  );
  test(
    'an unchanged failed primary URL falls through to the mirror for the same recording',
    () async {
      const track = CatalogTrack(12, 'Song', 'Artist');
      final attempts = <String>[];
      final catalog = MusicCatalog(
        fetch: (uri) async {
          if (uri.host == 'music.163.com') {
            return {
              'songs': [
                {'id': 12, 'duration': 240000},
              ],
            };
          }
          final primary = uri.host == 'music-api.gdstudio.xyz';
          return {
            'url': 'https://m1.music.126.net/${primary ? 'short' : 'full'}.mp3',
          };
        },
      );
      final heard = <SongSelection>[];
      await playCatalogSelection(
        (song: track, queue: [track]),
        replay: true,
        catalog: catalog,
        current: () => true,
        play: (_, url, duration, started) async {
          attempts.add(url.path);
          if (url.path == '/short.mp3') {
            throw const FormatException('Truncated recording');
          }
          started();
        },
        started: heard.add,
      );
      expect(attempts, ['/short.mp3', '/full.mp3']);
      expect(heard.single.song, same(track));
    },
  );
  test(
    'next after an exact title finds a different song by the artist',
    () async {
      final catalog = MusicCatalog(
        fetch: (uri) async => [
          row(1, 'Olly Murs', 'That Girl'),
          row(2, 'Olly Murs', 'Other Song'),
        ],
      );
      Future<SongSelection?> choose(String text, [SongSelection? previous]) =>
          selectSong(
            performanceRequest(text)!,
            library: RecordingLibrary(supported: true),
            book: Songbook(),
            catalog: catalog,
            previous: previous,
          );
      final first = await choose('播放 That Girl by Olly Murs');
      expect(first!.queue, hasLength(1));
      final next = await choose('换一首', first);
      expect((next!.song as CatalogTrack).id, 2);
      expect((await choose('重播', next))!.song, same(next.song));
    },
  );
  test(
    'play a song requests chart recordings while sing a song uses MOSS',
    () async {
      final catalog = MusicCatalog(
        fetch: (uri) async {
          expect(uri.path, '/api/playlist/detail');
          return {
            'result': {
              'tracks': [
                {
                  'id': 5,
                  'name': 'Song',
                  'artists': [
                    {'name': 'Artist'},
                  ],
                },
              ],
            },
          };
        },
      );
      Future<SongSelection?> request(String text) => selectSong(
        performanceRequest(text)!,
        book: Songbook(),
        library: RecordingLibrary(supported: true),
        catalog: catalog,
      );
      expect((await request('播放一首歌'))!.song, isA<CatalogTrack>());
      expect((await request('play a song'))!.song, isA<CatalogTrack>());
      expect((await request('唱首歌'))!.song, isNot(isA<CatalogTrack>()));
      expect(performanceRequest('取消播放'), CompanionPerformance.stop);
    },
  );
  test(
    'a failed signed URL refreshes once and replays the same track',
    () async {
      const track = CatalogTrack(17, 'One', 'Artist');
      var resolves = 0;
      final catalog = MusicCatalog(
        fetch: (request) async {
          if (request.host == 'music.163.com') {
            return {
              'songs': [
                {'id': 17, 'duration': 210000},
              ],
            };
          }
          expect(request.queryParameters['id'], '17');
          return {'url': 'https://m1.music.126.net/${++resolves}.mp3'};
        },
      );
      final heard = <SongSelection>[];
      await playCatalogSelection(
        (song: track, queue: [track]),
        replay: true,
        catalog: catalog,
        current: () => true,
        play: (_, url, duration, started) async {
          expect(duration, const Duration(seconds: 210));
          if (url.path == '/1.mp3') throw const FormatException('Expired URL');
          started();
        },
        started: heard.add,
      );
      expect(resolves, 2);
      expect(heard.single.song, same(track));
      expect(heard.single.queue, [track]);
    },
  );
  test(
    'an unavailable duet falls back to audio by the requested artist and acknowledges only the playable track',
    () async {
      final catalog = MusicCatalog(
        fetch: (uri) async {
          if (uri.host == 'music.163.com') {
            return {
              'songs': [
                for (final id in [1, 3]) {'id': id, 'duration': 240000},
              ],
            };
          }
          if (uri.queryParameters['types'] == 'url') {
            return {'url': 'https://m1.music.126.net/test.mp3'};
          }
          return [
            {
              'source': 'netease',
              'id': '1',
              'artist': ['Guest', 'The Weeknd'],
              'name': 'Duet',
            },
            row(3, 'The Weeknd', 'After Hours'),
          ];
        },
      );
      final first = await selectSong(
        performanceRequest('给我播放一首The weekend歌曲')!,
        book: Songbook(),
        library: RecordingLibrary(supported: true),
        catalog: catalog,
      );
      final attempts = <int>[], heard = <int>[];
      await playCatalogSelection(
        (
          song: first!.queue.firstWhere((t) => (t as CatalogTrack).id == 1),
          queue: first.queue,
        ),
        replay: false,
        catalog: catalog,
        current: () => true,
        play: (track, url, duration, started) async {
          attempts.add(track.id);
          if (track.id == 1) throw const FormatException('Unplayable audio');
          started();
        },
        started: (playing) => heard.add((playing.song as CatalogTrack).id),
      );
      expect(attempts, [1, 3]);
      expect(heard, [3]);
    },
  );
  test(
    'artist requests use GD mirrors and refresh the signed URL for replay',
    () async {
      final hosts = <String>[];
      final catalog = MusicCatalog(
        fetch: (uri) async {
          hosts.add(uri.host);
          if (uri.host == 'music.163.com') throw TimeoutException('official');
          if (uri.host.endsWith('.xyz')) throw TimeoutException('mirror');
          if (uri.queryParameters['types'] == 'url') {
            return {'url': 'https://m1.music.126.net/test.mp3'};
          }
          expect(uri.queryParameters['name'], 'The Weeknd');
          return [
            {
              'source': 'netease',
              'id': '1424460203',
              'artist': ['The Weeknd'],
              'name': 'After Hours',
            },
          ];
        },
      );
      final request = performanceRequest('我想要一首The Weekend的歌曲')!;
      final track = (await catalog.search(request.title!)).single;
      expect(track.name, 'After Hours');
      expect((await catalog.playbackUrl(track)).host, 'm1.music.126.net');
      expect(hosts, [
        'music.163.com',
        'music-api.gdstudio.xyz',
        'music.gdstudio.org',
        'music-api.gdstudio.xyz',
        'music.gdstudio.org',
      ]);
    },
  );
  test(
    'a repeated title keeps its version and replay needs a previous song',
    () async {
      final library = RecordingLibrary(supported: true);
      final catalog = MusicCatalog(
        fetch: (_) async => [
          row(1, 'Olly Murs', 'That Girl'),
          row(2, 'Stevie Wonder', 'That Girl'),
        ],
      );
      Future<SongSelection?> choose(String text, [SongSelection? last]) =>
          selectSong(
            performanceRequest(text)!,
            library: library,
            book: Songbook(),
            catalog: catalog,
            previous: last,
          );
      expect(await choose('重播'), isNull);
      final original = await choose('播放 That Girl');
      final again = await choose('点播 That Girl', original);
      expect((again!.song as CatalogTrack).id, 1);
      expect((await choose('再放一遍', again))!.song, same(again.song));
    },
  );
  test(
    'search rejects near titles and unrelated artists, then resolves the requested spelling',
    () async {
      final terms = <String>[];
      final catalog = MusicCatalog(
        fetch: (uri) async {
          if (uri.host == 'music.163.com') throw TimeoutException('official');
          final query = uri.queryParameters['name']!;
          terms.add(query);
          return query == 'That Girl Olly Murs'
              ? [
                  row(1, 'Stevie Wonder', 'That Girl'),
                  row(2, 'Olly Murs', 'That Girl (Sped Up)'),
                  row(3, 'Olly Murs', 'That Girl'),
                  row(3, 'Olly Murs', 'That Girl'),
                ]
              : [row(4, 'Fifth Harmony', "That's My Girl")];
        },
      );
      final query = performanceRequest("Play That's Girl by Olly Murs")!.title!;
      expect((await catalog.search(query)).single.id, 3);
      expect(terms, ['That Girl Olly Murs']);
    },
  );

  test(
    'artist request, next, and repeat share the selected queue in chat and calls',
    () async {
      var searches = 0;
      final catalog = MusicCatalog(
        fetch: (uri) async {
          if (uri.host == 'music.163.com') throw TimeoutException('official');
          expect(uri.queryParameters['name'], 'The Weeknd');
          searches++;
          return [
            row(1, 'The Weeknd', 'Starboy'),
            row(2, 'Another artist', 'The Weeknd'),
            row(3, 'The Weeknd', 'Blinding Lights'),
          ];
        },
      );
      final library = RecordingLibrary(supported: true);
      final book = Songbook();
      Future<SongSelection?> request(String text, [SongSelection? previous]) =>
          selectSong(
            performanceRequest(text)!,
            book: book,
            library: library,
            catalog: catalog,
            previous: previous,
          );
      final first = await request('播放 The weekend 的歌曲');
      final next = await request('换一首', first);
      expect(
        {(first!.song as CatalogTrack).id, (next!.song as CatalogTrack).id},
        {1, 3},
      );
      expect((await request('play it again', next))!.song, same(next.song));
      expect(searches, 1);
      expect(
        recordingQuery(
          performanceRequest('Play a song by Hozier')!.title!,
        ).artist,
        'Hozier',
      );
    },
  );

  test(
    'imported tracks take precedence, including possessive titles and artist rotation after removal',
    () async {
      const a = RecordedTrack('a', '你的答案', '阿冗'),
          b = RecordedTrack('b', '第二首', '阿冗'),
          c = RecordedTrack('c', '第二首', '其他歌手');
      final library = RecordingLibrary(supported: true)..tracks = [a, c, b];
      final catalog = MusicCatalog(
        fetch: (_) async =>
            throw StateError('Offline selection accessed the network'),
      );
      Future<SongSelection?> request(
        CompanionPerformance p, [
        SongSelection? last,
      ]) => selectSong(
        p,
        book: Songbook(),
        library: library,
        catalog: catalog,
        previous: last,
      );
      expect((await request(CompanionPerformance.named('你的答案')))!.song, a);
      final artist = await request(CompanionPerformance.named('阿冗的歌'));
      final next = await request(CompanionPerformance.next, artist);
      expect({artist!.song, next!.song}, {a, b});
      library.tracks = [c, next.song as RecordedTrack];
      expect((await request(CompanionPerformance.next, next))!.song, same(c));
      expect(await request(CompanionPerformance.replay, artist), isNull);
    },
  );

  test(
    'unknown and truncated durations cannot start or acknowledge playback',
    () async {
      for (final duration in [
        null,
        Duration.zero,
        const Duration(seconds: 30),
        const Duration(seconds: 90),
      ]) {
        final player = _PreviewPlayer()
          ..mediaDuration = duration
          ..prepared.complete();
        await expectLater(
          CatalogPreview(player: player).play(
            Uri.https('m1.music.126.net', '/track.mp3'),
            const Duration(minutes: 4),
            () => fail('Started a preview'),
          ),
          throwsFormatException,
        );
        expect(player.starts, 0);
        expect(player.disposed, 1);
      }
    },
  );

  test(
    'catalog rejects trial URLs, preview-only search results and mismatched duration records',
    () async {
      const track = CatalogTrack(12, 'Track', 'Artist');
      final catalog = MusicCatalog(
        fetch: (uri) async {
          if (uri.host == 'music.163.com') {
            return {
              'songs': [
                {'id': 1, 'duration': 240000},
              ],
            };
          }
          expect(uri.host, isNot(contains('apple')));
          return {
            'url': 'https://m1.music.126.net/sample.mp3',
            'freeTrialInfo': {'end': 30},
            'results': [
              {'previewUrl': 'sample'},
            ],
          };
        },
      );
      await expectLater(catalog.search('Track'), throwsA(isA<HttpException>()));
      await expectLater(catalog.playbackUrl(track), throwsFormatException);
      await expectLater(catalog.duration(track), throwsFormatException);
    },
  );

  test(
    'stopping while a track buffers never starts audio after the next turn',
    () async {
      final player = _PreviewPlayer();
      final preview = CatalogPreview(player: player);
      final playing = preview.play(
        Uri.https('m1.music.126.net', '/track.mp3'),
        const Duration(minutes: 4),
        () => fail('Late audio started'),
      );
      await preview.close();
      await playing;
      player.prepared.complete();
      await Future<void>.delayed(Duration.zero);
      expect(player.starts, 0);
      expect(player.disposed, 1);
    },
  );

  test(
    'preview completion and playback error release their respective players',
    () async {
      for (final failPlayback in [false, true]) {
        final player = _PreviewPlayer()..prepared.complete();
        final started = Completer<void>();
        final playing = CatalogPreview(player: player).play(
          Uri.https('m1.music.126.net', '/track.mp3'),
          const Duration(minutes: 4),
          started.complete,
        );
        final done = expectLater(
          playing,
          failPlayback ? throwsStateError : completes,
        );
        await started.future;
        expect(player.source, isA<UrlSource>());
        if (failPlayback) {
          player.events.addError(StateError('Network lost'));
        } else {
          player.events.add(null);
        }
        await done;
        expect(player.disposed, 1);
      }
    },
  );
}
