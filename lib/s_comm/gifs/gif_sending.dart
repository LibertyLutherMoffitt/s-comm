// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/s_comm/gifs/gif_favorites.dart';
import 'package:fluffychat/s_comm/gifs/gif_search.dart';
import 'package:fluffychat/utils/client_download_content_extension.dart';
import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

/// A file name for a GIF titled [title].
String sCommGifName(String title) {
  final words = title
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  final name = words.length > 40 ? words.substring(0, 40) : words;
  return '${name.isEmpty ? 'gif' : name}.gif';
}

/// GIFs go as ordinary pictures (`m.image`), so every client shows them,
/// with no thumbnail: a still thumbnail is what most clients would show in
/// its place, and the GIF wouldn't move.
extension SCommGifSending on ChatController {
  Future<void> sendKlipyGif(SCommGif gif) async {
    final bytes = await SCommGifSearch.of(room.client).download(gif.gif);
    await _sendGifBytes(bytes, sCommGifName(gif.title), {
      'mimetype': 'image/gif',
      'size': bytes.length,
      'w': ?gif.gif.width,
      'h': ?gif.gif.height,
    });
  }

  /// A favourite is on the homeserver already. In an unencrypted chat the
  /// message just points at it; an encrypted chat needs its own encrypted
  /// copy, made from the homeserver's, not from Klipy.
  Future<void> sendFavoriteGif(SCommGifFavorite favorite) async {
    if (!room.encrypted) {
      final reply = replyEvent;
      _clearReply();
      await room.sendEvent(
        {
          'msgtype': MessageTypes.Image,
          'body': favorite.name,
          'filename': favorite.name,
          'url': favorite.url.toString(),
          'info': favorite.info,
        },
        inReplyTo: reply,
        threadRootEventId: activeThreadId,
        threadLastEventId: threadLastEventId,
      );
      return;
    }
    final bytes = await room.client.downloadMxcCached(
      favorite.url,
      isThumbnail: false,
    );
    await _sendGifBytes(bytes, favorite.name, favorite.info);
  }

  Future<void> _sendGifBytes(
    Uint8List bytes,
    String name,
    Map<String, Object?> info,
  ) async {
    final reply = replyEvent;
    _clearReply();
    await room.sendFileEvent(
      MatrixFile(bytes: bytes, name: name, mimeType: 'image/gif'),
      inReplyTo: reply,
      threadRootEventId: activeThreadId,
      threadLastEventId: threadLastEventId,
      // Sent as a plain file, which gets no thumbnail, but shown as a picture.
      extraContent: {'msgtype': MessageTypes.Image, 'info': info},
    );
  }

  void _clearReply() {
    if (replyEvent != null && editEvent == null) cancelReplyEventAction();
  }
}

/// Saves a Klipy GIF as a favourite: uploads it to the homeserver once.
Future<void> sCommFavoriteKlipyGif(Client client, SCommGif gif) async {
  final bytes = await SCommGifSearch.of(client).download(gif.gif);
  final name = sCommGifName(gif.title);
  final url = await client.uploadContent(
    bytes,
    filename: name,
    contentType: 'image/gif',
  );
  await client.addGifFavorite(
    SCommGifFavorite(
      url: url,
      name: name,
      width: gif.gif.width,
      height: gif.gif.height,
      size: bytes.length,
      klipyId: gif.id,
    ),
  );
}

Map<String, Object?> _info(Event event) =>
    event.content.tryGetMap<String, Object?>('info') ?? const {};

String? _mimeType(Event event) =>
    _info(event).tryGet<String>('mimetype') ??
    event.content
        .tryGetMap<String, Object?>('file')
        ?.tryGet<String>('mimetype');

/// Whether the right-click menu offers "Add to favourite GIFs" for [event].
bool sCommIsGifEvent(Event event) =>
    !event.redacted &&
    event.messageType == MessageTypes.Image &&
    _mimeType(event) == 'image/gif';

/// The address of [event]'s file: the GIF itself, or for an encrypted
/// chat the encrypted copy.
Uri? _fileUrl(Event event) => Uri.tryParse(
  event.content.tryGet<String>('url') ??
      event.content.tryGetMap<String, Object?>('file')?.tryGet<String>('url') ??
      '',
);

/// Whether [event]'s GIF is a favourite already.
bool sCommIsFavoriteGifEvent(Event event) {
  final url = _fileUrl(event);
  return url != null && event.room.client.isGifFavorite(url: url);
}

/// Whether saving [event] as a favourite puts an unencrypted copy on the
/// homeserver: it's from an encrypted chat.
bool sCommFavoriteGifUploadsCopy(Event event) =>
    event.content.tryGet<String>('url') == null;

/// Saves a GIF from the chat as a favourite. An unencrypted one is used
/// where it is; an encrypted one is decrypted and uploaded unencrypted once.
Future<void> sCommFavoriteGifEvent(Event event) async {
  final client = event.room.client;
  final info = _info(event);
  final name = event.content.tryGet<String>('filename') ?? event.body;
  var url = Uri.tryParse(event.content.tryGet<String>('url') ?? '');
  var size = info.tryGet<int>('size');
  Uri? sourceUrl;
  if (url == null || url.scheme != 'mxc') {
    sourceUrl = _fileUrl(event);
    final file = await event.downloadAndDecryptAttachment();
    size = file.bytes.length;
    url = await client.uploadContent(
      file.bytes,
      filename: name,
      contentType: 'image/gif',
    );
  }
  await client.addGifFavorite(
    SCommGifFavorite(
      url: url,
      name: name.endsWith('.gif') ? name : '$name.gif',
      width: info.tryGet<int>('w'),
      height: info.tryGet<int>('h'),
      size: size,
      sourceUrl: sourceUrl,
    ),
  );
}
