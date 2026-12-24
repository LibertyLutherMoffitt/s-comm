// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

/// Lua 5.3 string patterns (`%w+`, `[^,]*`, `%b()`, ...), because
/// lua_dardo_plus passes them to Dart's RegExp, which is another language.
///
/// Unlike stock Lua, which works on bytes, letters are those of any alphabet
/// and an emoji is one character: `%w+` matches "blåbær" and `.` matches "🍉".
class LuaPattern {
  final String source;
  final String pattern;

  /// Called for every step, so the caller can stop a pattern that backtracks
  /// for too long.
  final void Function() onStep;

  final List<({int start, int end})> _captures = [];

  LuaPattern(this.source, this.pattern, this.onStep);

  static const _open = -1;
  static const _position = -2;

  /// The end of the match that starts at [start], or null. [patternStart] is
  /// 1 to skip a leading `^`.
  int? matchAt(int start, {int patternStart = 0}) {
    _captures.clear();
    return _match(start, patternStart);
  }

  /// What the last match captured: strings, or positions (from 1) for `()`.
  List<Object> get captures => [
    for (final (:start, :end) in _captures)
      switch (end) {
        _position => start + 1,
        _open => throw const FormatException('unfinished capture'),
        _ => source.substring(start, end),
      },
  ];

  int? _match(int s, int p) {
    while (true) {
      onStep();
      if (p == pattern.length) return s;
      final next = p + 1 < pattern.length ? pattern[p + 1] : '';
      switch (pattern[p]) {
        case '(':
          return next == ')'
              ? _capture(s, p + 2, _position)
              : _capture(s, p + 1, _open);
        case ')':
          return _closeCapture(s, p + 1);
        case r'$' when next.isEmpty:
          return s == source.length ? s : null;
        case '%' when next == 'b':
          final end = _balanced(s, p + 2);
          if (end == null) return null;
          s = end;
          p += 4;
          continue;
        case '%' when next == 'f':
          final setEnd = _itemEnd(p + 2);
          if (pattern[p + 2] != '[') {
            throw const FormatException("missing '[' after '%f' in pattern");
          }
          final before = s == 0 ? 0 : _codePointBefore(s);
          final after = s == source.length ? 0 : _codePointAt(source, s);
          if (_inSet(before, p + 2, setEnd) || !_inSet(after, p + 2, setEnd)) {
            return null;
          }
          p = setEnd;
          continue;
        case '%' when _isDigit(next):
          final index = int.parse(next) - 1;
          if (index < 0 ||
              index >= _captures.length ||
              _captures[index].end < 0) {
            throw FormatException('invalid capture index %$next');
          }
          final text = source.substring(
            _captures[index].start,
            _captures[index].end,
          );
          if (!source.startsWith(text, s)) return null;
          s += text.length;
          p += 2;
          continue;
      }

      final end = _itemEnd(p);
      final width = _width(s, p, end);
      switch (end < pattern.length ? pattern[end] : '') {
        case '?':
          if (width > 0) {
            final result = _match(s + width, end + 1);
            if (result != null) return result;
          }
          p = end + 1;
        case '*':
          return _greedy(s, p, end);
        case '+':
          return width == 0 ? null : _greedy(s + width, p, end);
        case '-':
          return _lazy(s, p, end);
        case _:
          if (width == 0) return null;
          s += width;
          p = end;
      }
    }
  }

  int? _greedy(int s, int p, int end) {
    final stops = [s];
    for (var w = _width(s, p, end); w > 0; w = _width(s, p, end)) {
      onStep();
      s += w;
      stops.add(s);
    }
    for (final stop in stops.reversed) {
      final result = _match(stop, end + 1);
      if (result != null) return result;
    }
    return null;
  }

  int? _lazy(int s, int p, int end) {
    while (true) {
      final result = _match(s, end + 1);
      if (result != null) return result;
      final width = _width(s, p, end);
      if (width == 0) return null;
      s += width;
    }
  }

  int? _capture(int s, int p, int end) {
    if (_captures.length >= 32) {
      throw const FormatException('too many captures');
    }
    _captures.add((start: s, end: end));
    final result = _match(s, p);
    if (result == null) _captures.removeLast();
    return result;
  }

  int? _closeCapture(int s, int p) {
    final index = _captures.lastIndexWhere((c) => c.end == _open);
    if (index < 0) throw const FormatException('invalid pattern capture');
    final start = _captures[index].start;
    _captures[index] = (start: start, end: s);
    final result = _match(s, p);
    if (result == null) _captures[index] = (start: start, end: _open);
    return result;
  }

