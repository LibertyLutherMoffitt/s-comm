// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/reply_thumbnail.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

void main() {
  test('the chat list shows a poll by its question', () async {
    final client = await prepareTestClient(loggedIn: true);
    final room = Room(id: RoomId('!r:localhost'), client: client);
    Event event(String type, Map<String, Object?> content) => Event(
      type: type,
      content: content,
      senderId: UserId('@a:localhost'),
      eventId: EventId(r'$1'),
      originServerTs: DateTime(2026),
      room: room,
    );
    expect(
      sCommPollPreview(
        event(PollEventContent.startType, {
          'org.matrix.msc1767.text': 'Lunch where? 1. Pizza',
          'org.matrix.msc3381.poll.start': {
            'kind': 'org.matrix.msc3381.poll.disclosed',
            'max_selections': 1,
            'question': {'org.matrix.msc1767.text': 'Lunch\nwhere?'},
            'answers': [
              {'id': 'a', 'org.matrix.msc1767.text': 'Pizza'},
            ],
          },
        }),
      ),
      '📊 Lunch where?',
    );
    expect(sCommPollPreview(event(PollEventContent.startType, {})), isNull);
    expect(sCommPollPreview(event(EventTypes.Message, {'body': 'x'})), isNull);
  });
}
