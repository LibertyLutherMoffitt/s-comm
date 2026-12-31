// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffychat/s_comm/cards/card.dart';
import 'package:fluffychat/s_comm/formatting/markdown.dart';
import 'package:fluffychat/s_comm/live_messages/live_message.dart';
import 'package:fluffychat/s_comm/message_effects.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';

/// Link previews made by the sender, like Discord's, without giving away
/// what people read: the sender's s-comm reads the page (title,
/// description, picture), uploads the picture (encrypted in an encrypted
/// room) and puts it all in the message, in the format of MSC4095
/// ("bundled URL previews", `com.beeper.linkpreviews`, which Beeper also
/// uses). Everyone else's s-comm draws the card from the message alone and
/// never contacts the site.
///
/// Android and desktop read the page themselves; the web app can't read
/// other sites from a browser, so it asks the user's own homeserver
/// (`/preview_url`), as Element does.
abstract class SCommLinkPreviews {
  static const key = 'com.beeper.linkpreviews';

  // Links as the chat shows them: with http(s):// or starting with www.
  static final _url = RegExp(
    r'''(?:https?://|\bwww\.)[^\s<>"'`]+''',
    caseSensitive: false,
  );

  static final Map<String, Future<Map<String, Object?>?>> _cache = {};
  static const _cacheSize = 50;

  // What sign-in, reset and confirmation links carry in their address.
  static final _secretParameter = RegExp(
    r'token|secret|passw|signature|^(?:sig|code|otp|ticket|auth|key|nonce)$|'
    r'api_?key|auth_?key|magic|confirmation|verification',
    caseSensitive: false,
  );
  static final _secretPath = RegExp(
    r'/(?:(?:password|passwort)[-_]?reset|reset[-_]?password|magic[-_]?(?:link|'
    r'login)|verify(?:[-_]?e?mail)?|confirm(?:[-_]?e?mail)?|activate|'
    r'one[-_]?time[^/]*|unsubscribe)/.',
    caseSensitive: false,
  );
  static const _secretHosts = {
    'onetimesecret.com',
    'eu.onetimesecret.com',
    'us.onetimesecret.com',
    'privnote.com',
    'pwpush.com',
  };

  /// Whether [link] looks like it works only once, or lets whoever has it in.
  /// Opening it for a preview could use it up before the person it's for gets
  /// it, and the preview could show what's behind it.
  static bool _isSecret(Uri link) =>
      link.userInfo.isNotEmpty ||
      _secretHosts.contains(link.host.replaceFirst('www.', '')) ||
      _secretPath.hasMatch(link.path) ||
      _parameters(link).any(_secretParameter.hasMatch);

  static Iterable<String> _parameters(Uri link) =>
      link.query.split('&').map((parameter) => parameter.split('=').first);

  /// The links in [text] worth a preview: at most three, without the
  /// punctuation that ends a sentence, not inside `code`, and none that
  /// [_isSecret].
  static List<String> linksIn(String text) {
    // They're part of a live message's code.
    if (text.trimLeft().startsWith(LiveMessages.start)) return const [];
    final withoutCode = text.replaceAll(RegExp(r'`[^`]*`'), '');
    final links = <String>[];
    for (final m in _url.allMatches(withoutCode)) {
      var link = m[0]!;
      while (link.isNotEmpty && '.,;:!?)]}'.contains(link[link.length - 1])) {
        // Keep a closing bracket that has its opening one in the link.
        final last = link[link.length - 1];
        if (last == ')' &&
            '('.allMatches(link).length >= ')'.allMatches(link).length) {
          break;
        }
        link = link.substring(0, link.length - 1);
      }
      if (link.toLowerCase().startsWith('www.')) link = 'https://$link';
      final uri = Uri.tryParse(link);
      if (uri == null || uri.host.isEmpty) continue;
      if (uri.host == 'matrix.to' || _isSecret(uri)) continue;
      if (!links.contains(link)) links.add(link);
      if (links.length == 3) break;
    }
    return links;
  }

