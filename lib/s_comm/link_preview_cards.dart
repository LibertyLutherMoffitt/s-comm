// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:typed_data';

import 'package:fluffychat/s_comm/link_previews.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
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
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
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
    final width = preview['og:image:width'];
    final height = preview['og:image:height'];
    final wide =
        isVideo ||
        width is! int ||
        height is! int ||
        height == 0 ||
        width / height >= 1.3;
    final image = _PreviewImage.from(preview, room);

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
            child: image == null
                ? text
                : wide
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      text,
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: AspectRatio(
                          aspectRatio:
                              width is int && height is int && height > 0
                              ? (width / height).clamp(1.0, 2.0)
                              : 16 / 9,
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
                    ],
                  )
                : Row(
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
          ),
        ),
      ),
    );
  }
}

/// A preview's picture: from the homeserver as it is, or downloaded and
/// decrypted (`beeper:image:encryption`).
class _PreviewImage extends StatelessWidget {
  final Uri? plain;
  final Map<String, Object?>? encrypted;
  final Room room;

  const _PreviewImage({this.plain, this.encrypted, required this.room});

  static Widget? from(Map<String, Object?> preview, Room room) {
    final enc = preview['beeper:image:encryption'];
    if (enc is Map<String, Object?> && enc['url'] is String) {
      return _PreviewImage(encrypted: enc, room: room);
    }
    final url = preview['og:image'];
    if (url is String && url.startsWith('mxc://')) {
      return _PreviewImage(plain: Uri.parse(url), room: room);
    }
    return null;
  }

  static final Map<String, Future<Uint8List?>> _cache = {};

  Future<Uint8List?> _decrypted(Map<String, Object?> enc) =>
      _cache[enc['url'] as String] ??= () async {
        try {
          final client = room.client;
          final mxc = Uri.parse(enc['url'] as String);
          final uri = await mxc.getDownloadUri(client);
          final response = await client.httpClient.get(
            uri,
            headers: {'authorization': 'Bearer ${client.accessToken}'},
          );
          if (response.statusCode >= 400) return null;
          final key = enc['key'];
          final hashes = enc['hashes'];
          if (key is! Map || hashes is! Map) return null;
          return await client.nativeImplementations.decryptFile(
            EncryptedFile(
              data: response.bodyBytes,
              k: key['k'] as String,
              iv: enc['iv'] as String,
              sha256: hashes['sha256'] as String,
            ),
          );
        } catch (e) {
          Logs().w('s-comm: link preview picture', e);
          return null;
        }
      }();

  @override
  Widget build(BuildContext context) {
    final plain = this.plain;
    if (plain != null) {
      return MxcImage(
        uri: plain,
        fit: BoxFit.cover,
        isThumbnail: false,
        animated: false,
      );
    }
    final placeholder = Container(color: Colors.black12);
    return FutureBuilder<Uint8List?>(
      future: _decrypted(encrypted!),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) return placeholder;
        return Image.memory(
          bytes,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => placeholder,
        );
      },
    );
  }
}
