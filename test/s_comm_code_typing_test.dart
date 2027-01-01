// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/code_editor/code_colors.dart';
import 'package:fluffychat/s_comm/code_editor/code_file_list.dart';
import 'package:fluffychat/s_comm/code_editor/code_saves.dart';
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
    expect(codeFileNameProblem('main', ['util.py']), isNull);
    expect(codeFileNameProblem('game/main.py', []), isNull);
    for (final bad in [
      '',
      ' ',
      '/etc/x.py',
      'a//b.py',
      '../x.py',
      'a/../b.py',
      r'a\b.py',
      'C:x.py',
      'Main',
    ]) {
      expect(codeFileNameProblem(bad, ['main.py']), isNotNull, reason: bad);
    }
  });

  test('a save says what is in it', () {
    expect(describeCodeSave([]), 'Saved the shared code');
    expect(describeCodeSave(['a.py']), 'Saved the shared code: a.py');
    expect(
      describeCodeSave(['a.py', 'b.py', 'c.py']),
      'Saved the shared code: a.py, b.py and c.py',
    );
    expect(
      describeCodeSave(['a.py', 'b.py', 'c.py', 'd.py']),
      'Saved the shared code: a.py, b.py and 2 more files',
    );
  });
}
