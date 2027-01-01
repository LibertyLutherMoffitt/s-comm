// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:fluffychat/s_comm/code_editor/code_colors.dart';
import 'package:fluffychat/s_comm/code_editor/code_typing.dart';
import 'package:fluffychat/s_comm/code_editor/shared_project.dart';
import 'package:fluffychat/s_comm/code_editor/text_change.dart';
import 'package:flutter/widgets.dart';

/// Where someone else is in the file, and what they have selected.
typedef OtherCursor = ({String name, Color color, TextSelection selection});

/// The text field's side of a file in a [SharedProject].
///
/// What is typed goes into the [SharedProject] and to the others. What they type
/// is put into the field without moving the cursor away from its place.
class SharedTextController extends TextEditingController {
  SharedTextController(
    this._project,
    this.file, {
    required String language,
    required this.toOthers,
  }) : _language = language,
       super.fromValue(
         TextEditingValue(
           text: _project.textOf(file),
           selection: const TextSelection.collapsed(offset: 0),
         ),
       ) {
    _color();
  }

  final SharedProject _project;

  /// The file's id in the project.
  final String file;

  /// A language's name or a file extension, for the colours and the indents.
  String get language => _language;
  String _language;
  set language(String language) {
    if (_language == language) return;
    _language = language;
    _color();
    notifyListeners();
  }

  /// Takes the edits made in this field for the other devices.
  final void Function(Uint8List edits) toOthers;

  /// Longer files stay without colours, so that typing doesn't lag.
  static const _longestColored = 100000;
  static const _undoSteps = 1000;
  static const _colorDelay = Duration(milliseconds: 200);

  /// Typing without a longer pause than this is undone at once.
  static const _undoPause = Duration(milliseconds: 700);

  /// How much is coloured above and below what is on the screen. Colouring
  /// everything makes the layout of a long file many times slower.
  static const _colorMargin = 4000;

  List<CodeColor> _colors = const [];
  TextRange _coloredRange = const TextRange(start: 0, end: 2 * _colorMargin);
  Timer? _colorTimer;
  final Map<String, OtherCursor> _others = {};

  /// What undoes the edits made here, the newest first. Each fits the text
  /// that the one before it leaves. Steps with the same number go together.
  final List<({int step, TextChange change})> _undo = [];

  /// The same for what was undone.
  final List<({int step, TextChange change})> _redo = [];
  int _step = 0;
  final Stopwatch _sinceEdit = Stopwatch();
  int? _typedUntil;

  /// By device or person, as given to [moveOther].
  Map<String, OtherCursor> get others => Map.unmodifiable(_others);

  @override
  set value(TextEditingValue newValue) {
    final edit = textDifference(text, newValue.text);
    if (edit != null) {
      final typesOn =
          edit.start == _typedUntil &&
          edit.end == edit.start &&
          !edit.text.contains('\n') &&
          _sinceEdit.elapsed < _undoPause;
      if (!typesOn) _step++;
      _typedUntil = edit.start + edit.text.length;
      _sinceEdit
        ..reset()
        ..start();
      _redo.clear();
      _undo.insert(0, (step: _step, change: _makeEdit(edit)));
      if (_undo.length > _undoSteps) _undo.removeLast();
    } else if (newValue.selection != selection) {
      _typedUntil = null;
    }
    super.value = newValue;
  }

  /// Shows edits from another device that the project has taken in.
  void receive(List<TextEdit> edits) {
    var newValue = value;
    for (final edit in edits) {
      final change = textChangeOf(edit, newValue.text.length);
      _fitIn(change, _undo);
      _fitIn(change, _redo);
      newValue = TextEditingValue(
        text: newValue.text.replaceRange(edit.start, edit.end, edit.text),
        selection: _moveSelection(newValue.selection, edit),
        composing: newValue.composing.isValid
            ? TextRange(
                start: _move(newValue.composing.start, edit),
                end: _move(newValue.composing.end, edit),
              )
            : TextRange.empty,
      );
      if (_typedUntil case final until?) _typedUntil = _move(until, edit);
      _moveAlong(edit);
    }
    super.value = newValue;
  }

  /// Shows where someone is, or that they left if [cursor] is null.
  void moveOther(String id, OtherCursor? cursor) {
    if (cursor == null) {
      _others.remove(id);
    } else {
      // Their text may be longer than ours for a moment.
      final length = text.length;
      _others[id] = (
        name: cursor.name,
        color: cursor.color,
        selection: TextSelection(
          baseOffset: cursor.selection.baseOffset.clamp(0, length),
          extentOffset: cursor.selection.extentOffset.clamp(0, length),
        ),
      );
    }
    notifyListeners();
  }

  /// Colours the part of the file around what is on the screen.
  void showColorsAround(int start, int end) {
    if (_coloredRange.start <= start &&
        (_coloredRange.end >= end || _coloredRange.end >= text.length)) {
      return;
    }
    _coloredRange = TextRange(
      start: max(0, start - _colorMargin),
      end: end + _colorMargin,
    );
    if (_colors.isNotEmpty) notifyListeners();
  }

