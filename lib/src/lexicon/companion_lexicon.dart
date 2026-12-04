import 'package:talk2u/src/lexicon/song_score.dart';

enum PerformanceKind {
  dance,
  song,
  recording,
  next,
  replay,
  catalog,
  stop,
  observe,
}

final companionToolTopic = RegExp(
  r'歌|曲|音乐|唱|播放|放点|来点|听听|跳舞|摄像头|镜头|看看我|看我|表情|\b(song|music|play|sing|camera|look at me|expression|dance)\b',
  caseSensitive: false,
);
final declinesPerformance = RegExp(
  r'(?:别|不要|不用|不想)(?:再|你|给我|听你)?(?:唱|播放|跳舞|开摄像头)|\b(?:don.t|do not|never) (?:play|sing|dance|turn on)\b',
  caseSensitive: false,
);

class CompanionPerformance {
  const CompanionPerformance._(this.kind, [this.title, this.selected]);
  const CompanionPerformance.pick(SongEntry song)
    : this._(PerformanceKind.song, null, song);
  const CompanionPerformance.named(String title)
    : this._(PerformanceKind.song, title);
  const CompanionPerformance.recording([String? title])
    : this._(PerformanceKind.recording, title);

  final PerformanceKind kind;
  final String? title;
  final SongEntry? selected;
  static const dance = CompanionPerformance._(PerformanceKind.dance);
  static const song = CompanionPerformance._(PerformanceKind.song);
  static const next = CompanionPerformance._(PerformanceKind.next);
  static const replay = CompanionPerformance._(PerformanceKind.replay);
  static const catalog = CompanionPerformance._(PerformanceKind.catalog);
  static const stop = CompanionPerformance._(PerformanceKind.stop);
  static const observe = CompanionPerformance._(PerformanceKind.observe);
}

const sungVowel = '啦。';
final mentionsFatigue = RegExp(
  r'累坏了|好累|很累|精疲力尽|撑不住|\bexhausted\b',
  caseSensitive: false,
);
final sharesSuccess = RegExp(
  r'我(?:终于)?(?:考过了|通过了|做到了|成功了)|\bI (?:finally )?(?:passed|did it)\b',
  caseSensitive: false,
);
final gentlePersona = RegExp(
  '温柔|内向|文静|安静|沉静|害羞|gentle|reserved|quiet|shy',
  caseSensitive: false,
);
final requestsQuiet = RegExp(
  r'^(?:请(?:你)?|我们|我)?\s*(?:想静一静|想安静|想静静|先安静|安静一会(?:儿)?|别说话|不要说话|别打扰(?:我)?|让我独处|让我一个人待(?:一会(?:儿)?)?)(?:吧|一下)?[，。！？,.!?\s]*$|'
  r"^(?:please\s+|i\s+)?(?:need (?:some )?(?:quiet|space)|want (?:some )?quiet|let['’]s (?:be|stay) quiet|leave me alone|be quiet|don['’]t talk)(?: for (?:a moment|a while))?[,.!?\s]*$",
  caseSensitive: false,
);
final addressesCompanion = RegExp(
  r'^(?:请你?|麻烦你?|能不能|可以|你能|你可以)\s*[，,]?\s*(?:帮我|告诉我|解释|说说|用[^，。！？]{1,16}(?:告诉|解释|回答))|'
  r'^(?:please\s+|(?:can|could|would|will)\s+you\s+(?:please\s+)?)'
  r'(?:tell me|help me|explain|answer|say)\b',
  caseSensitive: false,
);
const _prefix =
    r'(?:(?:我(?:这里)?(?:希望|想要|想)|请问|请|可以|能不能|能否|能|会不会|会|我想看你|我想听你|想听你|麻烦|帮我|你|给我|为我|帮忙)\s*)*';
const _suffix = r'(?:给我听|给我看|一下)?(?:好吗|好不好|可以吗|吧|嘛|吗)?[呀啊呢~～！？?!.。\s]*$';
final _dance = RegExp('^$_prefix跳(?:一支|支|一段|段|个|一曲)?舞$_suffix');
final _another = RegExp(
  '^$_prefix(?:再唱一首(?:歌)?|换(?:一)?首(?:歌)?|下一首(?:歌)?|换一首别的(?:歌)?|唱(?:一)?首别的(?:歌)?)$_suffix',
);
final _again = RegExp(
  '^$_prefix(?:再(?:唱|哼|放|播)一遍|重(?:唱|播|放)(?:一遍)?|再唱一次|再唱这首(?:歌)?)$_suffix',
);
final _catalog = RegExp(
  r'^(?:你(?:还)?会唱(?:什么|哪些)歌(?:曲)?|你会唱的歌有哪些|看看歌单|歌单)[呀呢吗？?！!。\s]*$',
);
final _zhTitle = RegExp(
  '^$_prefix(唱|哼|播放|点播|点歌|放(?=一首|首|《|[a-zA-Z\\s])|来一首|点(?:一首|首)|(?:我)?想听(?=《|一首))(?:一首|一支|一曲|首|支|个)?\\s*(.*?)$_suffix',
);
final _wantToHear = RegExp('^(?:我)?想(?:要)?听(?:一首|首)?\\s*(.*?)$_suffix');
final possiblePossessiveSongTitle = RegExp(r'[\u3400-\u9fff]的');
final _discussion = RegExp(r'^(?:歌[的有时是很能不真好比]|得|过|功|法|片|戏的)');
final _quotedTitle = RegExp(r'''^(?:《(.+)》|“(.+)”|"(.+)"|'(.+)')$''');
String _unquoteTitle(String raw) {
  final quoted = _quotedTitle.firstMatch(raw);
  return quoted == null ? raw : raw.substring(1, raw.length - 1).trim();
}

