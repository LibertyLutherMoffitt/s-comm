// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/s_comm/code_editor/shared_text.dart';

/// A change to a whole text, from its start to its end: a positive number keeps
/// that many UTF-16 units, a negative one removes them, and a string is put in.
///
/// It goes to VS Code as JSON. `extensions/vscode/text_change.js` has the same
/// functions, and the two have to agree on every case.
typedef TextChange = List<Object>;

/// Checks a change that came from outside, for a text of [length].
TextChange parseTextChange(Object? json, int length) {
  if (json is! List) throw const FormatException('Not a change');
  final change = <Object>[];
  var covered = 0;
  for (final part in json) {
    if (part is! String && part is! int) {
      throw const FormatException('Not a change');
    }
    if (part is int) covered += part.abs();
    _add(change, part as Object);
  }
  if (covered != length) {
    throw const FormatException('The change is for another text');
  }
  return change;
}

TextChange textChangeOf(TextEdit edit, int length) {
  final change = <Object>[];
  _add(change, edit.start);
  _add(change, edit.text);
  _add(change, edit.start - edit.end);
  _add(change, length - edit.end);
  return change;
}

/// The same change as edits, each on top of the one before.
List<TextEdit> textEditsOf(TextChange change) {
  final edits = <TextEdit>[];
  var at = 0;
  for (final part in change) {
    if (part is String) {
      edits.add((start: at, end: at, text: part));
      at += part.length;
    } else if (part is int && part > 0) {
      at += part;
    } else if (part is int) {
      edits.add((start: at, end: at - part, text: ''));
    }
  }
  return edits;
}

/// What [first] and [second] become when the other one was made before them.
///
/// Both were made to the same text. Where both put something in at the same
/// place, that of [first] comes first.
(TextChange, TextChange) transformTextChanges(
  TextChange first,
  TextChange second,
) {
  final firstAfter = <Object>[];
  final secondAfter = <Object>[];
  final a = _Parts(first);
  final b = _Parts(second);
  while (!a.isDone || !b.isDone) {
    if (a.text case final text?) {
      _add(firstAfter, text);
      _add(secondAfter, text.length);
      a.next();
      continue;
    }
    if (b.text case final text?) {
      _add(firstAfter, text.length);
      _add(secondAfter, text);
      b.next();
      continue;
    }
    if (a.isDone || b.isDone) {
      throw ArgumentError('The changes are for different texts');
    }
    final length = min(a.length, b.length);
    if (a.keeps && b.keeps) {
      _add(firstAfter, length);
      _add(secondAfter, length);
    } else if (b.keeps) {
      _add(firstAfter, -length);
    } else if (a.keeps) {
      _add(secondAfter, -length);
    }
    a.skip(length);
    b.skip(length);
  }
  return (firstAfter, secondAfter);
}

void _add(TextChange change, Object part) {
  if (part == 0 || part == '') return;
  final last = change.lastOrNull;
  if (part is String && last is String) {
    change.last = last + part;
  } else if (part is int && last is int && part.isNegative == last.isNegative) {
    change.last = last + part;
  } else {
    change.add(part);
  }
}

class _Parts {
  _Parts(this._change);

  final TextChange _change;
  int _index = 0;
  int _used = 0;

  bool get isDone => _index >= _change.length;

  String? get text => switch (isDone ? null : _change[_index]) {
    final String text => text,
    _ => null,
  };

  bool get keeps => (_change[_index] as int) > 0;

  int get length => (_change[_index] as int).abs() - _used;

  void next() {
    _index++;
    _used = 0;
  }

  void skip(int count) {
    _used += count;
    if (length == 0) next();
  }
}
