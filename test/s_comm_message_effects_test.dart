// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/daily_games/daily_game.dart';
import 'package:fluffychat/s_comm/daily_games/daily_result.dart';
import 'package:fluffychat/s_comm/daily_games/daily_result_card.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/s_comm/message_effects.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/models/timeline_chunk.dart'; // ignore: implementation_imports

import 'utils/test_client.dart';

class _Room extends Room {
  final sent = <Map<String, dynamic>>[];

  _Room({required super.id, required super.client});

  @override
  Future<EventId?> sendEvent(
    Map<String, dynamic> content, {
    String type = EventTypes.Message,
    String? txid,
    Event? inReplyTo,
    EventId? editEventId,
    EventId? threadRootEventId,
    EventId? threadLastEventId,
    bool displayPendingEvent = true,
  }) async {
    sent.add(content);
    return EventId('\$sent');
  }
}

void main() {
  late _Room room;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    room = _Room(id: RoomId('!r:b'), client: await prepareTestClient());
    SCommEffect.register(room.client);
    // ignore: invalid_use_of_internal_member
    room.setState(
      StrippedStateEvent(
        type: 'im.ponies.room_emotes',
        stateKey: 'frogs',
        senderId: UserId('@ann:b'),
        content: {
          'images': {
            'pepe': {'url': 'mxc://b/pepe'},
          },
        },
      ),
    );
  });

  setUp(() async {
    await AppSettings.store.clear();
    room.sent.clear();
  });

  Event event(
    String id,
    Map<String, Object?> content, {
    String sender = '@ann:b',
    Duration age = Duration.zero,
  }) => Event(
    eventId: EventId(id),
    type: EventTypes.Message,
    senderId: UserId(sender),
    originServerTs: DateTime.now().subtract(age),
    room: room,
    content: {'msgtype': 'm.text', 'body': 'x', ...content},
    status: EventStatus.synced,
  );

  Timeline timeline(List<Event> events) => Timeline(
    room: room,
    chunk: TimelineChunk(events: events),
  );

  group('Commands', () {
    Future<Map<String, dynamic>> send(String text) async {
      await GoSecure.of(room.client).sendText(room, text);
      return room.sent.single;
    }

    test('send an ordinary message with the effect', () async {
      final content = await send('/confetti **Well** done');
      expect(content['msgtype'], 'm.text');
      expect(content['body'], '**Well** done 🎉');
      expect(content['formatted_body'], '<strong>Well</strong> done 🎉');
      expect(content[SCommEffect.key], 'confetti');
    });

    test('without text send the emoji', () async {
      final content = await send('/explosion');
      expect(content['body'], '💥');
      expect(content[SCommEffect.key], 'explosion');
    });

    test('work with text on the next lines', () async {
      expect((await send('/snow\n- a\n- b'))['body'], '- a\n- b\n\n❄️');
    });

    test('/rain takes any emoji', () async {
      for (final (text, body, drop) in [
        ('/rain 🍉 Summer!', 'Summer! 🍉', '🍉'),
        ('/rain :watermelon: Summer!', 'Summer! 🍉', '🍉'),
        ('/rain 👍🏽', '👍🏽', '👍🏽'),
        // Newer than the picker's emoji, and flags.
        ('/rain 🫩 tired', 'tired 🫩', '🫩'),
        ('/rain 🇳🇴', '🇳🇴', '🇳🇴'),
        ('/rain 🏳️‍🌈', '🏳️‍🌈', '🏳️‍🌈'),
        ('/rain 🟣 hollow', 'hollow 🟣', '🟣'),
        ('/rain :pepe: hi', 'hi :pepe:', 'mxc://b/pepe'),
        ('/rain :frogs~pepe:', ':frogs~pepe:', 'mxc://b/pepe'),
        ('/rain', '💧', '💧'),
        ('/rain again', 'again 💧', '💧'),
        ('/rain :nonsense_x: a', ':nonsense_x: a 💧', '💧'),
      ]) {
        room.sent.clear();
        final content = await send(text);
        expect(content['body'], body, reason: text);
        expect(content[SCommEffect.key], 'rain');
        expect(content[SCommEffect.dropKey], drop, reason: text);
      }
    });

    test('only rain what is an emoji', () {
      String drop(Object? drop) =>
          SCommEffect.dropOf(event('\$1', {SCommEffect.dropKey: drop}));
      expect(drop('🍓'), '🍓');
      expect(drop('🫩'), '🫩');
      expect(drop('mxc://b/pepe'), 'mxc://b/pepe');
      for (final bad in [
        null,
        3,
        'a long text',
        'https://a.b/c',
        'mxc:',
        '🍉🍉',
      ]) {
        expect(drop(bad), '💧');
      }
    });

    test('leave other text alone', () async {
      final content = await send('no /confetti here');
      expect(content['body'], 'no /confetti here');
      expect(content, isNot(contains(SCommEffect.key)));
    });

    test('/me still works', () async {
      final content = await send('/me waves');
      expect(content['msgtype'], 'm.emote');
      expect(content['body'], 'waves');
    });
  });

  group('Effects', () {
    Finder playing() => find.descendant(
      of: find.byType(SCommEffects),
      matching: find.byType(CustomPaint),
    );

    Future<void> show(
      WidgetTester tester,
      List<Event> events, {
      String readUpTo = '',
      bool still = false,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: still),
            child: SCommEffects(
              room: room,
              timeline: timeline(events),
              threadId: null,
              readUpTo: readUpTo,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    }

    Event effect(String name, String id, [Duration age = Duration.zero]) =>
        event(id, {SCommEffect.key: name}, age: age);

    for (final kind in SCommEffect.values) {
      testWidgets('${kind.name} plays once', (tester) async {
        await show(tester, []);
        expect(playing(), findsNothing);
        await show(tester, [effect(kind.name, '\$1')]);
        expect(playing(), findsOneWidget);
        await tester.pumpAndSettle();
        expect(playing(), findsNothing);
        await show(tester, [effect(kind.name, '\$1')]);
        expect(playing(), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('🟣 rain is Hollow Purple, which plays to the end', (
      tester,
    ) async {
      await show(tester, [
        event('\$1', {SCommEffect.key: 'rain', SCommEffect.dropKey: '🟣'}),
      ]);
      expect(playing(), findsOneWidget);
      // Through every part of it.
      for (var i = 0; i < 70; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpAndSettle();
      expect(playing(), findsNothing);
    });

    testWidgets('rain without its picture is still rain', (tester) async {
      await show(tester, [
        event('\$1', {
          SCommEffect.key: 'rain',
          SCommEffect.dropKey: 'mxc://b/none',
        }),
      ]);
      // Not before it's clear that there is none.
      for (var i = 0; i < 50 && playing().evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(playing(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(playing(), findsNothing);
    });

    testWidgets('old ones only play if they are unread', (tester) async {
      final old = effect('snow', '\$2', const Duration(hours: 1));
      final read = event('\$1', {}, age: const Duration(hours: 2));
      await show(tester, [old, read]);
      expect(playing(), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await show(tester, [old, read], readUpTo: '\$1');
      expect(playing(), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('stay off when switched off or unwanted', (tester) async {
      await show(tester, [effect('snow', '\$1')], still: true);
      expect(playing(), findsNothing);
      await SCommSettings.messageEffects.setItem(false);
      await show(tester, [effect('snow', '\$2')]);
      expect(playing(), findsNothing);
      await show(tester, [effect('nonsense', '\$3')]);
      expect(tester.takeException(), isNull);
    });
  });

  group('Daily results', () {
    DailyResult wordle(List<String> patterns, {String date = '2026-12-28'}) =>
        DailyResult.ofRound(DailyGame.wordle, {
          'date': date,
          'completed': true,
          'won': patterns.last == 'ggggg',
          'word': 'bonce',
          'guesses': [
            for (final pattern in patterns)
              {'word': 'crane', 'pattern': pattern},
          ],
        })!;

    test('give nothing away', () {
      final content = wordle(['yxxyg', 'ggggg']).content;
      expect(content['body'], 'Wordle 2026-12-28 2/6\n🟨⬛⬛🟨🟩\n🟩🟩🟩🟩🟩');
      expect('$content', isNot(contains('bonce')));
      expect('$content', isNot(contains('crane')));
      final quotes = DailyResult.ofRound(DailyGame.quotes, {
        'date': '2026-12-28',
        'completed': true,
        'won': true,
        'attempts': [5, 4],
        'quote': 'Hello',
        'correct_option': 4,
      })!;
      expect(quotes.text, 'Quotes 2026-12-28 2/3\n🟥🟩');
      expect(quotes.content[DailyResult.key], {
        'game': 'quotes',
        'date': '2026-12-28',
        'won': true,
        'tries': 2,
        'patterns': <String>[],
      });
    });

    test('need a finished round', () {
      expect(
        DailyResult.ofRound(DailyGame.wordle, {
          'date': '2026-12-28',
          'completed': false,
          'guesses': <Object?>[],
        }),
        null,
      );
    });

    test('that make no sense are ordinary messages', () {
      for (final bad in <Object?>[
        'x',
        {'game': 'chess'},
        {'game': 'wordle', 'date': 'x', 'won': true, 'tries': 1},
        {
          'game': 'wordle',
          'date': '2026-12-28',
          'won': true,
          'tries': 999,
          'patterns': ['ggggg'],
        },
        {
          'game': 'wordle',
          'date': '2026-12-28',
          'won': true,
          'tries': 2,
          'patterns': ['ggggg'],
        },
      ]) {
        expect(DailyResult.of(event('\$x', {DailyResult.key: bad})), null);
      }
    });

    testWidgets('are together in the newest message about a round', (
      tester,
    ) async {
      final ann = event('\$1', wordle(['xxxxx', 'yyxxx', 'ggggg']).content);
      final other = event(
        '\$2',
        wordle(['ggggg'], date: '2026-12-27').content,
        sender: '@cat:b',
      );
      final ben = event(
        '\$3',
        wordle(['xxxxy', 'ggggg']).content,
        sender: '@ben:b',
      );
      final events = timeline([ben, other, ann]);
      Future<List<String>> scores(Event event) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: DailyResultCard.cardFor(event, events)),
          ),
        );
        expect(tester.takeException(), isNull);
        return [
          for (final text in tester.widgetList<Text>(
            find.textContaining(RegExp(r'^[\dX]/6$')),
          ))
            text.data!,
        ];
      }

      expect(await scores(ben), ['2/6', '3/6']);
      expect(await scores(ann), ['3/6']);
      expect(await scores(other), ['1/6']);
      expect(DailyResultCard.cardFor(event('\$4', {}), events), null);
      // The fake server is asked who they are.
      await tester.pump(const Duration(hours: 1));
    });
  });
}
