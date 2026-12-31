// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/events/message_content.dart';
import 'package:fluffychat/s_comm/events/chat_event.dart';
import 'package:fluffychat/s_comm/events/event_card.dart';
import 'package:fluffychat/s_comm/events/known_events.dart';
import 'package:fluffychat/s_comm/events/reminders.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/swipe_to_edit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/models/timeline_chunk.dart';

import 'utils/test_client.dart';

void main() {
  late Room room;
  final start = DateTime.fromMillisecondsSinceEpoch(
    DateTime.now().add(const Duration(days: 2)).millisecondsSinceEpoch,
  );
  final party = ChatEvent(
    title: 'Watermelon party',
    start: start,
    place: 'The park',
    notes: 'Bring a spoon',
  );
  const alice = '@alice:example.org';
  const bob = '@bob:example.org';

  setUp(() async {
    room = Room(
      id: RoomId('!room:example.org'),
      client: await prepareTestClient(loggedIn: true),
    );
    await AppSettings.store.clear();
    await SCommSettings.events.setItem(true);
  });

  Event make(
    String type,
    Map<String, Object?> content, {
    String id = r'$party',
    String sender = alice,
    int minute = 0,
  }) => Event(
    type: type,
    content: content,
    eventId: EventId(id),
    senderId: UserId(sender),
    originServerTs: DateTime(2026, 1, 1, 0, minute),
    room: room,
  );

  Event reaction(String id, String sender, String key, int minute) => make(
    EventTypes.Reaction,
    {
      'm.relates_to': {
        'rel_type': 'm.annotation',
        'event_id': r'$party',
        'key': key,
      },
    },
    id: id,
    sender: sender,
    minute: minute,
  );

  Event edit(ChatEvent event, {String sender = alice, int minute = 5}) => make(
    EventTypes.Message,
    {
      ...event.content,
      'm.new_content': event.content,
      'm.relates_to': {'rel_type': 'm.replace', 'event_id': r'$party'},
    },
    id: '\$edit$sender$minute',
    sender: sender,
    minute: minute,
  );

  Timeline timeline(List<Event> events) => Timeline(
    room: room,
    chunk: TimelineChunk(events: events),
  );

  test('it is an ordinary message that says it all', () {
    final event = make(EventTypes.Message, party.content);
    expect(event.body, contains('Watermelon party'));
    expect(event.body, contains('The park'));
    expect(event.body, contains('UTC'));
    final read = ChatEvent.of(event)!;
    expect(read.toJson(), party.toJson());
    // Editing it as text would lose the event.
    expect(SCommSwipeToReply.isText(event), isFalse);
  });

  test('nonsense from others is no event', () {
    for (final json in [
      null,
      'x',
      <String, Object?>{},
      {'title': 'x'},
      {'title': '', 'start': 1},
      {'title': 'x', 'start': 'soon'},
      {'title': 'x', 'start': -5},
      {'title': 'x', 'start': 1 << 62},
    ]) {
      expect(ChatEvent.parse(json), isNull, reason: '$json');
    }
    expect(
      ChatEvent.parse({'title': 'x' * 999, 'start': 1})!.title.length,
      ChatEvent.maxTitle,
    );
  });

  test("everyone's last answer counts", () {
    final event = make(EventTypes.Message, party.content);
    final answers = EventAnswer.to(
      event,
      timeline([
        reaction(r'$3', bob, '❌', 3),
        reaction(r'$2', alice, '✅\uFE0F', 2),
        reaction(r'$1', bob, '✅', 1),
        reaction(r'$4', bob, '👍', 4),
        event,
      ]),
    );
    expect(answers.map((who, answer) => MapEntry('$who', answer.$1)), {
      alice: EventAnswer.yes,
      bob: EventAnswer.no,
    });
  });

  SCommReminder reminder(String id, DateTime at, {Duration? before}) =>
      SCommReminder(
        id: id,
        clientName: room.client.clientName,
        roomId: room.id,
        eventId: r'$party',
        title: 'Watermelon party',
        text: 'x',
        at: at,
        before: before,
      );

  test('reminders follow an event that moves or goes', () async {
    const hour = Duration(hours: 1);
    await KnownEvents.look(make(EventTypes.Message, party.content));
    expect(KnownEvents.upcoming.single.event.title, 'Watermelon party');
    await SCommReminders.save(
      reminder('a', start.subtract(hour), before: hour),
    );

    final moved = ChatEvent(
      title: 'Melon party',
      start: start.add(const Duration(days: 1)),
    );
    // Not by somebody else.
    await KnownEvents.look(edit(moved, sender: bob));
    expect(SCommReminders.all.single.title, 'Watermelon party');
    await KnownEvents.look(edit(moved));
    expect(SCommReminders.all.single.title, 'Melon party');
    expect(SCommReminders.all.single.at, moved.start.subtract(hour));
    // The first version can come again when history is loaded.
    await KnownEvents.look(make(EventTypes.Message, party.content));
    expect(KnownEvents.upcoming.single.event.title, 'Melon party');

    await KnownEvents.look(
      make(EventTypes.Redaction, {'redacts': r'$party'}, id: r'$gone'),
    );
    expect(KnownEvents.upcoming, isEmpty);
    expect(SCommReminders.all, isEmpty);
  });

  test('nothing is remembered while events are off', () async {
    await SCommSettings.events.setItem(false);
    await KnownEvents.look(make(EventTypes.Message, party.content));
    expect(KnownEvents.upcoming, isEmpty);
  });

  testWidgets('a reminder that was missed goes off at the start', (
    tester,
  ) async {
    await SCommReminders.save(
      reminder('late', DateTime.now().subtract(const Duration(hours: 1))),
    );
    await SCommReminders.save(reminder('next', start));
    expect(SCommReminders.all.map((r) => r.id), ['late', 'next']);
    SCommReminders.start();
    await tester.pump();
    await tester.pump();
    expect(SCommReminders.all.map((r) => r.id), ['next']);
    SCommReminders.stop();
  });

  test('a reminder of your own is in no chat, and stays', () async {
    await SCommReminders.save(
      SCommReminder(id: 'own', title: 'Reminder', text: 'Buy milk', at: start),
    );
    await SCommReminders.removeForClient(room.client.clientName);
    await SCommReminders.eventChanged(r'$party', null);
    final own = SCommReminders.all.single;
    expect(own.text, 'Buy milk');
    expect(own.roomId, isNull);
    expect(own.at, start);
  });

  test('signing out takes its events and reminders along', () async {
    await KnownEvents.look(make(EventTypes.Message, party.content));
    await SCommReminders.save(reminder('a', start));
    await SCommReminders.removeForClient(room.client.clientName);
    await KnownEvents.removeForClient(room.client.clientName);
    expect(SCommReminders.all, isEmpty);
    expect(KnownEvents.upcoming, isEmpty);
  });

  testWidgets('the card shows who comes', (tester) async {
    final event = make(EventTypes.Message, party.content);
    final card = ChatEventCard.cardFor(
      event,
      timeline([reaction(r'$1', bob, '✅', 1), event]),
    )!;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(body: card),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Watermelon party'), findsOneWidget);
    expect(find.text('The park'), findsOneWidget);
    expect(find.textContaining('Going (1)'), findsOneWidget);
    expect(find.text('Remind me'), findsOneWidget);
    // Only for whoever sent it.
    expect(find.text('Change'), findsNothing);
    // A card that was drawn is on the Events page.
    expect(KnownEvents.upcoming, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    // The database warns after 10 seconds, on the test's clock.
    await tester.pump(const Duration(seconds: 11));
    await SCommSettings.events.setItem(false);
    expect(ChatEventCard.cardFor(event, timeline([event])), isNull);
  });

  testWidgets('a changed event keeps its answers', (tester) async {
    final event = make(EventTypes.Message, party.content);
    final moved = ChatEvent(
      title: 'Melon party',
      start: start.add(const Duration(days: 1)),
    );
    final change = edit(moved);
    // The change is a message of the timeline too, before what it changes.
    final messages = timeline([change, reaction(r'$1', bob, '✅', 1), event]);
    final shown = event.getDisplayEvent(messages);
    expect(shown.eventId, change.eventId);
    // As it was before: with the change taken for an event of its own.
    await KnownEvents.remember(shown, moved, eventId: shown.eventId);
    await SCommReminders.save(
      SCommReminder(
        id: 'a',
        clientName: room.client.clientName,
        roomId: room.id,
        eventId: shown.eventId,
        title: 'Melon party',
        text: 'x',
        at: start,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: MessageContent(
            shown,
            sCommOriginal: event,
            timeline: messages,
            textColor: Colors.black,
            linkColor: Colors.blue,
            borderRadius: BorderRadius.zero,
            selected: false,
            bigEmojis: const {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Melon party'), findsOneWidget);
    expect(find.textContaining('Going (1)'), findsOneWidget);
    // What an answer, the next change and a reminder go to.
    final card = tester.widget<ChatEventCard>(find.byType(ChatEventCard));
    expect(card.message.eventId, r'$party');

    expect(KnownEvents.upcoming.single.eventId, r'$party');
    expect(SCommReminders.all.single.eventId, r'$party');
    await KnownEvents.look(
      make(EventTypes.Redaction, {'redacts': r'$party'}, id: r'$gone'),
    );
    expect(KnownEvents.upcoming, isEmpty);
    expect(SCommReminders.all, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });
}
