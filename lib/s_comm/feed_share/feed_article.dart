// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:fluffychat/s_comm/go_secure/chat_actions.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/s_comm/link_previews.dart';
import 'package:html/parser.dart';
import 'package:matrix/matrix.dart';

/// An article in someone's rhysfuller.com feed.
class FeedArticle {
  final String id;
  final String title;
  final String source;
  final DateTime? published;

  const FeedArticle({
    required this.id,
    required this.title,
    required this.source,
    this.published,
  });

  factory FeedArticle.parse(GameJson json) => FeedArticle(
    id: json['id'] as String,
    title: _plain(json['title'] as String),
    source: json['source_name'] as String? ?? '',
    // The site's times are in UTC, without saying so.
    published: DateTime.tryParse('${json['published_at']}Z')?.toLocal(),
  );

  /// Feeds put entities in their titles. Read like the site reads them, where
  /// a `<` doesn't start a tag.
  static String _plain(String title) =>
      (parseFragment(title, container: 'textarea').text ?? title)
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

  static final _site = Uri.parse('https://rhysfuller.com/feed/');

  /// The site's own share link. It works without an account.
  Uri get link => _site.resolve('share/$id/');

  /// The feed, or what [search] finds in it, and whether there is more.
  static Future<(List<FeedArticle>, bool more)> load({
    String search = '',
    int offset = 0,
  }) async {
    final json = await SiteAccount.get(
      _site
          .resolve(search.isEmpty ? 'api/items/' : 'api/search/')
          .replace(
            queryParameters: {
              if (search.isNotEmpty) 'q': search,
              'limit': '$pageSize',
              'offset': '$offset',
            },
          ),
    );
    return (
      [
        for (final item in json['items'] as List)
          FeedArticle.parse(item as GameJson),
      ],
      json['has_more'] == true,
    );
  }

  static const pageSize = 30;

  /// Sends the title, linked, with a preview if those are on. Built here since
  /// a title isn't Markdown and shouldn't mention anyone. Sealed, without a
  /// preview, if a Go Secure bubble is on.
  Future<void> send(Room room, {EventId? threadRootEventId}) async {
    final previews = goSecureKeepsDraft(room)
        ? null
        : await SCommLinkPreviews.previewsFor(room, '$link');
    // Go Secure messages are always Markdown. The SDK escapes < and > itself.
    final literal = title.replaceAllMapped(
      RegExp(r'[!-%\x27-/:;=?@\[-`{-~]'),
      (m) => '\\${m[0]}',
    );
    final sealed = await GoSecure.of(
      room.client,
    ).seal(room, '[$literal]($link)', mentions: false);
    if (sealed != null) {
      await room.sendEvent(sealed, threadRootEventId: threadRootEventId);
      return;
    }
    await room.sendEvent({
      'msgtype': MessageTypes.Text,
      'body': '$title\n$link',
      'format': 'org.matrix.custom.html',
      'formatted_body': '<a href="$link">${htmlEscape.convert(title)}</a>',
      // Without this, a server looks for @room and names in the title.
      'm.mentions': <String, Object?>{},
      if (previews != null && previews.isNotEmpty)
        SCommLinkPreviews.key: previews,
    }, threadRootEventId: threadRootEventId);
  }
}
