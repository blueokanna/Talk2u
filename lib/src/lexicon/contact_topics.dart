final contactTopics = {
  'meeting': (
    RegExp(
      r'(?:^|[，。！\s])(?:我(?:先|要|得|现在)?|先)?去开会(?:了|啦|咯|[，。！\s]|$)|\b(?:I have a meeting now|I.m (?:off|heading) to a meeting)\b',
      caseSensitive: false,
    ),
    RegExp(
      r'(?:会开完了|开完会了|散会了|会议结束了|\b(?:meeting is over|back from (?:the |my )?meeting)\b)',
      caseSensitive: false,
    ),
  ),
  'break': (
    RegExp(
      r'(?:^|[，。！\s])(?:我先|我去|先去)休息(?:一会儿?|一下|了)|\bI.m taking a break\b',
      caseSensitive: false,
    ),
    RegExp(r'我休息好了|\bback from (?:my |the )?break\b', caseSensitive: false),
  ),
};
