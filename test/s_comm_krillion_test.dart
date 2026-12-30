// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/daily_games/krillion_card.dart';
import 'package:fluffychat/s_comm/daily_games/krillion_result.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/models/timeline_chunk.dart'; // ignore: implementation_imports

import 'utils/test_client.dart';

const _row = '🟪🟦🟦🟩🟨🟧⬛';

void main() {
  test('reads what Krillion shares', () {
    for (final (game, points, emojis, stops) in [
      (168, 330, '🦑🦑🦑🐟🦑🐟🐟', [60, 120, 180, 210, 270, 300, 330]),
      (168, 490, '🏮🏮🏮🦑🐟🦑🏮', [85, 170, 255, 315, 345, 405, 490]),
      (164, 440, '🏮🏮🏮🏮🫧🦑🐟', [85, 170, 255, 340, 350, 410, 440]),
      (157, 700, '🌟🌟🌟🌟🌟🌟🌟', [100, 200, 300, 400, 500, 600, 700]),
    ]) {
      final result = KrillionResult.parse(
        'Krillion #$game 🦐\n$points\n\n$emojis',
      )!;
      expect(result.game, game);
      expect(result.points, points);
      expect(result.emojis.join(), emojis);
      expect(result.stops, stops);
      expect(result.note, '');
    }
    expect(
      KrillionResult.parse('Krillion #1 🦐\n330\n\n$_row')!.stops,
      isEmpty,
      reason: 'unknown emoji',
    );
  });

  test('reads the score or the depth, however it is written', () {
    for (final text in [
      'Krillion #138\n430\n$_row\nhttps://krillion.io',
      'Krillion #138 430/700\n$_row',
      'Krillion #138 🦐\n4,300 m\n$_row',
      'Krillion #138 - 430 points, 4300m deep\n$_row',
      'Krillion #138\nDepth: 4.300 / 7.000 m\n$_row',
      '🦐 Krillion Daily #138\nScore: 430\n${_row.characters.join(' ')}',
    ]) {
      final result = KrillionResult.parse(text);
      expect(result?.game, 138, reason: text);
      expect(result?.points, 430, reason: text);
      expect(result?.metres, 4300, reason: text);
      expect(result?.emojis.join(), _row, reason: text);
    }
  });

  test('keeps what people write with it', () {
    KrillionResult? parse(String text) => KrillionResult.parse(text);
    expect(parse('Krillion #138\n430\n$_row\nkrillion.io')!.note, '');
    expect(parse('so close!\nKrillion #138\n430\n$_row')!.note, 'so close!');
    expect(
      parse('Krillion #138 I got 430 points')!.note,
      'Krillion #138 I got 430 points',
    );
  });

  test('leaves other messages alone', () {
    for (final text in [
      'Has anyone played Krillion?',
      'Krillion 430',
      'Krillion #138 was hard',
      'Krillion #138 took me 3 tries',
      'Krillion #138\n$_row',
      'Krillion #138\n900/700\n$_row',
      'Krillion #138\n430 or 440\n$_row',
      'Wordle 1,234 4/6\n$_row',
    ]) {
      expect(KrillionResult.parse(text), null, reason: text);
    }
  });

  group('In a chat', () {
    late Room room;
    setUpAll(() async {
      room = Room(id: RoomId('!r:b'), client: await prepareTestClient());
    });

    Event event(String id, String sender, String body) => Event(
      eventId: EventId(id),
      type: EventTypes.Message,
      senderId: UserId(sender),
      originServerTs: DateTime.now(),
      room: room,
      content: {'msgtype': MessageTypes.Text, 'body': body},
    );

    // Four people, as wide as on a phone, to catch what doesn't fit.
    testWidgets('fits on a phone', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final events = [
        for (final (i, (points, emojis)) in const [
          (700, '🌟🌟🌟🌟🌟🌟🌟'),
          (440, '🏮🏮🏮🏮🫧🦑🐟'),
          (490, '🏮🏮🏮🦑🐟🦑🏮'),
          (330, '🦑🦑🦑🐟🦑🐟🐟'),
        ].indexed)
          event(
            '\$p$i',
            '@${['ann', 'ben', 'cat', 'someone_with_a_very_long_name'][i]}:b',
            'Krillion #168 🦐\n$points\n\n$emojis',
          ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: KrillionCard.cardFor(
                events.first,
                Timeline(
                  room: room,
                  chunk: TimelineChunk(events: events),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(Avatar), findsNWidgets(4));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(hours: 1));
    });

    testWidgets('the newest has everyone, the deepest first', (tester) async {
      String share(int points, [int game = 138]) =>
          'Krillion #$game\n$points\n$_row';
      final ann = event('\$1', '@ann:b', share(430));
      final old = event('\$2', '@cat:b', share(700, 137));
      final ben = event('\$3', '@ben:b', share(615));
      final again = event('\$4', '@ann:b', share(690));
      final timeline = Timeline(
        room: room,
        chunk: TimelineChunk(events: [again, ben, old, ann]),
      );
      Future<List<int>> scores(Event event) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: KrillionCard.cardFor(event, timeline),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        return [
          for (final text in tester.widgetList<Text>(
            find.textContaining(RegExp(r'^\d{3}$')),
          ))
            int.parse(text.data!),
        ];
      }

      // Only the first one of Ann's counts.
      expect(await scores(again), [615, 430]);
      expect(await scores(ann), [430]);
      expect(await scores(old), [700]);
      expect(KrillionCard.cardFor(event('\$5', '@a:b', 'hi'), timeline), null);
      await tester.pumpWidget(const SizedBox());
      // The fake server is asked who they are.
      await tester.pump(const Duration(hours: 1));
    });
  });
}
