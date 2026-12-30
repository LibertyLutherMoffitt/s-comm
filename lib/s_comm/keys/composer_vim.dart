// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:math';

import 'package:fluffychat/s_comm/keys/vim_macros.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// What a key in the message field's normal mode led to.
enum ComposerVimResult {
  /// Used, or part of a sequence still being typed.
  handled,

  /// Not a vim key here: let the text field have it.
  ignored,

  /// Leave the message field for the messages above (Esc, or k on the
  /// first line).
  toMessages,

  /// Send the message (Enter).
  send,
}

enum _Mode { insert, normal, visual, visualLine }

enum _Kind { exclusive, inclusive, linewise }

typedef _Motion = ({int to, _Kind kind});

/// Vim's normal and visual modes for the message being written: Escape in
/// the message field switches to normal mode on the draft, with motions
/// (h j k l w b e W B E 0 ^ \$ gg G f t F T ; , %), operators (d c y with
/// motions and text objects like iw, a", i(), x X D C s S Y p P r ~ J,
/// u and Ctrl-r, and v / V.
///
/// The text field keeps focus, so its caret and mouse still work. Keys
/// reach this before the field turns them into text, so letters typed in
/// normal mode never land in the message.
abstract class SCommComposerVim {
  static _Mode _mode = _Mode.insert;
  static TextEditingController? _controller;
  static void Function(String text)? _onEdited;

  /// `NORMAL`, `VISUAL` or `VISUAL LINE`, or null while typing.
  static final ValueNotifier<String?> label = ValueNotifier(null);

  /// Keys typed so far of an unfinished command, for the corner display.
  static final ValueNotifier<String> pending = ValueNotifier('');

  static int _cur = 0;
  static int _anchor = 0;
  static final List<String> _keys = [];
  static String _register = '';
  static bool _registerLinewise = false;
  static final List<TextEditingValue> _undo = [];
  static final List<TextEditingValue> _redo = [];
  static String? _lastFind;
  static bool _selfEdit = false;
  static int? _column;

  static bool get isNormal => _mode != _Mode.insert;

  /// Runs iamb's spell commands (`z=`, `za`) with the cursor's
  /// offset in the draft. Set by SCommSpellKeys.
  static void Function(String command, int cursor)? onSpell;

  /// Replaces [start, end) of the draft with [text] as one undoable change,
  /// leaving the cursor on its last character, as `ciw…<Esc>` does.
  static void replace(int start, int end, String text) {
    final t = _t;
    if (_controller == null || start < 0 || end > t.length) return;
    _snapshot();
    final cursor = start + text.length - (text.isEmpty ? 0 : 1);
    _setText(t.replaceRange(start, end, text), cursor);
    _cur = _normalClamp(cursor);
    _show();
  }

  /// Whether normal mode is on for [controller]'s draft, not another room's.
  static bool isNormalFor(TextEditingController controller) =>
      isNormal && _controller == controller;

  /// Whether the chat's own key handling should leave [event] in the field
  /// of [controller] to vim: everything in normal mode, and Escape while
  /// typing.
  static bool takes(KeyEvent event, TextEditingController controller) =>
      SCommSettings.vimMode.value &&
      (isNormalFor(controller) ||
          event.logicalKey == LogicalKeyboardKey.escape);

  // ---------------------------------------------------------------- modes

  /// Escape while typing: normal mode on the draft. Like vim, the cursor
  /// steps back onto the last character typed.
  /// [onEdited] is told the text after each change made here, which the text
  /// field itself doesn't report.
  static void enter(
    TextEditingController controller, {
    void Function(String text)? onEdited,
  }) {
    _onEdited = onEdited;
    if (_controller != controller) {
      try {
        _controller?.removeListener(_onChanged);
      } catch (_) {
        // Already disposed with its chat.
      }
      controller.addListener(_onChanged);
      _controller = controller;
      _undo.clear();
      _redo.clear();
    }
    final sel = controller.selection;
    final at = sel.isValid ? sel.baseOffset : controller.text.length;
    _setMode(_Mode.normal);
    _cur = _normalClamp(at > _lineStart(at) ? at - 1 : at);
    _keys.clear();
    pending.value = '';
    _show();
  }

  /// Back to typing, e.g. when the message field loses focus.
  static void exit() {
    if (_mode == _Mode.insert) return;
    final c = _controller;
    _setMode(_Mode.insert);
    _keys.clear();
    pending.value = '';
    if (c != null) _select(TextSelection.collapsed(offset: _cur));
  }

