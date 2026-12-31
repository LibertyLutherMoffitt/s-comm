// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/browser_sign_in.dart';
import 'package:fluffychat/s_comm/game_cards/acquire_game.dart';
import 'package:fluffychat/s_comm/game_cards/acquire_sheet.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_board.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _link = GameLink(GameKind.acquire, '7');
final _state = Uri.parse('https://rhysfuller.com/api/acquire/7/state/');

GameJson _game({
  String phase = 'place',
  String current = 'alice',
  GameJson? merger,
  GameJson chains = const {
    'La Quinoa': {'size': 2, 'price': 300, 'is_safe': false},
    'Sus Spaces': {'size': 11, 'price': 700, 'is_safe': true},
  },
}) => {
  'me': 'alice',
  'board': {
    'A1': 'La Quinoa',
    'A2': 'La Quinoa',
    'C1': 'Sus Spaces',
    'E5': 'lone',
  },
  'chains': chains,
  'players': {
    'alice': {
      'money': 1000,
      'stocks': {'La Quinoa': 5},
    },
    'bob': {'money': null, 'stocks': null},
  },
  'bank_stocks': {'La Quinoa': 20, 'Sus Spaces': 1},
  'current_player': current,
  'phase': phase,
  'winner': '',
  'merger_state': merger,
  'turn_order': ['alice', 'bob'],
  'can_end_game': false,
  'all_chains': ['La Quinoa', 'Sus Spaces', 'Hammer Halls'],
  'my_hand': ['A3', 'B1', 'E6', 'I12'],
};