  bool get canUndo => _undo.isNotEmpty;

  bool get canRedo => _redo.isNotEmpty;

  /// Takes back the last thing typed here, never what others typed.
  void undo() => _takeBack(_undo, _redo);

  void redo() => _takeBack(_redo, _undo);

  /// Moves the lines of the selection in, or puts in spaces at the cursor.
  void indent() => value = indentCode(value, language);

  /// Moves the lines of the selection out. Returns whether they could.
  bool outdent() {
    final before = text;
    value = outdentCode(value, language);
    return text != before;
  }

  /// Makes comments of the lines of the selection, or code again.
  void toggleComment() => value = toggleCodeComment(value, language);

  void _takeBack(
    List<({int step, TextChange change})> from,
    List<({int step, TextChange change})> to,
  ) {
    if (from.isEmpty) return;
    final step = from.first.step;
    var newText = text;
    var cursor = selection.extentOffset;
    while (from.isNotEmpty && from.first.step == step) {
      for (final edit in textEditsOf(from.removeAt(0).change)) {
        to.insert(0, (step: step, change: _makeEdit(edit, newText)));
        newText = newText.replaceRange(edit.start, edit.end, edit.text);
        cursor = edit.start + edit.text.length;
      }
    }
    _typedUntil = null;
    super.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(
        offset: cursor.clamp(0, newText.length),
      ),
    );
  }

  /// Puts [edit] into the file and returns what undoes it.
  TextChange _makeEdit(TextEdit edit, [String? before]) {
    before ??= text;
    final edits = _project.edit(file, edit);
    _moveAlong(edit);
    toOthers(edits);
    return textChangeOf((
      start: edit.start,
      end: edit.start + edit.text.length,
      text: before.substring(edit.start, edit.end),
    ), before.length + edit.text.length - (edit.end - edit.start));
  }

  /// Makes [steps] fit a text that [change] was made to.
  static void _fitIn(
    TextChange change,
    List<({int step, TextChange change})> steps,
  ) {
    for (var i = 0; i < steps.length; i++) {
      final step = steps[i];
      final (changeAfter, stepAfter) = transformTextChanges(
        change,
        step.change,
      );
      steps[i] = (step: step.step, change: stepAfter);
      change = changeAfter;
    }
  }

  static int _move(int offset, TextEdit edit) {
    if (offset <= edit.start) return offset;
    if (offset < edit.end) return edit.start;
    return offset + edit.text.length - (edit.end - edit.start);
  }

  static TextSelection _moveSelection(TextSelection selection, TextEdit edit) =>
      selection.isValid
      ? selection.copyWith(
          baseOffset: _move(selection.baseOffset, edit),
          extentOffset: _move(selection.extentOffset, edit),
        )
      : selection;

  /// Moves the others' cursors and the colours with the text.
  void _moveAlong(TextEdit edit) {
    _others.updateAll(
      (_, other) => (
        name: other.name,
        color: other.color,
        selection: _moveSelection(other.selection, edit),
      ),
    );
    _colors = [
      for (final color in _colors)
        if (color.end <= edit.start)
          color
        else
          (
            start: _move(color.start, edit),
            end: max(_move(color.start, edit), _move(color.end, edit)),
            style: color.style,
          ),
    ];
    _colorTimer?.cancel();
    _colorTimer = Timer(_colorDelay, () {
      _color();
      notifyListeners();
    });
  }

  void _color() => _colors = text.length > _longestColored
      ? const []
      : codeColors(text, language);

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final text = this.text;
    final composing = withComposing && value.isComposingRangeValid
        ? value.composing
        : TextRange.empty;
    final spans = <TextSpan>[];

    void add(int start, int end, TextStyle? style) {
      if (start < end) {
        spans.add(TextSpan(text: text.substring(start, end), style: style));
      }
    }

    /// Underlines the part that the keyboard is still working on.
    void addComposing(int start, int end, TextStyle? style) {
      final from = composing.isValid ? composing.start.clamp(start, end) : end;
      final to = composing.isValid ? composing.end.clamp(start, end) : end;
      add(start, from, style);
      add(
        from,
        to,
        (style ?? const TextStyle()).copyWith(
          decoration: TextDecoration.underline,
        ),
      );
      add(to, end, style);
    }

    var at = 0;
    for (final color in _colors) {
      if (color.end <= _coloredRange.start) continue;
      if (color.start >= _coloredRange.end) break;
      addComposing(at, color.start, null);
      addComposing(color.start, color.end, color.style);
      at = color.end;
    }
    addComposing(at, text.length, null);
    return TextSpan(style: style, children: spans);
  }

  @override
  void dispose() {
    _colorTimer?.cancel();
    super.dispose();
  }
}