  /// Lets go of a draft whose chat is closing. Call before disposing
  /// [controller].
  static void detach(TextEditingController controller) {
    if (_controller != controller) return;
    controller.removeListener(_onChanged);
    _controller = null;
    _onEdited = null;
    _mode = _Mode.insert;
    _keys.clear();
    _undo.clear();
    _redo.clear();
    // The corner display can't rebuild while the chat is being taken down.
    scheduleMicrotask(() {
      if (_mode != _Mode.insert) return;
      label.value = null;
      pending.value = '';
    });
  }

  static void _setMode(_Mode mode) {
    _mode = mode;
    label.value = switch (mode) {
      _Mode.insert => null,
      _Mode.normal => 'NORMAL',
      _Mode.visual => 'VISUAL',
      _Mode.visualLine => 'VISUAL LINE',
    };
  }

  /// Back to typing at [offset]. After a [changed] draft (`cw`, `o`), undo
  /// already goes back to before that, and what's typed belongs to it.
  static void _insertAt(int offset, {bool changed = false}) {
    if (!changed) _snapshot();
    _cur = offset;
    exit();
  }

  /// Follows changes made by something else: a mouse click moves the
  /// cursor, and a sent message (the field emptied) goes back to typing.
  static void _onChanged() {
    final c = _controller;
    if (_selfEdit || c == null || _mode == _Mode.insert) return;
    if (c.text.isEmpty) {
      exit();
      return;
    }
    final sel = c.selection;
    if (!sel.isValid) return;
    if (_mode == _Mode.normal) {
      _cur = _normalClamp(
        sel.extentOffset > sel.baseOffset ? sel.baseOffset : sel.extentOffset,
      );
      _show();
    }
  }

  // ----------------------------------------------------------- text help

  static String get _t => _controller?.text ?? '';

  static int _lineStart(int i) =>
      i <= 0 ? 0 : _t.lastIndexOf('\n', min(i, _t.length) - 1) + 1;

  static int _lineEnd(int i) {
    final n = _t.indexOf('\n', min(i, _t.length));
    return n == -1 ? _t.length : n;
  }

  /// Normal mode sits on a character, never on a line's end.
  static int _normalClamp(int i) {
    if (_t.isEmpty) return 0;
    i = i.clamp(0, _t.length);
    final start = _lineStart(i);
    final end = _lineEnd(i);
    if (end == start) return start;
    return _charStart(i.clamp(start, end - 1));
  }

  // Characters as people see them: an emoji can be several code units long
  // (even several emojis joined, like 👨‍🚒), and must never be cut in half.

  /// The start of the character that [i] is on or inside.
  static int _charStart(int i) => i < 0 || i >= _t.length
      ? i.clamp(0, _t.length)
      : CharacterRange.at(_t, i, i + 1).stringBeforeLength;

  /// The start of the character after the one at [i].
  static int _next(int i) {
    if (i >= _t.length) return _t.length;
    final char = CharacterRange.at(_t, i, i + 1);
    return char.stringBeforeLength + char.current.length;
  }

  static int _prev(int i) => i <= 0 ? 0 : _charStart(i - 1);

  /// The end of [count] characters from the cursor, within its line.
  static int _charsEnd(int count) {
    final lineEnd = _lineEnd(_cur);
    var end = _cur;
    for (var n = 0; n < count && end < lineEnd; n++) {
      end = _next(end);
    }
    return end;
  }

  static final _wordChar = RegExp(r'[\p{L}\p{N}_]', unicode: true);

  static int _cls(int i, bool big) {
    if (i < 0 || i >= _t.length) return 0;
    final ch = _t[i];
    if (ch.trim().isEmpty) return 0;
    if (big) return 1;
    return _wordChar.hasMatch(ch) ? 1 : 2;
  }

  static int _firstNonBlank(int i) {
    var p = _lineStart(i);
    final end = _lineEnd(i);
    while (p < end && (_t[p] == ' ' || _t[p] == '\t')) {
      p++;
    }
    return p;
  }

  // ----------------------------------------------------------- display

  static void _select(TextSelection selection) {
    final c = _controller;
    if (c == null) return;
    _selfEdit = true;
    try {
      c.selection = selection;
    } catch (_) {
      // The chat was closed and its field is gone.
      _controller = null;
    } finally {
      _selfEdit = false;
    }
  }

