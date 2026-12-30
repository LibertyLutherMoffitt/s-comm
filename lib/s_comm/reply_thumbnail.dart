// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:typed_data';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/cards/card.dart';
import 'package:fluffychat/s_comm/formatting/timestamps.dart';
import 'package:fluffychat/utils/file_description.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/spoiler_extension.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// For a reply to a picture (or a sticker, or a video with a preview): a
/// tiny picture to show in place of "🖼️ … sent a picture". Null for any
/// other message, and for spoilers, which stay hidden.
Widget? sCommReplyThumbnail(Event event, double size) {
  final hasPicture = switch (event.messageType) {
    MessageTypes.Image || MessageTypes.Sticker => true,
    MessageTypes.Video => event.hasThumbnail,
    _ => false,
  };
  if (!hasPicture || event.redacted || event.isMsc4193Spoiler) return null;
  return ClipRRect(
    borderRadius: BorderRadius.circular(6),
    child: Stack(
      alignment: Alignment.center,
      children: [
        MxcImage(
          key: ValueKey('s-comm-reply-${event.eventId}'),
          event: event,
          isThumbnail: true,
          width: size,
          height: size,
          fit: BoxFit.cover,
          animated: false,
        ),
        if (event.messageType == MessageTypes.Video)
          Icon(
            Icons.play_circle_outline,
            size: size * 0.5,
            color: Colors.white,
          ),
      ],
    ),
  );
}

/// What a reply to a picture still says in words: its caption, if any.
String sCommReplyThumbnailText(Event event) => event.fileDescription ?? '';

/// The chat list's preview of a picture message: a tiny copy of it beside
/// its caption, or "Picture" (or "Sticker", "Video"), instead of
/// "🖼️ … sent a picture". Null for other messages.
({Widget thumbnail, String text})? sCommPicturePreview(Event event) {
  if (!AppSettings.showThumbnailsInTimeline.value) return null;
  final thumbnail = sCommReplyThumbnail(event, 20);
  if (thumbnail == null) return null;
  return (thumbnail: thumbnail, text: sCommPictureLabel(event) ?? '');
}

/// The chat list's preview of a poll, its question, of a card, its title, or of a
/// message with timestamps. Null for other events.
String? sCommPollPreview(Event event) {
  if (sCommCardPreview(event) ?? SCommTimestamps.previewOf(event)
      case final text?) {
    return text;
  }
  if (event.type != PollEventContent.startType || event.redacted) return null;
  try {
    final question =
        event.parsedPollEventContent.pollStartContent.question.mText;
    return '📊 ${question.trim().replaceAll('\n', ' ')}';
  } catch (_) {
    return null; // Malformed: "… started a poll" instead.
  }
}

/// A picture message in words, for notifications and the chat list: its
/// caption, or "Picture" (or "Sticker", "Video"). A card's title too, and
/// a message with timestamps. Null for other messages.
String? sCommPictureLabel(Event event) {
  if (sCommCardPreview(event) ?? SCommTimestamps.previewOf(event)
      case final text?) {
    return text;
  }
  final hasPicture = switch (event.messageType) {
    MessageTypes.Image || MessageTypes.Sticker => true,
    MessageTypes.Video => true,
    _ => false,
  };
  if (!hasPicture || event.redacted || event.type == EventTypes.Encrypted) {
    return null;
  }
  final caption = event.fileDescription?.trim().replaceAll('\n', ' ');
  if (caption != null && caption.isNotEmpty) return caption;
  return switch (event.messageType) {
    MessageTypes.Sticker => 'Sticker',
    MessageTypes.Video => 'Video',
    _ => 'Picture',
  };
}

/// The picture of a picture message, small, to show in an Android
/// notification. Null for other messages, spoilers, and when it can't be
/// had quickly.
Future<Uint8List?> sCommNotificationPicture(Event event) async {
  final hasPicture = switch (event.messageType) {
    MessageTypes.Image || MessageTypes.Sticker => true,
    MessageTypes.Video => event.hasThumbnail,
    _ => false,
  };
  if (!hasPicture || event.redacted || event.isMsc4193Spoiler) return null;
  try {
    final file = await event
        .downloadAndDecryptAttachment(getThumbnail: true)
        .timeout(const Duration(seconds: 10));
    if (file.bytes.length > 2 * 1024 * 1024) return null;
    return file.bytes;
  } catch (e) {
    Logs().w('s-comm: no picture for the notification', e);
    return null;
  }
}

/// On Android, a notification style that shows the picture [event] sends,
/// with [summary] under it. Null elsewhere, or when there's no picture.
Future<StyleInformation?> sCommNotificationPictureStyle(
  Event event, {
  required String title,
  required String summary,
  Uint8List? senderAvatar,
}) async {
  if (!PlatformInfos.isAndroid) return null;
  final picture = await sCommNotificationPicture(event);
  if (picture == null) return null;
  return BigPictureStyleInformation(
    ByteArrayAndroidBitmap(picture),
    contentTitle: title,
    summaryText: summary,
    largeIcon: senderAvatar == null
        ? null
        : ByteArrayAndroidBitmap(senderAvatar),
    hideExpandedLargeIcon: true,
  );
}
