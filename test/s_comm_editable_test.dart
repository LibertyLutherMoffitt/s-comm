// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/swipe_to_edit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

void main() {
  test('only text can be edited', () async {
    final client = await prepareTestClient(loggedIn: true);
    final room = Room(id: RoomId('!r:localhost'), client: client);
    bool isText(String type, [String? msgtype]) => SCommSwipeToReply.isText(
      Event(
        type: type,
        content: {'msgtype': ?msgtype, 'body': 'x'},
        senderId: UserId('@a:localhost'),
        eventId: EventId(r'$1'),
        originServerTs: DateTime(2026),
        room: room,
      ),
    );
    expect(isText(EventTypes.Message, MessageTypes.Text), isTrue);
    expect(isText(EventTypes.Message, MessageTypes.Emote), isTrue);
    expect(isText(EventTypes.Message, MessageTypes.Image), isFalse);
    expect(isText(EventTypes.Message, MessageTypes.File), isFalse);
    expect(isText(EventTypes.Sticker), isFalse);
    expect(isText(PollEventContent.startType), isFalse);
  });
}
