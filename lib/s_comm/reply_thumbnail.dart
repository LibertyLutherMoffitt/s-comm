// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/file_description.dart';
import 'package:fluffychat/utils/spoiler_extension.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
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
