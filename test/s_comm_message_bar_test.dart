// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/message_bar.dart';
import 'package:fluffychat/widgets/layouts/two_column_layout.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final wide in [false, true]) {
    testWidgets('a message is seen, wide: $wide', (tester) async {
      const page = Scaffold(body: Text('page'));
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: wide
              ? const TwoColumnLayout(mainView: page, sideView: page)
              : page,
        ),
      );
      sCommShowMessage('Bob declined', context: navigator.currentContext);
      await tester.pump();
      expect(find.text('Bob declined'), findsOneWidget);
    });
  }
}
