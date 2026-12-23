// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// ignore_for_file: invalid_use_of_internal_member

import 'package:fluffychat/s_comm/read_markers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
// ignore: implementation_imports
import 'package:matrix/src/models/timeline_chunk.dart';

/// Answers every lookup with nothing.
class _NoDatabase extends Fake implements DatabaseApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<Null>.value();
}

void main() {
  test('each reader sits under the last message they read', () {
    final room = Room(
      id: RoomId('!r:b'),
      client: Client('test', database: _NoDatabase()),
    );
    Event message(
      String id,
      int ts, {
      String type = EventTypes.Message,
      String sender = '@me:b',
    }) => Event.fromJson({
      'content': {'msgtype': 'm.text', 'body': id},
      'type': type,
      'event_id': '\$$id',
      'sender': sender,
      'origin_server_ts': ts,
    }, room);
    // Newest first, as the chat holds them.
    final all = [
      message('e5', 500),
      message('e4', 400, sender: '@talker:b'),
      message('hidden', 350, type: 'm.call.notify'),
      message('e3', 300),
      message('e2', 200),
      message('e1', 100),
    ];
    final shown = [
      for (final e in all)
        if (e.eventId != '\$hidden') e,
    ];
    final timeline = Timeline(
      room: room,
      chunk: TimelineChunk(events: all),
    );
    Map<String, Object?> r(String e, int ts) => {'e': '\$$e', 'ts': ts};
    room.receiptState = LatestReceiptState.fromJson({
      'global': {
        'others': {
          '@caught-up:b': r('e5', 510),
          '@behind:b': r('e3', 310),
          '@hidden:b': r('hidden', 360),
          '@old:b': r('gone', 150),
          // Their receipt lags behind the message they sent.
          '@talker:b': r('e2', 210),
        },
      },
    });

    final positions = SCommReadMarkers.readPositions(timeline, shown);
    String who(int i) =>
        [for (final u in positions[i] ?? <User>[]) u.id.toString()].join(',');
    expect(positions.containsKey(0), false);
    // e3: read directly, and read past by the one on the hidden event,
    // which was sent after e3 but before e4.
    expect(who(2), '@behind:b,@hidden:b');
    expect(who(1), '@talker:b'); // their own message, e4
    expect(who(4), '@old:b'); // e1, by time
  });
}
