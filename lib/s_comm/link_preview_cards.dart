// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:typed_data';

import 'package:fluffychat/s_comm/link_previews.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The link previews a message carries (SCommLinkPreviews), as cards
/// under its text: site, title, description and picture. YouTube and other
/// videos get a big picture with a play button. Nothing is fetched from
/// the site; the picture comes from the homeserver, decrypted here in an
/// encrypted room.
class SCommLinkPreviewCards extends StatelessWidget {
  final Event event;
  final Color textColor;
  final Color linkColor;

  /// How long after failing to load, a picture is tried again.
  @visibleForTesting
  static Duration retryPictureAfter = const Duration(seconds: 30);

  /// How many bytes of pictures are kept in memory, for all chats together.
  @visibleForTesting
  static int maxPictureBytes = 32 * 1024 * 1024;

  const SCommLinkPreviewCards({
    super.key,
    required this.event,
    required this.textColor,
    required this.linkColor,
  });

  @override
  Widget build(BuildContext context) {
    final previews = SCommLinkPreviews.of(event);
    if (previews.isEmpty || event.redacted) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(left: 12, right: 12, bottom: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          for (final p in previews)
            _Card(
              preview: p,
              room: event.room,
              textColor: textColor,
              linkColor: linkColor,
            ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final Map<String, Object?> preview;
  final Room room;
  final Color textColor;
  final Color linkColor;

  const _Card({
    required this.preview,
    required this.room,
    required this.textColor,
    required this.linkColor,
  });

  String? _s(String key) {
    final v = preview[key];
    return v is String && v.trim().isNotEmpty ? v.trim() : null;
  }

  @override
  Widget build(BuildContext context) {
    final link = _s('matched_url') ?? _s('og:url');
    final uri = link == null ? null : Uri.tryParse(link);
    final site = _s('og:site_name') ?? uri?.host.replaceFirst('www.', '');
    final title = _s('og:title');
    final description = _s('og:description');
    final isVideo =
        (_s('og:type')?.startsWith('video') ?? false) ||
        site == 'YouTube' ||
        (uri != null &&
            const {
              'youtu.be',
              'www.youtube.com',
              'youtube.com',
            }.contains(uri.host));
    final hintWidth = preview['og:image:width'];
    final hintHeight = preview['og:image:height'];
    final picture = _PreviewPicture.of(preview, room);

    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        if (site != null)
          Text(
            site,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: textColor.withAlpha(170)),
          ),
        if (title != null)
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: linkColor,
              fontSize: 14,
            ),
          ),
        if (description != null)
          Text(
            description,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: textColor),
          ),
      ],
    );

    if (picture == null) {
      return _CardFrame(
        link: link,
        textColor: textColor,
        linkColor: linkColor,
        child: text,
      );
    }

    return FutureBuilder<_Loaded?>(
      future: picture.load(),
      builder: (context, snapshot) {
        final loaded = snapshot.data;
        final done = snapshot.connectionState == ConnectionState.done;
        if (done && loaded == null) {
          return _CardFrame(
            link: link,
            textColor: textColor,
            linkColor: linkColor,
            child: text,
          );
        }
        // The picture's real size, else what the sender said, else 16:9.
        final w = loaded?.width ?? (hintWidth is int ? hintWidth : null);
        final h = loaded?.height ?? (hintHeight is int ? hintHeight : null);
        final known = w != null && h != null && w > 0 && h > 0;
        // A logo or icon goes small beside the text; a real picture (a
        // comic, a photo, a video's frame) goes big under it.
        final small = !isVideo && known && (w < 300 || h < 150);
        final image = loaded == null
            ? Container(color: Colors.black12)
            : Image.memory(
                loaded.bytes,
                fit: small ? BoxFit.cover : BoxFit.contain,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => Container(color: Colors.black12),
              );
        if (small) {
          return _CardFrame(
            link: link,
            textColor: textColor,
            linkColor: linkColor,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Expanded(child: text),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(width: 72, height: 72, child: image),
                ),
              ],
            ),
          );
        }
        // Show the whole picture: its own shape, as tall as 420 px (a long
        // comic is scaled down to fit rather than cropped).
        final aspect = known ? w / h : 16 / 9;
        return _CardFrame(
          link: link,
          textColor: textColor,
          linkColor: linkColor,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              text,
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: AspectRatio(
                  aspectRatio: aspect.clamp(0.25, 4.0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        image,
                        if (isVideo)
                          const Center(
                            child: CircleAvatar(
                              radius: 24,
                              backgroundColor: Colors.black54,
                              child: Icon(
                                Icons.play_arrow,
                                color: Colors.white,
                                size: 32,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The card's frame: a tinted box with a bar in the link colour, opening
/// [link] when tapped.
class _CardFrame extends StatelessWidget {
  final String? link;
  final Color textColor;
  final Color linkColor;
  final Widget child;

  const _CardFrame({
    required this.link,
    required this.textColor,
    required this.linkColor,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final link = this.link;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: Material(
        color: textColor.withAlpha(18),
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: link == null
              ? null
              : () => UrlLauncher(context, link).launchUrl(),
          child: Container(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: linkColor, width: 3)),
            ),
            padding: const EdgeInsets.all(10),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _Loaded {
  final Uint8List bytes;
  final int width;
  final int height;

  const _Loaded(this.bytes, this.width, this.height);
}

/// A preview's picture, from the homeserver: as it is, or downloaded and
/// decrypted (`beeper:image:encryption`). Its size is read from the
/// picture itself, so a comic shows in its own shape even when the sender
/// didn't say how big it is.
class _PreviewPicture {
  final Uri? plain;
  final Map<String, Object?>? encrypted;
  final Room room;

  const _PreviewPicture({this.plain, this.encrypted, required this.room});

  static _PreviewPicture? of(Map<String, Object?> preview, Room room) {
    final enc = preview['beeper:image:encryption'];
    if (enc is Map<String, Object?> && enc['url'] is String) {
      return _PreviewPicture(encrypted: enc, room: room);
    }
    final url = preview['og:image'];
    final uri = url is String ? Uri.tryParse(url) : null;
    if (uri == null || !uri.isScheme('mxc')) return null;
    return _PreviewPicture(plain: uri, room: room);
  }

  /// The pictures loaded, the least recently drawn first.
  static final Map<String, Future<_Loaded?>> _cache = {};

  /// How many bytes each picture in [_cache] takes.
  static final Map<String, int> _sizes = {};

  /// When a picture last failed to load. It may just have been the
  /// connection, so it is tried again, but not each time a message is drawn.
  static final Map<String, DateTime> _failedAt = {};

  Future<_Loaded?> load() {
    final url = plain?.toString() ?? encrypted!['url'] as String;
    final failedAt = _failedAt[url];
    if (failedAt != null &&
        DateTime.now().difference(failedAt) >
            SCommLinkPreviewCards.retryPictureAfter) {
      _failedAt.remove(url);
      _cache.remove(url);
    }
    final cached = _cache.remove(url);
    if (cached != null) return _cache[url] = cached;
    return _cache[url] = _load(url).then((loaded) {
      if (loaded == null) {
        _failedAt[url] = DateTime.now();
      } else {
        _sizes[url] = loaded.bytes.length;
        _dropOld(url);
      }
      return loaded;
    });
  }

  /// Forgets the pictures drawn longest ago until the rest, with [newest],
  /// fit in [SCommLinkPreviewCards.maxPictureBytes].
  static void _dropOld(String newest) {
    var total = _sizes.values.fold(0, (sum, size) => sum + size);
    for (final url in _cache.keys.toList()) {
      if (total <= SCommLinkPreviewCards.maxPictureBytes) return;
      if (url == newest) continue;
      final size = _sizes.remove(url);
      // Still loading, or failed.
      if (size == null) continue;
      _cache.remove(url);
      total -= size;
    }
  }

  Future<_Loaded?> _load(String url) async {
    try {
      final client = room.client;
      final mxc = Uri.parse(url);
      final uri = await mxc.getDownloadUri(client);
      final response = await client.httpClient.get(
        uri,
        headers: {'authorization': 'Bearer ${client.accessToken}'},
      );
      if (response.statusCode >= 400) return null;
      Uint8List? bytes = response.bodyBytes;
      final enc = encrypted;
      if (enc != null) {
        final key = enc['key'];
        final hashes = enc['hashes'];
        if (key is! Map || hashes is! Map) return null;
        bytes = await client.nativeImplementations.decryptFile(
          EncryptedFile(
            data: bytes,
            k: key['k'] as String,
            iv: enc['iv'] as String,
            sha256: hashes['sha256'] as String,
          ),
        );
      }
      if (bytes == null) return null;
      final size = await sCommPictureSize(bytes);
      if (size == null) return null;
      return _Loaded(bytes, size.$1, size.$2);
    } catch (e) {
      Logs().w('s-comm: link preview picture', e);
      return null;
    }
  }
}
