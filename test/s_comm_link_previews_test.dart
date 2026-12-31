// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fluffychat/s_comm/link_previews.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  testWidgets('reads a picture\'s size', (tester) async {
    // A 3x2 PNG.
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAMAAAACCAIAAAASFvFNAAAAEElEQVR4nGP8zwAFTDAGAwATKQED8NgHhAAAAABJRU5ErkJggg==',
    );
    final size = await tester.runAsync(() => sCommPictureSize(png));
    expect(size, (3, 2));
  });

  test('links worth a preview', () {
    expect(
      SCommLinkPreviews.linksIn(
        'look: https://example.com/a. and (https://en.wikipedia.org/wiki/Foo_(bar)), '
        '`https://code.example` https://matrix.to/#/@a:b',
      ),
      ['https://example.com/a', 'https://en.wikipedia.org/wiki/Foo_(bar)'],
    );
    expect(SCommLinkPreviews.linksIn('no links here'), isEmpty);
    expect(SCommLinkPreviews.linksIn('see www.xkcd.com/927 and xkcd.com'), [
      'https://www.xkcd.com/927',
    ]);
  });

  test('leaves links alone that may work only once', () {
    for (final link in [
      'https://example.com/login?token=abc',
      'https://example.com/a?x=1&confirmation_code=2',
      'https://example.com/reset-password/abc',
      'https://example.com/auth/magic-link/abc',
      'https://example.com/verify-email/abc',
      'https://onetimesecret.com/secret/abc',
      'https://bucket.example/a.pdf?X-Amz-Signature=abc',
      'https://me:pass@example.com/',
    ]) {
      expect(SCommLinkPreviews.linksIn(link), isEmpty, reason: link);
    }
    for (final link in [
      'https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=3',
      'https://example.com/how-to-reset-password',
      'https://example.com/search?q=token',
      'https://discord.gg/abc',
    ]) {
      expect(SCommLinkPreviews.linksIn(link), [link]);
    }
  });

  test('reads a news page', () {
    final page = SCommLinkPreviews.parseForTest(
      Uri.parse('https://news.example/story'),
      '''<html><head><title>Fallback</title>
      <meta property="og:title" content="Big &amp; news">
      <meta name="description" content='A thing &#8211; happened'>
      <meta property="og:image" content="/img/a.jpg">
      <meta property="og:site_name" content="Example News">
      </head></html>''',
    );
    expect(page['title'], 'Big & news');
    expect(page['description'], 'A thing – happened');
    expect(page['site'], 'Example News');
    expect(page['image'], 'https://news.example/img/a.jpg');
  });

  test('a character that does not exist does not lose the page', () {
    final page = SCommLinkPreviews.parseForTest(
      Uri.parse('https://news.example/story'),
      '<title>Big&#x110000; &#9999999999;news&#33;</title>',
    );
    expect(page['title'], 'Big\ufffd \ufffdnews!');
  });

  test('reads the tags as a browser does', () {
    for (final (html, title) in [
      (
        '<meta property="og:title" content="A -> B explained">',
        'A -> B explained',
      ),
      ('<title>Caf&eacute; &mdash; menu</title>', 'Café — menu'),
      (
        '<!-- <meta property="og:title" content="old"> -->'
            '<meta property="og:title" content="new">',
        'new',
      ),
      (
        '<script>var t = "<title>no</title>"</script><title>Real</title>',
        'Real',
      ),
      // Written about, so escaped twice.
      ('<title>The &amp;amp; entity</title>', 'The &amp; entity'),
    ]) {
      final page = SCommLinkPreviews.parseForTest(
        Uri.parse('https://news.example/story'),
        html,
      );
      expect(page['title'], title);
    }
  });

  group('the picture of a page', () {
    late HttpServer site;
    late int pictureSize;
    late int uploadStatus;
    late List<int> uploaded;
    late Room room;

    setUp(() async {
      HttpOverrides.global = null;
      uploaded = [];
      uploadStatus = 200;
      site = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      site.listen((request) async {
        final response = request.response;
        if (request.uri.path == '/a.png') {
          response.headers.contentType = ContentType('image', 'png');
          response.add(Uint8List(pictureSize));
        } else {
          response.headers.contentType = ContentType.html;
          response.write(
            '<title>Page</title><meta property="og:image" content="/a.png">',
          );
        }
        await response.close();
      });
      final client =
          Client(
              'previews',
              database: await MatrixSdkDatabase.init(
                'previews',
                database: await databaseFactoryFfi.openDatabase(':memory:'),
                sqfliteFactory: databaseFactoryFfi,
              ),
              httpClient: MockClient((request) async {
                final upload = request.url.path.contains('upload');
                if (upload) uploaded.add(request.bodyBytes.length);
                return http.Response(
                  '{"content_uri":"mxc://a.example/b","versions":["v1.11"]}',
                  upload ? uploadStatus : 200,
                  headers: {'content-type': 'application/json'},
                );
              }),
            )
            ..homeserver = Uri.parse('https://a.example')
            ..accessToken = 'token';
      room = Room(id: RoomId('!room:a.example'), client: client);
    });

    tearDown(() => site.close(force: true));

    Future<Map<String, Object?>> preview() async =>
        (await SCommLinkPreviews.previewsFor(
          room,
          'http://127.0.0.1:${site.port}/',
        ))!.single;

    test('is uploaded whole', () async {
      pictureSize = 1024 * 1024;
      final made = await preview();
      expect(uploaded, [pictureSize]);
      expect(made['og:image'], 'mxc://a.example/b');
      expect(made['matrix:image:size'], pictureSize);
    });

    test('is left out when it is too big, not cut off', () async {
      pictureSize = 5 * 1024 * 1024;
      final made = await preview();
      expect(uploaded, isEmpty);
      expect(made['og:title'], 'Page');
      expect(made.keys.where((k) => k.contains('image')), isEmpty);
    });

    test('is not claimed when it could not be uploaded', () async {
      pictureSize = 1024;
      uploadStatus = 500;
      final made = await preview();
      expect(uploaded, isNotEmpty);
      expect(made['og:title'], 'Page');
      expect(made.keys.where((k) => k.contains('image')), isEmpty);
    });
  });

  test('falls back to the title tag and host', () {
    final page = SCommLinkPreviews.parseForTest(
      Uri.parse('https://www.blog.example/p'),
      '<title> Hello </title>',
    );
    expect(page['title'], 'Hello');
    expect(page['site'], 'blog.example');
    expect(page['image'], isNull);
  });
}
