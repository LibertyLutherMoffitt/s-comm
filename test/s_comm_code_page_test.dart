// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:io';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/code_editor/code_editor.dart';
import 'package:fluffychat/s_comm/code_editor/code_saves.dart';
import 'package:fluffychat/s_comm/code_editor/run/output_panel.dart';
import 'package:fluffychat/s_comm/code_editor/run/run_native.dart';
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

/// Files on the real page, from making one to getting an old version back.
void main() {
  testWidgets('files are made, edited, saved and brought back', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1200, 800);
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
        'code_page',
        httpClient: server.client(),
        database: await MatrixSdkDatabase.init(
          'code_page',
          database: await databaseFactoryFfi.openDatabase(
            inMemoryDatabasePath,
            options: OpenDatabaseOptions(singleInstance: false),
          ),
          sqfliteFactory: databaseFactoryFfi,
        ),
      )..backgroundSync = false;
      client.homeserver = Uri.parse('https://localhost');
      await client.register(username: 'alice', password: 'x');
      roomId = await client.createRoom(
        initialState: [
          StateEvent(
            type: EventTypes.Encryption,
            content: {'algorithm': AlgorithmTypes.megolmV1AesSha2},
          ),
        ],
      );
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
    FluffyChatApp.router.go('/rooms/$roomId/code');
    await settle();

    final saves = CodeSaves.of(client.getRoomById(RoomId(roomId))!);
    Finder inEditor(Type type) => find.descendant(
      of: find.byType(CodeEditor),
      matching: find.byType(type),
    );
    Future<void> newFile(String name) async {
      await tester.tap(find.text('New file').last);
      await settle();
      await tester.enterText(find.byType(TextField).last, name);
      await tester.tap(find.text('Create'));
      await settle();
    }

    expect(find.text('There are no files yet.'), findsOneWidget);
    await newFile('snake');
    await tester.enterText(inEditor(TextField), 'print("old")');
    await settle();
    await newFile('game/board.py');
    expect(find.text('snake.py'), findsOneWidget);
    expect(find.text('game'), findsOneWidget);
    expect(find.text('board.py'), findsOneWidget);
    await tester.enterText(inEditor(TextField), 'SIZE = 20');
    await settle();

    // Ctrl+S
    expect(saves.hasUnsaved, isTrue);
    await tester.tap(inEditor(TextField));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle();
    expect(saves.hasUnsaved, isFalse);

    // The files keep their own text, and deleting one shows the other.
    await tester.tap(find.text('snake.py'));
    await settle();
    expect(find.text('print("old")', findRichText: true), findsOneWidget);
    await tester.tap(find.byTooltip('Change this file').last);
    await settle();
    await tester.tap(find.text('Delete').last);
    await settle();
    await tester.tap(find.text('Delete').last);
    await settle();
    expect(find.text('snake.py'), findsNothing);
    expect(find.text('SIZE = 20', findRichText: true), findsOneWidget);

    // Folders open, close, and take their files along.
    Future<void> choose(String tooltip, String action) async {
      await tester.tap(find.byTooltip(tooltip).first);
      await settle();
      await tester.tap(find.text(action).last);
      await settle();
    }

    await tester.tap(find.text('game'));
    await settle();
    expect(find.text('board.py'), findsNothing);
    await tester.tap(find.text('New folder'));
    await settle();
    await tester.enterText(find.byType(TextField).last, 'src');
    await tester.tap(find.text('Create'));
    await settle();
    await choose('Change this folder', 'Move');
    await tester.tap(find.text('src').last);
    await settle();
    expect(saves.project.files.values, ['src/game/board.py']);
    expect(find.text('board.py'), findsOneWidget);
    await tester.tap(find.byTooltip('Change this file'));
    await settle();
    await tester.tap(find.text('Move'));
    await settle();
    await tester.tap(find.text('The top, in no folder'));
    await settle();
    expect(saves.project.files.values, ['board.py']);
    expect(saves.project.folders, {'src', 'src/game'});
    await choose('Change this folder', 'Rename');
    await tester.enterText(find.byType(TextField).last, 'lib');
    await tester.tap(find.text('Rename').last);
    await settle();
    expect(saves.project.folders, {'lib', 'lib/game'});
    await choose('Change this folder', 'Delete');
    await tester.tap(find.text('Delete').last);
    await settle();
    expect(saves.project.folders, isEmpty);
    await choose('Change this file', 'Rename');
    await tester.enterText(find.byType(TextField).last, 'game/board');
    await tester.tap(find.text('Rename').last);
    await settle();
    expect(saves.project.files.values, ['game/board.py']);

    // It comes back from the history, on a phone's screen.
    tester.view.physicalSize = const Size(400, 800);
    await settle();
    await tester.tap(find.byTooltip('Saved versions'));
    await settle();
    await tester.tap(find.byIcon(Icons.history_outlined).last);
    await settle();
    await tester.tap(find.byType(DropdownButton<String>));
    await settle();
    await tester.tap(find.text('snake.py').last);
    await settle();
    await tester.tap(find.text('Bring this file back'));
    await settle();
    expect(saves.project.files.values, ['game/board.py', 'snake.py']);
    expect(find.text('print("old")', findRichText: true), findsOneWidget);

    // It runs with the other files, and asks for input.
    final python = Directory.systemTemp.createTempSync('python-page');
    interpretersFolder = python;
    addTearDown(() => python.deleteSync(recursive: true));
    Finder inPanel(Finder finder) =>
        find.descendant(of: find.byType(OutputPanel), matching: finder);
    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
        await settle();
      }
      expect(finder, findsOneWidget);
    }

    await tester.enterText(
      inEditor(TextField),
      'from game.board import SIZE\n'
      'name = input("Who plays? ")\n'
      'print(f"{name} has {SIZE} fields")\n'
      'print(SIZE / 0)\n',
    );
    await settle();
    await tester.tap(find.byTooltip('Run snake.py'));
    await waitFor(inPanel(find.byType(TextField)));
    await tester.enterText(inPanel(find.byType(TextField)), 'Zoë');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await waitFor(find.text('snake.py: Ended with an error (1)'));
    expect(
      inPanel(
        find.textContaining(
          'Who plays? Zoë\nZoë has 20 fields\nTraceback',
          findRichText: true,
        ),
      ),
      findsWidgets,
    );
    await tester.tap(inPanel(find.byTooltip('Close')));
    await settle();
    expect(find.byType(OutputPanel), findsNothing);

    // Nobody else is there, so closing it saves.
    expect(saves.hasUnsaved, isTrue);
    await tester.tap(find.byType(BackButton));
    await settle();
    expect(saves.hasUnsaved, isFalse);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 3));
    await tester.runAsync(client.dispose);
  });
}
