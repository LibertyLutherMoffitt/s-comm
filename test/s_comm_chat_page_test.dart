// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/s_comm/extras_menu.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'utils/mini_homeserver.dart';
import 'utils/set_up_vodozemac.dart';

class _NoNotifications extends FlutterLocalNotificationsPlatform {}

/// Writing and sending on the real chat page, through [SCommComposer].
void main() {
  testWidgets('the message field sends, reacts, edits and keeps drafts', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(500, 900);
    addTearDown(tester.view.reset);
    FlutterLocalNotificationsPlatform.instance = _NoNotifications();
    // The page lets the screen sleep again when it closes.
    tester.binding.defaultBinaryMessenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi'
      '.toggle',
      (_) async => const StandardMessageCodec().encodeMessage([null]),
    );
    final server = MiniHomeserver();
    late final Client client;
    late final SharedPreferences store;
    late final String roomId;
    await tester.runAsync(() async {
      await setUpVodozemac();
      SharedPreferences.setMockInitialValues({});
      await AppSettings.init(loadWebConfigFile: false);
      store = await SharedPreferences.getInstance();
      client = Client(
        'chat_page',
        httpClient: server.client(),
        database: await MatrixSdkDatabase.init(
          'chat_page',
          database: await databaseFactoryFfi.openDatabase(
            inMemoryDatabasePath,
            options: OpenDatabaseOptions(singleInstance: false),
          ),
          sqfliteFactory: databaseFactoryFfi,
        ),
      )..backgroundSync = false;
      client.homeserver = Uri.parse('https://localhost');
      await client.register(username: 'alice', password: 'x');
      roomId = await client.createRoom();
      await client.oneShotSync(timeout: Duration.zero);
    });

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() async {
          // Not awaited: it may wait for what the page does in between.
          if (i.isEven) unawaited(client.oneShotSync(timeout: Duration.zero));
          await Future<void>.delayed(const Duration(milliseconds: 15));
        });
        await tester.pump(const Duration(milliseconds: 100));
      }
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
    FluffyChatApp.router.go('/rooms/$roomId');
    await settle();

    final chat = tester.state<ChatController>(find.byType(ChatPageWithRoom));
    final field = find.byType(TextField).last;
    List<Map<String, Object?>> sent(String type) => [
      for (final e in server.events)
        if (e['type'] == type) e['content'] as Map<String, Object?>,
    ];
    Future<void> send(String text) async {
      await tester.enterText(field, text);
      await tester.pump();
      await tester.tap(find.byKey(const Key('send_button')));
      await settle();
    }

    // An ordinary message, with a :shortcode: that typing didn't pause on.
    await send('hello :tada:');
    expect(sent('m.room.message').single['body'], 'hello 🎉');
    expect(chat.sendController.text, isEmpty);
    expect(chat.sComm.isSending, isFalse);
    expect(store.getString('draft_$roomId') ?? '', isEmpty);

    // A reaction instead of a message.
    await send('+:heart:');
    expect(sent('m.room.message'), hasLength(1));
    expect(
      (sent('m.reaction').single['m.relates_to'] as Map)['key'],
      startsWith('❤'),
    );
    expect(chat.sendController.text, isEmpty);

    // Editing puts the draft aside, and brings it back.
    await tester.enterText(field, 'half a tho');
    await tester.pump();
    chat.editLastSentMessage();
    await settle();
    expect(chat.sendController.text, 'hello 🎉');
    await send('hello again');
    expect(
      (sent('m.room.message').last['m.relates_to'] as Map)['rel_type'],
      'm.replace',
    );
    expect(chat.sendController.text, 'half a tho');

    // S-Comm Extras opens in place of the + menu.
    await tester.enterText(field, '');
    await settle();
    await tester.tap(find.byIcon(Icons.add_circle_outline));
    await settle();
    await tester.tap(find.text(SCommExtrasMenu.title));
    await settle();
    expect(find.text('Start poll'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await settle();

    // A thread that isn't secure shares the draft of the chat.
    await tester.enterText(field, 'a draft');
    await tester.pump(const Duration(seconds: 1));
    expect(store.getString('draft_$roomId'), 'a draft');
    final root = chat.timeline!.events.firstWhere(
      (e) => e.type == EventTypes.Message,
    );
    chat.enterThread(EventId(root.eventId));
    await settle();
    expect(chat.activeThreadId, root.eventId);
    expect(chat.sendController.text, 'a draft');
    chat.closeThread();
    await settle();
    expect(chat.activeThreadId, isNull);

    // Refused: nobody is mentioned. It comes back, and nothing went out.
    final before = server.events.length;
    await send('Go secure');
    expect(find.text('Go Secure'), findsOneWidget);
    expect(server.events, hasLength(before));
    expect(chat.sendController.text, 'Go secure');
    expect(GoSecure.of(client).activeIn(roomId, null), isNull);
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 3));
    await tester.runAsync(client.dispose);
  });
}
