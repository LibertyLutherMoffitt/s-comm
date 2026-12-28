// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/daily_games/daily_game.dart';
import 'package:fluffychat/s_comm/daily_games/daily_game_page.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/settings_sync.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _stats = {'played': 4, 'won': 3, 'current_streak': 2, 'best_streak': 3};

Map<String, Object?> _wordle(
  Map<String, String> guesses, {
  bool won = false,
  String? word,
  String date = '2026-12-28',
}) => {
  'date': date,
  'skipped': false,
  'guesses': [
    for (final MapEntry(:key, :value) in guesses.entries)
      {'word': key, 'pattern': value},
  ],
  'completed': word != null,
  'won': won,
  'word': word,
  'stats': _stats,
};

Map<String, Object?> _quotes(
  List<int> attempts, {
  bool won = false,
  int? right,
}) => {
  'date': '2026-12-28',
  'quote': 'Hello there',
  'options': ['Ann', 'Ben', 'Cat', 'Dan', 'Eve'],
  'attempts': attempts,
  'max_attempts': 3,
  'completed': right != null,
  'won': won,
  'score': won ? 200 : 0,
  'correct_option': right,
  'stats': _stats,
};

void main() {
  final asked = <http.Request>[];
  late FutureOr<http.Response> Function(http.Request request) answer;

  http.Response json(Object? body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);
  List<Object?> guesses() => [
    for (final request in asked)
      if (request.method == 'POST') jsonDecode(request.body),
  ];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    await AppSettings.store.clear();
    asked.clear();
    GameApi.testClient = MockClient((request) async {
      asked.add(request);
      return answer(request);
    });
  });

  tearDown(() => GameApi.testClient = null);

  Future<void> open(WidgetTester tester, DailyGame game) async {
    // A small phone.
    tester.view
      ..physicalSize = const Size(360, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: DailyGamePage(game)));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String word) async {
    for (final letter in word.split('')) {
      await tester.sendKeyEvent(
        LogicalKeyboardKey(letter.codeUnitAt(0)),
        character: letter,
      );
    }
    await tester.pump();
  }

  testWidgets('are off until turned on, and shared between devices', (
    tester,
  ) async {
    expect(DailyGame.values.where((game) => game.isOn), isEmpty);
    for (final game in DailyGame.values) {
      expect(sCommSyncedSettings, contains(game.setting.key));
    }
    await tester.pumpWidget(
      const MaterialApp(home: Material(child: SCommDailySettings())),
    );
    await tester.tap(find.text('Wordle'));
    await tester.pumpAndSettle();
    expect((DailyGame.wordle.isOn, DailyGame.quotes.isOn), (true, false));
  });

  testWidgets('Wordle is played on both keyboards', (tester) async {
    answer = (request) => json(
      request.method == 'GET' ? _wordle({}) : _wordle({'arose': 'ygxxg'}),
    );
    await open(tester, DailyGame.wordle);
    expect(
      asked.single.url.toString(),
      'https://rhysfuller.com/api/play/wordle/',
    );
    expect(find.text('Played 4 · Won 3 · Streak 2 (best 3)'), findsOneWidget);

    await type(tester, 'aros');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(guesses(), isEmpty, reason: 'it has only four letters');
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.tap(find.text('S').last);
    await tester.tap(find.text('E').last);
    await tester.pump();
    await tester.tap(find.text('Enter'));
    await tester.pumpAndSettle();
    expect(guesses(), [
      {'date': '2026-12-28', 'guess': 'arose'},
    ]);
    expect(find.bySemanticsLabel('r, in the right place'), findsOneWidget);
    expect(find.bySemanticsLabel('o, not in the word'), findsOneWidget);

    // The next row is empty again.
    await type(tester, 'crane');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(guesses(), hasLength(2));
    await tester.pumpAndSettle();
  });

  testWidgets('a word the site refuses stays, to be changed', (tester) async {
    answer = (request) => request.method == 'GET'
        ? json(_wordle({}))
        : json({'error': 'Not in the word list'}, 400);
    await open(tester, DailyGame.wordle);
    await type(tester, 'zzzzz');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Not in the word list'), findsOneWidget);
    // Five tiles and the key.
    expect(find.text('Z'), findsNWidgets(6));
  });

  testWidgets('a guess whose answer got lost is not made twice', (
    tester,
  ) async {
    var counted = false;
    answer = (request) {
      if (request.method == 'GET') {
        return json(_wordle(counted ? {'arose': 'ygxxg'} : {}));
      }
      counted = true;
      throw http.ClientException('Connection reset');
    };
    await open(tester, DailyGame.wordle);
    await type(tester, 'arose');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('r, in the right place'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(guesses(), hasLength(1));
  });

  testWidgets('a hint lists the words that fit, and fills one in', (
    tester,
  ) async {
    var hint = <String, Object?>{'total': 2315, 'words': <String>[]};
    answer = (request) => json(
      request.url.path.endsWith('/hint/')
          ? hint
          : request.method == 'GET'
          ? _wordle({'arose': 'ygxxg'})
          : _wordle({'arose': 'ygxxg', 'crane': 'ggggg'}, word: 'crane'),
    );
    await open(tester, DailyGame.wordle);
    await tester.tap(find.text('Hint'));
    await tester.pumpAndSettle();
    expect(asked.last.url.path, '/api/play/wordle/hint/');
    expect(find.textContaining('any of 2315 words'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    hint = {
      'total': 2,
      'words': ['brace', 'crane'],
    };
    await tester.tap(find.text('Hint'));
    await tester.pumpAndSettle();
    expect(find.text('2 words fit'), findsOneWidget);
    await tester.tap(find.text('CRANE'));
    await tester.pumpAndSettle();
    expect(guesses(), isEmpty, reason: 'it is only filled in');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(guesses().single, {'date': '2026-12-28', 'guess': 'crane'});
  });

  testWidgets('a new day starts over', (tester) async {
    var date = '2026-12-28';
    answer = (request) => request.method == 'GET'
        ? json(_wordle({}, date: date))
        : json({'error': "There's a new game today"}, 409);
    await open(tester, DailyGame.wordle);
    await type(tester, 'arose');
    date = '2026-12-29';
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text("There's a new game today"), findsOneWidget);
    expect(find.text('O'), findsOneWidget, reason: 'only the key');
  });

  testWidgets('Wordle ends, or is called off', (tester) async {
    answer = (_) => json(
      _wordle({'arose': 'ygxxg', 'crane': 'ggggg'}, won: true, word: 'crane'),
    );
    await open(tester, DailyGame.wordle);
    expect(find.textContaining('You got it in 2.'), findsOneWidget);
    expect(find.text('Enter'), findsNothing);

    answer = (_) => json({'date': '2026-12-28', 'skipped': true});
    await tester.pumpWidget(const SizedBox());
    await open(tester, DailyGame.wordle);
    expect(find.textContaining('called off'), findsOneWidget);
  });

  testWidgets('Quotes crosses out wrong names and shows the right one', (
    tester,
  ) async {
    answer = (request) => json(
      request.method == 'GET'
          ? _quotes([])
          : _quotes(
              [2, 1].sublist(0, guesses().length),
              won: guesses().length == 2,
              right: guesses().length == 2 ? 1 : null,
            ),
    );
    await open(tester, DailyGame.quotes);
    expect(find.text('“Hello there”'), findsOneWidget);
    expect(find.text('Who said it? 3 tries left'), findsOneWidget);
    await tester.tap(find.text('Ben'));
    await tester.pumpAndSettle();
    expect(find.text('Who said it? 2 tries left'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Wrong')), findsOneWidget);
    await tester.tap(find.text('Ben'));
    await tester.pumpAndSettle();
    expect(guesses(), hasLength(1), reason: 'it was tried already');
    await tester.tap(find.text('Ann'));
    await tester.pumpAndSettle();
    expect(guesses().last, {'date': '2026-12-28', 'guess': 1});
    expect(find.textContaining('for 200 points'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Right')), findsOneWidget);
  });

  testWidgets('ask to sign in first, and say when the site is away', (
    tester,
  ) async {
    answer = (_) => json({
      'error': 'Authentication required',
      'sign_in': {'scope': 'play'},
    }, 401);
    await open(tester, DailyGame.quotes);
    expect(find.text('Sign in'), findsOneWidget);

    answer = (_) => throw http.ClientException('No route');
    await tester.pumpWidget(const SizedBox());
    await open(tester, DailyGame.quotes);
    expect(find.text("Couldn't reach rhysfuller.com"), findsOneWidget);
    answer = (_) => json(_quotes([]));
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('“Hello there”'), findsOneWidget);
  });
}
