// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/timeline_catch_up.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/models/timeline_chunk.dart';

import 'utils/test_client.dart';

void main() {
  late Room room;

  setUp(() async {
    room = Room(id: RoomId('!catch:b'), client: await prepareTestClient());
  });

  Event make(
    String id,
    int minute, {
    String type = EventTypes.Message,
    Map<String, Object?>? content,
    RoomId? roomId,
  }) => Event(
    type: type,
    content: content ?? {'msgtype': 'm.text', 'body': id},
    eventId: EventId('\$$id'),
    senderId: UserId('@bob:b'),
    originServerTs: DateTime(2026, 1, 1, 0, minute),
    room: roomId == null ? room : Room(id: roomId, client: room.client),
  );

  /// Loads [stored], while [meanwhile] comes in before the SDK listens.
  Future<Timeline> load(List<Event> stored, List<Event> meanwhile) =>
      sCommLoadTimeline(room, () async {
        final chunk = TimelineChunk(events: stored);
        meanwhile.forEach(room.client.onTimelineEvent.add);
        await Future<void>.delayed(Duration.zero);
        return Timeline(room: room, chunk: chunk);
      });

  List<String> ids(Timeline timeline) => [
    for (final event in timeline.events) event.eventId,
  ];

  test('a message that comes while the chat loads is in it', () async {
    final timeline = await load(
      [make('b', 2), make('a', 1)],
      [make('c', 3), make('x', 3, roomId: RoomId('!other:b'))],
    );
    expect(ids(timeline), [r'$c', r'$b', r'$a']);
    // And in the database, for the next time.
    await room.client.database.transaction(() async {});
    final stored = await room.client.database.getEventList(room);
    expect(stored.map((event) => event.eventId), [r'$c']);
    timeline.cancelSubscriptions();
  });

  test('one that was read already is not there twice', () async {
    final timeline = await load([make('c', 3), make('b', 2)], [make('c', 3)]);
    expect(ids(timeline), [r'$c', r'$b']);
    timeline.cancelSubscriptions();
  });

  test('a message deleted meanwhile is gone, an edited one is new', () async {
    final timeline = await load(
      [make('b', 2), make('a', 1)],
      [
        make(
          'gone',
          3,
          type: EventTypes.Redaction,
          content: {'redacts': r'$a'},
        ),
        make(
          'edit',
          4,
          content: {
            'msgtype': 'm.text',
            'body': '* new',
            'm.new_content': {'msgtype': 'm.text', 'body': 'new'},
            'm.relates_to': {'rel_type': 'm.replace', 'event_id': r'$b'},
          },
        ),
      ],
    );
    final [b, a] = timeline.events.sublist(2);
    expect(a.redacted, isTrue);
    expect(b.getDisplayEvent(timeline).body, 'new');
    timeline.cancelSubscriptions();
  });
}
