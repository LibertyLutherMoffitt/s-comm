// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/call_ring.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/filtered_timeline_extension.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

void main() {
  test('knows a voice call, also one from Element', () {
    expect(
      SCommCallRing.intentOf({'m.call.intent': 'voice'}),
      MatrixRtcCallIntent.voice,
    );
    expect(
      SCommCallRing.intentOf({'m.call.intent': 'audio'}),
      MatrixRtcCallIntent.voice,
    );
    expect(
      SCommCallRing.intentOf({'m.call.intent': 'video'}),
      MatrixRtcCallIntent.video,
    );
    expect(SCommCallRing.intentOf({'m.call.intent': 1}), isNull);
    expect(SCommCallRing.intentOf({}), isNull);
  });

  test('hears of declines of its own call only', () async {
    final client = await prepareTestClient(loggedIn: true);
    final room = Room(id: RoomId('!r:localhost'), client: client);
    Event event({
      String type = SCommCallRing.declineType,
      String about = r'$ring',
      String roomId = '!r:localhost',
      DateTime? sent,
    }) => Event(
      type: type,
      content: {
        'm.relates_to': {'rel_type': 'm.reference', 'event_id': about},
      },
      senderId: UserId('@bob:localhost'),
      eventId: EventId(r'$1'),
      originServerTs: sent ?? DateTime.now(),
      room: roomId == room.id ? room : Room(id: RoomId(roomId), client: client),
    );

    final heard = <Event>[];
    String? ringId;
    final sub = SCommCallRing.declines(room, () => ringId).listen(heard.add);
    addTearDown(sub.cancel);
    Future<void> receive(Event event) async {
      client.onTimelineEvent.add(event);
      await pumpEventQueue();
    }

    await receive(event());
    ringId = r'$ring';
    await receive(event(about: r'$other'));
    await receive(event(roomId: '!other:localhost'));
    await receive(event(type: EventTypes.Message));
    expect(heard, isEmpty);
    await receive(event());
    expect(heard, hasLength(1));
    // Readable only once its key came in.
    client.onDecryptedTimelineEvent.add(event());
    await pumpEventQueue();
    expect(heard, hasLength(2));

    expect(event().isVisibleInGui, isFalse);
    expect(SCommCallRing.isRecent(event()), isTrue);
    expect(
      SCommCallRing.isRecent(
        event(sent: DateTime.now().subtract(const Duration(minutes: 5))),
      ),
      isFalse,
    );
  });
}
