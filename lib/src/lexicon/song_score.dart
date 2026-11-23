/// A quarter-beat tick keeps short, dotted and sustained notes exact at any
/// sample rate. A null pitch is a rest. Pitch is relative to the singer's tonic.
typedef MelodyNote = ({int? semitones, int ticks});

abstract interface class SongEntry {
  String title(String language);
}

class SongScore implements SongEntry {
  const SongScore(
    this.zh,
    this.en,
    this.beatMs,
    this.notation, [
    this.aliases = const [],
  ]);

  final String zh, en, notation;
  final int beatMs;
  final List<String> aliases;

  @override
  String title(String language) => language == 'zh' ? zh : en;
  bool matches(String query) {
    final key = songNameKey(query);
    return [zh, en, ...aliases].any((name) => songNameKey(name) == key);
  }
}

final _punctuation = RegExp(r'[\s\p{P}]', unicode: true);
String songNameKey(String value) =>
    value.toLowerCase().replaceAll(_punctuation, '');

final _note = RegExp(r"^([#b]?)([0-7])([',]?)(/?)(\.?)$");

List<MelodyNote> parseSongScore(String notation, int beatMs) {
  if (notation.length > 2048 || beatMs < 250 || beatMs > 1000) {
    throw const FormatException('Score or tempo out of range');
  }
  const scale = [0, 0, 2, 4, 5, 7, 9, 11];
  final notes = <MelodyNote>[];
  var ticks = 0;
  for (final token
      in notation.trim().split(RegExp(r'[\s|]+')).where((s) => s.isNotEmpty)) {
    if (token == '-') {
      if (notes.isEmpty || notes.last.ticks + 4 > 32) {
        throw const FormatException('Invalid sustain');
      }
      final previous = notes.removeLast();
      notes.add((semitones: previous.semitones, ticks: previous.ticks + 4));
      ticks += 4;
      continue;
    }
    final match = _note.firstMatch(token);
    if (match == null) throw const FormatException('Invalid note');
    final degree = int.parse(match[2]!);
    final accidental = switch (match[1]) {
      '#' => 1,
      'b' => -1,
      _ => 0,
    };
    final octave = switch (match[3]) {
      "'" => 12,
      ',' => -12,
      _ => 0,
    };
    if (degree == 0 && (octave != 0 || accidental != 0)) {
      throw const FormatException('Invalid rest');
    }
    final baseTicks = match[4] == '/' ? 2 : 4;
    final duration = match[5] == '.' ? baseTicks + baseTicks ~/ 2 : baseTicks;
    notes.add((
      semitones: degree == 0 ? null : scale[degree] + accidental + octave,
      ticks: duration,
    ));
    ticks += duration;
  }
  if (!notes.any((n) => n.semitones != null) || ticks * beatMs > 90000 * 4) {
    throw const FormatException('Expected a melody of at most 90 seconds');
  }
  return notes;
}

const builtInSongs = [
  SongScore(
    '小星星',
    'Twinkle, Twinkle, Little Star',
    390,
    '1 1 5 5 6 6 5 - | 4 4 3 3 2 2 1 - | 5 5 4 4 3 3 2 - | 5 5 4 4 3 3 2 - | 1 1 5 5 6 6 5 - | 4 4 3 3 2 2 1 -',
    ['Twinkle Twinkle', '一闪一闪亮晶晶'],
  ),
  SongScore(
    '两只老虎',
    'Frère Jacques',
    510,
    '1 2 3 1 | 1 2 3 1 | 3 4 5 - | 3 4 5 - | 5/ 6/ 5/ 4/ 3 1 | 5/ 6/ 5/ 4/ 3 1 | 1 5, 1 - | 1 5, 1 -',
    ['Frere Jacques', 'Are You Sleeping', 'Brother John'],
  ),
  SongScore(
    '生日快乐',
    'Happy Birthday',
    510,
    "5,/ 5,/ 6, 5, 1 7, - | 5,/ 5,/ 6, 5, 2 1 - | 5,/ 5,/ 5 3 1 7, 6, | 4/ 4/ 3 1 2 1 -",
    ['祝你生日快乐', '生日快乐歌', 'Happy Birthday to You'],
  ),
  SongScore(
    '欢乐颂',
    'Ode to Joy',
    425,
    '3 3 4 5 5 4 3 2 | 1 1 2 3 3. 2/ 2 - | 3 3 4 5 5 4 3 2 | 1 1 2 3 2. 1/ 1 - | 2 2 3 1 2 3/ 4/ 3 1 | 2 3/ 4/ 3 2 1 2 5, - | 3 3 4 5 5 4 3 2 | 1 1 2 3 2. 1/ 1 -',
  ),
  SongScore(
    '伦敦桥',
    'London Bridge',
    440,
    '5. 6/ 5 4 | 3 4 5 - | 2 3 4 - | 3 4 5 - | 5. 6/ 5 4 | 3 4 5 - | 2 - 5 - | 3 1 - -',
    ['伦敦铁桥垮下来', 'London Bridge Is Falling Down'],
  ),
  SongScore(
    '玛丽有只小羊羔',
    'Mary Had a Little Lamb',
    440,
    '3 2 1 2 3 3 3 - | 2 2 2 - 3 5 5 - | 3 2 1 2 3 3 3 3 | 2 2 3 2 1 - - -',
    ['玛丽有只小羊', '玛丽有一只小羊羔'],
  ),
  SongScore(
    '小蜜蜂',
    'Little Bee',
    405,
    '5 3 3 - | 4 2 2 - | 1 2 3 4 | 5 5 5 - | 5 3 3 - | 4 2 2 - | 1 3 5 5 | 1 - - - | 2 2 2 2 | 2 3 4 - | 3 3 3 3 | 3 4 5 - | 5 3 3 - | 4 2 2 - | 1 3 5 5 | 1 - - -',
    ['蜜蜂做工', 'Hänschen klein'],
  ),
  SongScore(
    '铃儿响叮当',
    'Jingle Bells',
    385,
    '3 3 3 - 3 3 3 - | 3 5 1 2 3 - - - | 4 4 4 4 4 3 3 3/ 3/ | 3 2 2 3 2 - 5 - | 3 3 3 - 3 3 3 - | 3 5 1 2 3 - - - | 4 4 4 4 4 3 3 3/ 3/ | 5 5 4 2 1 - - -',
    ['铃儿响丁当'],
  ),
];
