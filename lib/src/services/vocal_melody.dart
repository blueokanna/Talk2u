import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:talk2u/src/lexicon/song_score.dart';

typedef VocalTone = ({int rate, Float64List grain});

/// Extract one windowed pitch period pair. Keep only this small grain when
/// the same voice sings another score.
VocalTone analyzeVocalTone(String vowelPath) {
  final file = File(vowelPath);
  if (file.lengthSync() > 8 * 1024 * 1024) {
    throw const FormatException('Vocal sample is too long');
  }
  final bytes = file.readAsBytesSync();
  final data = ByteData.sublistView(bytes);
  // The native MOSS writer produces a canonical 44-byte PCM header.
  if (bytes.length < 44 ||
      data.getUint32(0) != 0x52494646 ||
      data.getUint32(8) != 0x57415645 ||
      data.getUint32(12) != 0x666d7420 ||
      data.getUint32(36) != 0x64617461 ||
      data.getUint16(20, Endian.little) != 1 ||
      data.getUint16(34, Endian.little) != 16) {
    throw const FormatException('Expected a PCM16 MOSS vowel');
  }
  final rate = data.getUint32(24, Endian.little);
  final channels = data.getUint16(22, Endian.little);
  if (rate < 8000 || rate > 96000 || (channels != 1 && channels != 2)) {
    throw const FormatException('Unsupported vocal format');
  }
  final frames = (bytes.length - 44) ~/ (channels * 2);
  final window = rate ~/ 40;
  final maxLag = rate ~/ 72;
  if (frames <= 2 * maxLag + window) {
    throw const FormatException('Vocal sample is too short');
  }
  double sample(int i) =>
      data.getInt16(44 + i * channels * 2, Endian.little).toDouble();
  // A loud consonant or breath can have more energy than the vowel. Keep
  // one candidate per time slice so a noisy peak cannot hide voiced audio.
  final centers = List<int>.filled(8, maxLag);
  final energies = Float64List(centers.length);
  for (var i = maxLag; i + window + maxLag < frames; i += window ~/ 2) {
    var sum = 0.0;
    for (var j = 0; j < window; j += 4) {
      final s = sample(i + j);
      sum += s * s;
    }
    final slot = i * centers.length ~/ frames;
    if (sum > energies[slot]) {
      energies[slot] = sum;
      centers[slot] = i;
    }
  }
  var period = 0;
  var center = maxLag;
  final candidates = List<int>.generate(centers.length, (i) => i)
    ..sort((a, b) => energies[b].compareTo(energies[a]));
  for (final slot in candidates) {
    if (energies[slot] < window * 100) break;
    center = centers[slot];
    var best = 0.0;
    for (var lag = rate ~/ 550; lag <= maxLag; lag++) {
      var cross = 0.0, left = 0.0, right = 0.0;
      for (var j = 0; j < window; j += 3) {
        final a = sample(center + j), b = sample(center + j + lag);
        cross += a * b;
        left += a * a;
        right += b * b;
      }
      final correlation = cross / math.sqrt(1 + left * right);
      // Prefer the shortest clear period over its equally good multiples.
      if (correlation > best + .008) {
        best = correlation;
        period = lag;
      }
    }
    if (best >= .55) break;
    period = 0;
  }
  if (period == 0) {
    throw const FormatException(
      'No stable voiced vowel in the generated audio',
    );
  }
  final grain = Float64List(period * 2);
  var peak = 1.0;
  for (var i = 0; i < grain.length; i++) {
    grain[i] =
        sample(center - period + i) *
        (.5 - .5 * math.cos(math.pi * i / period));
    peak = math.max(peak, grain[i].abs());
  }
  for (var i = 0; i < grain.length; i++) {
    grain[i] *= 12500 / peak;
  }
  return (rate: rate, grain: grain);
}

/// Render one note at a time. Absolute tick positions prevent rounding error
/// from accumulating across notes at fractional beat lengths.
void renderVocalMelody(VocalTone tone, SongScore score, String outputPath) {
  final notes = parseSongScore(score.notation, score.beatMs);
  final (:rate, :grain) = tone;
  final period = grain.length ~/ 2;
  int frameAt(int tick) => (tick * rate * score.beatMs + 2000) ~/ 4000;
  final totalTicks = notes.fold(0, (sum, note) => sum + note.ticks);
  final payload = frameAt(totalTicks) * 2;
  final header = ByteData(44)
    ..setUint32(0, 0x52494646)
    ..setUint32(4, payload + 36, Endian.little)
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
    ..setUint32(40, payload, Endian.little);
  final rootHz = (rate / period).clamp(145.0, 295.0);
  final output = File(outputPath).openSync(mode: FileMode.write);
  try {
    output.writeFromSync(header.buffer.asUint8List());
    final maxLength = frameAt(notes.map((n) => n.ticks).reduce(math.max)) + 1;
    final mix = Float64List(maxLength);
    final pcm = ByteData(maxLength * 2);
    var tick = 0;
    for (final note in notes) {
      final length = frameAt(tick + note.ticks) - frameAt(tick);
      tick += note.ticks;
      mix.fillRange(0, length, 0);
      final pitch = note.semitones;
      if (pitch != null) {
        final hz = rootHz * math.pow(2, pitch / 12);
        for (var pos = 0.0; pos < length;) {
          final t = pos / rate;
          final attack = (pos / (rate * .043)).clamp(0.0, 1.0);
          final release = ((length - pos - rate * .018) / (rate * .069)).clamp(
            0.0,
            1.0,
          );
          final gain =
              attack *
              release *
              (0.86 + .14 * math.sin(math.pi * pos / length));
          final offset = pos.round() - period;
          for (
            var j = math.max(0, -offset);
            j < math.min(grain.length, length - offset);
            j++
          ) {
            mix[offset + j] += grain[j] * gain;
          }
          final vibrato =
              .009 * math.sin(2 * math.pi * 5.2 * t) * (t * 4).clamp(0.0, 1.0);
          pos += rate / (hz * (1 + vibrato - .025 * (1 - attack)));
        }
      }
      for (var i = 0; i < length; i++) {
        pcm.setInt16(i * 2, mix[i].round().clamp(-32767, 32767), Endian.little);
      }
      output.writeFromSync(pcm.buffer.asUint8List(), 0, length * 2);
    }
  } finally {
    output.closeSync();
  }
}
