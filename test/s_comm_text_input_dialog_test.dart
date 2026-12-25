// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<BuildContext> pump(WidgetTester tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return context;
  }

  testWidgets('typing goes to the field and Enter confirms', (tester) async {
    final context = await pump(tester);
    String? result;
    showTextInputDialog(
      context: context,
      title: 'Name',
      validator: (text) => text.isEmpty ? 'empty' : null,
    ).then((text) => result = text);
    await tester.pumpAndSettle();

    // No tap first: the field has the focus.
    expect(tester.testTextInput.hasAnyClients, isTrue);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('empty'), findsOneWidget);

    tester.testTextInput.enterText('Alice');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(result, 'Alice');
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('several lines keep Enter for a new line', (tester) async {
    final context = await pump(tester);
    showTextInputDialog(context: context, title: 'Text', maxLines: 6);
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.keyboardType, TextInputType.multiline);
  });
}
