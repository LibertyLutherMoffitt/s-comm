// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/compact_suggestions.dart';
import 'package:fluffychat/s_comm/enter_to_confirm.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Enter confirms, except on another button', (tester) async {
    var confirmed = 0;
    var cancelled = 0;
    final cancel = FocusNode();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EnterToConfirm(
            onConfirm: () async => confirmed++,
            child: Column(
              children: [
                const TextField(),
                TextButton(
                  focusNode: cancel,
                  onPressed: () => cancelled++,
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect((confirmed, cancelled), (1, 0));

    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect((confirmed, cancelled), (2, 0));

    cancel.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect((confirmed, cancelled), (2, 1));
  });

  test('a single letter after a colon is a smiley', () {
    bool smiley(String text) => SCommSuggestions.isSmiley(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
    );
    for (final text in ['haha :D', ':p', ':3', ':-D']) {
      expect(smiley(text), isTrue, reason: text);
    }
    for (final text in [':fi', '+:x', '@a', 'a:b', ':thumbs-u']) {
      expect(smiley(text), isFalse, reason: text);
    }
  });
}
