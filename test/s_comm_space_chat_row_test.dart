// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/call_window.dart';
import 'package:fluffychat/s_comm/space_rooms_as_chats.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

void main() {
  late Client client;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    client = await prepareTestClient();
  });

  Room room(int i, String name, String body, {int unread = 0}) {
    final room = Room(
      id: RoomId('!space_row$i:b'),
      client: client,
      notificationCount: unread,
    );
    // ignore: invalid_use_of_internal_member
    room.setState(
      StrippedStateEvent(
        type: EventTypes.RoomName,
        stateKey: '',
        senderId: UserId('@a:b'),
        content: {'name': name},
      ),
    );
    // ignore: invalid_use_of_internal_member
    room.lastEvent = Event(
      eventId: EventId('\$space_row$i'),
      type: EventTypes.Message,
      senderId: UserId('@bob:b'),
      originServerTs: DateTime.now(),
      room: room,
      content: {'msgtype': 'm.text', 'body': body},
    );
    return room;
  }

  for (final scale in [1.0, 1.6]) {
    testWidgets('a space room drawn like a chat fits its row at $scale', (
      tester,
    ) async {
      final rooms = [
        room(0, 'general', 'Is anyone up for frisbee tonight? ' * 4),
        room(1, 'meme', 'lol', unread: 12),
      ];
      late double extent;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: Builder(
                builder: (context) {
                  extent = SCommSpaceChatRow.extent(context);
                  return Column(
                    children: [
                      for (final (i, room) in rooms.indexed)
                        SizedBox(
                          height: extent,
                          child: SCommSpaceChatRow(
                            room,
                            activeChat: i == 0,
                            onTap: () {},
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
      // The words load first.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      // No overflow, and the message is shown.
      expect(tester.takeException(), isNull);
      expect(find.textContaining('frisbee'), findsOneWidget);
      expect(extent, greaterThan(40));
      // The selected one's colour stays within its row.
      final selected = tester.getRect(
        find
            .ancestor(of: find.text('general'), matching: find.byType(Material))
            .first,
      );
      expect(selected.height, lessThanOrEqualTo(extent));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30));
    });
  }

  testWidgets('the small call window can be dragged', (tester) async {
    SCommCallPositioned.placed.value = null;
    addTearDown(() => SCommCallPositioned.placed.value = null);
    Widget call({required bool mini}) => MaterialApp(
      home: Stack(
        children: [
          SCommCallPositioned(
            mini: mini,
            duration: const Duration(milliseconds: 100),
            curve: Curves.linear,
            top: mini ? 86 : 0,
            left: mini ? null : 0,
            right: mini ? 8 : 0,
            bottom: mini ? null : 0,
            width: mini ? 256 : null,
            height: mini ? 256 : null,
            child: const ColoredBox(
              color: Colors.blue,
              child: SizedBox.expand(key: Key('call')),
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(call(mini: true));
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    final start = tester.getTopLeft(find.byKey(const Key('call')));
    expect(start, Offset(screen.width - 8 - 256, 86));

    await tester.drag(
      find.byKey(const Key('call')),
      const Offset(-300, 200),
      touchSlopX: 0,
      touchSlopY: 0,
    );
    await tester.pumpAndSettle();
    final moved = tester.getTopLeft(find.byKey(const Key('call')));
    expect(moved.dx, lessThan(start.dx - 250));
    expect(moved.dy, greaterThan(start.dy + 150));

    // It can't leave the screen.
    await tester.drag(find.byKey(const Key('call')), const Offset(-5000, 5000));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byKey(const Key('call'))),
      Offset(0, screen.height - 256),
    );

    // Full screen is full screen, and the small one comes back where it was.
    await tester.pumpWidget(call(mini: false));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(const Key('call'))), screen);
    await tester.pumpWidget(call(mini: true));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byKey(const Key('call'))),
      Offset(0, screen.height - 256),
    );
  });
}
