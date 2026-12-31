// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:io';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/notification_hooks/hooks_settings.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/storage/storage_page.dart';
import 'package:fluffychat/s_comm/storage/storage_usage.dart';
import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'utils/mini_homeserver.dart';
import 'utils/set_up_vodozemac.dart';

class _NoNotifications extends FlutterLocalNotificationsPlatform {}

void main() {
  testWidgets("Settings > s-comm has all of s-comm's settings", (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(500, 4000);
    addTearDown(tester.view.reset);
    FlutterLocalNotificationsPlatform.instance = _NoNotifications();
    final server = MiniHomeserver();
    late final Client client;
    late final SharedPreferences store;
    await tester.runAsync(() async {
      await setUpVodozemac();
      SharedPreferences.setMockInitialValues({});
      await AppSettings.init(loadWebConfigFile: false);
      store = await SharedPreferences.getInstance();
      client = Client(
        'settings_page',
        httpClient: server.client(),
        database: await MatrixSdkDatabase.init(
          'settings_page',
          database: await databaseFactoryFfi.openDatabase(
            inMemoryDatabasePath,
            options: OpenDatabaseOptions(singleInstance: false),
          ),
          sqfliteFactory: databaseFactoryFfi,
        ),
      )..backgroundSync = false;
      client.homeserver = Uri.parse('https://localhost');
      await client.register(username: 'alice', password: 'x');
      await client.oneShotSync(timeout: Duration.zero);
    });

    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await settle();
    }

    await tester.pumpWidget(
      FluffyChatApp(
        clients: [client],
        store: store,
        appLockSettings: (pincode: null, useBiometrics: false),
        locale: const Locale('en'),
      ),
    );
    await tester.pump();
    FluffyChatApp.router.go('/rooms/settings');
    await settle();
    await tap(find.text('s-comm'));

    // Each section, with one of its settings.
    for (final (section, setting) in [
      ('Look', 'Rune letters'),
      ('Messages', 'Send link previews'),
      ('Notifications', 'Notification hooks'),
      ('Go Secure and encryption', 'Go Secure animations'),
      ('Translation', 'Translation server'),
      ('Messages', 'Cards'),
      ('Messages', 'Timestamps'),
      ('Messages', 'Events and reminders'),
      ('rhysfuller.com', 'Game cards'),
      ('rhysfuller.com', 'Games'),
      ('Keyboard', 'Vim mode'),
    ]) {
      final header = find.widgetWithText(ExpansionTile, section);
      expect(find.text(setting), findsNothing);
      await tap(find.descendant(of: header, matching: find.text(section)));
      expect(find.text(setting), findsOneWidget, reason: section);
      if (setting == 'Rune letters') {
        await tap(find.text(setting));
        expect(SCommLook.showsRunes, isTrue);
        // The way back stays readable.
        for (final text in ['s-comm', 'Look', setting]) {
          expect(
            tester.widget<Text>(find.text(text).last).style?.fontFamily,
            SCommLook.exactFont,
            reason: text,
          );
        }
        await tap(find.text(setting));
        expect(SCommLook.showsRunes, isFalse);
      }
      if (setting == 'Send link previews') {
        await tap(find.text(setting));
        expect(SCommSettings.sendLinkPreviews.value, isFalse);
      }
      if (section != 'Notifications') {
        await tap(find.descendant(of: header, matching: find.text(section)));
      }
    }

    await tap(find.text('Notification hooks'));
    expect(find.byType(NotificationHooksSettings), findsOneWidget);
    await tap(find.byType(BackButton));
    expect(find.text('Go Secure and encryption'), findsOneWidget);

    // Storage: a chat's downloads and the rest, and deleting one of them.
    final folder = Directory.systemTemp.createTempSync('s_comm_storage_page');
    addTearDown(() => folder.deleteSync(recursive: true));
    for (final (name, size) in [
      ('localhost_p_', 2000),
      ('localhost_x_', 500),
    ]) {
      File('${folder.path}/$name').writeAsBytesSync(List.filled(size, 0));
    }
    await tester.runAsync(() async {
      final room = await client.createRoom();
      server.add(room, client.userID!, 'm.room.name', {
        'name': 'Trip',
      }, stateKey: '');
      server.add(room, client.userID!, 'm.room.message', {
        'msgtype': 'm.image',
        'body': 'p.jpg',
        'url': 'mxc://localhost/p',
      });
      await client.oneShotSync(timeout: Duration.zero);
    });
    // Outside the test's clock, which holds up reading files.
    SCommStoragePage.measure = (clients) => Zone.root.run(
      () => StorageUsage.measureIn(clients, downloads: folder, temporary: null),
    );
    addTearDown(() => SCommStoragePage.measure = StorageUsage.measure);
    await tap(find.text('Storage'));
    expect(find.text('2.5 KB'), findsOneWidget);
    expect(find.text('2.0 KB, 1 file'), findsOneWidget);
    expect(find.text('Everything else'), findsOneWidget);
    await tap(find.byTooltip('Delete the downloads from Trip?'));
    expect(folder.listSync(), hasLength(2));
    await tap(find.text('Delete'));
    expect(folder.listSync().single.path, endsWith('localhost_x_'));
    expect(find.text('2.0 KB, 1 file'), findsNothing);
    expect(find.text('Everything else'), findsOneWidget);
    await tap(find.byType(BackButton));

    // Look is also in Settings > Style, and each shows what the other set.
    bool runesSwitch() => tester
        .widget<SwitchListTile>(
          find.widgetWithText(SwitchListTile, 'Rune letters'),
        )
        .value;
    await tap(find.text('Look'));
    await tap(find.text('Rune letters'));
    FluffyChatApp.router.go('/rooms/settings/style');
    await settle();
    expect(runesSwitch(), isTrue);
    await tap(find.text('Rune letters'));
    FluffyChatApp.router.go('/rooms/settings/s-comm');
    await settle();
    await tap(find.text('Look'));
    expect(runesSwitch(), isFalse);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });
}
