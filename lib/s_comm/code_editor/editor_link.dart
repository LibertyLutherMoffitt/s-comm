// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:typed_data';

import 'package:fluffychat/s_comm/code_editor/shared_text.dart';
import 'package:fluffychat/s_comm/code_editor/text_change.dart';

/// Keeps an editor outside s-comm, such as VS Code, on the same text as a
/// [SharedText].
///
/// Only s-comm merges what people write. The editor numbers its changes by the
/// last one it got from here, so a change made to an older text can be fitted
/// in. Its side is `extensions/vscode/editor_link.js`.
class EditorLink {
  EditorLink(this._text, {required this.toEditor, required this.toOthers}) {
    toEditor({'type': 'open', 'text': _text.text});
  }

  final SharedText _text;

  /// Takes messages for the editor, in order. They can be sent as JSON.
  final void Function(Map<String, Object?> message) toEditor;

  /// Takes the editor's edits for the other devices.
  final void Function(Uint8List edits) toOthers;

  /// The changes the editor may not have seen when it made its next one.
  final List<TextChange> _recent = [];
  int _version = 0;

  /// Call with what [SharedText.receive] returned, or an edit made in s-comm.
  /// [lengthBefore] is the length of the text before the first of [edits].
  void changed(List<TextEdit> edits, {required int lengthBefore}) {
    var length = lengthBefore;
    for (final edit in edits) {
      final change = textChangeOf(edit, length);
      length += edit.text.length - (edit.end - edit.start);
      _remember(change);
      toEditor({'type': 'change', 'version': _version, 'change': change});
    }
  }

  /// Throws a [FormatException] if [message] makes no sense. The editor has to
  /// be opened again then.
  void fromEditor(Map<String, Object?> message) {
    final version = message['version'];
    final oldest = _version - _recent.length;
    if (version is! int || version < oldest || version > _version) {
      throw const FormatException('Not a version the editor can have');
    }
    _recent.removeRange(0, version - oldest);
    var length = _text.text.length;
    for (final change in _recent.reversed) {
      for (final part in change) {
        if (part is String) length -= part.length;
        if (part is int && part < 0) length -= part;
      }
    }
    var change = parseTextChange(message['change'], length);
    for (final missed in _recent) {
      (_, change) = transformTextChanges(missed, change);
    }
    for (final edit in textEditsOf(change)) {
      toOthers(_text.edit(edit));
    }
    _remember(change);
    toEditor({'type': 'done', 'version': _version});
  }

  void _remember(TextChange change) {
    _recent.add(change);
    _version++;
  }
}