  static bool get enabled => SCommSettings.sendLinkPreviews.value;

  static Timer? _prefetchTimer;

  /// Starts making the previews once typing pauses, so sending needn't wait
  /// for them (and half-typed links aren't fetched). Nothing is fetched
  /// unless [allowed] once typing has paused.
  static void prefetch(
    Room room,
    String text, {
    required bool Function() allowed,
  }) {
    _prefetchTimer?.cancel();
    if (!enabled || linksIn(text).isEmpty) return;
    _prefetchTimer = Timer(const Duration(milliseconds: 800), () {
      if (!allowed()) return;
      for (final link in linksIn(text)) {
        _preview(room, link);
      }
    });
  }

  static final Map<String, Future<void>> _queues = {};

  /// Sends a text message through [deliver], with its previews when [text]
  /// has links and [withPreviews] (not for edits, commands or Go Secure).
  /// Messages in a room go out in order, so one waiting for its preview
  /// doesn't fall behind a later one. Fails if [deliver] does.
  static Future<void> send(
    Room room,
    String text, {
    required bool withPreviews,
    required Future<void> Function(List<Map<String, Object?>> previews) deliver,
  }) {
    final previews = withPreviews ? previewsFor(room, text) : null;
    final queued = _queues[room.id];
    if (previews == null && queued == null) {
      return deliver(const []);
    }
    final sending = (queued ?? Future<void>.value()).then(
      (_) async => deliver(await (previews ?? Future.value(const []))),
    );

    late final Future<void> next;
    next = sending
        .catchError((Object e) => Logs().w('s-comm: sending failed', e))
        .whenComplete(() {
          if (identical(_queues[room.id], next)) _queues.remove(room.id);
        });
    _queues[room.id] = next;
    return sending;
  }

  /// The previews for the links in [text], made or still being made. Null
  /// when the message has no link to preview.
  static Future<List<Map<String, Object?>>>? previewsFor(
    Room room,
    String text,
  ) {
    if (!enabled) return null;
    final links = linksIn(text);
    if (links.isEmpty) return null;
    return Future.wait([
      for (final link in links)
        _preview(
          room,
          link,
        ).timeout(const Duration(seconds: 10), onTimeout: () => null),
    ]).then((all) => all.nonNulls.toList());
  }

  static Future<Map<String, Object?>?> _preview(Room room, String link) {
    final key = '${room.encrypted}|$link';
    // The oldest first.
    if (!_cache.containsKey(key) && _cache.length >= _cacheSize) {
      _cache.remove(_cache.keys.first);
    }
    return _cache[key] ??= _make(room, link)
        .catchError((Object e) {
          Logs().w('s-comm: no link preview for $link', e);
          return null;
        })
        .then((preview) {
          // A page that was down or slow gets another try next time.
          if (preview == null) _cache.remove(key);
          return preview;
        });
  }

  static Future<Map<String, Object?>?> _make(Room room, String link) async {
    final client = room.client;
    if (kIsWeb) {
      final preview = await client.getUrlPreview(Uri.parse(link));
      final json = preview.toJson();
      final title = json['og:title'];
      if (title == null && json['og:description'] == null) return null;
      return {
        'matched_url': link,
        for (final e in json.entries)
          if (e.value != null &&
              const {
                'og:url',
                'og:title',
                'og:description',
                'og:site_name',
                'og:type',
                'og:image',
                'og:image:type',
                'og:image:width',
                'og:image:height',
                'matrix:image:size',
              }.contains(e.key))
            e.key: e.value,
      };
    }

    final page = await _readPage(Uri.parse(link));
    if (page == null) return null;
    final preview = <String, Object?>{
      'matched_url': link,
      'og:url': page.url,
      'og:title': ?page.title,
      'og:description': ?page.description,
      'og:site_name': ?page.siteName,
      'og:type': ?page.type,
    };
    final imageUrl = page.image;
    if (imageUrl != null) {
      // The picture gets its own time limit, so a big or slow one leaves a
      // preview without a picture instead of no preview at all.
      try {
        preview.addAll(
          await _picture(
            room,
            page,
            imageUrl,
          ).timeout(const Duration(seconds: 6)),
        );
      } catch (e) {
        Logs().w('s-comm: no link preview picture: $imageUrl', e);
      }
    }
    if (page.title == null &&
        page.description == null &&
        !preview.containsKey('matrix:image:size')) {
      return null;
    }
    return preview;
  }

