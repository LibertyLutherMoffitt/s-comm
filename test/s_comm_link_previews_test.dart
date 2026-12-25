// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/s_comm/link_previews.dart';
import 'package:flutter_test/flutter_test.dart';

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
