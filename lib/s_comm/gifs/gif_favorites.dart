// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

/// The account data that holds the user's favourite GIFs, so they follow
/// the account to every device. Account data isn't end-to-end encrypted:
/// the homeserver's admins can see the list (GIFs, not messages).
const sCommGifFavoritesType = 'top.ws42.scomm.gif_favorites';

/// How many favourites are kept; the oldest go first.
const sCommGifFavoritesMax = 120;

/// A favourite: a GIF already uploaded to the homeserver, unencrypted, so
/// sending it again never asks Klipy, and in unencrypted chats isn't even
/// uploaded again.
class SCommGifFavorite {
  final Uri url;
  final String name;
  final String mimeType;
  final int? width;
  final int? height;
  final int? size;

  /// The Klipy GIF it came from, so the picker can show it as a favourite.
  final String? klipyId;

  /// For a GIF saved from an encrypted chat: the address of the encrypted
  /// file it was copied from, so the menu knows it's a favourite already.
  final Uri? sourceUrl;

  const SCommGifFavorite({
    required this.url,
    required this.name,
    this.mimeType = 'image/gif',
    this.width,
    this.height,
    this.size,
    this.klipyId,
    this.sourceUrl,
  });

  static SCommGifFavorite? fromJson(Object? json) {
    if (json is! Map) return null;
    final url = Uri.tryParse(json['url'] as String? ?? '');
    if (url == null || url.scheme != 'mxc') return null;
    int? number(String key) => (json[key] as num?)?.toInt();
    return SCommGifFavorite(
      url: url,
      name: json['name'] as String? ?? 'gif.gif',
      mimeType: json['mimetype'] as String? ?? 'image/gif',
      width: number('w'),
      height: number('h'),
      size: number('size'),
      klipyId: json['klipy_id'] as String?,
      sourceUrl: Uri.tryParse(json['source_url'] as String? ?? ''),
    );
  }

  Map<String, Object?> toJson() => {
    'url': url.toString(),
    'name': name,
    'mimetype': mimeType,
    'w': ?width,
    'h': ?height,
    'size': ?size,
    'klipy_id': ?klipyId,
    'source_url': ?sourceUrl?.toString(),
  };

  /// The `info` of an `m.image` event for it.
  Map<String, Object?> get info => {
    'mimetype': mimeType,
    'size': ?size,
    'w': ?width,
    'h': ?height,
  };
}

/// Writes waiting their turn, per client: each one starts from the list the
/// one before it wrote.
final _writes = Expando<Future<void>>('s-comm gif favourites');

extension SCommGifFavorites on Client {
  List<SCommGifFavorite> get gifFavorites =>
      parseGifFavorites(accountData[sCommGifFavoritesType]?.content);

  bool isGifFavorite({String? klipyId, Uri? url}) => gifFavorites.any(
    (f) =>
        (klipyId != null && f.klipyId == klipyId) ||
        (url != null && (f.url == url || f.sourceUrl == url)),
  );

  /// Puts [favorite] first. One that is there already moves to the front.
  Future<void> addGifFavorite(SCommGifFavorite favorite) => _changeGifFavorites(
    (list) => [
      favorite,
      ...list.where(
        (f) =>
            f.url != favorite.url &&
            (favorite.klipyId == null || f.klipyId != favorite.klipyId),
      ),
    ],
  );

  Future<void> removeGifFavorite({String? klipyId, Uri? url}) =>
      _changeGifFavorites(
        (list) => list
            .where(
              (f) =>
                  !(klipyId != null && f.klipyId == klipyId) &&
                  !(url != null && f.url == url),
            )
            .toList(),
      );

  /// Account data only changes here when the next sync brings the write
  /// back, so a second change straight after the first would start from
  /// the old list and drop the first. So changes wait for each other, and
  /// each puts what it wrote in place at once.
  Future<void> _changeGifFavorites(
    List<SCommGifFavorite> Function(List<SCommGifFavorite>) change,
  ) {
    Future<void> write() async {
      final content = {
        'gifs': [
          for (final f in change(gifFavorites).take(sCommGifFavoritesMax))
            f.toJson(),
        ],
      };
      await setAccountData(userID!, sCommGifFavoritesType, content);
      accountData[sCommGifFavoritesType] = BasicEvent(
        type: sCommGifFavoritesType,
        content: content,
      );
    }

    final next = (_writes[this] ?? Future.value()).then(
      (_) => write(),
      onError: (_) => write(),
    );
    _writes[this] = next.catchError((_) {});
    return next;
  }
}

@visibleForTesting
List<SCommGifFavorite> parseGifFavorites(Map<String, Object?>? content) =>
    (content?['gifs'] as List? ?? const [])
        .map(SCommGifFavorite.fromJson)
        .nonNulls
        .toList();
