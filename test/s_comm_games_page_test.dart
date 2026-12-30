// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:fluffychat/s_comm/games_page/my_games.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final asked = <String>[];
  late http.Response Function(String path) answer;

  http.Response json(Object? body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);

  GameJson hnef({required String turn, String winner = 'N'}) => {
    'me': 'bob',
    'player1': 'alice',
    'player2': 'bob',
    'winner': winner,
    'cells': [
      for (var row = 0; row < 11; row++) [for (var i = 0; i < 11; i++) ' '],
    ],
    'current_turn': turn,
    'legal_moves': const <Object?>[],
  };

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    await AppSettings.store.clear();
    MyGames.instance.clear();
    asked.clear();
    GameApi.testClient = MockClient((request) async {
      asked.add(request.url.path);
      return answer(request.url.path);
    });
    answer = (_) => json({'access_token': 'a', 'refresh_token': 'r'});
  });

  tearDown(() => GameApi.testClient = null);

  Future<void> signIn() => SiteAccount.signIn(
    redirectUrl: Uri.parse('s-comm:/login'),
    openBrowser: (url, redirect) async => redirect.replace(
      queryParameters: {'state': url.queryParameters['state'], 'code': 'code'},
    ),
  );

  test('a stored game name is only ever a game', () {
    const link = GameLink(GameKind.senet, '12');
    expect(GameLink.named(link.name), link);
    for (final name in ['', 'senet', 'senet/', 'chess/1', 'senet/../../x']) {
      expect(GameLink.named(name), isNull, reason: name);
    }
  });

  test('without a sign-in it asks for one, not the site', () async {
    await MyGames.instance.refresh([]);
    expect(MyGames.instance.loaded, isTrue);
    expect(MyGames.instance.signIn, isNotNull);
    expect(asked, isEmpty);
  });

  test('your games, those waiting for you first', () async {
    await signIn();
    asked.clear();
    answer = (path) => switch (path) {
      '/api/hnef/games/' => json([
        {'game_id': 1, 'winner': 'N'},
        {'game_id': 2, 'winner': 'N'},
        {'game_id': 3, 'winner': 'W'},
        {'game_id': 4, 'winner': 'N'},
      ]),
      '/api/hnef/1/state/' => json(hnef(turn: 'W')),
      '/api/hnef/2/state/' => json(hnef(turn: 'B')),
      // Over since the list was made.
      '/api/hnef/4/state/' => json(hnef(turn: 'B', winner: 'B')),
      _ => json(<Object?>[]),
    };
    await MyGames.instance.refresh([]);
    final mine = MyGames.instance;
    expect(mine.signIn, isNull);
    expect(mine.incomplete, isFalse);
    expect(mine.games.map((game) => game.link.id), ['2', '1']);
    expect(mine.games.first.status, 'Your turn');
    expect(mine.games.first.against, 'alice');
    expect(mine.waiting, 1);
    expect(asked, isNot(contains('/api/hnef/3/state/')));

    // What's over or taken off the list isn't asked about again.
    mine.hide(const GameLink(GameKind.hnef, '1'));
    asked.clear();
    await mine.refresh([]);
    expect(mine.games.map((game) => game.link.id), ['2']);
    expect(asked, isNot(contains('/api/hnef/4/state/')));
    expect(asked, isNot(contains('/api/hnef/1/state/')));

    // Offline, what it knew stays.
    answer = (_) => http.Response('', 502);
    await mine.refresh([]);
    expect(mine.incomplete, isTrue);
  });
}
