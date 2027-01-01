// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/code_editor/code_colors.dart';
import 'package:fluffychat/s_comm/code_editor/code_file_list.dart';
import 'package:fluffychat/s_comm/code_editor/code_typing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// `|` is the cursor, and two of them are a selection.
TextEditingValue _value(String marked) {
  final start = marked.indexOf('|');
  final end = marked.lastIndexOf('|');
  return TextEditingValue(
    text: marked.replaceAll('|', ''),
    selection: TextSelection(
      baseOffset: start,
      extentOffset: end == start ? start : end - 1,
    ),
  );
}

String _marked(TextEditingValue value) {
  final TextSelection(:start, :end) = value.selection;
  final text = value.text.replaceRange(end, end, '|');
  return start == end ? text : text.replaceRange(start, start, '|');
}

void main() {
  /// Types [typed] at the cursor, or Backspace if it's empty.
  String type(String marked, String typed, {String language = 'python'}) {
    final before = _value(marked);
    final TextSelection(:start, :end) = before.selection;
    final from = typed.isEmpty && start == end ? start - 1 : start;
    return _marked(
      CodeTyping(language).formatEditUpdate(
        before,
        TextEditingValue(
          text: before.text.replaceRange(from, end, typed),
          selection: TextSelection.collapsed(offset: from + typed.length),
        ),
      ),
    );
  }

  test('a new line in Python starts where it belongs', () {
    expect(type('def f(x):|', '\n'), 'def f(x):\n    |');
    expect(type('  if x:  # why|', '\n'), '  if x:  # why\n      |');
    expect(type('    x = 1|', '\n'), '    x = 1\n    |');
    expect(type('for x in y:\n    pass|', '\n'), 'for x in y:\n    pass\n|');
    expect(type('\tif x:|', '\n'), '\tif x:\n\t\t|');
    expect(type('a|bc|d', '\n'), 'a\n|d');
    expect(type('  if x:|', '\n', language: 'dart'), '  if x:\n  |');
    expect(type('x|', 'y'), 'xy|');
  });

  test('a new line in Lua starts where it belongs', () {
    String lua(String marked, String typed) =>
        type(marked, typed, language: 'lua');
    for (final line in [
      'if x then',
      'else',
      'for i = 1, 3 do -- why',
      'repeat',
      'function M.f(a, b)',
      'local f = function()',
      'local t = {',
      'print(',
    ]) {
      expect(lua('  $line|', '\n'), '  $line\n    |');
    }
    for (final line in ['x = 1', 'if x then y() end', 'f(1, 2)', 'weekend']) {
      expect(lua('  $line|', '\n'), '  $line\n  |');
    }
    expect(lua('  return x|', '\n'), '  return x\n|');
  });

  test('what closes a block in Lua goes out', () {
    String lua(String marked, String typed) =>
        type(marked, typed, language: 'lua');
    expect(lua('if x then\n  y()\n  en|', 'd'), 'if x then\n  y()\nend|');
    expect(lua('if x then\n  els|', 'e'), 'if x then\nelse|');
    expect(lua('  t = {\n    |\n', '}'), '  t = {\n  }|\n');
    // It's already there, or is something else.
    expect(lua('  if x then\n  en|', 'd'), '  if x then\n  end|');
    expect(lua('do\n  return 1\nen|', 'd'), 'do\n  return 1\nend|');
    expect(lua('if x then\n  y = en|', 'd'), 'if x then\n  y = end|');
    expect(type('if x:\n  en|', 'd'), 'if x:\n  end|');
  });

  test('Backspace takes a whole indent', () {
    expect(type('if x:\n        |', ''), 'if x:\n    |');
    expect(type('      |x', ''), '    |x');
    expect(type('x    |', ''), 'x   |');
    expect(type('\t\t|', ''), '\t|');
    expect(type(' |', ''), '|');
  });

  test('Tab and Shift+Tab move lines in and out', () {
    String tab(String text) => _marked(indentCode(_value(text), 'python'));
    String back(String text) => _marked(outdentCode(_value(text), 'python'));
    expect(tab('|x'), '    |x');
    expect(tab('ab|'), 'ab  |');
    expect(tab('|a\n\nb|'), '|    a\n\n    b|');
    // The line that the selection only touches stays.
    expect(tab('|a\n|b'), '|    a\n|b');
    expect(back('|    a\n      b|'), '|a\n  b|');
    expect(back('    a|b'), 'a|b');
    expect(back('  |  a'), '|a');
    expect(back('a|'), 'a|');
  });

  test('comments go in and out', () {
    String toggle(String text, [String language = 'python']) =>
        _marked(toggleCodeComment(_value(text), language));
    expect(toggle('x = 1|'), '# x = 1|');
    expect(toggle('# x = 1|'), 'x = 1|');
    expect(toggle('|  if x:\n\n    y|'), '|  # if x:\n\n  #   y|');
    expect(toggle('|  # if x:\n\n  #   y|'), '|  if x:\n\n    y|');
    expect(toggle('x|', 'dart'), '// x|');
    expect(toggle('x|', 'md'), 'x|');
    expect(toggle('|'), '|');
  });

  test('Python files get their colours', () {
    expect(codeLanguageOf('game/Snake.PY'), 'python');
    expect(codeLanguageOf('a.b/Makefile'), '');
    expect(
      codeColors('def f():\n    return "x"', codeLanguageOf('a.py')),
      isNotEmpty,
    );
    expect(codeColors('hello', codeLanguageOf('notes.xyz')), isEmpty);
    expect(codeColors('hello', ''), isEmpty);
  });

  test('file names', () {
    expect(completeCodeFileName(' main '), 'main.py');
    expect(completeCodeFileName('game/read.me'), 'game/read.me');
    expect(completeCodeFileName('main', ending: '.lua'), 'main.lua');
    String? problem(
      String path, {
      List<String> files = const ['main.py', 'game/board.py'],
      List<String> folders = const ['game', 'Empty'],
    }) => codeNameProblem(path, files: files, folders: folders);
    expect(problem('util.py'), isNull);
    expect(problem('game/main.py'), isNull);
    expect(problem('new/main.py'), isNull);
    for (final bad in [
      '',
      ' ',
      'game/',
      '/etc/x.py',
      'a//b.py',
      '../x.py',
      'a/../b.py',
      r'a\b.py',
      'C:x.py',
      'Main.py',
      'GAME/Board.py',
      'empty',
      'main.py/x.py',
    ]) {
      expect(problem(bad), isNotNull, reason: bad);
    }
  });
}
