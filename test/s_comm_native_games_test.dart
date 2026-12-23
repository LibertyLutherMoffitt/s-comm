// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:math';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_board.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_play_sheet.dart';
import 'package:fluffychat/s_comm/game_cards/game_seats.dart';
import 'package:fluffychat/s_comm/game_cards/game_session.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/game_cards/quantum_ttt.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _id = '01234567-89ab-cdef-0123-456789abcdef';
const _ttt3d = GameLink(GameKind.ttt3d, _id);
const _qttt = GameLink(GameKind.qttt, _id);

GameJson _quantumGame({GameJson? state, int version = 3}) => {
  'phase': 'playing',
  'version': version,
  'max_players': 2,
  'win_length': 3,
  'players': [
    {'name': 'Alice'},
    {'name': 'Bob'},
  ],
  'game_state': state,
  'winner': null,
};

/// Always picks the last choice.
class _Last implements Random {
  @override
  int nextInt(int max) => max - 1;
  @override
  bool nextBool() => true;
  @override
  double nextDouble() => 0;
}

void main() {
  final posts = <(String path, GameJson body)>[];
  late GameJson state;
  late http.Response Function(String path, GameJson body) onPost;

  http.Response json(Object? body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    await AppSettings.store.clear();
    posts.clear();
    GameApi.testClient = MockClient((request) async {
      expect(request.url.host, 'rhysfuller.com');
      if (request.method == 'GET') return json(state);
      final body = jsonDecode(request.body) as GameJson;
      posts.add((request.url.path, body));
      return onPost(request.url.path, body);
    });
  });

  tearDown(() => GameApi.testClient = null);

  GameJson threeD({List<Object?>? players, int turn = 0, GameJson? board}) => {
    'state': board ?? <String, Object?>{},
    'players':
        players ??
        [
          {'id': 'secret', 'name': 'Alice', 'symbol': 'X'},
          {'id': 'b', 'name': 'Bob', 'symbol': 'O'},
        ],
    'current_turn': turn,
    'winner': '',
  };

  group('Quantum Tic-Tac-Toe', () {
    test('settles a mark, and opens the squares around it', () {
      final next = QuantumTurn(_quantumGame()).place((1, 1));
      expect(next['currentPlayerIdx'], 1);
      expect((next['grid'] as GameJson)['1,1'], {'type': 'solid', 'player': 0});
      expect(quantumOpenSquares(next), contains((2, 2)));
      expect(quantumOpenSquares(next), isNot(contains((1, 1))));
      expect(quantumCanObserve(next), isFalse);
    });

    test('observing settles quantum marks for whoever made them', () {
      var state = QuantumTurn(_quantumGame()).split((0, 0), (0, 1));
      expect(quantumCanObserve(state), isTrue);
      state = QuantumTurn(_quantumGame(state: state)).observe(_Last());
      expect((state['grid'] as GameJson)['0,0'], {
        'type': 'solid',
        'player': 0,
      });
      expect(state['currentPlayerIdx'], 0);
    });

    test('a full line wins, and the state it came from is unchanged', () {
      final game = _quantumGame(
        state: QuantumTurn(_quantumGame()).split((0, 0), (0, 1)),
      );
      game['game_state'] = QuantumTurn(game).observe(_Last());
      final before = jsonEncode(game);
      final won = QuantumTurn(game).place((0, -1));
      expect(won['gameOver'], isTrue);
      expect(won['winner'], 0);
      expect(won['winLine'], ['0,-1', '0,0', '0,1']);
      expect(jsonEncode(game), before);
    });
  });

  group('sessions', () {
    test('start a game with you in the first seat', () async {
      onPost = (path, body) => json(
        path == '/api/ttti/create/' ? {'game_uuid': _id} : {'player_index': 0},
      );
      final link = await GameSession.create(
        GameKind.ttti,
        name: 'Alice',
        players: 3,
      );
      expect(link, const GameLink(GameKind.ttti, _id));
      expect(posts.first.$2, {'max_players': 3});
      expect(posts.last.$1, '/api/ttti/$_id/join/');
      expect(posts.last.$2['symbol'], 'X');
      expect(GameSeats.of(link)?.index, 0);
      expect(GameSeats.of(link)?.secret, posts.last.$2['player_id']);
    });

    test('join with a symbol nobody has', () async {
      state = threeD(
        players: [
          {'id': 'a', 'name': 'Alice', 'symbol': 'X'},
        ],
      );
      onPost = (path, body) => json({'player_index': 1});
      final session = GameSession(_ttt3d);
      await session.refresh();
      expect(session.canJoin, isTrue);
      await session.join('Bob');
      expect(posts.single.$2['symbol'], 'O');
      expect(session.seat, 1);
      expect(session.canJoin, isFalse);
      session.dispose();
    });

    test('keep saying why a move was refused, until the next one', () async {
      await GameSeats.save(_ttt3d, const GameSeat('secret', 0));
      state = threeD();
      onPost = (path, body) => json({'error': 'Cell occupied'}, 400);
      final session = GameSession(_ttt3d);
      await session.refresh();
      await session.play(2, (0, 1));
      expect(posts.single.$2, {
        'layer': 2,
        'row': 1,
        'col': 0,
        'player_id': 'secret',
      });
      expect(session.problem, 'Cell occupied');
      await session.refresh();
      expect(session.problem, 'Cell occupied');

      onPost = (path, body) => json(threeD(turn: 1, board: {'2,1,0': 'X'}));
      await session.play(2, (0, 1));
      expect(session.problem, isNull);
      expect(session.yourTurn, isFalse);
      // Not your turn: nothing is sent.
      await session.play(2, (1, 1));
      expect(posts, hasLength(2));
      session.dispose();
    });

    test('send a quantum move on top of the board it was made on, and load '
        'the new board when that was an old one', () async {
      await GameSeats.save(_qttt, const GameSeat('token', 0));
      state = _quantumGame();
      onPost = (path, body) => json({'error': 'stale', 'version': 5}, 409);
      final session = GameSession(_qttt);
      await session.refresh();
      state = _quantumGame(
        version: 5,
        state: QuantumTurn(_quantumGame()).place((0, 0)),
      );
      // The top left of the first nine squares is -1,-1.
      await session.play(0, (0, 0), second: (1, 0));
      final (_, body) = posts.single;
      expect(body['version'], 3);
      expect(body['token'], 'token');
      expect(((body['state'] as GameJson)['grid'] as GameJson).keys, [
        '-1,-1',
        '-1,0',
      ]);
      expect(session.problem, 'The board changed. Try again.');
      expect(session.yourTurn, isFalse);
      session.dispose();
    });
  });

  testWidgets('picking a square shows at once', (tester) async {
    const grid = GameGrid(columns: 1, rows: 1, cells: {}, playable: {(0, 0)});
    Future<CustomPainter> show((int, int)? picked) async {
      await tester.pumpWidget(
        MaterialApp(
          home: GameGridView(grid, cellSize: 40, picked: picked, onTap: (_) {}),
        ),
      );
      return tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byType(GameGridView),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter!;
    }

    final before = await show(null);
    final after = await show((0, 0));
    expect(after.shouldRepaint(before), isTrue);
  });

  testWidgets('a game can be joined and played without leaving the chat', (
    tester,
  ) async {
    final alice = {'id': 'a', 'name': 'Alice', 'symbol': 'X'};
    state = threeD(players: [alice]);
    onPost = (path, body) {
      if (path.endsWith('/join/')) {
        state = threeD(
          turn: 1,
          board: {'0,0,0': 'X'},
          players: [
            alice,
            {'id': body['player_id'], 'name': body['name'], 'symbol': 'O'},
          ],
        );
        return json({'player_index': 1});
      }
      return json({
        ...state,
        'current_turn': 0,
        'state': {'0,0,0': 'X', '0,0,1': 'O'},
      });
    };
    await tester.pumpWidget(
      MaterialApp(
        home: GamePlaySheet(_ttt3d, suggestedName: Future.value('Bob')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Waiting for players (1 of 2)'), findsOneWidget);
    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();
    expect(find.text('Your turn'), findsOneWidget);

    final board = tester.getTopLeft(find.byType(GameGridView).first);
    // A taken square does nothing, an empty one is a move.
    await tester.tapAt(board + const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(posts, hasLength(1));
    await tester.tapAt(board + const Offset(64, 20));
    await tester.pumpAndSettle();
    expect(posts.last.$2, containsPair('col', 1));
    expect(find.text("Alice's turn"), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
