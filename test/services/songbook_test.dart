import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/src/services/songbook.dart';
import 'package:talk2u/src/lexicon/song_score.dart';
import 'package:talk2u/src/lexicon/companion_lexicon.dart';

void main() {
  test(
    'each built-in can be requested by name and the queue visits every melody',
    () {
      final book = Songbook();
      var song = book.next(null);
      final scores = <String>{};
      for (var i = 0; i < builtInSongs.length; i++) {
        scores.add(song.notation);
        expect(parseSongScore(song.notation, song.beatMs), isNotEmpty);
        for (final command in [
          '请给我唱一首《${song.zh}》好吗？',
          'Could you sing ${song.en} for me?',
        ]) {
          expect(
            book.named(performanceRequest(command)!.title!),
            same(song),
            reason: command,
          );
        }
        expect(book.next(song, repeat: true), same(song));
        song = book.next(song);
      }
      expect(scores.length, builtInSongs.length);
      expect(performanceRequest('唱首歌'), CompanionPerformance.song);
      expect(performanceRequest('换一首吧'), CompanionPerformance.next);
      expect(performanceRequest('再唱一遍'), CompanionPerformance.replay);
      expect(performanceRequest('你还会唱什么歌？'), CompanionPerformance.catalog);
      expect(
        book.named(performanceRequest('Sing Frere Jacques')!.title!),
        builtInSongs[1],
      );
      expect(book.named(performanceRequest('请唱《未知的旋律》')!.title!), isNull);
      expect(performanceRequest('我想听听你的意见'), isNull);
      expect(performanceRequest('我想听两只老虎')?.title, '两只老虎');
      expect(performanceRequest('你会唱《生日快乐》吗？')?.title, '生日快乐');
      expect(
        performanceRequest('Sing me a song called Happy Birthday.')?.title,
        'Happy Birthday',
      );
    },
  );

  test(
    'custom scores survive restart and concurrent changes, invalid writes leave the file intact',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'talk2u-songbook-',
      );
      addTearDown(() => directory.delete(recursive: true));
      Songbook open() => Songbook(directory: () async => directory);
      final book = open();
      final entries = await Future.wait([
        book.add('晨光', '1 3 5 0'),
        book.add('散步', '5, 1. #2/ 3 -'),
      ]);
      for (final bad in [
        '',
        '0 -',
        '1 xxx',
        '- 1',
        '1 - - - - - - - -',
        List.filled(200, '1 -').join(' '),
      ]) {
        await expectLater(book.add('坏谱', bad), throwsFormatException);
      }
      await expectLater(
        book.add('happy birthday!', '1 2'),
        throwsFormatException,
      );
      await expectLater(book.add('晨光', '1 2'), throwsFormatException);
      final reopened = open();
      await reopened.load();
      expect(reopened.named('《晨光》')?.notation, entries[0].notation);
      expect(reopened.named('散步')?.notation, entries[1].notation);
      await reopened.remove(reopened.named('散步')!);
      final after = open();
      await after.load();
      expect(after.named('散步'), isNull);
      expect(after.named('晨光'), isNotNull);
    },
  );
}
