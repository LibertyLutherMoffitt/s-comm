// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/browser_back.dart';
import 'package:fluffychat/s_comm/keys/keyboard.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late BuildContext page;
  late FocusNode behind;

  Future<void> open(WidgetTester tester, {bool autofocus = false}) async {
    behind = FocusNode();
    addTearDown(behind.dispose);
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [SCommBrowserBack.observer()],
        builder: (_, child) => SCommKeyboard(child: child!),
        home: Focus(
          focusNode: behind,
          child: Builder(
            builder: (context) {
              page = context;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    showDialog<void>(
      context: page,
      builder: (_) => Scaffold(body: TextField(autofocus: autofocus)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  }

  testWidgets('Escape closes a dialog with a page in it', (tester) async {
    await open(tester, autofocus: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('keys go to the dialog, not to what is behind it', (
    tester,
  ) async {
    await open(tester);
    behind.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pump();
    expect(behind.hasPrimaryFocus, isFalse);
    behind.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
  });
}
