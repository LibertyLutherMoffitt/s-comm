// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_card.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _id = '01234567-89ab-cdef-0123-456789abcdef';
const _two = [
  {'id': 'a', 'name': 'Alice', 'symbol': 'X'},
  {'id': 'b', 'name': 'Bob', 'symbol': 'O'},
];

Map<String, Object?> _ttt3d({
  List<Object?> players = _two,
  Map<String, Object?> state = const {'0,1,2': 'X'},
  int turn = 1,
  String winner = '',
}) => {
  'state': state,
  'players': players,
  'current_turn': turn,
  'winner': winner,
  'my_index': -1,
};

Map<String, Object?> _acquire({
  String phase = 'place',
  Map<String, Object?>? merger,
  String winner = '',
}) => {
  'phase': phase,
  'current_player': 'Alice',
  'winner': winner,
  'turn_order': ['Alice', 'Bob', 'Carol'],
  'board': {'A1': 'lone', 'I12': 'Sus Spaces'},
  'merger_state': merger,
};

void main() {
  group('links', () {
    test('of every kind are recognised', () {
      for (final (path, kind, id) in [
        ('/ttt/3d/$_id/', GameKind.ttt3d, _id),
        ('/ttt3d/$_id/', GameKind.ttt3d, _id),
        ('/ttt/infinite/$_id', GameKind.ttti, _id),
        ('/ttt/quantum/$_id/', GameKind.qttt, _id),
        ('/acquire/42/', GameKind.acquire, '42'),
        ('/hnef/7/', GameKind.hnef, '7'),
        ('/mmm/0123456789/', GameKind.mmm, '0123456789'),
      ]) {
        final link = GameLink.parseUrl('https://rhysfuller.com$path');
        expect((link?.kind, link?.id), (kind, id), reason: path);
      }
    });

    test('elsewhere are left alone', () {
      for (final url in [
        'https://rhysfuller.com/',
        'https://rhysfuller.com/acquire/',
        'https://rhysfuller.com/acquire/42/extra/',
        'https://rhysfuller.com/acquire/api/games/42/',
        'https://rhysfuller.com.example.org/acquire/42/',
        'https://rhysfuller.com@example.org/acquire/42/',
        'https://example.org/?u=https://rhysfuller.com/acquire/42/',
      ]) {
        expect(GameLink.findAll(url), isEmpty, reason: url);
      }
    });

    test('are found once each in a message', () {
      const text =
          'join (https://rhysfuller.com/acquire/42/), or '
          'http://www.rhysfuller.com/hnef/7 and '
          'https://rhysfuller.com/acquire/42/?x=1.';
      expect(GameLink.findAll(text), const [
        GameLink(GameKind.acquire, '42'),
        GameLink(GameKind.hnef, '7'),
      ]);
      expect(
        GameLink.findAll(text).first.page.toString(),
        'https://rhysfuller.com/acquire/42/',
      );
      expect(GameLink.isOnlyLink(text), isFalse);
      expect(
        GameLink.isOnlyLink(' https://rhysfuller.com/acquire/42/ '),
        isTrue,
      );
      // As the SDK shows a link in a formatted message.
      expect(
        GameLink.isOnlyLink('🔗https://rhysfuller.com/acquire/42/'),
        isTrue,
      );
    });
  });

  group('boards', () {
    test('3D Tic-Tac-Toe', () {
      final game = parseTtt3d(_ttt3d());
      expect((game.status, game.turn), ("Bob's turn", 1));
      expect(game.grids.first.cells[(2, 1)]?.mark, 'X');
      expect(
        parseTtt3d(_ttt3d(players: _two.sublist(0, 1))).status,
        'Waiting for players (1 of 2)',
      );
      expect(parseTtt3d(_ttt3d(winner: 'O')).status, 'Bob won');
      expect(parseTtt3d(_ttt3d(winner: 'draw')).status, 'Draw');
      expect(parseTtt3d(_ttt3d(winner: 'draw')).finished, isTrue);
    });

    test('an endless board is cropped around the latest mark', () {
      final small = parseInfiniteTtt(_ttt3d(state: {'0,0': 'X', '1,-2': 'O'}));
      final grid = small.grids.single;
      expect((grid.columns, grid.rows), (4, 5));
      expect(grid.cells[(1, 3)]?.mark, 'X');
      expect(grid.cells[(2, 1)]?.mark, 'O');

      final long = GameGrid.crop({
        for (var x = 0; x < 40; x++) (x, 0): const GameCell(mark: 'X'),
      });
      expect((long.columns, long.rows), (11, 3));
      expect(long.cells.keys.last, (9, 1));
    });

    test('Quantum Tic-Tac-Toe', () {
      Map<String, Object?> json(Object? state, [int? winner]) => {
        'phase': winner == null ? 'playing' : 'finished',
        'max_players': 2,
        'players': [
          {'name': 'Alice'},
          {'name': 'Bob'},
        ],
        'game_state': state,
        'winner': winner,
      };
      expect(parseQuantumTtt(json(null)).status, "Alice's turn");
      final state = {
        'currentPlayerIdx': 1,
        'grid': {
          '0,0': {'type': 'solid', 'player': 0},
          '0,1': {
            'type': 'quantum',
            'players': [0, 1],
          },
        },
      };
      final game = parseQuantumTtt(json(state));
      expect(game.status, "Bob's turn");
      expect(game.grids.single.cells[(1, 1)]?.mark, 'X');
      expect(game.grids.single.cells[(2, 1)]?.mark, 'XO');
      expect(game.grids.single.cells[(2, 1)]?.faint, isTrue);
      expect(parseQuantumTtt(json(state, 0)).status, 'Alice won');
    });

    test('Acquire waits for the shareholder deciding in a merger', () {
      final game = parseAcquire(_acquire());
      expect(game.status, "Alice's turn");
      expect(game.grids.single.cells.keys, [(0, 0), (11, 8)]);
      expect(
        parseAcquire(
          _acquire(
            phase: 'merger_resolve',
            merger: {
              'shareholder_order': ['Alice', 'Bob', 'Carol'],
              'current_sh_idx': 2,
            },
          ),
        ).status,
        "Carol's turn",
      );
      expect(parseAcquire(_acquire(winner: 'Bob')).status, 'Bob won');
    });

    Map<String, Object?> two(String turn, String winner, Map more) => {
      'player1': 'Alice',
      'player2': 'AI',
      'current_turn': turn,
      'winner': winner,
      ...more,
    };

    test('Hnefatafl', () {
      final cells = List.generate(11, (_) => List.filled(11, ' '));
      cells[0][0] = 'E';
      cells[0][3] = 'B';
      cells[4][5] = 'W';
      cells[5][6] = 'K';
      final game = parseHnefatafl(two('B', 'N', {'cells': cells}));
      expect(game.status, "AI's turn");
      final board = game.grids.single.cells;
      expect(
        (board[(0, 0)]!.piece, board[(0, 0)]!.fill != null),
        (false, true),
      );
      expect((board[(3, 0)]!.piece, board[(3, 0)]!.player), (true, 1));
      expect((board[(5, 4)]!.player, board[(5, 4)]!.mark), (0, ''));
      expect((board[(6, 5)]!.player, board[(6, 5)]!.mark), (0, 'K'));
      // The empty throne shows too.
      expect(
        (board[(5, 5)]!.piece, board[(5, 5)]!.fill != null),
        (false, true),
      );
      expect(
        parseHnefatafl(two('B', 'W', {'cells': cells})).status,
        'Alice won',
      );
    });

    test('Senet', () {
      final squares = List.filled(30, ' ');
      squares[0] = 'L';
      squares[10] = 'D';
      squares[29] = 'L';
      final json = {
        'squares': squares,
        'borne_off': {'L': 2, 'D': 1},
      };
      final game = parseSenet(two('L', 'N', json));
      expect(game.status, "Alice's turn");
      final grid = game.grids.single;
      expect(grid.label, 'Off the board: 2 and 1');
      expect(grid.cells[(0, 0)]?.player, 0);
      // The second row runs back to the left.
      expect(grid.cells[(9, 1)]?.player, 1);
      expect(grid.cells[(9, 2)]?.player, 0);
      expect(grid.cells[(5, 1)]?.piece, isFalse);
      // The houses keep their symbols with a piece on them.
      expect(
        {
          for (final MapEntry(:key, :value) in grid.cells.entries)
            if (value.house case final house?) key: house.name,
        },
        {
          (5, 1): 'rebirth',
          (5, 2): 'beauty',
          (6, 2): 'water',
          (7, 2): 'threeTruths',
          (8, 2): 'twoTruths',
          (9, 2): 'horus',
        },
      );
      expect(parseSenet(two('L', 'D', json)).status, 'AI won');
    });
  });

  group('cards', () {
    final asked = <Uri>[];
    late http.Response Function() answer;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      await AppSettings.init(loadWebConfigFile: false);
      asked.clear();
      GameApi.testClient = MockClient((request) async {
        asked.add(request.url);
        return answer();
      });
    });

    Future<void> show(WidgetTester tester, String text) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SCommGameCards(text: text, child: const Text('the message')),
        ),
      ),
    );

    testWidgets('follow the game until it ends', (tester) async {
      var json = _ttt3d();
      answer = () => http.Response(jsonEncode(json), 200);
      await show(tester, 'https://rhysfuller.com/ttt/3d/$_id/');
      await tester.pump();
      expect(find.text('the message'), findsNothing);
      expect(find.text("Bob's turn"), findsOneWidget);
      expect(find.text('Play'), findsOneWidget);
      expect(
        asked.single.toString(),
        'https://rhysfuller.com/api/ttt3d/$_id/state/',
      );

      json = _ttt3d(winner: 'O');
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(find.text('Bob won'), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);
      await tester.pump(const Duration(hours: 1));
      expect(asked, hasLength(2));
    });

    testWidgets('ask less often while nobody moves, and stop off screen', (
      tester,
    ) async {
      answer = () => http.Response(jsonEncode(_acquire()), 200);
      await show(tester, 'https://rhysfuller.com/acquire/42/');
      await tester.pump(const Duration(seconds: 10));
      expect(asked, hasLength(2));
      await tester.pump(const Duration(seconds: 10));
      expect(asked, hasLength(2));
      await tester.pump(const Duration(seconds: 10));
      expect(asked, hasLength(3));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(hours: 1));
      expect(asked, hasLength(3));
    });

    testWidgets('keep the message around a link, and never ask about games '
        'that need signing in', (tester) async {
      await show(tester, 'your move https://rhysfuller.com/strait/7/');
      await tester.pump(const Duration(hours: 1));
      expect(find.text('the message'), findsOneWidget);
      expect(find.text('Open it to see the board'), findsOneWidget);
      expect(find.text('Play'), findsOneWidget);
      expect(asked, isEmpty);
    });

    testWidgets('still offer Play when the site is down or answers nonsense', (
      tester,
    ) async {
      for (final (id, response) in [
        (1, http.Response('', 502)),
        (2, http.Response('{"players": 3}', 200)),
      ]) {
        answer = () => response;
        await show(tester, 'https://rhysfuller.com/acquire/$id/');
        await tester.pump();
        expect(find.text("Couldn't load the board"), findsOneWidget);
        expect(find.text('Play'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('tell a missing game from a board the site lacks', (
      tester,
    ) async {
      for (final (body, message, requests) in [
        ('{"error": "Game not found"}', 'This game no longer exists', 1),
        ('<h1>Not found</h1>', "Couldn't load the board", 2),
      ]) {
        asked.clear();
        answer = () => http.Response(body, 404);
        await show(tester, 'https://rhysfuller.com/senet/5/');
        await tester.pump();
        expect(find.text(message), findsOneWidget);
        await tester.pump(const Duration(seconds: 20));
        expect(asked, hasLength(requests));
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('go away and stop asking once switched off', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await AppSettings.init(loadWebConfigFile: false);
      answer = () => http.Response(jsonEncode(_acquire()), 200);
      await show(tester, 'https://rhysfuller.com/acquire/44/');
      await tester.pump();
      expect(find.byType(SCommGameCard), findsOneWidget);
      expect(asked, hasLength(1));

      await SCommSettings.gameCards.setItem(false);
      await tester.pump();
      expect(find.byType(SCommGameCard), findsNothing);
      expect(find.text('the message'), findsOneWidget);
      await tester.pump(const Duration(hours: 1));
      expect(asked, hasLength(1));
      await SCommSettings.gameCards.reset();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('other messages are untouched', (tester) async {
      await show(tester, 'see https://rhysfuller.com/games/');
      expect(find.text('the message'), findsOneWidget);
      expect(find.byType(SCommGameCard), findsNothing);
    });

    testWidgets('fit a narrow bubble', (tester) async {
      tester.view.physicalSize = const Size(230, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      answer = () => http.Response(jsonEncode(_acquire()), 200);
      await show(tester, 'https://rhysfuller.com/acquire/43/');
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
