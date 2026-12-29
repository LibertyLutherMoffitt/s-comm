// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/s_comm/gifs/gif_favorites.dart';
import 'package:fluffychat/s_comm/gifs/gif_search.dart';
import 'package:fluffychat/s_comm/gifs/gif_sending.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

const _page = {
  'gifs': [
    {
      'id': '42',
      'slug': 'happy-dance-42',
      'title': 'Happy Dance!',
      'preview': {
        'url': 'https://ws42.top/_scomm/gifs/media?u=a&s=b',
        'width': 220,
        'height': 124,
      },
      'gif': {
        'url': 'https://ws42.top/_scomm/gifs/media?u=c&s=d',
        'width': 498,
        'height': 280,
        'size': 1234567,
      },
    },
    // Without the picture that is sent: left out.
    {
      'id': '43',
      'preview': {'url': 'https://ws42.top/x'},
    },
    // Not https: left out.
    {
      'id': '44',
      'preview': {'url': 'http://ws42.top/x'},
      'gif': {'url': 'http://ws42.top/y'},
    },
  ],
  'next_page': 2,
};

void main() {
  test('the server answer is read, broken entries left out', () {
    final page = parseGifPage(jsonEncode(_page));
    expect(page.gifs.map((g) => g.id), ['42']);
    expect(page.nextPage, 2);
    final gif = page.gifs.single;
    expect(gif.gif.width, 498);
    expect(gif.gif.size, 1234567);
    expect(gif.preview.url.queryParameters['u'], 'a');
  });

  test('GIF file names', () {
    expect(sCommGifName('Happy Dance!'), 'happy-dance.gif');
    expect(sCommGifName('   '), 'gif.gif');
    expect(sCommGifName('a' * 80).length, 44);
  });

  test('favourites are read from account data, broken ones left out', () {
    final favorites = parseGifFavorites({
      'gifs': [
        {'url': 'mxc://ws42.top/abc', 'name': 'dance.gif', 'w': 10, 'h': 5},
        {'url': 'https://example.com/not-on-the-homeserver.gif'},
        'nonsense',
      ],
    });
    expect(favorites.single.url.toString(), 'mxc://ws42.top/abc');
    expect(favorites.single.info, {'mimetype': 'image/gif', 'w': 10, 'h': 5});
    expect(parseGifFavorites(null), isEmpty);
  });

  test(
    'searches send an OpenID token, and get a new one when refused',
    () async {
      final client = await prepareTestClient(loggedIn: true);
      final requests = <http.Request>[];
      var refuse = true;
      var tokens = 0;
      final search = SCommGifSearch(
        client,
        server: Uri.parse('https://ws42.top/_scomm/gifs'),
        requestToken: () async {
          tokens++;
          return OpenIdCredentials(
            accessToken: 'token$tokens',
            expiresIn: 3600,
            matrixServerName: 'ws42.top',
            tokenType: 'Bearer',
          );
        },
        httpClient: MockClient((request) async {
          requests.add(request);
          if (refuse) {
            refuse = false;
            return http.Response('{}', 401);
          }
          return http.Response(jsonEncode(_page), 200);
        }),
      );
      final page = await search.search('happy dance');
      expect(page.gifs, hasLength(1));
      expect(requests, hasLength(2));
      final request = requests.last;
      expect(request.url.path, '/_scomm/gifs/search');
      expect(request.url.queryParameters, {
        'q': 'happy dance',
        'page': '1',
        'per_page': '24',
      });
      // The first token was refused, so it asked for a second.
      expect(requests.first.headers['Authorization'], 'Bearer token1');
      expect(request.headers['Authorization'], 'Bearer token2');
      expect(request.headers['X-Matrix-Server'], 'ws42.top');
      // Nothing about the user but the token goes to the server.
      expect(request.url.toString(), isNot(contains('test')));
    },
  );

  test('a server that refuses the account says so', () async {
    final client = await prepareTestClient(loggedIn: true);
    final search = SCommGifSearch(
      client,
      server: Uri.parse('https://ws42.top/_scomm/gifs'),
      requestToken: () async => OpenIdCredentials(
        accessToken: 't',
        expiresIn: 3600,
        matrixServerName: 'ws42.top',
        tokenType: 'Bearer',
      ),
      httpClient: MockClient((_) async => http.Response('{}', 403)),
    );
    expect(
      search.trending(),
      throwsA(
        isA<SCommGifException>().having(
          (e) => e.message,
          'message',
          contains("doesn't serve"),
        ),
      ),
    );
  });

  test('favourites round-trip through account data', () {
    final a = SCommGifFavorite(url: _a, name: 'a.gif', klipyId: '1');
    final b = SCommGifFavorite(url: _b, name: 'b.gif');
    expect(a.toJson(), {
      'url': 'mxc://ws42.top/a',
      'name': 'a.gif',
      'mimetype': 'image/gif',
      'klipy_id': '1',
    });
    expect(SCommGifFavorite.fromJson(b.toJson())!.url, _b);
  });
}

final _a = Uri.parse('mxc://ws42.top/a');
final _b = Uri.parse('mxc://ws42.top/b');
