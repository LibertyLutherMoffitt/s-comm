// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:fluffychat/s_comm/code_editor/shared_project.dart';
import 'package:fluffychat/s_comm/code_editor/text_change.dart';
import 'package:flutter_test/flutter_test.dart';

const _pieces = [
  'a',
  'x',
  '\n',
  '    ',
  'for (',
  'return x;\n',
  '🍉',
  'é',
  '日本',
];

String _apply(String text, List<TextEdit> edits) => edits.fold(
  text,
  (text, edit) => text.replaceRange(edit.start, edit.end, edit.text),
);

/// Typing, deleting or replacing, somewhere in [text].
TextEdit _randomEdit(Random random, String text) {
  final removes = text.isNotEmpty && random.nextInt(5) < 2;
  // Not in the middle of an emoji, where no editor puts the cursor.
  int whole(int at) =>
      at < text.length && text.codeUnitAt(at) & 0xFC00 == 0xDC00 ? at + 1 : at;
  final start = whole(random.nextInt(text.length + 1));
  final end = removes
      ? whole(min(text.length, start + random.nextInt(8)))
      : start;
  final types = !removes || random.nextInt(4) == 0;
  return (
    start: start,
    end: end,
    text: types ? _pieces[random.nextInt(_pieces.length)] : '',
  );
}

/// A project with one file, which everyone has from the start.
class _File {
  _File() : this.open(_empty);

  _File.open(Uint8List saved) : project = SharedProject.open(saved);

  static final _empty = (SharedProject()..add('main.py')).save();

  final SharedProject project;
  String get _file => project.files.keys.single;
  String get text => project.textOf(_file);
  Uint8List edit(TextEdit edit) => project.edit(_file, edit);
  List<TextEdit> receive(Uint8List edits) =>
      project.receive(edits).files[_file] ?? const [];
  Uint8List save() => project.save();
  Uint8List get version => project.version;
  Uint8List editsSince(Uint8List version) => project.editsSince(version);
  bool get isMissingEdits => project.isMissingEdits;
}

