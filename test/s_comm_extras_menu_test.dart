// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/s_comm/extras_menu.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    await AppSettings.store.clear();
  });

  testWidgets('S-Comm Extras opens its own menu', (tester) async {
    final chosen = <AddPopupMenuActions>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomLeft,
            child: Builder(
              builder: (button) => PopupMenuButton<AddPopupMenuActions>(
                onSelected: (_) => SCommExtrasMenu.open(button, chosen.add),
                itemBuilder: (context) => [SCommExtrasMenu.entry(context)],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> open() async {
      await tester.tap(find.byType(PopupMenuButton<AddPopupMenuActions>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('S-Comm Extras'));
      await tester.pumpAndSettle();
    }

    await open();
    expect(tester.takeException(), isNull);
    // Everything is there without changing a setting. Location is only on
    // phones, which a test isn't.
    for (final item in [
      'Start poll',
      'Insert a time',
      'Create an event',
      'Start a game',
      'Share an article',
    ]) {
      expect(find.text(item), findsOneWidget, reason: item);
    }
    await tester.tap(find.text('Create an event'));
    await tester.pumpAndSettle();
    expect(chosen, [AddPopupMenuActions.event]);

    await SCommSettings.events.setItem(false);
    await open();
    expect(find.text('Create an event'), findsNothing);
    expect(find.text('Insert a time'), findsOneWidget);
  });
}
