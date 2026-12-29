// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/keys/room_list.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class _NoDatabase extends Fake implements DatabaseApi {}

void main() {
  testWidgets('cursor scrolls once, and only acts on a visible list', (
    tester,
  ) async {
    final client = Client('test', database: _NoDatabase());
    final rooms = [
      for (var i = 0; i < 60; i++)
        Room(id: RoomId('!$i:localhost'), client: client),
    ];
    final scroll = ScrollController();
    late StateSetter rebuild;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              SCommRoomList.attach(context, rooms, (_) {});
              return ListView.builder(
                controller: scroll,
                itemCount: rooms.length,
                itemBuilder: (_, i) => SizedBox(
                  height: 60,
                  child: Text('$i'),
                ).withSCommListCursor(rooms[i].id),
              );
            },
          ),
        ),
      ),
    );
    expect(SCommRoomList.isShown, isTrue);

    // Down past the bottom edge, one at a time, and back up.
    for (var i = 0; i < 20; i++) {
      SCommRoomList.move(1);
      await tester.pumpAndSettle();
    }
    expect(scroll.offset, 20 * 60 - 600);
    for (var i = 0; i < 19; i++) {
      SCommRoomList.move(-1);
      await tester.pumpAndSettle();
    }
    expect(scroll.offset, 0);

    // Scrolled away by hand, a rebuild leaves it there.
    scroll.jumpTo(200);
    rebuild(() {});
    await tester.pumpAndSettle();
    expect(scroll.offset, 200);

    // Under another page, or gone, it isn't there for the keys.
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    expect(SCommRoomList.isShown, isFalse);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(SCommRoomList.isShown, isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(SCommRoomList.isShown, isFalse);
  });

  testWidgets('a room opened with Alt+Down is scrolled into view', (
    tester,
  ) async {
    final client = Client('test', database: _NoDatabase());
    final rooms = [
      for (var i = 0; i < 60; i++)
        Room(id: RoomId('!$i:localhost'), client: client),
    ];
    final scroll = ScrollController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              SCommRoomList.attach(context, rooms, (_) {}, scroll: scroll);
              return ListView.builder(
                controller: scroll,
                itemCount: rooms.length,
                itemBuilder: (_, i) => SizedBox(
                  height: 60,
                  child: Text('$i'),
                ).withSCommListCursor(rooms[i].id),
              );
            },
          ),
        ),
      ),
    );

    SCommRoomList.hide();
    await tester.pumpAndSettle();
    // The next room, just past the bottom edge.
    SCommRoomList.reveal(rooms[10].id);
    await tester.pumpAndSettle();
    expect(scroll.offset, 11 * 60 - 600);
    expect(SCommRoomList.cursor.value, isNull);

    // From the last room round to the first, and far down again: rooms the
    // list hasn't built yet.
    SCommRoomList.reveal(rooms[55].id);
    await tester.pumpAndSettle();
    expect(find.text('55'), findsOneWidget);
    expect(tester.getRect(find.text('55')).bottom, lessThanOrEqualTo(600));
    SCommRoomList.reveal(rooms[0].id);
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
  });
}
