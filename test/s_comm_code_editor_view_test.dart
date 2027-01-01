// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/s_comm/code_editor/code_colors.dart';
import 'package:fluffychat/s_comm/code_editor/code_editor.dart';
import 'package:fluffychat/s_comm/code_editor/shared_project.dart';
import 'package:fluffychat/s_comm/code_editor/shared_text_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final projects = Expando<SharedProject>();

  /// Ann's and Bo's editors for one file, and what is on its way between them.
  ({
    SharedTextController ann,
    SharedTextController bo,
    List<Uint8List> toAnn,
    List<Uint8List> toBo,
    SharedProject annFile,
    SharedProject boFile,
  })
  open(String text) {
    final annFile = SharedProject();
    final file = annFile.add('main.dart').file;
    annFile.edit(file, (start: 0, end: 0, text: text));
    final boFile = SharedProject.open(annFile.save());
    final toAnn = <Uint8List>[];
    final toBo = <Uint8List>[];
    final ann = SharedTextController(
      annFile,
      file,
      language: 'dart',
      toOthers: toBo.add,
    );
    final bo = SharedTextController(
      boFile,
      file,
      language: 'dart',
      toOthers: toAnn.add,
    );
    addTearDown(ann.dispose);
    addTearDown(bo.dispose);
    projects[ann] = annFile;
    projects[bo] = boFile;
    return (
      ann: ann,
      bo: bo,
      toAnn: toAnn,
      toBo: toBo,
      annFile: annFile,
      boFile: boFile,
    );
  }

  void deliver(SharedTextController to, List<Uint8List> edits) {
    while (edits.isNotEmpty) {
      final received = projects[to]!.receive(edits.removeAt(0));
      to.receive(received.files[to.file] ?? const []);
    }
  }

  void replace(SharedTextController at, int start, int end, String text) =>
      at.value = TextEditingValue(
        text: at.text.replaceRange(start, end, text),
        selection: TextSelection.collapsed(offset: start + text.length),
      );

  test('the cursor stays at its place when others type', () {
    final room = open('one\ntwo\nthree');
    room.ann.selection = const TextSelection(baseOffset: 4, extentOffset: 7);
    replace(room.bo, 0, 0, 'zero\n');
    replace(room.bo, room.bo.text.length, room.bo.text.length, '!');
    deliver(room.ann, room.toAnn);
    expect(room.ann.text, 'zero\none\ntwo\nthree!');
    expect(room.ann.selection.textInside(room.ann.text), 'two');
  });

  test('one emoji can replace a similar one', () {
    final room = open('a🍉b');
    replace(room.ann, 1, 3, '🍊');
    deliver(room.bo, room.toBo);
    expect(room.annFile.textOf(room.ann.file), 'a🍊b');
    expect(room.bo.text, 'a🍊b');
  });

  test("undo takes back your own typing and leaves the others'", () {
    final room = open('name');
    replace(room.ann, 4, 4, ' = 1');
    replace(room.bo, 0, 0, 'final ');
    deliver(room.ann, room.toAnn);
    room.ann.undo();
    expect(room.ann.text, 'final name');
    room.ann.redo();
    expect(room.ann.text, 'final name = 1');
    deliver(room.bo, room.toBo);
    expect(room.bo.text, 'final name = 1');
    room.bo.undo();
    expect(room.bo.text, 'name = 1');
  });

  test('others keep their cursor while text moves', () {
    final room = open('one two');
    room.ann.moveOther('bo', (
      name: 'Bo',
      color: Colors.green,
      selection: const TextSelection.collapsed(offset: 4),
    ));
    replace(room.ann, 0, 0, '// ');
    expect(room.ann.others['bo']?.selection.extentOffset, 7);
    room.ann.moveOther('bo', null);
    expect(room.ann.others, isEmpty);
  });

  test('typing, undo and redo on both sides end up the same', () {
    const pieces = ['x', '\n', '🍉', '🍊', 'for (', '  '];
    for (var seed = 0; seed < 100; seed++) {
      final random = Random(seed);
      final room = open('void main() {\n  print("🍉");\n}\n');
      for (var step = 0; step < 100; step++) {
        final isAnn = random.nextBool();
        final me = isAnn ? room.ann : room.bo;
        final inbox = isAnn ? room.toAnn : room.toBo;
        switch (random.nextInt(8)) {
          case 0:
            me.undo();
          case 1:
            me.redo();
          case 2 || 3:
            if (inbox.isNotEmpty) deliver(me, [inbox.removeAt(0)]);
          default:
            final text = me.text;
            int whole(int at) =>
                at < text.length && text.codeUnitAt(at) & 0xFC00 == 0xDC00
                ? at + 1
                : at;
            final start = whole(random.nextInt(text.length + 1));
            final end = random.nextInt(3) == 0
                ? whole(min(text.length, start + random.nextInt(6)))
                : start;
            replace(me, start, end, pieces[random.nextInt(pieces.length)]);
        }
        expect(
          room.ann.text,
          room.annFile.textOf(room.ann.file),
          reason: 'seed $seed',
        );
        expect(
          room.bo.text,
          room.boFile.textOf(room.bo.file),
          reason: 'seed $seed',
        );
      }
      deliver(room.ann, room.toAnn);
      deliver(room.bo, room.toBo);
      expect(room.ann.text, room.bo.text, reason: 'seed $seed');
    }
  });

  test('colours fit the text', () {
    const text = 'final a = "🍉"; // note';
    final colors = codeColors(text, 'dart');
    expect(
      colors.map((color) => text.substring(color.start, color.end)),
      containsAll(['final', '"🍉"', '// note']),
    );
    expect(codeColors(text, 'nothing-known'), isEmpty);
  });

  testWidgets('two editors side by side', (tester) async {
    final room = open('void main() {\n  print("hi");\n}\n');
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            for (final controller in [room.ann, room.bo])
              Expanded(child: CodeEditor(controller: controller)),
          ],
        ),
      ),
    );
    final annField = find.byType(EditableText).first;
    await tester.tap(annField);
    await tester.pump();

    // Enter keeps the indent.
    final line = room.ann.text.indexOf(';') + 1;
    room.ann.selection = TextSelection.collapsed(offset: line);
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: room.ann.text.replaceRange(line, line, '\n'),
        selection: TextSelection.collapsed(offset: line + 1),
      ),
    );
    await tester.pump();
    expect(room.ann.text, 'void main() {\n  print("hi");\n  \n}\n');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    expect(room.ann.text, 'void main() {\n  print("hi");\n    \n}\n');

    deliver(room.bo, room.toBo);
    replace(room.bo, 0, 0, '// Bo\n');
    deliver(room.ann, room.toAnn);
    room.ann.moveOther('bo', (
      name: 'Bo',
      color: Colors.green,
      selection: room.bo.selection,
    ));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(room.ann.text, room.bo.text);

    // Ctrl+Z reaches our undo instead of the field's own.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(seconds: 1));
    expect(room.ann.text, startsWith('// Bo\nvoid main() {'));
    expect(room.ann.text, isNot(contains('    ')));
  });

  testWidgets('a long file is coloured where you look', (tester) async {
    final room = open(List.generate(2000, (i) => 'final a$i = $i;').join('\n'));
    await tester.pumpWidget(
      MaterialApp(home: CodeEditor(controller: room.ann)),
    );
    int coloredFrom() {
      var at = 0;
      final span = tester
          .state<EditableTextState>(find.byType(EditableText))
          .renderEditable
          .text!;
      for (final child in (span as TextSpan).children!.cast<TextSpan>()) {
        if (child.style != null) return at;
        at += child.text!.length;
      }
      return -1;
    }

    expect(coloredFrom(), 0);
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).last);
    scroll.position.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    expect(coloredFrom(), greaterThan(20000));
    expect(tester.takeException(), isNull);
  });
}
