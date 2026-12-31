// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/chat/events/image_bubble.dart';
import 'package:fluffychat/pages/image_viewer/image_viewer.dart';
import 'package:fluffychat/s_comm/photo_album.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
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

void main() {
  test('rows of up to three, the short one first', () {
    expect(
      [for (var n = 2; n <= 9; n++) SCommAlbumGrid.rowsFor(n)],
      [
        [2],
        [3],
        [2, 2],
        [2, 3],
        [3, 3],
        [1, 3, 3],
        [2, 3, 3],
        [3, 3, 3],
      ],
    );
  });

  testWidgets('pictures sent together are one grid in the chat', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(500, 900);
    addTearDown(tester.view.reset);
    FlutterLocalNotificationsPlatform.instance = _NoNotifications();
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
        'album',
        httpClient: server.client(),
        database: await MatrixSdkDatabase.init(
          'album',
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
    final alice = client.userID!;

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() async {
          if (i.isEven) unawaited(client.oneShotSync(timeout: Duration.zero));
          await Future<void>.delayed(const Duration(milliseconds: 15));
        });
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    var sent = 0;
    String picture({
      String? album,
      String? caption,
      String type = 'image/jpeg',
      bool spoiler = false,
    }) => server.add(roomId, alice, 'm.room.message', {
      'msgtype': 'm.image',
      'body': caption ?? 'p.jpg',
      'filename': 'p.jpg',
      'url': 'mxc://localhost/p${sent++}',
      'info': {'mimetype': type, 'w': 400, 'h': 300, 'size': 10},
      SCommAlbum.contentKey: ?album,
      if (spoiler)
        'page.codeberg.everypizza.msc4193.spoiler': <String, Object>{},
    });
    void text(String body) => server.add(roomId, alice, 'm.room.message', {
      'msgtype': 'm.text',
      'body': body,
    });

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
    final grid = find.byType(SCommAlbumGrid);
    final alone = find.byType(ImageBubble);
    Finder tile(String id) => find.byKey(ValueKey('album_$id'));

    final ids = [
      picture(album: 'a', caption: 'The trip'),
      for (var i = 0; i < 4; i++) picture(album: 'a'),
    ];
    await settle();
    expect(grid, findsOneWidget);
    expect(alone, findsNothing);
    expect(ids.map((id) => tile(id).evaluate().length), everyElement(1));
    expect(find.textContaining('The trip'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Each picture is its own: a tap opens it, and it can be selected.
    await tester.tap(tile(ids[2]));
    await settle();
    expect(
      tester.widget<ImageViewer>(find.byType(ImageViewer)).event.eventId,
      ids[2],
    );
    Navigator.of(tester.element(find.byType(ImageViewer))).pop();
    await settle();
    await tester.longPress(tile(ids[2]));
    await settle();
    expect(chat.selectedEvents.map((e) => e.eventId), [ids[2]]);
    await tester.tap(tile(ids[4]));
    await tester.pump();
    expect(chat.selectedEvents, hasLength(2));
    chat.clearSelectedEvents();

    // A reaction to one that isn't the first is on that picture.
    server.add(roomId, alice, 'm.reaction', {
      'm.relates_to': {
        'rel_type': 'm.annotation',
        'event_id': ids[3],
        'key': '🎉',
      },
    });
    await settle();
    expect(
      find.descendant(of: tile(ids[3]), matching: find.text('🎉')),
      findsOneWidget,
    );

    // A thread would be out of reach in the grid, so its picture leaves it.
    server.add(roomId, alice, 'm.room.message', {
      'msgtype': 'm.text',
      'body': 'where is this?',
      'm.relates_to': {'rel_type': 'm.thread', 'event_id': ids[4]},
    });
    await settle();
    expect(tile(ids[4]), findsNothing);
    expect(alone, findsOneWidget);

    // Two sent one after the other from another app, another album, and what
    // stays alone: a GIF and a spoiler.
    text('next');
    picture();
    picture();
    await settle();
    expect(grid, findsNWidgets(2));
    text('next');
    picture(album: 'b');
    picture(album: 'c');
    picture(type: 'image/gif');
    picture(spoiler: true);
    await settle();
    expect(alone, findsNWidgets(4));

    text('next');
    for (var i = 0; i < 12; i++) {
      picture(album: 'd');
    }
    await settle();
    expect(find.text('+3'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await SCommSettings.photoAlbums.setItem(false);
    chat.refreshSelection();
    await settle();
    expect(grid, findsNothing);

    // The chat's menu has the pictures by month.
    FluffyChatApp.router.go('/rooms/$roomId/search?tab=gallery');
    await settle();
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(client.dispose);
    await tester.pump(const Duration(minutes: 1));
  });
}
