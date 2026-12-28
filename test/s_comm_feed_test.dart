// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/feed/feed_entry.dart';
import 'package:fluffychat/s_comm/feed/feed_page.dart';
import 'package:fluffychat/s_comm/feed_share/feed_article.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/settings_sync.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object?> _item(int n, [Map<String, Object?> more = const {}]) => {
  'id': 'a$n',
  'title': 'Article $n',
  'source_name': 'The Paper',
  'published_at': '2026-01-02T03:04:05',
  'summary': '<p>About   <b>$n</b></p>',
  ...more,
};

void main() {
  final asked = <http.Request>[];
  late FutureOr<http.Response> Function(http.Request request) answer;

  http.Response json(Object? body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);
  http.Response page(List<Object?> items, {bool more = false}) =>
      json({'items': items, 'has_more': more});
  Iterable<String> paths() => asked.map((r) => r.url.path);

  setUpAll(initializeDateFormatting);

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

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: FeedPage()));
    await tester.pumpAndSettle();
  }

  test('reads what the site says about an article', () {
    final article = FeedArticle.parse(
      _item(1, {
        'image_url': 'https://paper.example/1.jpg',
        'category_key': 'news',
        'category_display': 'News',
        'reading_time_minutes': 4,
        'recommended_by': ['bob'],
        'is_read': true,
        'is_bookmarked': true,
      }),
    );
    expect(article.summary, 'About 1');
    expect('${article.picture}', 'https://paper.example/1.jpg');
    expect(article.category, (key: 'news', name: 'News'));
    expect(article.readingMinutes, 4);
    expect(article.starredBy, ['bob']);
    expect(
      (article.isRead, article.isStarred, article.isSaved),
      (true, false, true),
    );
    for (final bad in [null, '', 'file:///etc/passwd', 'javascript:x']) {
      expect(FeedArticle.parse(_item(1, {'image_url': bad})).picture, null);
    }
  });

  testWidgets('is off until turned on, and its settings are shared', (
    tester,
  ) async {
    expect(sCommFeedOn, isFalse);
    expect(sCommSyncedSettings, contains(SCommSettings.feed.key));
    await tester.pumpWidget(
      const MaterialApp(home: Material(child: SCommFeedSettings())),
    );
    expect(find.text('Pictures in the Feed'), findsNothing);
    await tester.tap(find.text('Feed'));
    await tester.pumpAndSettle();
    expect(sCommFeedOn, isTrue);
    expect(find.text('Pictures in the Feed'), findsOneWidget);
    expect(SCommSettings.feedPictures.value, isFalse);
  });

  testWidgets('filters the feed, and switches lists', (tester) async {
    answer = (_) => page([
      _item(1, {'category_key': 'news', 'category_display': 'News'}),
      _item(2, {'category_key': 'art', 'category_display': 'Art'}),
    ]);
    await open(tester);
    await tester.tap(find.text('Unread'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Art'));
    await tester.pumpAndSettle();
    expect(asked.last.url.path, '/feed/api/items/');
    expect(asked.last.url.queryParameters, containsPair('category', 'art'));
    expect(asked.last.url.queryParameters, containsPair('unread', '1'));
    await tester.tap(find.text('Read later'));
    await tester.pumpAndSettle();
    expect(asked.last.url.path, '/feed/api/saved/');
    expect(asked.last.url.queryParameters.keys, ['limit', 'offset']);
    expect(find.text('Unread'), findsNothing);
    await tester.enterText(find.byType(TextField), 'comets');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(asked.last.url.path, '/feed/api/search/');
    expect(find.text('Read later'), findsNothing);
  });

  testWidgets('opens an article, and marks it as read', (tester) async {
    answer = (request) => switch (request.url.path) {
      '/feed/api/items/' => page([_item(1)]),
      '/feed/api/reader/a1/' => json({'content': 'First.\n\nSecond.'}),
      '/feed/api/star/' => json({'starred': true}),
      _ => json({'status': 'ok'}),
    };
    await open(tester);
    await tester.tap(find.text('Article 1'));
    await tester.pumpAndSettle();
    expect(find.text('First.'), findsOneWidget);
    expect(find.text('Second.'), findsOneWidget);
    expect(paths(), containsAll(['/feed/api/read/', '/feed/api/view/']));
    await tester.tap(find.byTooltip('Star (others see it)'));
    await tester.pumpAndSettle();
    expect(asked.last.body, '{"item_id":"a1"}');
    expect(find.byTooltip('Remove star'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.star), findsOneWidget);
  });

  testWidgets('skips nothing when the unread list gets shorter', (
    tester,
  ) async {
    answer = (request) => request.url.path == '/feed/api/items/'
        ? page([
            for (var i = 0; i < 30; i++)
              _item(i + int.parse(request.url.queryParameters['offset']!)),
          ], more: true)
        : json({'content': 'Text'});
    await open(tester);
    await tester.tap(find.text('Unread'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Article 0'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Article 2'), const Offset(0, -6000));
    await tester.pumpAndSettle();
    final offsets = [
      for (final request in asked)
        if (request.url.queryParameters['unread'] == '1')
          request.url.queryParameters['offset'],
    ];
    expect(offsets.take(2), ['0', '29']);
  });

  testWidgets('works with a site that only lists the feed', (tester) async {
    answer = (request) => request.url.path == '/feed/api/items/'
        ? page([_item(1)])
        : json({'error': 'Authentication required'}, 401);
    await open(tester);
    await tester.tap(find.text('Article 1'));
    await tester.pumpAndSettle();
    expect(find.text('About 1'), findsOneWidget);
    expect(find.text('Read in your browser'), findsOneWidget);
    expect(find.text('Sign in'), findsNothing);
    await tester.tap(find.byTooltip('Read later'));
    await tester.pumpAndSettle();
    expect(find.textContaining("doesn't let s-comm"), findsWidgets);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trending'));
    await tester.pumpAndSettle();
    expect(find.textContaining("doesn't let s-comm"), findsWidgets);
    await tester.tap(find.text('For you'));
    await tester.pumpAndSettle();
    expect(find.text('Article 1'), findsOneWidget);
  });

  testWidgets('asks to sign in', (tester) async {
    answer = (_) => json({'error': 'x', 'sign_in': <String, Object?>{}}, 401);
    await open(tester);
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('loads pictures only when those are on', (tester) async {
    answer = (_) => page([
      _item(1, {'image_url': 'https://paper.example/1.jpg'}),
    ]);
    await open(tester);
    expect(find.byType(Image), findsNothing);
    await SCommSettings.feedPictures.setItem(true);
    await tester.pumpWidget(const SizedBox());
    await open(tester);
    expect(find.byType(Image), findsOneWidget);
  });
}
