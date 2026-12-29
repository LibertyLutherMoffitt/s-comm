// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:fluffychat/s_comm/code_editor/shared_text.dart';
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

void main() {
  group('SharedText', () {
    test('keeps what two people typed in the same place', () {
      final ann = SharedText()..edit((start: 0, end: 0, text: 'print();'));
      final bo = SharedText.open(ann.save());
      final fromAnn = ann.edit((start: 6, end: 6, text: '"hello"'));
      final fromBo = bo.edit((start: 6, end: 6, text: 'name'));
      ann.receive(fromBo);
      bo.receive(fromAnn);
      expect(ann.text, bo.text);
      expect(ann.text, anyOf('print("hello"name);', 'print(name"hello");'));
    });

    test('says which edits are missing', () {
      final ann = SharedText();
      final first = ann.edit((start: 0, end: 0, text: 'one'));
      final second = ann.edit((start: 3, end: 3, text: ' two'));
      final bo = SharedText();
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
      final text = SharedText()..edit((start: 0, end: 0, text: 'a🍉b'));
      text.edit((start: 2, end: 3, text: '-'));
      expect(text.text, 'a-b');
    });

    test('refuses what is not an edit', () {
      final text = SharedText()..edit((start: 0, end: 0, text: 'fine'));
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
      final text = SharedText()..edit((start: 0, end: 0, text: 'one'));
      final version = text.version;
      text.edit((start: 3, end: 3, text: ' two'));
      expect(
        () => SharedText.open(text.editsSince(version)),
        throwsFormatException,
      );
    });

    test('ends up the same everywhere, in any order', () {
      for (var seed = 0; seed < 40; seed++) {
        final random = Random(seed);
        final people = List.generate(4, (_) => SharedText());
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
          SharedText.open(people.last.save()).text,
          people.first.text,
          reason: 'seed $seed',
        );
      }
    });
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