void main() {
  group('SharedProject', () {
    test('keeps what two people typed in the same place', () {
      final ann = _File()..edit((start: 0, end: 0, text: 'print();'));
      final bo = _File.open(ann.save());
      final fromAnn = ann.edit((start: 6, end: 6, text: '"hello"'));
      final fromBo = bo.edit((start: 6, end: 6, text: 'name'));
      ann.receive(fromBo);
      bo.receive(fromAnn);
      expect(ann.text, bo.text);
      expect(ann.text, anyOf('print("hello"name);', 'print(name"hello");'));
    });

    test('says which edits are missing', () {
      final ann = _File();
      final first = ann.edit((start: 0, end: 0, text: 'one'));
      final second = ann.edit((start: 3, end: 3, text: ' two'));
      final bo = _File();
      expect(bo.receive(second), isEmpty);
      expect(bo.isMissingEdits, isTrue);
      expect(bo.text, '');
      bo.receive(ann.editsSince(bo.version));
      expect(bo.isMissingEdits, isFalse);
      expect(bo.text, 'one two');
      expect(bo.receive(first), isEmpty);
      expect(bo.text, 'one two');
    });

    test('replaces an emoji as a whole', () {
      final text = _File()..edit((start: 0, end: 0, text: 'a🍉b'));
      text.edit((start: 2, end: 3, text: '-'));
      expect(text.text, 'a-b');
    });

    test('refuses what is not an edit', () {
      final text = _File()..edit((start: 0, end: 0, text: 'fine'));
      for (final bytes in [
        [1, 2, 3],
        [255, 255, 255, 255, 255, 255],
        utf8.encode('{"edit": true}'),
      ]) {
        expect(
          () => text.receive(Uint8List.fromList(bytes)),
          throwsFormatException,
        );
      }
      expect(text.text, 'fine');
    });

    test("doesn't open a save with a part missing", () {
      final text = _File()..edit((start: 0, end: 0, text: 'one'));
      final version = text.version;
      text.edit((start: 3, end: 3, text: ' two'));
      expect(() => _File.open(text.editsSince(version)), throwsFormatException);
    });

    test('ends up the same everywhere, in any order', () {
      for (var seed = 0; seed < 40; seed++) {
        final random = Random(seed);
        final people = List.generate(4, (_) => _File());
        final shown = List.filled(4, '');
        final inbox = List.generate(4, (_) => <Uint8List>[]);

        void receive(int i) {
          final edits = inbox[i].removeAt(random.nextInt(inbox[i].length));
          shown[i] = _apply(shown[i], people[i].receive(edits));
          if (random.nextInt(20) == 0) people[i].receive(edits);
        }

        for (var step = 0; step < 200; step++) {
          final i = random.nextInt(4);
          // Now and then somebody is offline for a while.
          final offline = (step ~/ 40 + i) % 4 == 0;
          while (!offline && inbox[i].isNotEmpty && random.nextInt(3) > 0) {
            receive(i);
          }
          final edits = people[i].edit(_randomEdit(random, people[i].text));
          shown[i] = people[i].text;
          for (var other = 0; other < 4; other++) {
            if (other != i) inbox[other].add(edits);
          }
        }
        for (var i = 0; i < 4; i++) {
          while (inbox[i].isNotEmpty) {
            receive(i);
          }
        }
        for (var i = 0; i < 4; i++) {
          expect(people[i].isMissingEdits, isFalse, reason: 'seed $seed');
          expect(people[i].text, people.first.text, reason: 'seed $seed');
          expect(shown[i], people[i].text, reason: 'seed $seed');
        }
        expect(
          _File.open(people.last.save()).text,
          people.first.text,
          reason: 'seed $seed',
        );
      }
    });
  });

  test('files are added, renamed and deleted everywhere', () {
    final ann = SharedProject();
    final bo = SharedProject();
    final (:file, :edits) = ann.add('main.py');
    expect(bo.receive(edits).names, isTrue);
    expect(bo.files, {file: 'main.py'});
    expect(ann.isIn(bo.version), isTrue);
    final saved = bo.version;

    // Ann renames it while Bo writes in it and adds another.
    final renamed = ann.rename(file, 'game/Snake 10.py');
    final written = bo.edit(file, (start: 0, end: 0, text: 'x = 1'));
    final other = bo.add('game/snake 9.py');
    ann
      ..receive(written)
      ..receive(other.edits);
    bo.receive(renamed);
    for (final project in [ann, bo]) {
      expect(project.files.values, ['game/snake 9.py', 'game/Snake 10.py']);
      expect(project.textOf(file), 'x = 1');
      expect(project.isIn(saved), isFalse);
      expect(project.has(saved), isTrue);
      expect(project.changedSince(saved), project.files.values);
    }

    // Deleting wins over a new name, and nothing is lost.
    final deleted = ann.delete(file);
    final again = bo.rename(file, 'other.py');
    ann.receive(again);
    bo.receive(deleted);
    for (final project in [ann, bo]) {
      expect(project.files, {other.file: 'game/snake 9.py'});
    }
    ann.receive(bo.putBack(file, 'back.py'));
    expect(ann.files[file], 'back.py');
    expect(SharedProject.open(ann.save()).textOf(file), 'x = 1');
  });

  test('folders hold files, and stay without them', () {
    final ann = SharedProject();
    final bo = SharedProject();
    void both(Uint8List edits) => bo.receive(edits);
    void expectBoth(List<String> files, Set<String> folders) {
      for (final project in [ann, bo]) {
        expect(project.files.values, files);
        expect(project.folders, folders);
      }
    }

    both(ann.addFolder('docs'));
    final (:file, :edits) = ann.add('game/parts/snake.py');
    both(edits);
    both(ann.add('main.py').edits);
    expectBoth(
      ['game/parts/snake.py', 'main.py'],
      {'docs', 'game', 'game/parts'},
    );

    // A folder takes what is in it along, and no other that sounds like it.
    both(ann.add('games.py').edits);
    both(ann.renameFolder('game', 'docs/play'));
    expectBoth(
      ['docs/play/parts/snake.py', 'games.py', 'main.py'],
      {'docs', 'docs/play', 'docs/play/parts'},
    );

    both(ann.rename(file, 'snake.py'));
    expectBoth(
      ['games.py', 'main.py', 'snake.py'],
      {'docs', 'docs/play', 'docs/play/parts'},
    );
    both(ann.deleteFolder('docs/play'));
    expectBoth(['games.py', 'main.py', 'snake.py'], {'docs'});

    // What someone adds meanwhile isn't lost.
    final late = bo.add('docs/new.py').edits;
    both(ann.deleteFolder('docs'));
    ann.receive(late);
    expectBoth(['docs/new.py', 'games.py', 'main.py', 'snake.py'], {'docs'});
  });

  test('a lot of edits at once give the same as one by one', () {
    final random = Random(1);
    final ann = _File();
    final start = ann.version;
    final shown = _File();
    for (var i = 0; i < 300; i++) {
      ann.edit(_randomEdit(random, ann.text));
    }
    final edits = shown.receive(ann.editsSince(start));
    expect(edits.length, 1);
    expect(_apply('', edits), ann.text);
    expect(shown.text, ann.text);
  });

  test('changes fit after each other in either order', () {
    for (var seed = 0; seed < 2000; seed++) {
      final random = Random(seed);
      final text = List.generate(
        random.nextInt(12),
        (_) => _pieces[random.nextInt(_pieces.length)],
      ).join();
      final first = textChangeOf(_randomEdit(random, text), text.length);
      final second = textChangeOf(_randomEdit(random, text), text.length);
      final (firstAfter, secondAfter) = transformTextChanges(first, second);
      String apply(String text, TextChange change) =>
          _apply(text, textEditsOf(change));
      expect(
        apply(apply(text, first), secondAfter),
        apply(apply(text, second), firstAfter),
        reason: 'seed $seed',
      );
    }
  });
}
