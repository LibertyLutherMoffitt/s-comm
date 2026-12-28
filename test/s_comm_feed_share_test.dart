// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/feed_share/feed_article.dart';
import 'package:fluffychat/s_comm/feed_share/feed_share_sheet.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/link_previews.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'utils/test_client.dart';

const _article = FeedArticle(
  id: 'a1',
  title: '@room *Big* <news>',
  source: 'S',
);

class _Room extends Room {
  final sent = <Map<String, dynamic>>[];
  EventId? thread;

  _Room(Client client) : super(id: RoomId('!room:example.org'), client: client);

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
    thread = threadRootEventId;
    return EventId(r'$event');
  }
}

Map<String, Object?> _item(int n, [String? title]) => {
  'id': 'a$n',
  'title': title ?? 'Article $n',
  'source_name': 'The Paper',
  'published_at': '2026-01-02T03:04:05',
};

void main() {
  final asked = <Uri>[];
  late FutureOr<http.Response> Function(Uri url) answer;

  http.Response json(Object? body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);
  http.Response page(List<Object?> items, {bool more = false}) =>
      json({'items': items, 'has_more': more});

  setUpAll(initializeDateFormatting);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    await AppSettings.store.clear();
    asked.clear();
    GameApi.testClient = MockClient((request) async {
      asked.add(request.url);
      return answer(request.url);
    });
  });

  tearDown(() => GameApi.testClient = null);

  Future<List<FeedArticle>> open(
    WidgetTester tester, {
    Future<void> Function(FeedArticle)? onSend,
  }) async {
    final sent = <FeedArticle>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => FeedShareSheet(
                  onSend: onSend ?? (article) async => sent.add(article),
                ),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return sent;
  }

  test('reads an article, with plain text for its title', () {
    final article = FeedArticle.parse(
      _item(1, 'Salt &amp; pepper:\n  it&#8217;s &lt;b&gt; <i>'),
    );
    expect(article.title, 'Salt & pepper: it’s <b> <i>');
    expect(article.published!.toUtc(), DateTime.utc(2026, 1, 2, 3, 4, 5));
    expect('${article.link}', 'https://rhysfuller.com/feed/share/a1/');
  });

  group('the message', () {
    late _Room room;

    setUp(() async => room = _Room(await prepareTestClient(loggedIn: true)));

    test('is the linked title, taken literally', () async {
      await SCommSettings.sendLinkPreviews.setItem(false);
      await _article.send(room, threadRootEventId: EventId(r'$root'));
      expect(room.sent.single, {
        'msgtype': 'm.text',
        'body': '@room *Big* <news>\nhttps://rhysfuller.com/feed/share/a1/',
        'format': 'org.matrix.custom.html',
        'formatted_body':
            '<a href="https://rhysfuller.com/feed/share/a1/">'
            '@room *Big* &lt;news&gt;</a>',
        // Or the @room in it could ping everyone.
        'm.mentions': <String, Object?>{},
      });
      expect(room.thread, EventId(r'$root'));
    });

    test('has a preview when those are on', () async {
      await SCommSettings.sendLinkPreviews.setItem(true);
      await http.runWithClient(
        () => _article.send(room),
        () => MockClient((request) async {
          expect('${request.url}', '${_article.link}');
          return http.Response(
            '<meta property="og:title" content="Big news">'
            '<meta property="og:site_name" content="The Paper">',
            200,
            headers: {'content-type': 'text/html'},
          );
        }),
      );
      final [preview as Map] = room.sent.single[SCommLinkPreviews.key] as List;
      expect(preview['matched_url'], '${_article.link}');
      expect(preview['og:title'], 'Big news');
      expect(preview['og:site_name'], 'The Paper');
    });
  });

  testWidgets('lists the feed and sends the picked one', (tester) async {
    answer = (_) => page([_item(1), _item(2)]);
    final sent = await open(tester);
    expect(asked.single.path, '/feed/api/items/');
    await tester.tap(find.byTooltip('Send').last);
    await tester.pumpAndSettle();
    expect(sent.single.id, 'a2');
    expect(find.byType(FeedShareSheet), findsNothing);
  });

  testWidgets('shows more, without repeats', (tester) async {
    answer = (url) => url.queryParameters['offset'] == '0'
        ? page([_item(1), _item(2)], more: true)
        : page([_item(2), _item(3)]);
    await open(tester);
    await tester.tap(find.text('Show more'));
    await tester.pumpAndSettle();
    expect(asked.last.queryParameters['offset'], '30');
    expect(find.text('Article 2'), findsOneWidget);
    expect(find.text('Article 3'), findsOneWidget);
    expect(find.text('Show more'), findsNothing);
  });

  testWidgets('searches, ignoring a late older answer', (tester) async {
    final feed = Completer<http.Response>();
    answer = (url) => url.path == '/feed/api/search/'
        ? page([_item(5, 'Comets')])
        : feed.future;
    await tester.pumpWidget(
      MaterialApp(home: FeedShareSheet(onSend: (_) async {})),
    );
    await tester.enterText(find.byType(TextField), ' comets ');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(asked.last.queryParameters['q'], 'comets');
    feed.complete(page([_item(1)]));
    await tester.pumpAndSettle();
    expect(find.text('Comets'), findsOneWidget);
    expect(find.text('Article 1'), findsNothing);
  });

  testWidgets('asks to sign in', (tester) async {
    answer = (_) => json({'error': 'x', 'sign_in': <String, Object?>{}}, 401);
    await open(tester);
    expect(find.textContaining('Your Feed needs your rhysfuller'), findsOne);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('asks to sign in again when signed in only for games', (
    tester,
  ) async {
    answer = (_) => http.Response(
      '{"error": "x"}',
      403,
      headers: {
        'www-authenticate': 'Bearer error="insufficient_scope", scope="feed"',
      },
    );
    await open(tester);
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('stays open when something fails', (tester) async {
    answer = (_) => json(null, 502);
    await open(tester, onSend: (_) async => throw Exception('offline'));
    expect(find.textContaining("Couldn't load your Feed"), findsOneWidget);
    answer = (_) => page([_item(1)]);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(find.textContaining("Couldn't send the article"), findsOneWidget);
    expect(find.byTooltip('Send'), findsOneWidget);
  });
}
