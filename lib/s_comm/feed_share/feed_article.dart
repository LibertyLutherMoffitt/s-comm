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

/// What the feed can show.
enum FeedView {
  forYou('For you', 'api/items/'),
  trending('Trending', 'api/trending/'),
  readLater('Read later', 'api/saved/');

  final String label;
  final String path;

  const FeedView(this.label, this.path);
}

/// An article in someone's rhysfuller.com feed.
class FeedArticle {
  final String id;
  final String title;
  final String source;
  final DateTime? published;
  final String summary;

  /// On the article's own site, which sees who loads it.
  final Uri? picture;
  final ({String key, String name})? category;
  final int? readingMinutes;

  /// Others on the site who starred it.
  final List<String> starredBy;
  final bool isRead;
  final bool isStarred;

  /// In Read Later.
  final bool isSaved;

  const FeedArticle({
    required this.id,
    required this.title,
    required this.source,
    this.published,
    this.summary = '',
    this.picture,
    this.category,
    this.readingMinutes,
    this.starredBy = const [],
    this.isRead = false,
    this.isStarred = false,
    this.isSaved = false,
  });

  FeedArticle copyWith({bool? isRead, bool? isStarred, bool? isSaved}) =>
      FeedArticle(
        id: id,
        title: title,
        source: source,
        published: published,
        summary: summary,
        picture: picture,
        category: category,
        readingMinutes: readingMinutes,
        starredBy: starredBy,
        isRead: isRead ?? this.isRead,
        isStarred: isStarred ?? this.isStarred,
        isSaved: isSaved ?? this.isSaved,
      );

  factory FeedArticle.parse(GameJson json) => FeedArticle(
    id: json['id'] as String,
    title: _plain(json['title'] as String),
    source: json['source_name'] as String? ?? '',
    // The site's times are in UTC, without saying so.
    published: DateTime.tryParse('${json['published_at']}Z')?.toLocal(),
    summary: _spaced(parseFragment(json['summary'] as String? ?? '').text),
    picture: _webAddress(json['image_url']),
    category: switch (json) {
      {
        'category_key': final String key,
        'category_display': final String name,
      } =>
        (key: key, name: name),
      _ => null,
    },
    readingMinutes: json['reading_time_minutes'] as int?,
    starredBy: [...?(json['recommended_by'] as List?)?.whereType<String>()],
    isRead: json['is_read'] == true,
    isStarred: json['is_starred'] == true,
    isSaved: json['is_bookmarked'] == true,
  );

  static Uri? _webAddress(Object? address) {
    final uri = address is String ? Uri.tryParse(address) : null;
    return uri != null && uri.isScheme('https') && uri.host.isNotEmpty
        ? uri
        : null;
  }

  static String _spaced(String? text) =>
      (text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Feeds put entities in their titles. Read like the site reads them, where
  /// a `<` doesn't start a tag.
  static String _plain(String title) =>
      _spaced(parseFragment(title, container: 'textarea').text ?? title);

  static final _site = Uri.parse('https://rhysfuller.com/feed/');

  /// The site's own share link. It works without an account.
  Uri get link => _site.resolve('share/$id/');

  /// One [view] of the feed, or what [search] finds in it, and whether there
  /// is more. Only [FeedView.forYou] can leave some out: those outside
  /// [category], or with [unreadOnly] those you have read.
  static Future<(List<FeedArticle>, bool more)> load({
    String search = '',
    int offset = 0,
    FeedView view = FeedView.forYou,
    String? category,
    bool unreadOnly = false,
  }) async {
    final filters = search.isEmpty && view == FeedView.forYou;
    final json = await SiteAccount.get(
      _site
          .resolve(search.isEmpty ? view.path : 'api/search/')
          .replace(
            queryParameters: {
              if (search.isNotEmpty) 'q': search,
              if (filters) 'category': ?category,
              if (filters && unreadOnly) 'unread': '1',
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

  /// The article's text, or null when the site can't get it.
  Future<String?> read() async {
    final json = await SiteAccount.get(_site.resolve('api/reader/$id/'));
    final text = (json['content'] as String?)?.trim();
    return text == null || text.isEmpty ? null : text;
  }

  /// Tells the site you opened it. Nothing you'd have to know about if it
  /// fails. Returns whether the site marked it as read.
  Future<bool> markRead() async {
    try {
      await SiteAccount.post(_site.resolve('api/read/'), {'item_id': id});
    } catch (e, s) {
      Logs().w('Unable to mark an article as read', e, s);
      return false;
    }
    try {
      await SiteAccount.post(_site.resolve('api/view/'), {'item_id': id});
    } catch (e, s) {
      Logs().w('Unable to count an opened article', e, s);
    }
    return true;
  }

  /// Stars it, or takes the star away. The site has the last word on which.
  Future<FeedArticle> toggleStar() async {
    final json = await SiteAccount.post(_site.resolve('api/star/'), {
      'item_id': id,
    });
    return copyWith(isStarred: json['starred'] == true);
  }

  /// Puts it in Read Later, or takes it out.
  Future<FeedArticle> toggleSaved() async {
    final json = await SiteAccount.post(_site.resolve('api/bookmark/'), {
      'item_id': id,
    });
    return copyWith(isSaved: json['bookmarked'] == true);
  }

  /// Sends the title, linked, with a preview if those are on. Built here since
  /// a title isn't Markdown and shouldn't mention anyone. Sealed, without a
  /// preview, if a Go Secure bubble is on.
  Future<void> send(Room room, {EventId? threadRootEventId}) async {
    final previews = goSecureKeepsDraft(room, thread: threadRootEventId)
        ? null
        : await SCommLinkPreviews.previewsFor(room, '$link');
    // Go Secure messages are always Markdown. The SDK escapes < and > itself.
    final literal = title.replaceAllMapped(
      RegExp(r'[!-%\x27-/:;=?@\[-`{-~]'),
      (m) => '\\${m[0]}',
    );
    final sealed = await GoSecure.of(room.client).seal(
      room,
      '[$literal]($link)',
      mentions: false,
      thread: threadRootEventId,
    );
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