  int? _balanced(int s, int p) {
    if (p + 1 >= pattern.length) {
      throw const FormatException("missing arguments to '%b'");
    }
    if (s >= source.length || source[s] != pattern[p]) return null;
    var depth = 1;
    for (var i = s + 1; i < source.length; i++) {
      onStep();
      if (source[i] == pattern[p + 1]) {
        depth--;
        if (depth == 0) return i + 1;
      } else if (source[i] == pattern[p]) {
        depth++;
      }
    }
    return null;
  }

  /// Where the single-character item at [p] ends.
  int _itemEnd(int p) {
    if (p >= pattern.length) {
      throw const FormatException('malformed pattern');
    }
    switch (pattern[p]) {
      case '%':
        if (p + 1 >= pattern.length) {
          throw const FormatException("malformed pattern (ends with '%')");
        }
        return p + 1 + _widthOf(_codePointAt(pattern, p + 1));
      case '[':
        var i = p + 1;
        if (i < pattern.length && pattern[i] == '^') i++;
        // The first character is part of the set even if it's a ].
        do {
          if (i >= pattern.length) {
            throw const FormatException("malformed pattern (missing ']')");
          }
          i += pattern[i] == '%' ? 2 : 1;
        } while (i >= pattern.length || pattern[i] != ']');
        return i + 1;
      default:
        return p + _widthOf(_codePointAt(pattern, p));
    }
  }

  /// The length of the character at [s] if the item at [p] matches it, or 0.
  int _width(int s, int p, int end) {
    if (s >= source.length) return 0;
    final char = _codePointAt(source, s);
    final matches = switch (pattern[p]) {
      '.' => true,
      '%' => _inClass(char, _codePointAt(pattern, p + 1)),
      '[' => _inSet(char, p, end),
      _ => char == _codePointAt(pattern, p),
    };
    return matches ? _widthOf(char) : 0;
  }

  bool _inSet(int char, int p, int end) {
    final last = end - 1;
    var i = p + 1;
    final negated = pattern[i] == '^';
    if (negated) i++;
    while (i < last) {
      final item = _codePointAt(pattern, i);
      i += _widthOf(item);
      if (item == _percent && i < last) {
        final name = _codePointAt(pattern, i);
        i += _widthOf(name);
        if (_inClass(char, name)) return !negated;
        continue;
      }
      if (i + 1 < last && pattern[i] == '-') {
        final to = _codePointAt(pattern, i + 1);
        i += 1 + _widthOf(to);
        if (item <= char && char <= to) return !negated;
        continue;
      }
      if (item == char) return !negated;
    }
    return negated;
  }

  static const _percent = 0x25;

  static final Map<String, RegExp> _classes = {
    'a': RegExp(r'\p{L}', unicode: true),
    'c': RegExp(r'\p{Cc}', unicode: true),
    'd': RegExp(r'[0-9]'),
    'g': RegExp(r'[^\s\p{C}]', unicode: true),
    'l': RegExp(r'\p{Ll}', unicode: true),
    'p': RegExp(r'[\p{P}$+<=>^`|~]', unicode: true),
    's': RegExp(r'\s'),
    'u': RegExp(r'\p{Lu}', unicode: true),
    'w': RegExp(r'[\p{L}\p{M}\p{N}]', unicode: true),
    'x': RegExp(r'[0-9a-fA-F]'),
  };

  static bool _inClass(int char, int name) {
    final letter = String.fromCharCode(name);
    final regExp = _classes[letter.toLowerCase()];
    if (regExp == null) return char == name;
    final negated = letter != letter.toLowerCase();
    return regExp.hasMatch(String.fromCharCode(char)) != negated;
  }

  static bool _isDigit(String s) =>
      s.isNotEmpty && s.codeUnitAt(0) >= 0x30 && s.codeUnitAt(0) <= 0x39;

  static int _widthOf(int codePoint) => codePoint > 0xFFFF ? 2 : 1;

  /// The length of the character at [index] of the source.
  int widthAt(int index) => _widthOf(_codePointAt(source, index));

  int _codePointBefore(int index) =>
      index >= 2 && _widthOf(_codePointAt(source, index - 2)) == 2
      ? _codePointAt(source, index - 2)
      : source.codeUnitAt(index - 1);

  static int _codePointAt(String s, int index) {
    final unit = s.codeUnitAt(index);
    if (unit & 0xFC00 != 0xD800 || index + 1 >= s.length) return unit;
    final low = s.codeUnitAt(index + 1);
    if (low & 0xFC00 != 0xDC00) return unit;
    return 0x10000 + ((unit & 0x3FF) << 10) + (low & 0x3FF);
  }
}
