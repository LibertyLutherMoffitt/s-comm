// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/wallpaper.dart';
import 'package:fluffychat/s_comm/wallpaper_sheet.dart';
import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'utils/mini_homeserver.dart';
import 'utils/set_up_vodozemac.dart';

class _NoNotifications extends FlutterLocalNotificationsPlatform {}

void main() {
  testWidgets('a chat has its own wallpaper, which the server cannot read', (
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
    late final String otherId;
    await tester.runAsync(() async {
      await setUpVodozemac();
      SharedPreferences.setMockInitialValues({});
      await AppSettings.init(loadWebConfigFile: false);
      store = await SharedPreferences.getInstance();
      client = Client(
        'wallpaper',
        httpClient: server.client(),
        database: await MatrixSdkDatabase.init(
          'wallpaper',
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
      otherId = await client.createRoom();
      await client.oneShotSync(timeout: Duration.zero);
    });

    Future<void> settle() async {
      for (var i = 0; i < 15; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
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

    Future<void> open() async {
      await tester.tap(find.byIcon(Icons.adaptive.more).last);
      await settle();
      await tester.tap(find.text('Wallpaper'));
      await settle();
    }

    // Without a chat backup there's nothing to encrypt it with.
    await open();
    expect(find.textContaining('chat backup'), findsOneWidget);
    expect(find.text('Choose a picture'), findsNothing);
    await tester.tap(find.byType(CloseButton));
    await settle();

    // What a device has once it's verified.
    client.accountData[EventTypes.MegolmBackup] = BasicEvent(
      type: EventTypes.MegolmBackup,
      content: {
        'encrypted': {
          'k': {'iv': 'x', 'ciphertext': 'cipher', 'mac': 'x'},
        },
      },
    );
    await tester.runAsync(
      () => client.database.storeSSSSCache(
        EventTypes.MegolmBackup,
        'k',
        'cipher',
        base64.encode(List.filled(32, 7)),
      ),
    );

    final picture = img.encodePng(
      img.Image(width: 60, height: 90)..clear(img.ColorRgb8(10, 120, 200)),
    );
    SCommWallpaperSheet.pick = (_) async => picture;
    await open();
    await tester.tap(find.text('Choose a picture'));
    await settle();
    await tester.tap(find.text('Save'));
    await settle();
    expect(tester.takeException(), isNull);

    // Behind this chat, at once, and no other.
    final view = find.byType(SCommWallpaperView);
    final shown = find.descendant(of: view, matching: find.byType(Image));
    expect(find.byType(SCommWallpaperSheet), findsNothing);
    expect(shown, findsOneWidget);
    final room = client.getRoomById(RoomId(roomId))!;
    expect(SCommWallpaper.of(client.getRoomById(RoomId(otherId))!), isNull);

    // The server has neither the picture nor a key it can use.
    final stored =
        server.roomAccountData[(
          client.userID!,
          roomId,
          SCommWallpaper.accountDataKey,
        )]!;
    final upload = server.media.values.single;
    expect(img.findDecoderForData(upload), isNull);
    expect(
      (stored['key']! as Map).keys,
      unorderedEquals(['iv', 'ciphertext', 'mac']),
    );

    // Another device reads it from there.
    await tester.runAsync(() async {
      SCommWallpaper.forget();
      final again = await SCommWallpaper.of(room)!.load(client);
      expect(img.decodeImage(again)!.width, 60);
    });

    // Adjusting it uploads nothing again.
    await open();
    await tester.drag(find.byType(Slider).last, const Offset(100, 0));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await settle();
    expect(SCommWallpaper.of(room)!.blur, greaterThan(0));
    expect(server.media, hasLength(1));

    await open();
    await tester.tap(find.byTooltip('Remove this wallpaper'));
    await settle();
    expect(SCommWallpaper.of(room), isNull);
    expect(view, findsNothing);

    // Nonsense from elsewhere is no wallpaper.
    for (final content in <Map<String, Object?>>[
      {'url': 5},
      {'url': 'https://x.org/a.png', 'key': <String, Object?>{}},
      {'url': 'mxc://localhost/x'},
    ]) {
      room.roomAccountData[SCommWallpaper.accountDataKey] = BasicEvent(
        type: SCommWallpaper.accountDataKey,
        content: content,
      );
      expect(SCommWallpaper.of(room), isNull);
    }

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(client.dispose);
    await tester.pump(const Duration(minutes: 1));
  });
}
