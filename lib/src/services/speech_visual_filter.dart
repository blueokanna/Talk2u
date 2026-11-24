/// Discards image labels and destinations before streaming sentence boundaries
/// are applied. Only nesting depth and a short opener are retained, even for
/// embedded data images. A single instance consumes the entire model turn.
class SpeechVisualFilter {
  String _prefix = '';
  int _depth = 0;
  bool _escaped = false;
  var _mode = _Mode.text;
  static const _openers = [
    '![',
    '<img',
    'https://',
    'http://',
    'www.',
    'resource:',
  ];

  String add(String delta) {
    final out = StringBuffer();
    for (var i = 0; i < delta.length; i++) {
      final c = delta[i];
      switch (_mode) {
        case _Mode.alt || _Mode.destination || _Mode.reference:
          if (_escaped) {
            _escaped = false;
            continue;
          }
          if (c == r'\') {
            _escaped = true;
            continue;
          }
          final parens = _mode == _Mode.destination;
          if (c == (parens ? '(' : '[')) _depth++;
          if (c == (parens ? ')' : ']')) {
            _depth--;
            if (_depth == 0) {
              _mode = _mode == _Mode.alt ? _Mode.afterAlt : _Mode.text;
            }
          }
          continue;
        case _Mode.afterAlt:
          if (c == '(' || c == '[') {
            _depth = 1;
            _mode = c == '(' ? _Mode.destination : _Mode.reference;
            continue;
          }
          _mode = _Mode.text;
        case _Mode.html:
          if (c == '>') _mode = _Mode.text;
          continue;
        case _Mode.url:
          if (!' \t\r\n，。！？；、)）】<>'.contains(c)) continue;
          _mode = _Mode.text;
        case _Mode.text:
          break;
      }
      _prefix += c;
      while (_prefix.isNotEmpty) {
        final lower = _prefix.toLowerCase();
        if (_openers.contains(lower)) {
          _mode = lower == '!['
              ? _Mode.alt
              : lower == '<img'
              ? _Mode.html
              : _Mode.url;
          _depth = 1;
          _prefix = '';
          break;
        }
        if (_openers.any((s) => s.startsWith(lower))) break;
        out.write(_prefix[0]);
        _prefix = _prefix.substring(1);
      }
    }
    return out.toString();
  }

  String finish() {
    final tail = _prefix;
    _prefix = '';
    return tail;
  }
}

enum _Mode { text, alt, afterAlt, destination, reference, html, url }
