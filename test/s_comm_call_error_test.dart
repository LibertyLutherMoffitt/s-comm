// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/call_error.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('says why a call does not work', (tester) async {
    Future<void> show(Object error) => tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(body: SCommCallError(error)),
      ),
    );

    await show(lk.MediaConnectException());
    await tester.pumpAndSettle();
    expect(find.text('No connection to the server'), findsOneWidget);
    await show('Camera is busy');
    await tester.pumpAndSettle();
    expect(find.text('Camera is busy'), findsOneWidget);
  });
}
