// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/notification_hooks/hooks_settings.dart';
import 'package:fluffychat/s_comm/notification_hooks/notification_hook.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/settings_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    await NotificationHook.save([]);
    await SCommSettings.allowedHooks.reset();
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: NotificationHooksSettings()),
    );
  }

  Finder field(String label) => find.widgetWithText(TextField, label);

  testWidgets('write, try and save a hook', (tester) async {
    await open(tester);
    await tester.tap(find.text('New hook'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Try it'));
    await tester.pump();
    expect(find.textContaining('Sender: Sintfoap\nWC: 11'), findsOneWidget);

    await tester.enterText(field('Script'), 'print("hi") return false');
    await tester.tap(find.text('Try it'));
    await tester.pump();
    expect(find.text('No notification'), findsOneWidget);
    expect(find.text('hi'), findsOneWidget);

    await tester.enterText(field('Script'), 'return return');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('line 1: '), findsOneWidget);
    expect(NotificationHook.load(), isEmpty);

    await tester.enterText(field('Name'), 'Quiet');
    await tester.enterText(field('Script'), 'return false');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Quiet'), findsOneWidget);
    expect(NotificationHook.load().single.script, 'return false');
    expect(NotificationHook.loadActive(), hasLength(1));
  });

  testWidgets('a hook changed elsewhere runs only once allowed', (
    tester,
  ) async {
    // As the settings sync would store them.
    await NotificationHook.save(const [
      NotificationHook(name: 'Synced', script: 'return false'),
    ]);
    await open(tester);
    Switch toggle() => tester.widget(find.byType(Switch));
    expect(NotificationHook.loadActive(), isEmpty);
    expect(toggle().value, isFalse);
    expect(find.textContaining('New or changed elsewhere'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('return false'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(NotificationHook.loadActive(), isEmpty);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Allow'));
    await tester.pumpAndSettle();
    expect(NotificationHook.loadActive(), hasLength(1));
    expect(toggle().value, isTrue);

    await NotificationHook.save(const [
      NotificationHook(name: 'Synced', script: 'return "changed"'),
    ]);
    await tester.pumpAndSettle();
    expect(NotificationHook.loadActive(), isEmpty);
    expect(toggle().value, isFalse);
  });

  test('allowing hooks is never synced', () {
    expect(
      sCommSyncedSettings,
      isNot(contains(SCommSettings.allowedHooks.key)),
    );
  });

  testWidgets('saving finds the hook after a sync moved it', (tester) async {
    const one = NotificationHook(name: 'One', script: '');
    const two = NotificationHook(name: 'Two', script: '');
    await NotificationHook.save(const [one, two]);
    await open(tester);
    await tester.tap(find.text('One'));
    await tester.pumpAndSettle();
    await NotificationHook.save([two, one.withEnabled(false)]);

    await tester.enterText(field('Name'), 'Uno');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(NotificationHook.load().map((h) => (h.name, h.enabled)), [
      ('Two', true),
      ('Uno', false),
    ]);

    await one.replaceWith(null);
    expect(NotificationHook.load(), hasLength(2), reason: 'already gone');
    await one.replaceWith(one);
    expect(NotificationHook.load(), hasLength(3), reason: 'not lost');
  });

  testWidgets('switch off, reorder and delete hooks', (tester) async {
    await NotificationHook.save(const [
      NotificationHook(name: 'One', script: ''),
      NotificationHook(name: 'Two', script: ''),
    ]);
    await NotificationHook.load().first.allow();
    await open(tester);
    String stored() => NotificationHook.load()
        .map((h) => '${h.name} ${h.enabled ? 'on' : 'off'}')
        .join(', ');

    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(stored(), 'One off, Two on');

    await tester.timedDrag(
      find.byIcon(Icons.drag_handle_outlined).first,
      const Offset(0, 90),
      const Duration(milliseconds: 500),
    );
    await tester.pumpAndSettle();
    expect(stored(), 'Two on, One off');

    await tester.tap(find.text('Two'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(stored(), 'One off');
  });
}
