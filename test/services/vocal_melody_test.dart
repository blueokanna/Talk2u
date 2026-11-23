import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/src/services/vocal_melody.dart';
import 'package:talk2u/src/lexicon/song_score.dart';

void main() {
  test(
    'one vocal tone follows the intervals and duration of all eight scores and custom rests',
    () {
      final directory = Directory.systemTemp.createTempSync('talk2u-melody-');
      addTearDown(() => directory.deleteSync(recursive: true));
      const rate = 16000;
      const frames = rate ~/ 2;
      final source = ByteData(44 + frames * 2)
        ..setUint32(0, 0x52494646)
        ..setUint32(4, frames * 2 + 36, Endian.little)
        ..setUint32(8, 0x57415645)
        ..setUint32(12, 0x666d7420)
        ..setUint32(16, 16, Endian.little)
        ..setUint16(20, 1, Endian.little)
        ..setUint16(22, 1, Endian.little)
        ..setUint32(24, rate, Endian.little)
        ..setUint32(28, rate * 2, Endian.little)
        ..setUint16(32, 2, Endian.little)
        ..setUint16(34, 16, Endian.little)
        ..setUint32(36, 0x64617461)
        ..setUint32(40, frames * 2, Endian.little);
      final burst = math.Random(83);
      for (var frame = 0; frame < frames; frame++) {
        final phase = frame * (2 * math.pi * 200 / rate);
        source.setInt16(
          44 + frame * 2,
          frame < rate ~/ 10
              ? burst.nextInt(60000) - 30000
              : (8000 * math.sin(phase) + 1700 * math.sin(phase * 2)).round(),
          Endian.little,
        );
      }
      final vowel = File('${directory.path}/vowel.wav')
        ..writeAsBytesSync(source.buffer.asUint8List());
      final song = File('${directory.path}/song.wav');
      final tone = analyzeVocalTone(vowel.path);
      renderVocalMelody(tone, builtInSongs.first, song.path);
      var wave = ByteData.sublistView(song.readAsBytesSync());
      var beat = (.39 * rate).round();
      expect(wave.getUint32(40, Endian.little), beat * 48 * 2);
      expect(wave.lengthInBytes, 44 + beat * 48 * 2);
      // Count rising zero crossings away from the attack/release of each note.
      double frequency(int note) {
        final start = note * beat + rate ~/ 10;
        final stop = start + rate ~/ 5;
        var crossings = 0;
        for (var i = start; i < stop; i++) {
          if (wave.getInt16(44 + 2 * i, Endian.little) <= 0 &&
              wave.getInt16(46 + 2 * i, Endian.little) > 0) {
            crossings++;
          }
        }
        return crossings * rate / (stop - start);
      }

      expect(frequency(0), closeTo(200, 8));
      expect(frequency(2) / frequency(0), closeTo(1.5, .05));
      expect(frequency(4) / frequency(0), closeTo(math.pow(2, 9 / 12), .05));
      expect(frequency(14), closeTo(frequency(0), 5));
      final jacques = builtInSongs[1];
      renderVocalMelody(tone, jacques, song.path);
      wave = ByteData.sublistView(song.readAsBytesSync());
      beat = (rate * jacques.beatMs / 1000).round();
      expect(wave.lengthInBytes, 44 + 32 * beat * 2);
      expect(frequency(1) / frequency(0), closeTo(math.pow(2, 2 / 12), .04));
      expect(frequency(2) / frequency(0), closeTo(math.pow(2, 4 / 12), .04));
      expect(frequency(25) / frequency(0), closeTo(math.pow(2, -5 / 12), .04));
      const custom = SongScore('demo', 'demo', 411, '1/ #2/. 0 -');
      renderVocalMelody(tone, custom, song.path);
      wave = ByteData.sublistView(song.readAsBytesSync());
      expect(wave.lengthInBytes, 44 + (rate * .411 * 3.25).round() * 2);
      final restStart = (rate * .411 * 1.25).round();
      expect(wave.buffer.asUint8List(44 + restStart * 2), everyElement(0));

      // Check the remaining arrangements against their bar counts and opening
      // intervals using the PCM sent to the player, with one shared vocal tone.
      const arrangements = [
        (beats: 24, from: 1, to: 3, semitones: 3), // Birthday, la to do
        (beats: 64, from: 0, to: 2, semitones: 1), // Ode to Joy
        (beats: 32, from: 0, to: 3, semitones: -2), // London Bridge
        (beats: 32, from: 0, to: 2, semitones: -4), // Mary Had a Little Lamb
        (beats: 64, from: 0, to: 1, semitones: -3), // Little Bee
        (beats: 64, from: 0, to: 9, semitones: 3), // Jingle Bells
      ];
      for (final (index, arrangement) in arrangements.indexed) {
        final score = builtInSongs[index + 2];
        renderVocalMelody(tone, score, song.path);
        wave = ByteData.sublistView(song.readAsBytesSync());
        beat = rate * score.beatMs ~/ 1000;
        expect(
          wave.lengthInBytes,
          44 + beat * arrangement.beats * 2,
          reason: score.en,
        );
        expect(
          frequency(arrangement.to) / frequency(arrangement.from),
          closeTo(math.pow(2, arrangement.semitones / 12), .055),
          reason: score.en,
        );
      }
    },
  );
}