  static void _setText(String text, int cursor) {
    final c = _controller;
    if (c == null) return;
    _selfEdit = true;
    c.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: cursor.clamp(0, text.length)),
    );
    _selfEdit = false;
    _onEdited?.call(text);
  }

  /// Shows the cursor as a block over its character, or the selection.
  static void _show() {
    final len = _t.length;
    switch (_mode) {
      case _Mode.insert:
        return;
      case _Mode.normal:
        if (len == 0 || _cur >= _lineEnd(_cur)) {
          _select(TextSelection.collapsed(offset: _cur.clamp(0, len)));
        } else {
          _select(TextSelection(baseOffset: _cur, extentOffset: _next(_cur)));
        }
      case _Mode.visual:
        final a = min(_anchor, _cur);
        final b = max(_anchor, _cur);
        _select(TextSelection(baseOffset: a, extentOffset: min(_next(b), len)));
      case _Mode.visualLine:
        _select(
          TextSelection(
            baseOffset: _lineStart(min(_anchor, _cur)),
            extentOffset: _lineEnd(max(_anchor, _cur)),
          ),
        );
    }
  }

  static void _snapshot() {
    final c = _controller;
    if (c == null) return;
    if (_undo.isEmpty || _undo.last.text != c.text) {
      _undo.add(c.value);
      if (_undo.length > 200) _undo.removeAt(0);
    }
    _redo.clear();
  }

  // ------------------------------------------------------------ motions

  static int _w(int i, bool big) {
    final len = _t.length;
    if (i >= len) return len;
    final c = _cls(i, big);
    if (c != 0) {
      while (i < len && _cls(i, big) == c) {
        i++;
      }
    }
    while (i < len && _cls(i, big) == 0) {
      i++;
    }
    return i;
  }

  static int _e(int i, bool big) {
    final len = _t.length;
    i++;
    while (i < len && _cls(i, big) == 0) {
      i++;
    }
    if (i >= len) return max(len - 1, 0);
    final c = _cls(i, big);
    while (i + 1 < len && _cls(i + 1, big) == c) {
      i++;
    }
    return i;
  }

  static int _b(int i, bool big) {
    i--;
    while (i > 0 && _cls(i, big) == 0) {
      i--;
    }
    if (i <= 0) return 0;
    final c = _cls(i, big);
    while (i > 0 && _cls(i - 1, big) == c) {
      i--;
    }
    return i;
  }

  static int _lineDown(int i, int n) {
    final col = _column ?? (i - _lineStart(i));
    _column = col;
    var start = _lineStart(i);
    for (var k = 0; k < n; k++) {
      final end = _lineEnd(start);
      if (end >= _t.length) break;
      start = end + 1;
    }
    return min(start + col, _lineEnd(start));
  }

  static int? _lineUp(int i, int n) {
    final col = _column ?? (i - _lineStart(i));
    _column = col;
    var start = _lineStart(i);
    if (start == 0) return null;
    for (var k = 0; k < n && start > 0; k++) {
      start = _lineStart(start - 1);
    }
    return min(start + col, _lineEnd(start));
  }

  static int? _find(
    String how,
    String ch,
    int i,
    int n, {
    bool repeat = false,
  }) {
    final start = _lineStart(i);
    final end = _lineEnd(i);
    var p = i;
    for (var k = 0; k < n; k++) {
      switch (how) {
        case 'f' || 't':
          final from = how == 't' && repeat && k == 0 ? p + 2 : p + 1;
          final at = _t.indexOf(ch, min(from, _t.length));
          if (at == -1 || at >= end) return null;
          p = at;
        case 'F' || 'T':
          final from = how == 'T' && repeat && k == 0 ? p - 2 : p - 1;
          if (from < start) return null;
          final at = _t.lastIndexOf(ch, from);
          if (at < start) return null;
          p = at;
      }
    }
    return switch (how) {
      't' => p - 1,
      'T' => p + 1,
      _ => p,
    };
  }

  static int? _matchBracket(int i) {
    const pairs = {'(': ')', '[': ']', '{': '}', ')': '(', ']': '[', '}': '{'};
    var p = i;
    final end = _lineEnd(i);
    while (p < end && !pairs.containsKey(_t[p])) {
      p++;
    }
    if (p >= end) return null;
    final open = _t[p];
    final close = pairs[open]!;
    final forward = '([{'.contains(open);
    var depth = 0;
    for (var q = p; forward ? q < _t.length : q >= 0; q += forward ? 1 : -1) {
      if (_t[q] == open) depth++;
      if (_t[q] == close) depth--;
      if (depth == 0) return q;
    }
    return null;
  }

  /// A motion from the cursor, or null if it can't move.
  static _Motion? _motion(
    String key,
    String? arg,
    int n, {
    String? op,
    int? line,
  }) {
    final i = _cur;
    final len = _t.length;
    switch (key) {
      case 'h' || '<Left>' || '<BS>':
        var p = i;
        for (var k = 0; k < n && p > _lineStart(i); k++) {
          p = _prev(p);
        }
        return (to: p, kind: _Kind.exclusive);
      case 'l' || '<Right>' || '<Space>':
        var p = i;
        final end = _lineEnd(i);
        for (var k = 0; k < n && p < end; k++) {
          p = _next(p);
        }
        return (
          to: op == null ? min(p, max(end - 1, _lineStart(i))) : p,
          kind: _Kind.exclusive,
        );
      case '0' || '<Home>':
        return (to: _lineStart(i), kind: _Kind.exclusive);
      case '^':
        return (to: _firstNonBlank(i), kind: _Kind.exclusive);
      case r'$' || '<End>':
        var p = i;
        if (n > 1) p = _lineDown(i, n - 1);
        final end = _lineEnd(p);
        // On an empty line there is no last character to include.
        if (end == _lineStart(p)) return (to: end, kind: _Kind.exclusive);
        return (to: end - 1, kind: _Kind.inclusive);
      case 'w' || 'W':
        final big = key == 'W';
        if (op == 'c' && _cls(i, big) != 0) {
          var p = i;
          for (var k = 0; k < n; k++) {
            p = k == 0 && _cls(p + 1, big) != _cls(p, big) ? p : _e(p, big);
          }
          return (to: p, kind: _Kind.inclusive);
        }
        var p = i;
        for (var k = 0; k < n; k++) {
          p = _w(p, big);
        }
        if (op != null) {
          final end = _lineEnd(i);
          if (p > end && i < end) p = end;
        }
        return (to: p, kind: _Kind.exclusive);
      case 'e' || 'E':
        var p = i;
        for (var k = 0; k < n; k++) {
          p = _e(p, key == 'E');
        }
        return (to: p, kind: _Kind.inclusive);
      case 'b' || 'B':
        var p = i;
        for (var k = 0; k < n; k++) {
          p = _b(p, key == 'B');
        }
        return (to: p, kind: _Kind.exclusive);
      case 'j' || '<Down>':
        if (_lineEnd(i) >= len) return null;
        return (to: _lineDown(i, n), kind: _Kind.linewise);
      case 'k' || '<Up>':
        final p = _lineUp(i, n);
        return p == null ? null : (to: p, kind: _Kind.linewise);
      case 'gg':
        return (
          to: _firstNonBlank(_startOfLine(line ?? 1)),
          kind: _Kind.linewise,
        );
      case 'G':
        return (
          to: _firstNonBlank(line == null ? len : _startOfLine(line)),
          kind: _Kind.linewise,
        );
      case 'f' || 'F' || 't' || 'T':
        if (arg == null) return null;
        _lastFind = '$key$arg';
        final p = _find(key, arg, i, n);
        if (p == null) return null;
        return (
          to: p,
          kind: key == 'f' || key == 't' ? _Kind.inclusive : _Kind.exclusive,
        );
      case ';' || ',':
        final last = _lastFind;
        if (last == null) return null;
        var how = last[0];
        if (key == ',') {
          how = const {'f': 'F', 'F': 'f', 't': 'T', 'T': 't'}[how]!;
        }
        final p = _find(how, last.substring(1), i, n, repeat: true);
        if (p == null) return null;
        return (
          to: p,
          kind: how == 'f' || how == 't' ? _Kind.inclusive : _Kind.exclusive,
        );
      case '%':
        final p = _matchBracket(i);
        return p == null ? null : (to: p, kind: _Kind.inclusive);
    }
    return null;
  }

  static const _motionKeys = {
    'h', 'l', 'j', 'k', 'w', 'W', 'e', 'E', 'b', 'B', '0', '^', r'$', 'G', //
    ';', ',', '%', '<Left>', '<Right>', '<Up>', '<Down>', '<BS>', '<Space>',
    '<Home>', '<End>',
  };

  /// `iw`, `a"`, `i(` and friends: the range [start, end).
  static (int, int)? _textObject(String which, String obj) {
    final i = _cur;
    final len = _t.length;
    final inner = which == 'i';
    switch (obj) {
      case 'w' || 'W':
        final big = obj == 'W';
        if (_t.isEmpty) return null;
        final c = _cls(i, big);
        var s = i;
        var e = i;
        while (s > _lineStart(i) && _cls(s - 1, big) == c) {
          s--;
        }
        while (e < _lineEnd(i) && _cls(e, big) == c) {
          e++;
        }
        if (!inner) {
          final before = e;
          while (e < _lineEnd(i) && _cls(e, big) == 0) {
            e++;
          }
          if (e == before) {
            while (s > _lineStart(i) && _cls(s - 1, big) == 0) {
              s--;
            }
          }
        }
        return (s, e);
      case '"' || "'" || '`':
        final start = _lineStart(i);
        final end = _lineEnd(i);
        int? open;
        int? close;
        if (i < len && _t[i] == obj) {
          final before = _t.substring(start, i).split(obj).length - 1;
          if (before.isOdd) {
            close = i;
            open = _t.lastIndexOf(obj, i - 1);
          } else {
            open = i;
            final c = _t.indexOf(obj, i + 1);
            close = c == -1 || c >= end ? null : c;
          }
        } else {
          final o = i == 0 ? -1 : _t.lastIndexOf(obj, i - 1);
          if (o >= start) {
            open = o;
            final c = _t.indexOf(obj, i);
            close = c == -1 || c >= end ? null : c;
          } else {
            final o2 = _t.indexOf(obj, i);
            if (o2 != -1 && o2 < end) {
              open = o2;
              final c = _t.indexOf(obj, o2 + 1);
              close = c == -1 || c >= end ? null : c;
            }
          }
        }
        if (open == null || close == null || open < start) return null;
        return inner ? (open + 1, close) : (open, close + 1);
      case '(' || ')' || 'b' || '[' || ']' || '{' || '}' || 'B' || '<' || '>':
        final open = switch (obj) {
          '(' || ')' || 'b' => '(',
          '[' || ']' => '[',
          '<' || '>' => '<',
          _ => '{',
        };
        final close = const {'(': ')', '[': ']', '{': '}', '<': '>'}[open]!;
        var depth = 0;
        var o = -1;
        for (var p = i; p >= 0; p--) {
          if (p < _t.length && _t[p] == close && p != i) depth++;
          if (p < _t.length && _t[p] == open) {
            if (depth == 0) {
              o = p;
              break;
            }
            depth--;
          }
        }
        if (o == -1) return null;
        depth = 0;
        for (var p = o; p < _t.length; p++) {
          if (_t[p] == open) depth++;
          if (_t[p] == close) depth--;
          if (depth == 0) return inner ? (o + 1, p) : (o, p + 1);
        }
        return null;
    }
    return null;
  }

  // ---------------------------------------------------------- operators

  /// The characters [from, to) a motion covers.
  static (int, int, bool) _span(int from, _Motion m) {
    final a = min(from, m.to);
    final b = max(from, m.to);
    switch (m.kind) {
      case _Kind.exclusive:
        return (a, b, false);
      case _Kind.inclusive:
        return (a, min(_next(b), _t.length), false);
      case _Kind.linewise:
        return (_lineStart(a), _lineEnd(b), true);
    }
  }

  static void _yank(String text, bool linewise, String? reg) {
    if (reg == '_') return;
    _register = text;
    _registerLinewise = linewise;
    if (reg == '+' || reg == '*') {
      Clipboard.setData(ClipboardData(text: text));
    }
  }

  static void _operate(String op, int s, int e, bool linewise, String? reg) {
    final t = _t;
    if (s >= e && !linewise) {
      // Nothing there: keep the register, and only c still does its part.
      if (op == 'c') _insertAt(s);
      return;
    }
    if (op == 'y') {
      _yank(t.substring(s, e), linewise, reg);
      _cur = _normalClamp(s);
      return;
    }
    _snapshot();
    _yank(t.substring(s, e), linewise, reg);
    if (op == 'c') {
      _setText(t.replaceRange(s, e, ''), s);
      _insertAt(s, changed: true);
      return;
    }
    if (op == 'd' && linewise) {
      // Take the line break too: the one after, or for the last line, the
      // one before.
      var ds = s;
      var de = e;
      if (de < t.length) {
        de++;
      } else if (ds > 0) {
        ds--;
      }
      final text = t.replaceRange(ds, de, '');
      _setText(text, 0);
      _cur = ds >= text.length ? _lineStart(text.length) : ds;
      _cur = _firstNonBlank(_cur);
      return;
    }
    if (op == '~' || op == 'gu' || op == 'gU') {
      final part = t.substring(s, e);
      final changed = op == 'gu'
          ? part.toLowerCase()
          : op == 'gU'
          ? part.toUpperCase()
          : String.fromCharCodes(
              part.runes.map((r) {
                final ch = String.fromCharCode(r);
                final up = ch.toUpperCase();
                return (ch == up ? ch.toLowerCase() : up).runes.first;
              }),
            );
      _setText(t.replaceRange(s, e, changed), s);
      _cur = _normalClamp(s);
      return;
    }
    _setText(t.replaceRange(s, e, ''), s);
    _cur = _normalClamp(s);
  }

  static void _put(bool before, int n) {
    if (_register.isEmpty) return;
    _snapshot();
    final t = _t;
    if (_registerLinewise) {
      final block = List.filled(n, _register).join('\n');
      if (before) {
        final at = _lineStart(_cur);
        _setText(t.replaceRange(at, at, '$block\n'), at);
        _cur = _firstNonBlank(at);
      } else {
        final at = _lineEnd(_cur);
        _setText(t.replaceRange(at, at, '\n$block'), at + 1);
        _cur = _firstNonBlank(at + 1);
      }
      return;
    }
    final text = List.filled(n, _register).join();
    final at = before || t.isEmpty || _cur >= _lineEnd(_cur)
        ? _cur
        : _next(_cur);
    _setText(t.replaceRange(at, at, text), at);
    _cur = _normalClamp(at + text.length - 1);
  }

  static Future<void> _putClipboard(bool before, int n) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (text.isEmpty || _mode == _Mode.insert) return;
    _register = text.endsWith('\n') ? text.substring(0, text.length - 1) : text;
    _registerLinewise = text.endsWith('\n');
    _put(before, n);
    _show();
  }

  static void _undoOnce(bool redo) {
    final c = _controller;
    if (c == null) return;
    final from = redo ? _redo : _undo;
    final to = redo ? _undo : _redo;
    // Typing that changed nothing (i, Esc) isn't a step of its own.
    while (from.isNotEmpty && from.last.text == c.text) {
      from.removeLast();
    }
    if (from.isEmpty) return;
    to.add(c.value);
    final v = from.removeLast();
    _setText(v.text, v.selection.isValid ? v.selection.baseOffset : 0);
    _cur = _normalClamp(v.selection.isValid ? v.selection.start : 0);
  }

  // ------------------------------------------------------------ parsing

  static int _readCount(List<String> k, int i, void Function(int) out) {
    var digits = '';
    while (i < k.length &&
        RegExp(r'^[0-9]$').hasMatch(k[i]) &&
        (k[i] != '0' || digits.isNotEmpty)) {
      digits += k[i];
      i++;
    }
    if (digits.isNotEmpty) out(parseVimCount(digits));
    return i;
  }

  /// Where line [number] starts, counting from 1, or the last one if there
  /// are fewer.
  static int _startOfLine(int number) {
    var start = 0;
    for (var line = 1; line < number; line++) {
      final end = _lineEnd(start);
      if (end >= _t.length) break;
      start = end + 1;
    }
    return start;
  }

  /// Feeds one key in normal or visual mode.
  static ComposerVimResult feed(String token) {
    if (_controller == null || _mode == _Mode.insert) {
      return ComposerVimResult.ignored;
    }
    if (_keys.isEmpty && token == '<Esc>') {
      if (_mode == _Mode.normal) return ComposerVimResult.toMessages;
      _setMode(_Mode.normal);
      _show();
      return ComposerVimResult.handled;
    }
    if (_keys.isEmpty && token == '<Enter>') return ComposerVimResult.send;
    if (token == '<Esc>') {
      _keys.clear();
      pending.value = '';
      return ComposerVimResult.handled;
    }
    _keys.add(token);
    final result = _run(List.of(_keys));
    if (result != _Run.more) {
      _keys.clear();
      if (!const {'j', 'k', '<Up>', '<Down>'}.contains(token)) _column = null;
    }
    pending.value = _keys.join();
    if (result == _Run.toMessages) return ComposerVimResult.toMessages;
    if (result == _Run.unknown && _isSpecial(token)) {
      return ComposerVimResult.ignored;
    }
    _show();
    return ComposerVimResult.handled;
  }

  static bool _isSpecial(String token) =>
      token.startsWith('<') && token.length > 1 && token.endsWith('>');

  static _Run _run(List<String> k) {
    var count = 1;
    // 1G is line 1, but G alone is the last one.
    var counted = false;
    void multiply(int n) {
      count = min(count * n, 999);
      counted = true;
    }

    String? reg;
    var i = _readCount(k, 0, multiply);
    if (i < k.length && k[i] == '"') {
      if (i + 1 >= k.length) return _Run.more;
      reg = k[i + 1];
      i = _readCount(k, i + 2, multiply);
    }
    if (i >= k.length) return _Run.more;
    var key = k[i];
    i++;
    final visual = _mode == _Mode.visual || _mode == _Mode.visualLine;

    // iamb's spell checking: z= suggestions, za adds the word.
    if (key == 'z' && !visual) {
      if (i >= k.length) return _Run.more;
      final command = 'z${k[i]}';
      if (!const {'z=', 'za'}.contains(command)) {
        return _Run.unknown;
      }
      final onSpell = SCommComposerVim.onSpell;
      if (onSpell != null) scheduleMicrotask(() => onSpell(command, _cur));
      return _Run.done;
    }

    // Two-key commands starting with g.
    if (key == 'g') {
      if (i >= k.length) return _Run.more;
      key = 'g${k[i]}';
      i++;
    }

    // Operators.
    const operators = {'d', 'c', 'y', '~', 'gu', 'gU'};
    if (operators.contains(key) && (visual || key != '~')) {
      if (visual) {
        final linewise = _mode == _Mode.visualLine;
        final a = min(_anchor, _cur);
        final b = max(_anchor, _cur);
        final s = linewise ? _lineStart(a) : a;
        final e = linewise ? _lineEnd(b) : min(_next(b), _t.length);
        _setMode(_Mode.normal);
        _operate(key, s, e, linewise, reg);
        return _Run.done;
      }
      i = _readCount(k, i, multiply);
      if (i >= k.length) return _Run.more;
      final n = count;
      var m = k[i];
      i++;
      // dd, cc, yy, guu: whole lines.
      if (m == key || m == key.substring(key.length - 1) && key.length == 2) {
        final s = _lineStart(_cur);
        final e = _lineEnd(n > 1 ? _lineDown(_cur, n - 1) : _cur);
        if (key == 'c') {
          _snapshot();
          _yank(_t.substring(s, e), true, reg);
          final indent = _firstNonBlank(s) - s;
          _setText(_t.replaceRange(s + indent, e, ''), s + indent);
          _insertAt(s + indent, changed: true);
          return _Run.done;
        }
        _operate(key, s, e, true, reg);
        return _Run.done;
      }
      if (m == 'i' || m == 'a') {
        if (i >= k.length) return _Run.more;
        final range = _textObject(m, k[i]);
        if (range == null) return _Run.done;
        _operate(key, range.$1, range.$2, false, reg);
        return _Run.done;
      }
      if (m == 'g') {
        if (i >= k.length) return _Run.more;
        m = 'g${k[i]}';
        i++;
      }
      String? arg;
      if ('fFtT'.contains(m) && m.length == 1) {
        if (i >= k.length) return _Run.more;
        arg = k[i];
      }
      if (!_motionKeys.contains(m) && m != 'gg' && !'fFtT'.contains(m)) {
        return _Run.unknown;
      }
      final motion = _motion(m, arg, n, op: key, line: counted ? n : null);
      if (motion == null) return _Run.done;
      final (s, e, linewise) = _span(_cur, motion);
      _operate(key, s, e, linewise, reg);
      return _Run.done;
    }

    // Motions.
    if (_motionKeys.contains(key) ||
        key == 'gg' ||
        (key.length == 1 && 'fFtT'.contains(key))) {
      String? arg;
      if (key.length == 1 && 'fFtT'.contains(key)) {
        if (i >= k.length) return _Run.more;
        arg = k[i];
      }
      if ((key == 'k' || key == '<Up>') && !visual && _lineStart(_cur) == 0) {
        return _Run.toMessages;
      }
      final m = _motion(key, arg, count, line: counted ? count : null);
      if (m == null) return _Run.done;
      _cur = m.to;
      if (_mode == _Mode.normal || _mode == _Mode.visual) {
        _cur = _mode == _Mode.normal
            ? _normalClamp(_cur)
            : _charStart(_cur.clamp(0, max(_t.length - 1, 0)));
      }
      return _Run.done;
    }

    final t = _t;
    switch (key) {
      case 'i':
        if (visual) return _Run.unknown;
        _insertAt(_cur);
      case 'a':
        if (visual) return _Run.unknown;
        _insertAt(t.isEmpty || _cur >= _lineEnd(_cur) ? _cur : _next(_cur));
      case 'I':
        _insertAt(_firstNonBlank(_cur));
      case 'A':
        _insertAt(_lineEnd(_cur));
      case 'o' when !visual:
        _snapshot();
        final at = _lineEnd(_cur);
        _setText(t.replaceRange(at, at, '\n'), at + 1);
        _insertAt(at + 1, changed: true);
      case 'O' when !visual:
        _snapshot();
        final at = _lineStart(_cur);
        _setText(t.replaceRange(at, at, '\n'), at);
        _insertAt(at, changed: true);
      case 'o':
        final a = _anchor;
        _anchor = _cur;
        _cur = a;
      case 'v' || 'V':
        final target = key == 'v' ? _Mode.visual : _Mode.visualLine;
        if (_mode == target) {
          _setMode(_Mode.normal);
        } else {
          if (!visual) _anchor = _cur;
          _setMode(target);
        }
      case 'x' || '<Del>':
        if (visual) return _run(['d']);
        if (t.isEmpty || _cur >= _lineEnd(_cur)) return _Run.done;
        _operate('d', _cur, _charsEnd(count), false, reg);
      case 'X':
        var s = _cur;
        for (var n = 0; n < count && s > _lineStart(_cur); n++) {
          s = _prev(s);
        }
        if (s < _cur) _operate('d', s, _cur, false, reg);
      case 'D':
        if (visual) return _run(['d']);
        _operate('d', _cur, _lineEnd(_cur), false, reg);
      case 'C':
        _operate('c', _cur, _lineEnd(_cur), false, reg);
      case 's':
        if (visual) return _run(['c']);
        final e = _cur >= _lineEnd(_cur) ? _cur : _next(_cur);
        _operate('c', _cur, e, false, reg);
      case 'S':
        return _run(['c', 'c']);
      case 'Y':
        if (visual) return _run(['y']);
        return _run(['y', 'y']);
      case 'p' || 'P':
        if (visual) {
          final a = min(_anchor, _cur);
          final b = max(_anchor, _cur);
          if (_mode == _Mode.visualLine) {
            // Whole lines, whatever was yanked.
            final s = _lineStart(a);
            final e = _lineEnd(b);
            _setMode(_Mode.normal);
            _snapshot();
            _setText(t.replaceRange(s, e, _register), s);
            _cur = _firstNonBlank(s);
            return _Run.done;
          }
          final saved = (_register, _registerLinewise);
          _setMode(_Mode.normal);
          _operate('d', a, min(_next(b), t.length), false, '_');
          _register = saved.$1;
          _registerLinewise = saved.$2;
          _put(true, 1);
          return _Run.done;
        }
        if (reg == '+' || reg == '*') {
          _putClipboard(key == 'P', count);
          return _Run.done;
        }
        _put(key == 'P', count);
      case 'u':
        if (visual) return _run(['g', 'u']);
        for (var n = 0; n < count; n++) {
          _undoOnce(false);
        }
      case 'U' when visual:
        return _run(['g', 'U']);
      case '<C-r>':
        for (var n = 0; n < count; n++) {
          _undoOnce(true);
        }
      case 'r':
        if (i >= k.length) return _Run.more;
        if (t.isEmpty || _cur >= _lineEnd(_cur)) return _Run.done;
        var ch = k[i];
        if (ch == '<Space>') ch = ' ';
        if (_isSpecial(ch)) return _Run.done;
        final end = _charsEnd(count);
        final replaced = t.substring(_cur, end).characters.length;
        _snapshot();
        _setText(t.replaceRange(_cur, end, ch * replaced), _cur);
        _cur += ch.length * (replaced - 1);
      case '~':
        if (t.isEmpty || _cur >= _lineEnd(_cur)) return _Run.done;
        final end = _charsEnd(count);
        _operate('~', _cur, end, false, reg);
        _cur = _normalClamp(end);
      case 'J':
        _snapshot();
        var text = t;
        var p = _cur;
        for (var n = 0; n < max(count - 1, 1); n++) {
          final end = text.indexOf('\n', _lineStart(p));
          if (end == -1) break;
          var s = end + 1;
          while (s < text.length && (text[s] == ' ' || text[s] == '\t')) {
            s++;
          }
          text = text.replaceRange(end, s, ' ');
          p = end;
        }
        _setText(text, p);
        _cur = _normalClamp(p);
      default:
        return _Run.unknown;
    }
    return _Run.done;
  }
}

enum _Run { done, more, unknown, toMessages }
