// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/forwarded.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

/// Answers every lookup with nothing.
class _NoDatabase extends Fake implements DatabaseApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<Null>.value();
}

void main() {
  test('a forward says who wrote it and when, not where', () {
    final room = Room(
      id: RoomId('!secret:b'),
      client: Client('test', database: _NoDatabase()),
    );
    Event event(Map<String, Object?> content, String sender, int ts) =>
        Event.fromJson({
          'content': content,
          'type': EventTypes.Message,
          'event_id': '\$e$ts',
          'sender': sender,
          'origin_server_ts': ts,
        }, room);

    final first = SCommForwarded.content(
      event(
        {
          'msgtype': 'm.text',
          'body': 'hi',
          'm.relates_to': {'rel_type': 'm.thread', 'event_id': '\$x'},
        },
        '@alice:b',
        1000,
      ),
    );
    expect(first.containsKey('m.relates_to'), false);
    final info = first[SCommForwarded.key] as Map;
    expect(info['sender'], '@alice:b');
    expect(info['origin_server_ts'], 1000);
    expect(info.toString().contains('secret'), false);

    // Forwarded again by Bob: still Alice's.
    final again = SCommForwarded.content(event(first, '@bob:b', 2000));
    final forwarded = SCommForwarded.of(event(again, '@carol:b', 3000))!;
    expect(forwarded.sender, '@alice:b');
    expect(forwarded.originServerTs, 1000);
    expect(forwarded.name, isNotEmpty);

    // A time no DateTime can hold.
    final broken = SCommForwarded.of(
      event(
        {
          SCommForwarded.key: {
            'sender': '@alice:b',
            'origin_server_ts': 9000000000000000,
          },
        },
        '@carol:b',
        3000,
      ),
    )!;
    expect(broken.sender, '@alice:b');
    expect(broken.originServerTs, isNull);
  });
}
