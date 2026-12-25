// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/browser_back.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Back closes the newest dialog, and only dialogs', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        navigatorObservers: [SCommBrowserBack.observer()],
        home: const Text('page'),
      ),
    );
    expect(SCommBrowserBack.closePopup(), isFalse);

    for (final name in ['first', 'second']) {
      showDialog<void>(
        context: navigator.currentContext!,
        builder: (_) => Text(name),
      );
      await tester.pumpAndSettle();
    }
    expect(SCommBrowserBack.closePopup(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('second'), findsNothing);
    expect(find.text('first'), findsOneWidget);
    expect(SCommBrowserBack.closePopup(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('first'), findsNothing);
    expect(find.text('page'), findsOneWidget);
    expect(SCommBrowserBack.closePopup(), isFalse);

    // A page without an address of its own.
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Text('editor')),
    );
    await tester.pumpAndSettle();
    expect(find.text('editor'), findsOneWidget);
    expect(SCommBrowserBack.closePopup(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('editor'), findsNothing);
    expect(SCommBrowserBack.closePopup(), isFalse);
  });
}