  /// The part of a preview about its picture, once that is uploaded. Empty
  /// if there is no picture to show.
  static Future<Map<String, Object?>> _picture(
    Room room,
    _Page page,
    Uri imageUrl,
  ) async {
    final client = room.client;
    final image = await _download(
      imageUrl,
      maxBytes: 3 * 1024 * 1024,
      whole: true,
    );
    final type = image?.headers['content-type']?.split(';').first.trim();
    final bytes = image?.bodyBytes;
    if (bytes == null || type == null || !type.startsWith('image/')) {
      return const {};
    }
    // The picture's own size (pages often don't say), so other clients can
    // show it in its own shape.
    final size = await sCommPictureSize(bytes);
    final about = {
      'og:image:type': type,
      'matrix:image:size': bytes.length,
      'og:image:width': ?(size?.$1 ?? page.imageWidth),
      'og:image:height': ?(size?.$2 ?? page.imageHeight),
    };
    if (!room.encrypted) {
      final mxc = await client.uploadContent(
        bytes,
        filename: 'preview',
        contentType: type,
      );
      return {...about, 'og:image': mxc.toString()};
    }
    final encrypted = await encryptFile(bytes);
    final mxc = await client.uploadContent(
      encrypted.data,
      filename: 'preview',
      contentType: 'application/octet-stream',
    );
    return {
      ...about,
      'beeper:image:encryption': {
        'url': mxc.toString(),
        'key': {
          'kty': 'oct',
          'alg': 'A256CTR',
          'ext': true,
          'k': encrypted.k,
          'key_ops': ['encrypt', 'decrypt'],
        },
        'iv': encrypted.iv,
        'hashes': {'sha256': encrypted.sha256},
        'v': 'v2',
      },
    };
  }

  static const _userAgent =
      'Mozilla/5.0 (compatible; s-comm link preview; +https://github.com/LibertyLutherMoffitt/s-comm)';

