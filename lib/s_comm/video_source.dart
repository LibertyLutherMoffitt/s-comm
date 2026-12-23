// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';
import 'package:path_provider/path_provider.dart';
import 'package:universal_html/html.dart' as html;
import 'package:video_player/video_player.dart';

/// Where a video message plays from, chosen to start as soon as possible:
///
/// - a copy already saved on this device from an earlier play: at once;
/// - an unencrypted video on Android, Windows or Linux: streamed straight
///   from the server, so it starts after the first seconds have arrived
///   instead of after the whole file;
/// - otherwise (encrypted, or the web app, which can't send the sign-in
///   header with a stream): downloaded and decrypted whole, then saved on
///   this device so the next play is instant.
class SCommVideoSource {
  final VideoPlayerController controller;
  final String? _blobUrl;

  SCommVideoSource._(this.controller, [this._blobUrl]);

  /// Frees the player and, on the web, the in-memory copy.
  void dispose() {
    controller.dispose();
    final blobUrl = _blobUrl;
    if (blobUrl != null) html.Url.revokeObjectUrl(blobUrl);
  }

  /// [onProgress] gets the share downloaded so far (0 to 1), at most ten
  /// times a second so the screen isn't rebuilt for every network packet.
  static Future<SCommVideoSource> load(
    Event event, {
    void Function(double? progress)? onProgress,
  }) async {
    final file = kIsWeb ? null : await _cacheFile(event);
    if (file != null && await file.exists() && await file.length() > 0) {
      return SCommVideoSource._(VideoPlayerController.file(file));
    }

    final mxc = event.attachmentMxcUrl;
    if (!kIsWeb && !event.isAttachmentEncrypted && mxc != null) {
      final client = event.room.client;
      final uri = await mxc.getDownloadUri(client);
      return SCommVideoSource._(
        VideoPlayerController.networkUrl(
          uri,
          httpHeaders: {'authorization': 'Bearer ${client.accessToken}'},
        ),
      );
    }

    final size = event.content
        .tryGetMap<String, Object?>('info')
        ?.tryGet<int>('size');
    var lastReport = DateTime.fromMillisecondsSinceEpoch(0);
    final video = await event.downloadAndDecryptAttachment(
      onDownloadProgress: size == null || onProgress == null
          ? null
          : (bytes) {
              final now = DateTime.now();
              if (now.difference(lastReport).inMilliseconds < 100) return;
              lastReport = now;
              final share = bytes / size;
              onProgress(share < 1 ? share : null);
            },
    );

    if (kIsWeb) {
      // A blob URL, not a data: URI, which browsers choke on for anything
      // but small videos.
      final blobUrl = html.Url.createObjectUrlFromBlob(
        html.Blob([video.bytes], video.mimeType),
      );
      return SCommVideoSource._(
        VideoPlayerController.networkUrl(Uri.parse(blobUrl)),
        blobUrl,
      );
    }
    // Write to a temporary name first, so a play cut short never leaves a
    // half-written copy that looks complete.
    final partial = File('${file!.path}.part');
    await partial.writeAsBytes(video.bytes, flush: true);
    await partial.rename(file.path);
    return SCommVideoSource._(VideoPlayerController.file(file));
  }

  static Future<File> _cacheFile(Event event) async {
    final dir = await getTemporaryDirectory();
    final id = event.attachmentMxcUrl?.pathSegments.last ?? event.eventId;
    var name = Uri.encodeComponent(
      event.content.tryGet<String>('filename') ?? event.body,
    );
    // Keep the end, with the extension the player goes by.
    if (name.length > 60) name = name.substring(name.length - 60);
    return File('${dir.path}/s-comm-video-${Uri.encodeComponent(id)}_$name');
  }
}
