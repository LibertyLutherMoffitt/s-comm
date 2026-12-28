// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_bar.dart';
import 'package:fluffychat/s_comm/game_cards/game_board.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_people.dart';
import 'package:fluffychat/s_comm/game_cards/game_play_sheet.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/game_cards/games_in_chat.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:fluffychat/s_comm/game_cards/start_game_sheet.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'utils/test_client.dart';

const _hnef = GameLink(GameKind.hnef, '3');
const _senet = GameLink(GameKind.senet, '4');

String _hash(String name) => '${sha256.convert(utf8.encode(name))}';

void main() {
  late Room room;
  final asked = <(String path, String body)>[];
  late http.Response Function(String path) answer;

  http.Response json(Object? body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);

  GameJson game(String kind, String id, GameJson more) => {
    'me': 'bobs_account',
    'player1': 'alice',
    'player2': 'bobs_account',
    'winner': 'N',
    'matrix_hashes': {'alice': _hash('$kind/$id/alice:example.org')},
    ...more,
  };

  GameJson hnef({String turn = 'B'}) => game('hnef', '3', {
    'cells': [
      for (var row = 0; row < 11; row++)
        [
          for (var column = 0; column < 11; column++)
            (row, column) == (0, 3)
                ? 'B'
                : (row, column) == (5, 5)
                ? 'K'
                : ' ',
        ],
    ],
    'current_turn': turn,
    // Row before column.
    'legal_moves': turn == 'B'
        ? [
            [0, 3, 0, 2],
            [0, 3, 4, 3],
          ]
        : const <Object?>[],
  });

  GameJson senet({int thrown = 0, List<List<int>> moves = const []}) =>
      game('senet', '4', {
        'squares': [
          for (var i = 0; i < 30; i++)
            i == 0
                ? 'L'
                : i == 12
                ? 'D'
                : ' ',
        ],
        'borne_off': {'L': 0, 'D': 0},
        'current_turn': 'D',
        'last_roll': thrown,
        'valid_moves': moves,
      });

  Future<void> signIn() async {
    final before = answer;
    answer = (_) => json({'access_token': 'a', 'refresh_token': 'r'});
    await SiteAccount.signIn(
      redirectUrl: Uri.parse('s-comm:/login'),
      openBrowser: (url, redirect) async => redirect.replace(
        queryParameters: {
          'state': url.queryParameters['state'],
          'code': 'code',
        },
      ),
    );
    answer = before;
    asked.clear();
  }

  // ignore: invalid_use_of_internal_member
  void member(String id, String name) => room.setState(
    Event(
      type: EventTypes.RoomMember,
      content: {'membership': 'join', 'displayname': name},
      eventId: EventId('\$member$id'),
      senderId: UserId(id),
      stateKey: id,
      originServerTs: DateTime.now(),
      room: room,
    ),
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    await AppSettings.store.clear();
    room = Room(
      id: RoomId('!room:example.org'),
      client: await prepareTestClient(loggedIn: true),
    );
    member('@alice:example.org', 'Alice Liddell');
    member('@carol:example.org', 'Carol');
    asked.clear();
    answer = (_) => json({'error': 'Not found'}, 404);
    GameApi.testClient = MockClient((request) async {
      asked.add((request.url.path, request.body));
      return answer(request.url.path);
    });
  });

  tearDown(() => GameApi.testClient = null);

  Future<void> show(WidgetTester tester, Widget sheet) async {
    tester.view
      ..physicalSize = const Size(500, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: sheet));
    await tester.pumpAndSettle();
  }

  Future<void> tapSquare(WidgetTester tester, int column, int row) async {
    final board = find.byType(GameGridView);
    final cell = tester.widget<GameGridView>(board).cellSize;
    await tester.tapAt(
      tester.getTopLeft(board) +
          Offset(cell * (column + 0.5), cell * (row + 0.5)),
    );
    await tester.pumpAndSettle();
  }

  test('players are recognised by what they linked', () {
    Map<String, String> names(String linked) => GamePeople.namesOf(_hnef, {
      'matrix_hashes': {'al': _hash('hnef/3/$linked')},
    }, room);
    expect(names('alice:example.org'), {'al': 'Alice Liddell'});
    // Only the first part, as some have it.
    expect(names('alice'), {'al': 'Alice Liddell'});
    expect(names('alice:elsewhere'), isEmpty);
    expect(names('mallory'), isEmpty);
    // With two of them here, that could be either.
    member('@alice:elsewhere', 'Another Alice');
    expect(names('alice'), isEmpty);
    expect(names('alice:elsewhere'), {'al': 'Another Alice'});
    // The game counts too, so hashes can't be compared between games.
    expect(
      GamePeople.namesOf(_senet, {
        'matrix_hashes': {'al': _hash('hnef/3/alice')},
      }, room),
      isEmpty,
    );
  });

  testWidgets('Hnefatafl: a piece, then where it goes', (tester) async {
    await signIn();
    answer = (path) => json(hnef());
    await show(tester, GamePlaySheet(_hnef, room: room));
    expect(find.textContaining('Alice Liddell', findRichText: true), findsOne);
    expect(
      find.textContaining('bobs_account (you)', findRichText: true),
      findsOne,
    );
    expect(find.text('Your turn: pick a piece'), findsOneWidget);
    // Nothing to do there, nor before a piece is picked.
    await tapSquare(tester, 3, 4);
    await tapSquare(tester, 5, 5);
    expect(find.text('Your turn: pick a piece'), findsOneWidget);
    await tapSquare(tester, 3, 0);
    expect(find.text('Pick where it goes'), findsOneWidget);
    answer = (path) => json(hnef(turn: 'W'));
    await tapSquare(tester, 3, 4);
    final (_, move) = asked.singleWhere((ask) => ask.$1.endsWith('/move/'));
    expect(jsonDecode(move), {'startX': 0, 'startY': 3, 'endX': 4, 'endY': 3});
    expect(find.text("Alice Liddell's turn"), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Senet: throw, then a piece, or skip', (tester) async {
    await signIn();
    var state = senet();
    answer = (path) => json(
      path.endsWith('/move/')
          ? {
              'events': [
                {'side': 'D', 'roll': 2},
                {'side': 'L', 'roll': 4},
                {'side': 'L', 'roll': 3},
              ],
            }
          : state,
    );
    await show(tester, GamePlaySheet(_senet, room: room));
    expect(find.text('Your turn: throw the sticks'), findsOneWidget);
    state = senet(
      thrown: 2,
      moves: [
        [12, 14],
      ],
    );
    await tester.tap(find.text('Throw the sticks'));
    await tester.pumpAndSettle();
    expect(find.text('You threw 2: pick a piece to move'), findsOneWidget);
    expect(find.text('Throw the sticks'), findsNothing);
    // 12 is in the middle row, which runs backwards.
    state = senet(thrown: 1);
    await tapSquare(tester, 7, 1);
    expect(jsonDecode(asked.singleWhere((a) => a.$1.endsWith('/move/')).$2), {
      'from_sq': 12,
      'to_sq': 14,
    });
    expect(find.text('The computer threw 4, then 3'), findsOneWidget);
    expect(find.text('You threw 1, but nothing can move'), findsOneWidget);
    asked.clear();
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(jsonDecode(asked.singleWhere((a) => a.$1.endsWith('/move/')).$2), {
      'from_sq': -1,
      'to_sq': -1,
    });
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('without a sign-in it offers one', (tester) async {
    answer = (_) => json({'error': 'x', 'sign_in': <String, Object?>{}}, 401);
    await show(tester, GamePlaySheet(_hnef, room: room));
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.textContaining('Hnefatafl needs'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("the bar knows your turn, and leaves out others' games", (
    tester,
  ) async {
    await signIn();
    GamesInChat(room.id).look([
      for (final link in [_hnef, _senet])
        Event(
          type: EventTypes.Message,
          content: {'msgtype': 'm.text', 'body': '${link.page}'},
          eventId: EventId('\$${link.kind.name}'),
          senderId: UserId('@alice:example.org'),
          originServerTs: DateTime.now(),
          room: room,
        ),
    ]);
    answer = (path) => switch (path) {
      '/api/hnef/3/state/' => json(hnef()),
      '/api/senet/4/state/' => json({'error': 'Not your game'}, 403),
      '/api/senet/4/public/' => json(senet()),
      _ => json({'error': path}, 404),
    };
    await show(
      tester,
      Scaffold(body: SCommGameBar(room: room, timeline: null)),
    );
    expect(find.textContaining('Hnefatafl · Your turn'), findsOneWidget);
    expect(find.textContaining('Senet'), findsNothing);
    // It isn't asked again as you.
    asked.clear();
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(asked.map((ask) => ask.$1), contains('/api/senet/4/public/'));
    expect(asked.map((ask) => ask.$1), isNot(contains('/api/senet/4/state/')));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a game starts with people from the chat', (tester) async {
    await signIn();
    answer = (path) => switch (path) {
      '/api/play/me/' => json({'username': 'x', 'matrix_username': '@x:y'}),
      _ => json({
        'error': 'Not linked',
        'not_linked': ['@carol:example.org'],
      }, 404),
    };
    await show(tester, StartGameSheet(room: room));
    await tester.tap(find.text('Senet'));
    await tester.pumpAndSettle();
    FilledButton start() => tester.widget(find.byType(FilledButton));
    expect(start().onPressed, isNull);
    await tester.tap(find.text('Computer'));
    await tester.pumpAndSettle();
    // One opponent only, so this one instead.
    await tester.tap(find.text('Carol'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(asked.last.$1, '/api/senet/create/');
    expect(jsonDecode(asked.last.$2), {
      'opponent_matrix': '@carol:example.org',
    });
    expect(find.textContaining("Carol hasn't linked"), findsOneWidget);

    await tester.tap(find.text('Acquire'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Carol'));
    await tester.tap(find.text('Alice Liddell'));
    await tester.enterText(find.byType(TextField).last, 'dave, erin');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(jsonDecode(asked.last.$2), {
      'opponents': ['dave', 'erin'],
      'opponents_matrix': ['@carol:example.org', '@alice:example.org'],
      'ai_count': 0,
    });
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('your Matrix ID is linked only when you say so', (tester) async {
    await signIn();
    var linked = false;
    answer = (path) {
      if (path == '/api/play/me/') {
        return json({
          'username': 'bobs_account',
          'matrix_username': linked ? 'x' : null,
        });
      }
      return json(hnef());
    };
    await show(tester, GamePlaySheet(_hnef, room: room));
    expect(find.textContaining('to bobs_account'), findsOneWidget);
    expect(asked.where((a) => a.$2.contains('matrix_username')), isEmpty);
    linked = true;
    await tester.tap(find.text('Link'));
    await tester.pumpAndSettle();
    expect(jsonDecode(asked.singleWhere((a) => a.$2.contains('matrix')).$2), {
      'matrix_username': '${room.client.userID}',
    });
    expect(find.text('Link'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    linked = false;
    await show(tester, GamePlaySheet(_hnef, room: room));
    await tester.tap(find.text('No thanks'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await show(tester, GamePlaySheet(_hnef, room: room));
    expect(find.text('Link'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