void main() {
  /// Everything asked, with the token it was asked with.
  final asked = <(String path, String? auth, String body)>[];
  late http.Response Function(http.Request request) answer;

  http.Response json(Object? body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);
  final signInFirst = json({
    'error': 'Authentication required',
    'sign_in': <String, Object?>{},
  }, 401);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    await AppSettings.store.clear();
    asked.clear();
    GameApi.testClient = MockClient((request) async {
      expect(request.url.origin, 'https://rhysfuller.com');
      asked.add((
        request.url.path,
        request.headers['Authorization'],
        request.body,
      ));
      return answer(request);
    });
  });

  tearDown(() => GameApi.testClient = null);

  Future<void> signIn({String? state, String? error}) => SiteAccount.signIn(
    redirectUrl: Uri.parse('s-comm:/login'),
    openBrowser: (url, redirectUrl) async {
      expect(url.origin + url.path, 'https://rhysfuller.com/o/authorize/');
      expect(url.queryParameters['scope'], 'play feed');
      expect(url.queryParameters['code_challenge_method'], 'S256');
      return redirectUrl.replace(
        queryParameters: {
          'state': state ?? url.queryParameters['state'],
          if (error == null) 'code': 'the-code' else 'error': error,
        },
      );
    },
  );

  group('the site account', () {
    test('renews an old token once and tries again', () async {
      var access = 'first';
      answer = (request) {
        if (request.url.path == '/o/token/') {
          return json({'access_token': access, 'refresh_token': 'refresh'});
        }
        return request.headers['Authorization'] == 'Bearer second'
            ? json(_game())
            : signInFirst;
      };
      await signIn();
      access = 'second';
      asked.clear();
      // Both find the token expired, and share the new one.
      await Future.wait([SiteAccount.get(_state), SiteAccount.get(_state)]);
      expect(asked.where((ask) => ask.$1 == '/o/token/'), hasLength(1));
      asked.clear();
      await SiteAccount.get(_state);
      expect(asked.single.$2, 'Bearer second');
    });

    test(
      'stays signed in when the site is down, not when it says no',
      () async {
        answer = (_) => json({'access_token': 'a', 'refresh_token': 'r'});
        await signIn();
        var renewing = 503;
        answer = (request) => request.url.path == '/o/token/'
            ? json({'error': 'invalid_grant'}, renewing)
            : signInFirst;
        await expectLater(
          SiteAccount.get(_state),
          throwsA(isA<GameApiException>()),
        );
        expect(await SiteAccount.isSignedIn(), isTrue);
        renewing = 400;
        await expectLater(
          SiteAccount.get(_state),
          throwsA(isA<SiteSignInNeeded>()),
        );
        expect(await SiteAccount.isSignedIn(), isFalse);
      },
    );

    test('refuses an answer that is not to its own question', () async {
      answer = (_) => fail('nothing should be sent');
      await expectLater(
        signIn(state: 'forged'),
        throwsA(isA<BrowserSignInException>()),
      );
      await expectLater(
        signIn(error: 'access_denied'),
        throwsA(
          isA<BrowserSignInException>().having(
            (e) => e.message,
            'message',
            'You declined access',
          ),
        ),
      );
    });
  });

  test('tiles are known by what they would do', () {
    final state = AcquireState(_game());
    expect(state.effectOf('A3'), TileEffect.extend);
    expect(state.effectOf('B1'), TileEffect.merge);
    expect(state.effectOf('E6'), TileEffect.found);
    expect(state.effectOf('I12'), TileEffect.isolated);
    expect(state.unfounded.single.name, 'Hammer Halls');

    final safe = AcquireState(
      _game(
        chains: {
          'La Quinoa': {'size': 12, 'price': 700, 'is_safe': true},
          'Sus Spaces': {'size': 11, 'price': 700, 'is_safe': true},
        },
      ),
    );
    expect(safe.effectOf('B1'), TileEffect.unplayable);
  });

  test('a merger offers only the trades the bank can make', () {
    final merger = AcquireState(
      _game(
        phase: 'merger_resolve',
        merger: {
          'acquirees': ['La Quinoa'],
          'current_acquiree_idx': 0,
          'survivor': 'Sus Spaces',
          'shareholder_order': ['alice'],
          'current_sh_idx': 0,
        },
      ),
    ).merger!;
    expect(merger.gone.yours, 5);
    // The bank has one share left, which takes two of yours.
    expect(merger.maxTrade(0), 2);
    expect(merger.maxTrade(4), 0);
  });

  testWidgets('a turn: found a chain, then buy what you can afford', (
    tester,
  ) async {
    answer = (request) => json(
      request.url.path.endsWith('/place/')
          ? _game(phase: 'buy')
          : request.url.path.endsWith('/buy/')
          ? _game(current: 'bob')
          : _game(),
    );
    tester.view
      ..physicalSize = const Size(400, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: AcquireSheet(_link)));
    await tester.pumpAndSettle();
    expect(find.text('Your turn: place a tile'), findsOneWidget);

    // E6, on the board.
    final board = find.byType(GameGridView);
    final cell = tester.widget<GameGridView>(board).cellSize;
    await tester.tapAt(
      tester.getTopLeft(board) + Offset(cell * 5.5, cell * 4.5),
    );
    await tester.pumpAndSettle();
    expect(find.text('E6 founds a chain. Which one?'), findsOneWidget);
    await tester.tap(find.text('Hammer Halls'));
    await tester.pumpAndSettle();
    expect(jsonDecode(asked.last.$3), {
      'tile': 'E6',
      'chain_name': 'Hammer Halls',
    });

    // With $1000: one Sus Spaces is all the bank has, then one La Quinoa.
    final sus = find.byTooltip('More: Sus Spaces');
    final quinoa = find.byTooltip('More: La Quinoa');
    await tester.tap(sus);
    await tester.pump();
    await tester.tap(quinoa);
    await tester.pump();
    await tester.tap(quinoa);
    await tester.pump();
    await tester.tap(find.text(r'Buy for $1000 and end turn'));
    await tester.pumpAndSettle();
    expect(jsonDecode(asked.last.$3), {
      'purchases': {'Sus Spaces': 1, 'La Quinoa': 1},
    });
    expect(find.text("bob's turn"), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('without a sign-in it offers one, if the site takes it', (
    tester,
  ) async {
    answer = (_) => signInFirst;
    await tester.pumpWidget(const MaterialApp(home: AcquireSheet(_link)));
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
    // It doesn't keep asking.
    await tester.pump(const Duration(minutes: 1));
    expect(asked, hasLength(1));
    await tester.pumpWidget(const SizedBox());

    answer = (_) => json({'error': 'Authentication required'}, 401);
    await tester.pumpWidget(const MaterialApp(home: AcquireSheet(_link)));
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsNothing);
    expect(find.textContaining('use your browser'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
