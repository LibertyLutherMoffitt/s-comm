// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:flutter/services.dart';

/// The language of a file by its name, as `codeColors` takes it.
String codeLanguageOf(String fileName) {
  final name = fileName.split('/').last.toLowerCase();
  final dot = name.lastIndexOf('.');
  final ending = dot < 0 ? '' : name.substring(dot + 1);
  return switch (ending) {
    'py' || 'pyw' || 'pyi' => 'python',
    _ => ending,
  };
}

/// How far one step goes in: as the file does it, or as the language's style
/// guide says.
String codeIndent(String text, String language) {
  if (RegExp(r'^\t', multiLine: true).hasMatch(text)) return '\t';
  return language == 'python' ? '    ' : '  ';
}

String? _commentStart(String language) => switch (language) {
  'python' || 'sh' || 'yaml' || 'yml' || 'toml' || 'rb' => '#',
  'dart' ||
  'js' ||
  'ts' ||
  'java' ||
  'kt' ||
  'c' ||
  'h' ||
  'cpp' ||
  'cs' ||
  'go' ||
  'rs' ||
  'swift' => '//',
  'sql' || 'lua' => '--',
  _ => null,
};

/// Moves the lines of the selection in, or puts in spaces up to the next step
/// at the cursor.
TextEditingValue indentCode(TextEditingValue value, String language) {
  final TextEditingValue(:text, :selection) = value;
  if (!selection.isValid) return value;
  final indent = codeIndent(text, language);
  if (selection.textInside(text).contains('\n')) {
    return _changeLines(
      value,
      (line) => line.trim().isEmpty ? line : '$indent$line',
    );
  }
  final column = selection.start - _lineStart(text, selection.start);
  final spaces = indent == '\t'
      ? indent
      : ' ' * (indent.length - column % indent.length);
  return TextEditingValue(
    text: text.replaceRange(selection.start, selection.end, spaces),
    selection: TextSelection.collapsed(offset: selection.start + spaces.length),
  );
}

/// Moves the lines of the selection out by one step.
TextEditingValue outdentCode(TextEditingValue value, String language) {
  final size = codeIndent(value.text, language).length;
  return _changeLines(
    value,
    (line) => line.startsWith('\t')
        ? line.substring(1)
        : line.substring(min(size, line.length - line.trimLeft().length)),
  );
}

/// Makes comments of the lines of the selection, or code again if they all are
/// comments.
TextEditingValue toggleCodeComment(TextEditingValue value, String language) {
  final mark = _commentStart(language);
  if (mark == null || !value.selection.isValid) return value;
  final (start, end) = _linesOf(value);
  final lines = value.text
      .substring(start, end)
      .split('\n')
      .where((line) => line.trim().isNotEmpty);
  if (lines.isEmpty) return value;
  if (lines.every((line) => line.trimLeft().startsWith(mark))) {
    return _changeLines(
      value,
      (line) => line.replaceFirst(RegExp('${RegExp.escape(mark)} ?'), ''),
    );
  }
  // All in one column, as far in as the line that is the least.
  final column = lines
      .map((line) => line.length - line.trimLeft().length)
      .reduce(min);
  return _changeLines(
    value,
    (line) => line.trim().isEmpty
        ? line
        : '${line.substring(0, column)}$mark ${line.substring(column)}',
  );
}

int _lineStart(String text, int at) =>
    at == 0 ? 0 : text.lastIndexOf('\n', at - 1) + 1;

/// From the start of the first selected line to the end of the last.
(int, int) _linesOf(TextEditingValue value) {
  final TextEditingValue(:text, :selection) = value;
  // A line that is only selected up to its start doesn't count.
  final last = !selection.isCollapsed && text[selection.end - 1] == '\n'
      ? selection.end - 1
      : selection.end;
  final end = text.indexOf('\n', last);
  return (_lineStart(text, selection.start), end < 0 ? text.length : end);
}

TextEditingValue _changeLines(
  TextEditingValue value,
  String Function(String line) change,
) {
  final TextEditingValue(:text, :selection) = value;
  if (!selection.isValid) return value;
  final (start, end) = _linesOf(value);
  final before = text.substring(start, end).split('\n');
  final after = [for (final line in before) change(line)];

  /// Keeps its place from the end of its line, where nothing changes.
  int move(int offset) {
    if (offset > end) {
      return offset + after.join('\n').length - (end - start);
    }
    var oldStart = start;
    var newStart = start;
    for (var i = 0; i < before.length; i++) {
      final fromEnd = oldStart + before[i].length - offset;
      if (fromEnd >= 0) return newStart + max(0, after[i].length - fromEnd);
      oldStart += before[i].length + 1;
      newStart += after[i].length + 1;
    }
    return newStart;
  }

  return TextEditingValue(
    text: text.replaceRange(start, end, after.join('\n')),
    selection: TextSelection(
      // Whole lines stay selected with what was put in front of them.
      baseOffset: selection.baseOffset == start && !selection.isCollapsed
          ? start
          : move(selection.baseOffset),
      extentOffset: selection.extentOffset == start && !selection.isCollapsed
          ? start
          : move(selection.extentOffset),
    ),
  );
}