  /// Downloads [uri]. Of something bigger than [maxBytes] only the start,
  /// which is enough of a page, or nothing if it has to be [whole].
  static Future<http.Response?> _download(
    Uri uri, {
    required int maxBytes,
    bool whole = false,
  }) async {
    final client = http.Client();
    try {
      final request = http.Request('GET', uri)
        ..headers['user-agent'] = _userAgent
        ..headers['accept-language'] = 'en';
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 8));
      if (response.statusCode >= 400) return null;
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 8),
      )) {
        bytes.add(chunk);
        if (bytes.length > maxBytes) {
          if (whole) return null;
          break;
        }
      }
      return http.Response.bytes(
        bytes.takeBytes(),
        response.statusCode,
        headers: response.headers,
        request: response.request,
      );
    } finally {
      client.close();
    }
  }

  static Future<_Page?> _readPage(Uri uri) async {
    // YouTube's pages hide their details from simple readers; its oEmbed
    // answers plainly.
    if (_isYouTube(uri)) {
      final response = await _download(
        Uri.https('www.youtube.com', '/oembed', {
          'url': uri.toString(),
          'format': 'json',
        }),
        maxBytes: 64 * 1024,
      );
      if (response != null) {
        final json = jsonDecode(utf8.decode(response.bodyBytes));
        if (json is Map<String, Object?>) {
          return _Page(
            url: uri.toString(),
            title: json['title'] as String?,
            description: json['author_name'] as String?,
            siteName: 'YouTube',
            type: 'video',
            image: _uri(uri, _youTubeThumbnail(uri) ?? json['thumbnail_url']),
            imageWidth: json['thumbnail_width'] as int?,
            imageHeight: json['thumbnail_height'] as int?,
          );
        }
      }
    }
    final response = await _download(uri, maxBytes: 1024 * 1024);
    if (response == null) return null;
    final type = response.headers['content-type'] ?? '';
    if (type.startsWith('image/')) {
      return _Page(url: uri.toString(), image: uri);
    }
    if (!type.contains('html')) return null;
    // Off the main thread: a big page takes a while.
    return compute(_parseBytes, (uri, response.bodyBytes));
  }

  /// A page's title, description, site and picture, for tests.
  @visibleForTesting
  static Map<String, Object?> parseForTest(Uri uri, String html) {
    final p = _parse(uri, html);
    return {
      'url': p.url,
      'title': p.title,
      'description': p.description,
      'site': p.siteName,
      'image': p.image?.toString(),
    };
  }

  static _Page _parseBytes((Uri, Uint8List) page) =>
      _parse(page.$1, utf8.decode(page.$2, allowMalformed: true));

  static _Page _parse(Uri uri, String html) {
    final document = html_parser.parse(html);
    final meta = <String, String>{};
    for (final tag in document.getElementsByTagName('meta')) {
      final attrs = tag.attributes;
      final name = (attrs['property'] ?? attrs['name'])?.toLowerCase();
      final content = attrs['content'];
      if (name == null || content == null) continue;
      meta.putIfAbsent(name, content.trim);
    }
    final title =
        meta['og:title'] ??
        meta['twitter:title'] ??
        document.querySelector('title')?.text.trim();
    return _Page(
      url: meta['og:url'] ?? uri.toString(),
      title: _short(title, 300),
      description: _short(
        meta['og:description'] ??
            meta['twitter:description'] ??
            meta['description'],
        600,
      ),
      siteName: meta['og:site_name'] ?? uri.host.replaceFirst('www.', ''),
      type: meta['og:type'],
      image: _uri(uri, meta['og:image'] ?? meta['twitter:image']),
      imageWidth: int.tryParse(meta['og:image:width'] ?? ''),
      imageHeight: int.tryParse(meta['og:image:height'] ?? ''),
    );
  }

  static bool _isYouTube(Uri uri) => const {
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
    'music.youtube.com',
    'youtu.be',
  }.contains(uri.host);

  /// The big thumbnail, not oEmbed's small one.
  static String? _youTubeThumbnail(Uri uri) {
    final id = uri.host == 'youtu.be'
        ? uri.pathSegments.firstOrNull
        : uri.queryParameters['v'] ??
              (uri.pathSegments.length >= 2 &&
                      const {
                        'shorts',
                        'live',
                        'embed',
                      }.contains(uri.pathSegments.first)
                  ? uri.pathSegments[1]
                  : null);
    if (id == null || !RegExp(r'^[\w-]{6,20}$').hasMatch(id)) return null;
    return 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
  }

  static Uri? _uri(Uri page, Object? link) {
    if (link is! String || link.isEmpty) return null;
    final resolved = page.resolve(link);
    return resolved.isScheme('https') || resolved.isScheme('http')
        ? resolved
        : null;
  }

  static String? _short(String? text, int max) {
    if (text == null || text.isEmpty) return null;
    return text.length <= max ? text : '${text.substring(0, max - 1)}…';
  }

  static String _unescape(String s) => s
      .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'), (m) {
        final code = int.tryParse(m[2]!, radix: m[1]!.isEmpty ? 10 : 16);
        return String.fromCharCode(
          code == null || code > 0x10ffff ? 0xfffd : code,
        );
      })
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&');

  /// Sends [text] as `Room.sendTextEvent` would (mentions, Markdown,
  /// replies, threads), with [previews] and an [effect] ([SCommEffect.parse])
  /// in it, and with [sCommMarkdown].
  static Future<EventId?> sendText(
    Room room,
    String text, {
    List<Map<String, Object?>> previews = const [],
    String msgtype = MessageTypes.Text,
    Map<String, Object?> effect = const {},
    String? txid,
    Event? inReplyTo,
    EventId? editEventId,
    EventId? threadRootEventId,
    EventId? threadLastEventId,
    bool displayPendingEvent = true,
  }) {
    final live = msgtype == MessageTypes.Text
        ? LiveMessages.contentFor(text, inReplyTo: inReplyTo)
        : null;
    if (live != null) {
      return room.sendEvent(
        {...live},
        txid: txid,
        inReplyTo: inReplyTo,
        editEventId: editEventId,
        threadRootEventId: threadRootEventId,
        threadLastEventId: threadLastEventId,
        displayPendingEvent: displayPendingEvent,
      );
    }

    final content = <String, dynamic>{'msgtype': msgtype, 'body': text};

    // Mentions, as in the SDK's sendTextEvent.
    var mentions =
        text
            .split('@')
            .map(
              (t) => t.startsWith('[')
                  ? '@${t.split(']').first}]'
                  : '@${t.split(RegExp(r'\s+')).first}',
            )
            .toList()
          ..removeAt(0);
    final roomMention = mentions.remove('@room');
    mentions =
        mentions
            .map(
              (m) => m.isValidMatrixIdStrict(strictDomainCheck: true)
                  ? m
                  : room.getMention(m),
            )
            .nonNulls
            .toSet()
            .toList()
          ..remove(room.client.userID);
    if (inReplyTo != null) mentions.add(inReplyTo.senderId);
    if (roomMention || mentions.isNotEmpty) {
      content['m.mentions'] = {
        if (roomMention) 'room': true,
        if (mentions.isNotEmpty) 'user_ids': mentions,
      };
    }

    final html = sCommMarkdown(
      text,
      getEmotePacks: () => room.getImagePacksFlat(ImagePackUsage.emoticon),
      getMention: room.getMention,
      convertLinebreaks: room.client.convertLinebreaksInFormatting,
      enableLatex: room.client.enableLatexMarkdown,
    );
    if (_unescape(html.replaceAll(RegExp(r'<br />\n?'), '\n')) != text) {
      content['format'] = 'org.matrix.custom.html';
      content['formatted_body'] = html;
    }
    // Apps that don't know cards show this in place of the tags.
    final card = SCommSettings.cards.value ? SCommCard.parse(text) : null;
    if (card != null) {
      content['format'] = 'org.matrix.custom.html';
      content['formatted_body'] = card.html;
    }
    if (previews.isNotEmpty && card == null) content[key] = previews;
    content.addAll(effect);
    return room.sendEvent(
      content,
      txid: txid,
      inReplyTo: inReplyTo,
      editEventId: editEventId,
      threadRootEventId: threadRootEventId,
      threadLastEventId: threadLastEventId,
      displayPendingEvent: displayPendingEvent,
    );
  }

  /// The previews in a received message.
  static List<Map<String, Object?>> of(Event event) {
    final list = event.content[key];
    if (list is! List) return const [];
    return [
      for (final p in list)
        if (p is Map<String, Object?> &&
            (p['og:title'] is String || p['og:description'] is String))
          p,
    ];
  }
}

class _Page {
  final String url;
  final String? title;
  final String? description;
  final String? siteName;
  final String? type;
  final Uri? image;
  final int? imageWidth;
  final int? imageHeight;

  _Page({
    required this.url,
    this.title,
    this.description,
    this.siteName,
    this.type,
    this.image,
    this.imageWidth,
    this.imageHeight,
  });
}

/// A picture's width and height, read without decoding the whole picture.
Future<(int, int)?> sCommPictureSize(Uint8List bytes) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final size = (descriptor.width, descriptor.height);
    descriptor.dispose();
    buffer.dispose();
    return size;
  } catch (_) {
    return null;
  }
}
