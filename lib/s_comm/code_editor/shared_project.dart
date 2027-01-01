// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:typed_data';

import 'package:collection/collection.dart';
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

/// The folder that something is in, or nothing for the project itself.
String codeFolderOf(String path) {
  final slash = path.lastIndexOf('/');
  return slash < 0 ? '' : path.substring(0, slash);
}

/// Whether something is in [folder], also further down.
bool isInCodeFolder(String path, String folder) =>
    folder.isEmpty || path.startsWith('$folder/');

/// What edits from another device changed here.
typedef ReceivedEdits = ({
  /// The edits to each file, each on top of the one before.
  Map<String, List<TextEdit>> files,

  /// Whether a file or folder was added, renamed or deleted.
  bool names,
});

/// Files that several people can edit at once.
///
/// Every device has its own copy. Once two copies have received the same edits
/// they hold the same files, whatever order the edits came in, and nobody's
/// typing is lost.
class SharedProject {
  SharedProject() : _document = CRDTDocument() {
    _names = CRDTMapHandler<String>(
      _document,
      _namesId,
      handlerType: 'CodeFileNames',
    );
  }

  /// Opens what [save] returned, on this or another device.
  ///
  /// Throws a [FormatException] if [saved] can't be read or isn't complete.
  factory SharedProject.open(Uint8List saved) {
    final project = SharedProject()..receive(saved);
    if (project.isMissingEdits) {
      project.dispose();
      throw const FormatException('Some edits are missing');
    }
    return project;
  }

  static const _namesId = 'files';

  /// With more edits than this at once, [receive] only looks at what they did
  /// together, as it goes through the whole text each time.
  static const _mostOneByOne = 40;

  final CRDTDocument _document;
  late final CRDTMapHandler<String> _names;

  /// Edits that build on others we haven't received yet.
  final Map<OperationId, Change> _waiting = {};

  /// The files' names by their ids, in the order to show them. Two people may
  /// have given the same name at the same time.
  ///
  /// A file in a folder has the folder in its name, as in `game/snake.py`.
  Map<String, String> get files => {
    for (final MapEntry(:key, :value)
        in _names.value.entries
            .where((entry) => !_isFolder(entry.value))
            .sorted(
              (a, b) =>
                  switch (compareAsciiLowerCaseNatural(a.value, b.value)) {
                    0 => a.key.compareTo(b.key),
                    final order => order,
                  },
            ))
      key: value,
  };

  /// The folders that were made, which stay when they are empty, are in
  /// [_names] too, with a slash at the end.
  static bool _isFolder(String name) => name.endsWith('/');

  /// All folders, also those that are only in a file's name.
  Set<String> get folders {
    final folders = <String>{};
    for (final name in _names.value.values) {
      // For `game/`, this is the folder itself.
      var folder = codeFolderOf(name);
      while (folder.isNotEmpty && folders.add(folder)) {
        folder = codeFolderOf(folder);
      }
    }
    return folders;
  }

  CRDTFugueTextHandler _handler(String file) =>
      _document.handler(CRDTFugueTextHandler.spec, 'file:$file');

  /// The text of a file, also of a deleted one.
  String textOf(String file) => _handler(file).value;

  /// Whether an edit got lost or is late. [version] tells the others what to
  /// send again.
  bool get isMissingEdits => _waiting.isNotEmpty;

  /// What this copy has, for [editsSince] on another device.
  Uint8List get version => _document.getVersionVector().toBytes();

  /// Whether this copy has everything that was there at [version].
  bool has(Uint8List version) => _document
      .getVersionVector()
      .isStrictlyNewerOrEqualThan(VersionVector.fromBytes(version));

  /// Whether nothing was done since [version].
  bool isIn(Uint8List version) => covers(version, this.version);

  /// Whether [version] has everything that [other] has.
  static bool covers(Uint8List version, Uint8List other) =>
      VersionVector.fromBytes(
        version,
      ).isStrictlyNewerOrEqualThan(VersionVector.fromBytes(other));

  static Uint8List together(Uint8List version, Uint8List other) =>
      VersionVector.fromBytes(
        version,
      ).merged(VersionVector.fromBytes(other)).toBytes();

  /// The [version] of a project that nobody has touched yet.
  static final Uint8List nothing = VersionVector({}).toBytes();

  /// Whether nobody has ever added a file.
  bool get isEmpty => _document.getVersionVector().isEmpty;

  Uint8List editsSince(Uint8List version) => _encode(
    _document.exportChanges(
      fromVersionVector: VersionVector.fromBytes(version),
    ),
  );

  /// The names of the files that were edited, added or renamed since
  /// [version], and are still there.
  List<String> changedSince(Uint8List version) {
    final edited = <String>{};
    final named = <String>[];
    for (final change in _document.exportChanges(
      fromVersionVector: VersionVector.fromBytes(version),
    )) {
      final handler = _handlerOf(change);
      handler == _namesId
          // It has the file's id in it.
          ? named.add(latin1.decode(change.payloadBytes()))
          : edited.add(handler);
    }
    return [
      for (final MapEntry(:key, :value) in files.entries)
        if (edited.contains('file:$key') ||
            named.any((change) => change.contains(key)))
          value,
    ];
  }