final _enInvitation = RegExp(
  r'^(?:please\s+)?(?:(?:can|could|would|will) you\s+(?:please\s+)?)?(.+?)(?:\s+please)?[?!.]*$',
  caseSensitive: false,
);
final _enTitle = RegExp(
  r'^(?:sing|hum|play)\b(?:\s+me\b)?(?:\s+(?:the |a )?song (?:called|named)\b)?(?:\s+(.*?))?(?:\s+for me)?$',
  caseSensitive: false,
);

/// Match a whole invitation, so quoted commands and negative requests remain
/// ordinary chat messages.
CompanionPerformance? performanceRequest(String text) {
  final value = text.trim();
  if (value.length > 350) return null;
  if (RegExp(
    r'^(?:请|帮我)?(?:打开摄像头|看看我(?:的表情)?|看一下我的表情|look at me|turn on the camera)[。！!.\s]*$',
    caseSensitive: false,
  ).hasMatch(value)) {
    return CompanionPerformance.observe;
  }
  if (RegExp(
    r'^(?:暂停播放|停止播放|取消播放|取消点歌|关掉音乐|别放了|stop (?:the )?music|(?:stop|cancel) playback)[。！!.\s]*$',
    caseSensitive: false,
  ).hasMatch(value)) {
    return CompanionPerformance.stop;
  }
  if (_dance.hasMatch(value)) return CompanionPerformance.dance;
  if (_again.hasMatch(value)) return CompanionPerformance.replay;
  if (_another.hasMatch(value)) return CompanionPerformance.next;
  if (_catalog.hasMatch(value)) return CompanionPerformance.catalog;
  final artistRequest = RegExp(
    r'^(?:我)?(?:想要|想听|来|要)一首\s*(.+?)\s*的歌(?:曲)?[。！？!?.\s]*$',
  ).firstMatch(value);
  if (artistRequest != null) {
    return CompanionPerformance.recording('${artistRequest[1]}的歌');
  }
  final chinese = _zhTitle.firstMatch(value);
  if (chinese != null) {
    final title = chinese[2]!.trim();
    final sing = chinese[1] == '唱' || chinese[1] == '哼';
    if (const {'', '歌', '歌曲', '曲', '一曲'}.contains(title)) {
      return sing
          ? CompanionPerformance.song
          : const CompanionPerformance.recording();
    }
    if (_discussion.hasMatch(title)) return null;
    return sing
        ? CompanionPerformance.named(_unquoteTitle(title))
        : CompanionPerformance.recording(_unquoteTitle(title));
  }
  final wanted = _wantToHear.firstMatch(value)?[1];
  if (wanted != null &&
      (builtInSongs.any((song) => song.matches(wanted)) ||
          RegExp(r'^[a-zA-Z]|的歌(?:曲)?$').hasMatch(wanted))) {
    return CompanionPerformance.recording(wanted);
  }
  final invitation = _enInvitation.firstMatch(value)?[1]?.trim();
  if (invitation == null) return null;
  switch (invitation.toLowerCase()) {
    case 'dance':
    case 'dance for me':
      return CompanionPerformance.dance;
    case 'sing it again':
    case 'sing that again':
    case 'sing again':
    case 'repeat the song':
    case 'play it again':
      return CompanionPerformance.replay;
    case 'next song':
    case 'play the next song':
    case 'another song':
    case 'sing another song':
    case 'play another song':
      return CompanionPerformance.next;
    case 'what songs can you sing':
    case 'show me the songbook':
      return CompanionPerformance.catalog;
  }
  final english = _enTitle.firstMatch(invitation);
  if (english == null) return null;
  final title = english[1]?.trim() ?? '';
  final play = invitation.toLowerCase().startsWith('play');
  if (const {
    '',
    'a song',
    'for me',
    'something',
  }.contains(title.toLowerCase())) {
    return play
        ? const CompanionPerformance.recording()
        : CompanionPerformance.song;
  }
  if (RegExp(
    r'^(?:a song\s(?!by\b)|about\s|along\b)',
    caseSensitive: false,
  ).hasMatch(title)) {
    return null;
  }
  return play
      ? CompanionPerformance.recording(_unquoteTitle(title))
      : CompanionPerformance.named(_unquoteTitle(title));
}

({String title, String artist}) recordingQuery(String query) {
  final en = RegExp(
    r'^(.+?)\s+by\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(query);
  if (en != null) {
    final title = en[1]!.trim();
    return (
      title:
          RegExp(
            r'^(?:something|(?:a |some )?(?:songs?|music))$',
            caseSensitive: false,
          ).hasMatch(title)
          ? ''
          : _unquoteTitle(title),
      artist: en[2]!.trim(),
    );
  }
  // Spoken artist requests often omit 的. Keep quoted titles and names such
  // as 生日快乐 intact. A bare 歌 suffix alone is ambiguous in Chinese titles.
  final artistOnly = RegExp(
    r'^(.+?)\s*(?:的\s*(?:歌曲?|音乐)|歌曲)$',
  ).firstMatch(query);
  if (artistOnly != null) return (title: '', artist: artistOnly[1]!.trim());
  final zh = RegExp(r'^(.+?)\s*的\s*(.+)$').firstMatch(query);
  if (zh == null) return (title: _unquoteTitle(query), artist: '');
  return (
    title: const {'歌', '歌曲', '音乐'}.contains(zh[2]) ? '' : _unquoteTitle(zh[2]!),
    artist: zh[1]!.trim(),
  );
}

String artistKey(String artist) {
  final key = songNameKey(artist);
  return key == 'theweekend' ? 'theweeknd' : key;
}

String recordingTitleAlias(String title) {
  final key = songNameKey(title);
  return key == 'thatsgirl' ? 'thatgirl' : key;
}