/// Indents new lines, and deletes an indent at once.
class CodeTyping extends TextInputFormatter {
  const CodeTyping(this.language);

  final String language;

  /// The lines after which the next one goes in, and out.
  static final _blocks = {
    'python': (
      opens: RegExp(r':\s*(#.*)?$'),
      ends: RegExp(r'^\s*(return|pass|break|continue|raise)\b'),
    ),
    'lua': (
      opens: RegExp(
        r'(\b(then|do|else|repeat)|\bfunction\b[^()]*\([^()]*\)|[{(])'
        r'\s*(--.*)?$',
      ),
      ends: RegExp(r'^\s*(return|break|goto)\b'),
    ),
  };

  /// What goes out a step once it's typed, as it closes a block.
  static final _closesBlock = {'lua': RegExp(r'^[ \t]+(end|else|until|[})])$')};

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final old = oldValue.selection;
    final cursor = newValue.selection.baseOffset;
    if (!old.isValid || !newValue.selection.isCollapsed) return newValue;
    final grownBy = newValue.text.length - oldValue.text.length;
    if (cursor == old.start + 1 &&
        grownBy == 1 - (old.end - old.start) &&
        newValue.text[old.start] == '\n') {
      return _newLine(newValue, cursor);
    }
    if (old.isCollapsed && grownBy == 1 && cursor == old.start + 1) {
      return _closeBlock(newValue, cursor);
    }
    if (old.isCollapsed && grownBy == -1 && cursor == old.start - 1) {
      return _deleteIndent(oldValue, newValue);
    }
    return newValue;
  }

  TextEditingValue _newLine(TextEditingValue value, int cursor) {
    final text = value.text;
    final line = text.substring(_lineStart(text, cursor - 1), cursor - 1);
    final indent = _indentAfter(line, codeIndent(text, language));
    return TextEditingValue(
      text: text.replaceRange(cursor, cursor, indent),
      selection: TextSelection.collapsed(offset: cursor + indent.length),
    );
  }

  String _indentAfter(String line, String step) {
    final indent = _indentOf(line);
    final blocks = _blocks[language];
    if (blocks == null) return indent;
    if (blocks.opens.hasMatch(line)) return '$indent$step';
    return blocks.ends.hasMatch(line) ? _stepOut(indent, step) : indent;
  }

  static String _indentOf(String line) => RegExp(r'^[ \t]*').stringMatch(line)!;

  static String _stepOut(String indent, String step) => indent.endsWith(step)
      ? indent.substring(0, indent.length - step.length)
      : indent;

  /// Only if the line is still as far in as what's in the block. Otherwise
  /// someone already moved it.
  TextEditingValue _closeBlock(TextEditingValue value, int cursor) {
    final text = value.text;
    final start = _lineStart(text, cursor);
    final line = text.substring(start, cursor);
    if (_closesBlock[language]?.hasMatch(line) != true) return value;
    if (cursor < text.length && text[cursor] != '\n') return value;
    final before = text
        .substring(0, start)
        .split('\n')
        .lastWhere((line) => line.trim().isNotEmpty, orElse: () => '');
    final step = codeIndent(text, language);
    final indent = _indentOf(line);
    final blocks = _blocks[language]!;
    final inBlock = blocks.opens.hasMatch(before)
        ? '${_indentOf(before)}$step'
        : _indentOf(before);
    if (indent != inBlock) return value;
    final out = _stepOut(indent, step);
    return TextEditingValue(
      text: text.replaceRange(start, start + indent.length, out),
      selection: TextSelection.collapsed(
        offset: cursor - indent.length + out.length,
      ),
    );
  }

  /// Backspace between the spaces at the start of a line goes back a step.
  TextEditingValue _deleteIndent(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = oldValue.text;
    final cursor = oldValue.selection.start;
    final start = _lineStart(text, cursor);
    final column = cursor - start;
    final step = codeIndent(text, language).length;
    if (step == 1 ||
        column < 2 ||
        text.substring(start, cursor).trim().isNotEmpty ||
        text.substring(start, cursor).contains('\t')) {
      return newValue;
    }
    final to = start + (column - 1) ~/ step * step;
    return TextEditingValue(
      text: text.replaceRange(to, cursor, ''),
      selection: TextSelection.collapsed(offset: to),
    );
  }
}