  /// Everything in this copy, with its history.
  Uint8List save() => _encode(_document.exportChanges());

  /// Adds an empty file, and returns its id with the edits for the other
  /// devices.
  ({String file, Uint8List edits}) add(String name) {
    final file = _document.newHandlerId();
    return (file: file, edits: _change(() => _names.set(file, name)));
  }

  /// Takes a deleted file back in.
  Uint8List putBack(String file, String name) =>
      _change(() => _names.set(file, name));

  /// A file that someone else deletes at the same time stays deleted.
  Uint8List rename(String file, String name) => _change(() {
    _keepFolderOf(file);
    _names.update(file, name);
  });

  Uint8List delete(String file) => _change(() {
    _keepFolderOf(file);
    _names.delete(file);
  });

  Uint8List addFolder(String folder) => _change(() => _makeFolder(folder));

  void _makeFolder(String folder) =>
      _names.set(_document.newHandlerId(), '$folder/');

  /// A folder stays when its last file goes.
  void _keepFolderOf(String file) {
    final names = {..._names.value};
    final folder = codeFolderOf(names.remove(file) ?? '');
    if (folder.isEmpty) return;
    if (!names.values.any((name) => isInCodeFolder(name, folder))) {
      _makeFolder(folder);
    }
  }

  /// Renames or moves a folder with everything in it. What someone else puts in
  /// at the same time stays in the old one.
  Uint8List renameFolder(String folder, String name) => _change(() {
    for (final MapEntry(:key, :value) in {..._names.value}.entries) {
      if (isInCodeFolder(value, folder)) {
        _names.update(key, '$name${value.substring(folder.length)}');
      }
    }
  });

  /// Deletes a folder with everything in it.
  Uint8List deleteFolder(String folder) => _change(() {
    for (final MapEntry(:key, :value) in {..._names.value}.entries) {
      if (isInCodeFolder(value, folder)) _names.delete(key);
    }
  });

  /// Makes an edit here, and returns it for the other devices.
  ///
  /// An emoji is replaced as a whole, even if the edit covers half of it.
  Uint8List edit(String file, TextEdit edit) {
    final handler = _handler(file);
    final current = handler.value;
    RangeError.checkValidRange(edit.start, edit.end, current.length);
    final start = RuneOffsets.runeIndex(current, edit.start);
    var end = RuneOffsets.runeIndex(current, edit.end);
    if (RuneOffsets.utf16Offset(current, end) < edit.end) end++;
    return _change(() {
      if (end > start) handler.delete(start, end - start);
      if (edit.text.isNotEmpty) handler.insert(start, edit.text);
    });
  }

  Uint8List _change(void Function() make) {
    final before = _document.getVersionVector();
    _document.runInTransaction(make);
    return _encode(_document.exportChanges(fromVersionVector: before));
  }

  /// Takes in edits from another device, and tells what they changed here.
  ///
  /// Edits may come late, twice or in any order. Throws a [FormatException] if
  /// [edits] can't be read.
  ReceivedEdits receive(Uint8List edits) {
    for (final change in _decode(edits)) {
      _waiting[change.id] = change;
    }
    final oneByOne = _waiting.length <= _mostOneByOne;
    final before = <String, String>{};
    final changed = <String, List<TextEdit>>{};
    var names = false;

    void compare(String file) {
      final now = textOf(file);
      final edit = textDifference(before[file]!, now);
      if (edit != null) (changed[file] ??= []).add(edit);
      before[file] = now;
    }

    var progress = true;
    while (progress && _waiting.isNotEmpty) {
      progress = false;
      for (final change in _waiting.values.toList()) {
        final handler = _handlerOf(change);
        final file = handler.startsWith('file:') ? handler.substring(5) : null;
        if (file != null) before[file] ??= textOf(file);
        try {
          _document.applyChange(change);
        } on CausallyNotReadyException {
          continue;
        }
        _waiting.remove(change.id);
        progress = true;
        if (handler == _namesId) names = true;
        if (file != null && oneByOne) compare(file);
      }
    }
    if (!oneByOne) before.keys.toList().forEach(compare);
    return (files: changed, names: names);
  }

  void dispose() => _document.dispose();

  /// Which part of the project [change] is about.
  static String _handlerOf(Change change) =>
      OperationEnvelopeCodec.decode(change.payloadBytes()).handlerId;

  static Uint8List _encode(List<Change> changes) =>
      ChangeCodec.encodeBlobs([for (final change in changes) change.toBytes()]);

  static List<Change> _decode(Uint8List edits) {
    try {
      final changes = [
        for (final blob in ChangeCodec.decodeBlobs(edits))
          Change.fromBytes(blob),
      ];
      // Throws for one that isn't about any part.
      changes.forEach(_handlerOf);
      return changes;
    } on FormatException {
      rethrow;
    } catch (e) {
      throw FormatException('Not a list of edits: $e');
    }
  }
}
