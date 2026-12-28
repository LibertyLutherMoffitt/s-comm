// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:typed_data';

import 'package:crdt_lf/crdt_lf.dart';

/// Replaces the text from [start] to [end] with [text]. Offsets are UTF-16, as
/// in Flutter's text fields and VS Code.
typedef TextEdit = ({int start, int end, String text});

/// The one edit that turns [before] into [after], or null if they are the same.
/// It never starts or ends inside an emoji.
TextEdit? textDifference(String before, String after) {
  if (before == after) return null;
  final shortest = before.length < after.length ? before.length : after.length;
  var start = 0;
  while (start < shortest &&
      before.codeUnitAt(start) == after.codeUnitAt(start)) {
    start++;
  }
  if (start > 0 && _isHighSurrogate(before.codeUnitAt(start - 1))) start--;
  var same = 0;
  while (same < shortest - start &&
      before.codeUnitAt(before.length - 1 - same) ==
          after.codeUnitAt(after.length - 1 - same)) {
    same++;
  }
  if (same > 0 && _isLowSurrogate(before.codeUnitAt(before.length - same))) {
    same--;
  }
  return (
    start: start,
    end: before.length - same,
    text: after.substring(start, after.length - same),
  );
}

bool _isHighSurrogate(int unit) => unit & 0xFC00 == 0xD800;

bool _isLowSurrogate(int unit) => unit & 0xFC00 == 0xDC00;

/// A file that several people can edit at once.
///
/// Every device has its own copy. Once two copies have received the same edits
/// they hold the same text, whatever order the edits came in, and nobody's
/// typing is lost.
class SharedText {
  SharedText() : _document = CRDTDocument() {
    _text = CRDTFugueTextHandler(_document, 'text');
  }

  /// Opens what [save] returned, on this or another device.
  ///
  /// Throws a [FormatException] if [saved] can't be read or isn't complete.
  factory SharedText.open(Uint8List saved) {
    final changes = _decode(saved);
    final text = SharedText();
    // All at once: [receive] looks at the whole text after every change.
    if (text._document.importChanges(changes) != changes.length) {
      text.dispose();
      throw const FormatException('Some edits are missing');
    }
    return text;
  }

  final CRDTDocument _document;
  late final CRDTFugueTextHandler _text;

  /// Edits that build on others we haven't received yet.
  final Map<OperationId, Change> _waiting = {};

  String get text => _text.value;

  /// Whether an edit got lost or is late. [version] tells the others what to
  /// send again.
  bool get isMissingEdits => _waiting.isNotEmpty;

  /// What this copy has, for [editsSince] on another device.
  Uint8List get version => _document.getVersionVector().toBytes();

  Uint8List editsSince(Uint8List version) => _encode(
    _document.exportChanges(
      fromVersionVector: VersionVector.fromBytes(version),
    ),
  );

  /// Everything in this copy, with its history.
  Uint8List save() => _encode(_document.exportChanges());

  /// Makes an edit here, and returns it for the other devices.
  ///
  /// An emoji is replaced as a whole, even if the edit covers half of it.
  Uint8List edit(TextEdit edit) {
    final before = _document.getVersionVector();
    final current = text;
    RangeError.checkValidRange(edit.start, edit.end, current.length);
    final start = RuneOffsets.runeIndex(current, edit.start);
    var end = RuneOffsets.runeIndex(current, edit.end);
    if (RuneOffsets.utf16Offset(current, end) < edit.end) end++;
    _document.runInTransaction(() {
      if (end > start) _text.delete(start, end - start);
      _text.insert(start, edit.text);
    });
    return _encode(_document.exportChanges(fromVersionVector: before));
  }

  /// Takes in edits from another device, and returns what they changed here,
  /// each on top of the one before.
  ///
  /// Edits may come late, twice or in any order. Throws a [FormatException] if
  /// [edits] can't be read.
  List<TextEdit> receive(Uint8List edits) {
    for (final change in _decode(edits)) {
      _waiting[change.id] = change;
    }
    final changed = <TextEdit>[];
    var before = text;
    var progress = true;
    while (progress && _waiting.isNotEmpty) {
      progress = false;
      for (final change in _waiting.values.toList()) {
        try {
          _document.applyChange(change);
        } on CausallyNotReadyException {
          continue;
        }
        _waiting.remove(change.id);
        progress = true;
        final after = text;
        final edit = textDifference(before, after);
        if (edit != null) changed.add(edit);
        before = after;
      }
    }
    return changed;
  }

  void dispose() => _document.dispose();

  static Uint8List _encode(List<Change> changes) =>
      ChangeCodec.encodeBlobs([for (final change in changes) change.toBytes()]);

  static List<Change> _decode(Uint8List edits) {
    try {
      return [
        for (final blob in ChangeCodec.decodeBlobs(edits))
          Change.fromBytes(blob),
      ];
    } on FormatException {
      rethrow;
    } catch (e) {
      throw FormatException('Not a list of edits: $e');
    }
  }
}
