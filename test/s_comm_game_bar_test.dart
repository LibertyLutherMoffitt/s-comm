// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_bar.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_seats.dart';
import 'package:fluffychat/s_comm/game_cards/games_in_chat.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'utils/test_client.dart';

GameLink _link(int n) =>
    GameLink(GameKind.ttt3d, '01234567-89ab-cdef-0123-45678900000$n');

void main() {
  late Room room;

  /// The state of each game, by its id's last digit.
  late Map<String, Map<String, Object?>> games;

  Map<String, Object?> game({int turn = 0, String winner = ''}) => {
    'state': <String, Object?>{},
    'players': [
      {'id': 'a', 'name': 'Alice', 'symbol': 'X'},
      {'id': 'b', 'name': 'Bob', 'symbol': 'O'},
    ],
    'current_turn': turn,
    'winner': winner,
  };

  Event message(int n, String body, {DateTime? at}) => Event(
    type: EventTypes.Message,
    content: {'msgtype': 'm.text', 'body': body},
    eventId: EventId('\$event$n'),
    senderId: UserId('@bob:example.org'),
    originServerTs: at ?? DateTime.now(),
    room: room,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    await AppSettings.store.clear();
    room = Room(
      id: RoomId('!room:example.org'),
      client: await prepareTestClient(loggedIn: true),
    );
    GameApi.testClient = MockClient((request) async {
      final state = games[request.url.pathSegments[2].characters.last];
      return http.Response(
        jsonEncode(state ?? {'error': 'Not found'}),
        state == null ? 404 : 200,
      );
    });
  });

  tearDown(() => GameApi.testClient = null);

  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SCommGameBar(room: room, timeline: null)),
      ),
    );
    await tester.pumpAndSettle();
  }

  void linked(List<int> numbers) => GamesInChat(
    room.id,
  ).look([for (final n in numbers.reversed) message(n, '${_link(n).page}')]);

  bool light(WidgetTester tester) =>
      tester.widget<Badge>(find.byType(Badge).first).isLabelVisible;

  test('remembers the games of a chat, but not old or hidden ones', () {
    final chat = GamesInChat(room.id);
    final old = DateTime.now().subtract(const Duration(days: 40));
    expect(
      chat.look([
        message(3, 'Hi'),
        message(2, 'Look: ${_link(2).page}'),
        message(1, '${_link(1).page}'),
        message(0, '${_link(0).page}', at: old),
      ]),
      isTrue,
    );
    expect(GamesInChat(room.id).going, [_link(2), _link(1)]);
    chat.over(_link(2));
    final again = GamesInChat(room.id);
    expect(again.look([message(2, '${_link(2).page}')]), isFalse);
    expect(again.going, [_link(1)]);
    expect(GamesInChat(RoomId('!other:example.org')).going, isEmpty);
  });

  testWidgets('lights up when it is your turn, and goes when it is over', (
    tester,
  ) async {
    await GameSeats.save(_link(1), const GameSeat('secret', 1));
    games = {'1': game()};
    linked([1]);
    await show(tester);
    expect(find.textContaining("Alice's turn"), findsOneWidget);
    expect(light(tester), isFalse);
    games = {'1': game(turn: 1)};
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your turn'), findsOneWidget);
    expect(light(tester), isTrue);
    games = {'1': game(winner: 'O')};
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(find.byType(Badge), findsNothing);
    expect(GamesInChat(room.id).going, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('hides a missing game, but not when the site has a bad moment', (
    tester,
  ) async {
    await GameSeats.save(_link(1), const GameSeat('secret', 0));
    linked([1]);
    final api = GameApi.testClient;
    GameApi.testClient = MockClient(
      (_) async => http.Response('<h1>Not found</h1>', 404),
    );
    await show(tester);
    expect(GamesInChat(room.id).going, [_link(1)]);
    await tester.pumpWidget(const SizedBox());
    GameApi.testClient = api;
    games = {};
    await show(tester);
    expect(GamesInChat(room.id).going, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('lists several games, yours first, and hides one', (
    tester,
  ) async {
    for (final n in [1, 2]) {
      await GameSeats.save(_link(n), const GameSeat('secret', 0));
    }
    games = {'1': game(), '2': game(turn: 1)};
    linked([1, 2]);
    await show(tester);
    expect(
      find.textContaining('2 games · Your turn in 3D Tic-Tac-Toe'),
      findsOneWidget,
    );
    await tester.tap(find.textContaining('2 games'));
    await tester.pumpAndSettle();
    expect(find.text('Games in this chat'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Your turn')).dy,
      lessThan(tester.getTopLeft(find.text("Bob's turn")).dy),
    );
    await tester.tap(find.byTooltip('Hide this game').last);
    await tester.pumpAndSettle();
    expect(find.text("Bob's turn"), findsNothing);
    expect(GamesInChat(room.id).going, [_link(1)]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("leaves out others' games in a group, and with cards off", (
    tester,
  ) async {
    games = {'1': game()};
    linked([1]);
    await show(tester);
    expect(find.byType(Badge), findsNothing);
    await GameSeats.save(_link(1), const GameSeat('secret', 0));
    await tester.pumpWidget(const SizedBox());
    await show(tester);
    expect(find.byType(Badge), findsOneWidget);
    await SCommSettings.gameCards.setItem(false);
    await tester.pumpAndSettle();
    expect(find.byType(Badge), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
